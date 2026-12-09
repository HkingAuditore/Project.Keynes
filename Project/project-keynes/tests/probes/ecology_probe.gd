extends Node
## 生态端到端探针：真实新开局验证监控、退化/修复、存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/ecology_probe.tscn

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
		print("[ecology-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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
		for node in get_tree().root.find_children("EcologyService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[ecology-probe] FAIL 找不到 EcologyService")
		get_tree().quit(3)
		return
	_check("生态服务已绑定", bool(service.is_ready()))
	var cells: Array = service.status()["cells"]
	print("[ecology-probe] monitored=%d" % cells.size())
	_ok_or_fail("监控了地块", cells.size() > 0)

	# 造一个退化→修复周期。生态存量现在读真实逐格储量（不再是注入量），
	# 所以要改地图的 res_timber_reserve_arr / res_fertile_soil_reserve_arr。
	var cell := int(cells[0]["cell"])
	var map = service._world_map
	var baseline_stock: int = int(service.stock_of(cell))
	var timber: PackedFloat32Array = PackedFloat32Array(map.get("res_timber_reserve_arr")) if map != null else PackedFloat32Array()
	var soil: PackedFloat32Array = PackedFloat32Array(map.get("res_fertile_soil_reserve_arr")) if map != null else PackedFloat32Array()
	_ok_or_fail("地图有真实储量数组", timber.size() > cell and soil.size() > cell)
	if timber.size() > cell and soil.size() > cell:
		# 先记基线，再把该格储量压到 20%，模拟过度开采。get() 返回副本，
		# 必须用 set() 写回 MapData 属性，生态服务才会读到下降后的真实储量。
		service._capture_baseline(cell)
		var low := maxf(timber[cell], soil[cell]) * 0.2
		timber[cell] = low
		soil[cell] = low
		map.set("res_timber_reserve_arr", timber)
		map.set("res_fertile_soil_reserve_arr", soil)
		service.run_cycle()
		var depressed_stock: int = int(service.stock_of(cell))
		_ok_or_fail("真实储量下降后生态下降", depressed_stock < baseline_stock)
		# 修复：储量回填到基线，生态应回升到（远高于）退化时的水平。
		var base := maxf(float(service._baselines.get(cell, low)), low)
		timber[cell] = base
		soil[cell] = base
		map.set("res_timber_reserve_arr", timber)
		map.set("res_fertile_soil_reserve_arr", soil)
		service.run_cycle()
		# stock 是 0..MAX_STOCK 的归一化量纲，不能和真实储量 low 直接比较；
		# 恢复后应显著高于退化时的 stock。
		_ok_or_fail("真实储量恢复后生态回升", service.stock_of(cell) > depressed_stock + 1000)

	# 存档往返。生态存量以真实储量为准，读档后由 _sync_cell_from_world 刷新，
	# 所以只校验 schema 与读档成功，不再要求存量等于存档快照值。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	_ok_or_fail("读档恢复", bool(service.import_save(payload).get("ok", false)))

	print("[ecology-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _ok_or_fail(label: String, condition: bool) -> void:
	_check(label, condition)


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
