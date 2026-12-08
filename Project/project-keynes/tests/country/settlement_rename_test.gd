extends SceneTree

## 玩家城市改名的后台行为：生效日、拒绝输入、重名、归属、降级清名、存档往返与状态哈希。
## 走真实的 ECP2 保存/恢复路径（和正式存档相同），不用旧的 PKEC 流。

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("聚居地目录可编译", bool(compiled.get("ok", false)))
	if bool(compiled.get("ok", false)) and ClassDB.class_exists("DCWorldExt"):
		var ext: Object = ClassDB.instantiate("DCWorldExt")
		if ext.has_method("queue_settlement_rename"):
			_run(compiled)
		else:
			_expect("原生库带有 queue_settlement_rename", false)
	print("=== settlement rename %s: checks=%d failures=%d ===" % [
		"PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run(compiled: Dictionary) -> void:
	var populations := PackedInt64Array([0, 1, 100, 500, 2500, 12500])
	var source: Object = _configured_world(compiled, populations, 7501)
	if source == null:
		return
	var handle := int(source.get_country_cell_summary(2).get("country_handle", 0))
	_expect("格 2 属于一个国家", handle != 0)
	var original_two := String(source.get_population_cell_summary(2).get("settlement_name", ""))
	var original_three := String(source.get_population_cell_summary(3).get("settlement_name", ""))
	_expect("格 2、3 有地名", not original_two.is_empty() and not original_three.is_empty())
	# 同种子、同周期推进的对照世界：名字不参与经济计算，所以没有改名的对照和
	# 只执行了合法改名的对照，在每个周期的状态哈希都应与被测世界在“同样已执行的改名”下一致。
	var control: Object = _configured_world(compiled, populations, 7501)
	var control_renamed: Object = _configured_world(compiled, populations, 7501)
	if control == null or control_renamed == null:
		return
	control_renamed.queue_settlement_rename(2, handle, "新罗马", 5, 2)

	# 入口只放行形状正确的请求；每条被拒绝的输入都必须真的被拒绝。
	_expect("空名被拒绝", not bool(source.queue_settlement_rename(2, handle, "", 0, 1).get("ok", true)))
	_expect("全空白名被拒绝", not bool(source.queue_settlement_rename(2, handle, "   ", 0, 1).get("ok", true)))
	_expect("超过 63 字节被拒绝",
		not bool(source.queue_settlement_rename(2, handle, "国".repeat(22), 0, 1).get("ok", true)))
	_expect("含控制字符被拒绝",
		not bool(source.queue_settlement_rename(2, handle, "新\n罗马", 0, 1).get("ok", true)))
	_expect("负地块号被拒绝",
		not bool(source.queue_settlement_rename(-1, handle, "新罗马", 0, 1).get("ok", true)))
	_expect("无效国家句柄被拒绝",
		not bool(source.queue_settlement_rename(2, handle + 987654, "新罗马", 0, 1).get("ok", true)))
	_run_cycle(source, 0)
	_run_cycle(control, 0)
	_run_cycle(control_renamed, 0)
	_expect("被拒绝的请求不改变状态哈希", source.get_economy_state_hash() == control.get_economy_state_hash())

	# 生效日之前名字不变；结算后才变，并通过聚落增量发布给前台。
	var revision_before := int(source.get_named_settlement_snapshot().get("revision", 0))
	_expect("合法请求入队", bool(source.queue_settlement_rename(2, handle, "新罗马", 5, 2).get("ok", false)))
	_expect("生效日之前名字不变",
		String(source.get_population_cell_summary(2).get("settlement_name", "")) == original_two)
	_run_cycle(source, 1)
	_run_cycle(control, 1)
	_run_cycle(control_renamed, 1)
	var renamed: Dictionary = source.get_population_cell_summary(2)
	_expect("生效日起使用新名字", String(renamed.get("settlement_name", "")) == "新罗马")
	_expect("改名后聚落仍然有名", bool(renamed.get("settlement_name_active", false)))
	var delta: Dictionary = source.get_settlement_delta(revision_before)
	var delta_cells: PackedInt32Array = delta.get("cell_indices", PackedInt32Array())
	var delta_names: PackedStringArray = delta.get("settlement_names", PackedStringArray())
	_expect("增量把新名字发布给前台",
		delta_cells.has(2) and delta_names[delta_cells.find(2)] == "新罗马")
	_expect("结算结果记为已改名", _result_code(source, 2) == "settlement_renamed")
	_expect("改名进入状态哈希", source.get_economy_state_hash() != control.get_economy_state_hash())
	_expect("同样的改名得到同样的状态哈希",
		source.get_economy_state_hash() == control_renamed.get_economy_state_hash())

	# 重名一律拒绝：既包括玩家起的名字，也包括别的地块的自动名字。
	source.queue_settlement_rename(3, handle, "新罗马", 10, 3)
	_run_cycle(source, 2)
	_run_cycle(control, 2)
	_run_cycle(control_renamed, 2)
	_expect("与玩家起的名字重名被拒绝",
		String(source.get_population_cell_summary(3).get("settlement_name", "")) == original_three
		and _result_code(source, 3) == "settlement_rename_duplicate")
	source.queue_settlement_rename(3, handle, original_two, 15, 4)
	_run_cycle(source, 3)
	_run_cycle(control, 3)
	_run_cycle(control_renamed, 3)
	_expect("与别的地块自动名字重名被拒绝",
		String(source.get_population_cell_summary(3).get("settlement_name", "")) == original_three
		and _result_code(source, 4) == "settlement_rename_duplicate")
	source.queue_settlement_rename(0, handle, "荒原镇", 20, 5)
	_run_cycle(source, 4)
	_run_cycle(control, 4)
	_run_cycle(control_renamed, 4)
	_expect("没有名字的地块不能改名", _result_code(source, 5) == "settlement_rename_no_settlement")
	_expect("被拒绝的改名不改变状态哈希",
		source.get_economy_state_hash() == control_renamed.get_economy_state_hash())

	# 改回原来的自动名字等于清除自定义名。
	source.queue_settlement_rename(2, handle, original_two, 25, 6)
	_run_cycle(source, 5)
	_run_cycle(control, 5)
	_expect("改回自动名字恢复默认",
		String(source.get_population_cell_summary(2).get("settlement_name", "")) == original_two
		and source.get_economy_state_hash() == control.get_economy_state_hash())

	_check_ownership(compiled, populations)
	_check_same_day_order(compiled, populations, handle)
	_check_save_round_trip(compiled, populations)
	_check_demotion_clears(compiled)


## 只有格子当天的所属国才能改名：别国的句柄被后台拒绝，所属国自己可以。
func _check_ownership(compiled: Dictionary, populations: PackedInt64Array) -> void:
	var world: Object = _configured_world(compiled, populations, 7504, true, 0, 5)
	if world == null:
		return
	var alpha := int(world.get_country_cell_summary(2).get("country_handle", 0))
	var beta := int(world.get_country_cell_summary(5).get("country_handle", 0))
	_expect("两个国家各有一个句柄", alpha != 0 and beta != 0 and alpha != beta)
	var before := String(world.get_population_cell_summary(5).get("settlement_name", ""))
	_expect("别国句柄的请求在入口通过形状检查", bool(world.queue_settlement_rename(5, alpha, "越权城", 0, 1).get("ok", false)))
	_run_cycle(world, 0)
	_expect("别国不能改名",
		String(world.get_population_cell_summary(5).get("settlement_name", "")) == before
		and _result_code(world, 1) == "settlement_rename_not_owner")
	world.queue_settlement_rename(5, beta, "乙国都", 5, 2)
	_run_cycle(world, 1)
	_expect("所属国可以改名",
		String(world.get_population_cell_summary(5).get("settlement_name", "")) == "乙国都"
		and _result_code(world, 2) == "settlement_renamed")


## 同一天两条改名同名：先到（sequence 小）的生效，后到的被拒绝，与提交先后无关。
func _check_same_day_order(compiled: Dictionary, populations: PackedInt64Array, _unused: int) -> void:
	var world: Object = _configured_world(compiled, populations, 7501)
	if world == null:
		return
	var handle := int(world.get_country_cell_summary(2).get("country_handle", 0))
	world.queue_settlement_rename(3, handle, "同名城", 0, 9)
	world.queue_settlement_rename(2, handle, "同名城", 0, 8)
	_run_cycle(world, 0)
	_expect("同日同名：sequence 小的先生效",
		String(world.get_population_cell_summary(2).get("settlement_name", "")) == "同名城"
		and String(world.get_population_cell_summary(3).get("settlement_name", "")) != "同名城"
		and _result_code(world, 9) == "settlement_rename_duplicate")


func _check_save_round_trip(compiled: Dictionary, populations: PackedInt64Array) -> void:
	var world: Object = _configured_world(compiled, populations, 7502)
	if world == null:
		return
	var handle := int(world.get_country_cell_summary(2).get("country_handle", 0))
	world.queue_settlement_rename(2, handle, "长安新城", 0, 1)
	_run_cycle(world, 0)
	# 第二条还没到生效日，必须随存档一起带走。
	world.queue_settlement_rename(4, handle, "待定城", 60, 2)
	var restored: Object = _restore_via_ecp2(world, compiled, populations.size(), 7502)
	_expect("ECP2 存档含自定义名可恢复", restored != null)
	if restored == null:
		return
	_expect("恢复后自定义名仍在",
		String(restored.get_population_cell_summary(2).get("settlement_name", "")) == "长安新城")
	_expect("恢复后状态哈希一致", restored.get_economy_state_hash() == world.get_economy_state_hash())
	var pending_before := String(restored.get_population_cell_summary(4).get("settlement_name", ""))
	_run_cycle(restored, 10)
	_expect("未到期的改名跨存档保持待办",
		String(restored.get_population_cell_summary(4).get("settlement_name", "")) == pending_before)
	_run_cycle(restored, 12)
	_expect("待办改名在生效日由恢复后的世界执行",
		String(restored.get_population_cell_summary(4).get("settlement_name", "")) == "待定城")
	# 恢复后重名检测仍然成立。
	restored.queue_settlement_rename(3, handle, "长安新城", 70, 3)
	_run_cycle(restored, 14)
	_expect("恢复后自定义名仍占用名字空间",
		_result_code(restored, 3) == "settlement_rename_duplicate")


## 聚落降级后失去名字，自定义名一起清掉；再次长成时拿到新的自动名字。
func _check_demotion_clears(compiled: Dictionary) -> void:
	var world: Object = _configured_world(compiled, PackedInt64Array([0, 0, 100, 500]), 7503)
	if world == null:
		return
	var handle := int(world.get_country_cell_summary(2).get("country_handle", 0))
	var generated := String(world.get_population_cell_summary(2).get("settlement_name", ""))
	world.queue_settlement_rename(2, handle, "临时城", 0, 1)
	_run_cycle(world, 0)
	_expect("降级前自定义名生效",
		String(world.get_population_cell_summary(2).get("settlement_name", "")) == "临时城")
	var person := int((world.get_population_cell_snapshot(2).get("handles", PackedInt64Array()) as PackedInt64Array)[0])
	_submit_population_delta(world, person, -20, 5, 2)
	_run_cycle(world, 1)
	_run_cycle(world, 2)
	var demoted: Dictionary = world.get_population_cell_summary(2)
	_expect("降级后失去地名", not bool(demoted.get("settlement_name_active", true)))
	_submit_population_delta(world, _largest_population_handle(world, 2), 30, 15, 4)
	_run_cycle(world, 3)
	var regrown: Dictionary = world.get_population_cell_summary(2)
	_expect("重新长成后不再沿用自定义名",
		bool(regrown.get("settlement_name_active", false))
		and String(regrown.get("settlement_name", "")) != "临时城")
	# 释放的自定义名可以被别人再用。
	world.queue_settlement_rename(3, handle, "临时城", 20, 5)
	_run_cycle(world, 4)
	_expect("释放后的自定义名可再次使用",
		String(world.get_population_cell_summary(3).get("settlement_name", "")) == "临时城")
	_expect("降级用例的自动名字不是自定义名", generated != "临时城")


func _restore_via_ecp2(source: Object, compiled: Dictionary, cells: int, seed: int) -> Object:
	var country_chunks: Array[PackedByteArray] = []
	if not bool(source.begin_country_save(4096).get("ok", false)):
		return null
	while true:
		var chunk: PackedByteArray = source.read_country_save_chunk(4096)
		if chunk.is_empty():
			break
		country_chunks.append(chunk)
	if not bool(source.end_country_save().get("ok", false)):
		return null
	var capture: Dictionary = source.capture_economy_ecp2(0)
	if not bool(capture.get("ok", false)):
		print("  ecp2 capture rejected=", capture)
		return null
	var restored: Object = _configured_world(compiled, PackedInt64Array(), seed, false, cells)
	if restored == null:
		return null
	if not bool(restored.begin_country_restore().get("ok", false)):
		return null
	for chunk in country_chunks:
		if not bool(restored.feed_country_restore_chunk(chunk).get("ok", false)):
			return null
	if not bool(restored.end_country_restore().get("ok", false)):
		return null
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	profile.starvation_death_rate_q32 = 0
	if not bool(restored.configure_economy(catalog, profile, cells, seed).get("ok", false)):
		return null
	var result: Dictionary = restored.restore_economy_ecp2(capture.get("bytes", PackedByteArray()))
	if not bool(result.get("ok", false)):
		print("  ecp2 restore rejected=", result)
		return null
	return restored


## 与 CountryTestHelper 相同的科技配置，但把 `beta_cell` 单独划给第二个国家。
func _configure_two_countries(ext: Object, catalog: Dictionary, cells: int, seed: int,
		beta_cell: int) -> bool:
	var starting := PackedStringArray()
	for id in catalog.get("technology_ids", PackedStringArray()):
		starting.append(id)
	var profile := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": starting}
	if not bool(ext.configure_country(catalog, profile, cells, seed).get("ok", false)):
		return false
	var alpha_cells := PackedInt32Array()
	for cell in range(cells):
		if cell != beta_cell:
			alpha_cells.append(cell)
	var territory := PackedInt32Array(alpha_cells)
	territory.append(beta_cell)
	var water := PackedByteArray()
	water.resize(cells)
	water.fill(0)
	var packet := {
		"country_ids": PackedStringArray(["country.alpha", "country.beta"]),
		"country_names": PackedStringArray(["甲国", "乙国"]),
		"country_cash": PackedInt64Array([0, 0]),
		"territory_offsets": PackedInt32Array([0, alpha_cells.size(), territory.size()]),
		"territory_cells": territory,
		"capital_cells": PackedInt32Array([alpha_cells[0], beta_cell]),
	}
	return bool(ext.bootstrap_country(packet, water).get("ok", false))


func _result_code(ext: Object, sequence: int) -> String:
	var rows: Dictionary = ext.settlement_rename_results()
	var sequences: PackedInt64Array = rows.get("sequences", PackedInt64Array())
	var codes: PackedStringArray = rows.get("codes", PackedStringArray())
	for i in range(sequences.size() - 1, -1, -1):
		if sequences[i] == sequence:
			return codes[i]
	return ""


func _configured_world(compiled: Dictionary, populations: PackedInt64Array,
		seed: int, bootstrap: bool = true, forced_cells: int = 0, beta_cell: int = -1):
	var cells := maxi(1, populations.size())
	if not bootstrap:
		cells = forced_cells
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_temp_365d"]:
		var values := PackedFloat32Array()
		values.resize(cells)
		values.fill(0.5)
		var slot: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(slot, 0, values)
	var zeros := PackedByteArray()
	zeros.resize(cells)
	zeros.fill(0)
	for slot_name in [&"cell_weather_type", &"cell_cover"]:
		var slot: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(slot, 0, zeros)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	if beta_cell < 0:
		if not CountryTestHelper.configure_all_technologies(ext, catalog, cells, seed):
			_expect("国家运行时可配置", false)
			return null
	elif not _configure_two_countries(ext, catalog, cells, seed, beta_cell):
		_expect("两国运行时可配置", false)
		return null
	if not bootstrap:
		return ext
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 5
	profile.starvation_death_rate_q32 = 0
	if not bool(ext.configure_economy(catalog, profile, cells, seed).get("ok", false)):
		_expect("经济运行时可配置", false)
		return null
	var worker_signature := (catalog.signature_keys as PackedStringArray).find("worker|default")
	var cell_indices := PackedInt32Array()
	var signature_ids := PackedInt32Array()
	var nonzero_populations := PackedInt64Array()
	var funds := PackedInt64Array()
	for cell in range(populations.size()):
		if populations[cell] <= 0:
			continue
		cell_indices.append(cell)
		signature_ids.append(worker_signature)
		nonzero_populations.append(populations[cell])
		funds.append(0)
	if not bool(ext.bootstrap_economy({
			"cell_indices": cell_indices,
			"signature_ids": signature_ids,
			"population": nonzero_populations,
			"funds": funds,
			"forced_named_cells": PackedInt32Array(),
		}, {}).get("ok", false)):
		_expect("人口可初始化", false)
		return null
	return ext


func _submit_population_delta(ext: Object, handle: int, amount: int,
		effective_day: int, sequence: int) -> void:
	var result: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([6]),
		"effective_days": PackedInt64Array([effective_day]),
		"sequences": PackedInt64Array([sequence]),
		"target_handles": PackedInt64Array([handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([amount]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("人口变更命令已接收", bool(result.get("ok", false)))


func _largest_population_handle(ext: Object, cell: int) -> int:
	var snapshot: Dictionary = ext.get_population_cell_snapshot(cell)
	var handles: PackedInt64Array = snapshot.get("handles", PackedInt64Array())
	var populations: PackedInt64Array = snapshot.get("populations", PackedInt64Array())
	var best := 0
	var best_population := -1
	for index in range(handles.size()):
		var population := int(populations[index]) if index < populations.size() else 0
		if population > best_population:
			best_population = population
			best = int(handles[index])
	return best


## 与 settlement_runtime_test 相同：一个周期 5 天，day_index = cycle * 5。
func _run_cycle(ext: Object, cycle: int) -> void:
	for slice in range(512):
		var report: Dictionary = ext.run_economy_slice({
			"day_index": cycle * 5,
			"tick_index": slice,
		})
		if bool(report.get("done", false)):
			return
	_expect("经济周期可提交", false)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
