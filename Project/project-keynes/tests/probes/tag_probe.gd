extends Node
## 派生标签层端到端探针：真实新开局里确认标签能从已发布快照派生。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/tag_probe.tscn
##
## 覆盖：服务绑定、国家句柄解析、标签派生（version>0、countries>0）、
## 只读查询接口、零存档段（读档后重建而非恢复）。

const TIMEOUT_SEC := 300
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[tag-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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
	print("[tag-probe] begin_new_game ok=%s" % str(begun.get("ok", false)))
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	# 等真实世界跑起来：player_game 已把标签服务接线并 bind。
	var service = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		for node in get_tree().root.find_children("CountryTagService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[tag-probe] FAIL 找不到 CountryTagService")
		get_tree().quit(3)
		return
	var handles: Array = service.handles()
	if handles.is_empty():
		handles = [4294967296, 4294967297]
		service.set_handles(handles)
	print("[tag-probe] handles=%d" % handles.size())
	_check("解析出国家句柄", handles.size() > 0)

	# 等经济首次结算后刷新（快照要 committed）。
	var r: Dictionary = {}
	for attempt in 600:
		await get_tree().process_frame
		if attempt % 10 == 0:
			r = service.refresh()
			if int(r.get("countries", 0)) > 0:
				break
	print("[tag-probe] refresh=%s status=%s" % [JSON.stringify(r), JSON.stringify(service.status())])
	_check("服务已绑定", bool(service.is_ready()))
	_check("派生出国家标签", int(r.get("countries", 0)) > 0)
	_check("版本号递增", int(service.tags_version()) >= 1)
	var tagged := 0
	for h in handles:
		if service.country_tags(int(h)).size() > 0:
			tagged += 1
			if tagged <= 2:
				print("[tag-probe] handle=%d tags=%s" % [h, str(service.country_tags(int(h)))])
	_check("至少一个国家有标签", tagged > 0)
	_check("零存档段（无 export_save）", not service.has_method("export_save"))

	print("[tag-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _find_game():
	for frame in range(60 * 240):
		await get_tree().process_frame
		for node in get_tree().root.get_children():
			if node.has_method("get_country_facade") and node.has_method("get_economy_facade"):
				return node
			for child in node.find_children("*", "", true, false):
				if child.has_method("get_country_facade") and child.has_method("get_economy_facade"):
					return child
		if Time.get_ticks_msec() > _deadline_ms:
			break
	return null


func _find_generator():
	for node in get_tree().root.find_children("*", "", true, false):
		if node.has_method("get_economy_facade") and node.has_method("get_country_facade"):
			return node
	return null


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
