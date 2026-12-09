extends Node
## 事件骨架端到端探针：真实新开局验证服务绑定、难度切换、存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/event_probe.tscn

const TIMEOUT_SEC := 240
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[event-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
		get_tree().quit(1)
		return
	_deadline_ms = Time.get_ticks_msec() + TIMEOUT_SEC * 1000
	await get_tree().process_frame
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		get_tree().quit(1)
		return
	var config := NewGameConfig.create_default()
	config.base.map_width = 48
	config.base.map_height = 34
	config.base.initial_seed = 1
	var begun: Dictionary = flow.begin_new_game(config)
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var service = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		for node in get_tree().root.find_children("EventService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[event-probe] FAIL 找不到 EventService")
		get_tree().quit(3)
		return
	_check("事件服务已绑定", bool(service.is_ready()))
	_eq_or_fail("默认难度", service.difficulty(), "normal")

	# 难度切换 + 确定性事件判定。
	_ok_or_fail("切到 hard", bool(service.set_difficulty("hard").get("ok", false)))
	var fired: Array = []
	service.event_fired.connect(func(event: Dictionary) -> void: fired.append(event))
	for i in 60:
		service.run_cycle(i * 30)
	print("[event-probe] fired=%d status=%s" % [fired.size(), JSON.stringify(service.status())])
	_ok_or_fail("事件可触发", fired.size() > 0)
	if fired.size() > 0:
		_ok_or_fail("事件带后果", (fired[0]["effects"] as Array).size() > 0)

	# 难度与事件日志存档往返。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	_eq_or_fail("存档难度", String(payload.get("difficulty", "")), "hard")
	_ok_or_fail("读档恢复", bool(service.import_save(payload).get("ok", false)))
	_eq_or_fail("读档难度", service.difficulty(), "hard")

	print("[event-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _ok_or_fail(label: String, condition: bool) -> void:
	_check(label, condition)


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
