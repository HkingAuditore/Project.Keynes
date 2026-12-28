extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

class SurveyHost extends WorldRuntimeHost:
	func _bind_renderer_and_camera(safe_area: Rect2) -> void:
		var map := current_map()
		var start := _resolve_player_start_cell()
		var slot := int(map.country_slot_arr[start])
		var catalog := ResearchSignalCatalog.compile_native_catalog()
		var ids: PackedStringArray = catalog.research_signal_ids
		var potato := 1 << ResearchSignalCatalog.occupancy_bit_for_signal(catalog, &"bio.potato")
		# 磁针导航只补静态信号。用资源密集区独立覆盖大批量投递。
		var resources := PackedInt32Array()
		for i in ids.size():
			if ids[i].begins_with("resource."):
				resources.append(i)
		var offsets := PackedInt32Array([0])
		var signals := PackedInt32Array()
		var visible: PackedByteArray = VisionSolver.compute_visible_for_sources(
			map, _world_data, PackedInt32Array([start])).visible
		for cell in map.cell_count():
			map.bio_occupancy_bits_arr[cell] &= ~potato
			if visible[cell] and int(map.country_slot_arr[cell]) != slot:
				map.bio_occupancy_bits_arr[cell] |= potato
				signals.append_array(resources)
			offsets.append(signals.size())
		map.cell_research_signal_offsets = offsets
		map.cell_research_signal_ids = signals
		await super._bind_renderer_and_camera(safe_area)


func _create_host() -> WorldRuntimeHost:
	return SurveyHost.new()


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var country = generator.get_country_facade()
	var economy = generator.get_economy_facade()
	var start := int(generator.gameplay_start_report().get("cell", -1))
	var handle := int(country.cell_summary(start).get("country_handle", 0))
	var grant: Dictionary = country.grant_technology(handle, &"tech.magnetic_navigation", 2, 920001, true)
	_expect("magnetic navigation is scheduled for day two",
		bool(grant.get("ok", false)) and int(grant.get("effective_day", -1)) == 2)
	clock.set_speed(SPEED)
	var observations := 0
	for day in range(1, 4):
		_publish_day(host, clock, day)
		var settled := await _wait_golden_read_boundary(host, economy, day)
		_expect("remote observation scenario settles day %d" % day, settled)
		if not settled:
			return {}
		if day == 1 or day == 3:
			var snapshot: Dictionary = country.research_signal_snapshot(handle)
			var ids: PackedStringArray = ResearchSignalCatalog.compile_native_catalog().research_signal_ids
			var found: PackedInt32Array = snapshot.signal_ids
			var potato_index := found.find(ids.find("bio.potato"))
			var coal_index := found.find(ids.find("resource.coal"))
			_expect("visible foreign potatoes recorded once on day one, day %d" % day,
				potato_index >= 0 and snapshot.first_days[potato_index] == 1
				and snapshot.last_days[potato_index] == 1)
			# 起点预览可能已有第 0 天的煤炭证据，新增矿点应在勘察后才入账。
			var coal_day := int(snapshot.last_days[coal_index]) if coal_index >= 0 else -1
			_expect("new coal evidence requires the navigation sweep, day %d" % day,
				coal_day <= 0 if day == 1 else coal_day == 3)
		if day == 2:
			observations = int(host._runtime_last_commit.get("vision_observations", 0))
			_expect("the magnetic sweep exceeds the 256-command batch limit", observations > 256)
	var terminal: Array = country.poll_worker_command_receipts(0, 4096).get("receipts", [])
	var committed_on_day_three := 0
	for receipt in terminal:
		if int(receipt.effective_day) == 3 and String(receipt.status) == "Committed":
			committed_on_day_three += 1
	var research: Dictionary = country.research_signal_snapshot(handle)
	var last_days: PackedInt64Array = research.get("last_days", PackedInt64Array())
	_expect("the large observation batch settles on day three", committed_on_day_three >= observations)
	_expect("day-three observations reach the research ledger", last_days.has(3))
	print("REMOTE_VISION_BATCH day=2 observations=%d next_day_terminals=%d" % [
		observations, committed_on_day_three])
	return {}
