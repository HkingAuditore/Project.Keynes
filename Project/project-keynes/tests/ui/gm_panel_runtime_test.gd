extends SceneTree

class FakeRuntime:
	extends Node

	var snapshot_calls := 0
	var command_calls := 0
	var toggle_set_calls := 0
	var flow_report_calls := 0
	var tod_preview_calls := 0
	var toggle_state := false
	var tod_preview := {
		"ok": true,
		"preview": false,
		"uv": Vector2(0.25, 0.5),
		"height_scale": 1.0,
	}

	func get_gm_tod_sun_preview() -> Dictionary:
		return tod_preview.duplicate()

	func set_gm_tod_sun_preview(active: bool, uv: Vector2, height_scale: float) -> Dictionary:
		tod_preview_calls += 1
		tod_preview = {
			"ok": true,
			"preview": active,
			"uv": uv,
			"height_scale": height_scale,
		}
		return tod_preview.duplicate()

	func get_gm_capabilities() -> Dictionary:
		return {
			"commands": [
				{"id": "time.speed", "destructive": false, "args": [
					{"name": "value", "type": "float", "required": true,
						"choices": PackedFloat32Array(WorldRuntimeHost.GM_SPEED_PRESETS)}]},
				{"id": "economy.mint_to_treasury", "destructive": true, "args": [
					{"name": "amount", "type": "float", "required": true, "min": 0.0001}]},
				{"id": "country.rename", "destructive": true, "args": [
					{"name": "country_handle", "type": "int", "required": true},
					{"name": "name", "type": "string", "required": true}]},
				{"id": "economy.treasury_cash", "destructive": true, "args": [
					{"name": "country_handle", "type": "int", "required": false},
					{"name": "amount", "type": "float", "required": true},
					{"name": "mode", "type": "enum", "required": false, "default": "delta",
						"choices": PackedStringArray(["delta", "set"])}]},
				{"id": "country.set_era", "destructive": true, "args": [
					{"name": "country_handle", "type": "int", "required": false},
					{"name": "era", "type": "int", "required": true, "min": 0, "max": 10},
					{"name": "include_current_era", "type": "enum", "required": false,
						"default": "false", "choices": PackedStringArray(["false", "true"])}]},
				{"id": "economy.set_settlement_tier", "destructive": true, "args": [
					{"name": "cell", "type": "int", "required": false},
					{"name": "tier", "type": "int", "required": true, "min": 0, "max": 7}]},
				{"id": "economy.adjust_building", "destructive": true, "args": [
					{"name": "cell", "type": "int", "required": false},
					{"name": "building_id", "type": "string", "required": true,
						"choices": PackedStringArray(["granary", "farm"])},
					{"name": "count", "type": "int", "required": true},
					{"name": "mode", "type": "enum", "required": false, "default": "delta",
						"choices": PackedStringArray(["delta", "set"])}]},
			],
			"sandbox_catalog": {
				"eras": [{"index": 0, "id": "stone", "name": "石器时代"},
					{"index": 6, "id": "steam", "name": "蒸汽时代"}],
				"settlement_tiers": [{"tier": 0, "id": "wilderness", "name": "无人区", "threshold": 0},
					{"tier": 4, "id": "county_seat", "name": "县城", "threshold": 2500}],
				"goods": [{"id": "grain", "name": "粮食"}, {"id": "coal", "name": "煤炭"}],
				"buildings": [{"id": "granary", "name": "粮仓"}, {"id": "farm", "name": "农田"}],
				"technologies": [{"id": "tech.writing", "name": "文字", "era_index": 1}],
			},
			"toggles": [
				{"id": "simulation.paused", "label": "暂停模拟", "group": "模拟"},
				{"id": "visual.day_night", "label": "昼夜循环", "group": "视觉"},
				{"id": "diagnostics.dump_flow_tex_report", "label": "输出 FlowTex 完整诊断",
					"group": "诊断", "kind": "button"},
			],
		}

	func dump_flow_tex_report() -> Dictionary:
		flow_report_calls += 1
		return {"ok": true, "message": "测试 FlowTex 诊断完成"}

	func get_gm_snapshot(section: String, _context: Dictionary = {}) -> Dictionary:
		snapshot_calls += 1
		if section == "selected":
			return {"ok": false, "message": "尚未选中地块。"}
		if section == "sandbox":
			return {"ok": true, "revision": snapshot_calls, "data": {
				"world_ready": true,
				"player_country_handle": 101,
				"target_country_handle": 101,
				"target_country": {"handle": 101, "slot": 0, "is_player": true,
					"name": "测试帝国", "cash": 500000000, "era_index": 0,
					"era_name": "石器时代", "technology_count": 4, "territory_count": 5},
				"target_treasury_goods": {"grain": 25000},
				"countries": [
					{"handle": 101, "slot": 0, "is_player": true, "name": "测试帝国",
						"cash": 500000000, "era_index": 0, "era_name": "石器时代",
						"technology_count": 4, "territory_count": 5},
					{"handle": 202, "slot": 1, "is_player": false, "name": "邻国",
						"cash": 100000000, "era_index": 1, "era_name": "农耕时代",
						"technology_count": 12, "territory_count": 3},
				],
				"selected_cell": {"index": 7, "q": 1, "r": 2, "country_handle": 101,
					"country_name": "测试帝国", "settlement_name": "安城",
					"tier": 2, "tier_name": "乡村", "population": 120, "cohort_count": 3,
					"buildings": [{"id": "farm", "name": "农田", "count": 2}],
					"market_stock": {"grain": 4000}},
			}}
		return {"ok": true, "revision": snapshot_calls, "data": {
			"world": {"ready": true, "seed": 7, "width": 10, "height": 8, "cells": 80},
			"clock": {"day_index": 12, "year": 1, "month": 1, "day": 13,
				"paused": false, "speed": 1.0},
			"runtime": {"fast_tick": snapshot_calls, "last_tick_ms": 1},
		}}

	func execute_gm_command(command_id: String, _args: Dictionary) -> Dictionary:
		command_calls += 1
		if command_id == "time.speed":
			return {"ok": false, "message": "测试错误"}
		return {"ok": true, "message": "已排队", "queued": true, "effective_day": 13}

	func get_gm_toggle_state(toggle_id: String) -> Dictionary:
		return {"ok": true,
			"enabled": true if toggle_id == "visual.day_night" else toggle_state}

	func set_gm_toggle(_toggle_id: String, enabled: bool) -> Dictionary:
		toggle_set_calls += 1
		# Deliberately reject the requested state so the panel must read truth back.
		toggle_state = not enabled
		return {"ok": true, "enabled": toggle_state, "message": "已回读"}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.gui_embed_subwindows = true
	root.size = Vector2i(1280, 720)
	var runtime := FakeRuntime.new()
	root.add_child(runtime)
	var console := DebugConsole.new()
	console.console_mode = DebugConsole.ConsoleMode.PLAYER_GM
	root.add_child(console)
	console.set_main(runtime)
	console.open_panel()
	await process_frame
	var failures := PackedStringArray()
	var money_amount := console.find_child("GMTreasuryAmount", true, false) as SpinBox
	var speed_options := console.find_child("GMSpeedOptions", true, false) as OptionButton
	_expect(money_amount != null and money_amount.value == 10000.0,
		"GM treasury quick amount defaults to 10000", failures)
	_expect(speed_options != null and speed_options.get_item_id(speed_options.item_count - 1) == 1000,
		"GM quick speed offers 1000x", failures)
	if money_amount != null:
		(money_amount.get_parent().get_child(1) as Button).pressed.emit()
		var pending: Dictionary = console.get("_gm_pending_command")
		_expect(pending.get("command_id", "") == "economy.mint_to_treasury"
			and float(pending.get("args", {}).get("amount", 0)) == 10000.0,
			"GM treasury button prepares the mint command", failures)
		(console.get("_gm_confirmation") as ConfirmationDialog).hide()
		console.set("_gm_pending_command", {})

	var calls_when_open := runtime.snapshot_calls
	await create_timer(0.62).timeout
	_expect(runtime.snapshot_calls > calls_when_open, "visible 2Hz refresh", failures)
	_expect(runtime.toggle_set_calls == 0, "opening and refreshing GM panel never writes toggles", failures)
	_expect(runtime.tod_preview_calls == 0, "opening GM panel never locks the sun", failures)
	console.call("_show_gm_page", "toggles")
	console.call("_refresh_gm_toggles")
	var day_night_toggle: CheckBox = (
		(console.get("_gm_toggle_buttons") as Dictionary).get("visual.day_night")
	)
	_expect(day_night_toggle != null and day_night_toggle.button_pressed,
		"day/night checkbox mirrors enabled runtime default", failures)
	var flow_report_button: Button = (
		(console.get("_gm_action_buttons") as Dictionary).get("diagnostics.dump_flow_tex_report")
	)
	_expect(flow_report_button != null, "flow report action button built", failures)
	if flow_report_button != null:
		flow_report_button.pressed.emit()
		await process_frame
		_expect(runtime.flow_report_calls == 1, "flow report action calls runtime", failures)
	_expect(runtime.toggle_set_calls == 0, "toggle-state readback never invokes setter", failures)
	var sun_pad: Control = console.get("_gm_tod_sun_pad")
	_expect(sun_pad != null, "sun position pad is on the toggle page", failures)
	if sun_pad != null:
		sun_pad.emit_signal("sun_preview_requested", true, Vector2(0.5, 0.8), 1.25)
		_expect(runtime.tod_preview_calls == 1, "enabling map sun drag requests a preview lock", failures)
		_expect(bool(runtime.tod_preview.get("preview", false)), "preview lock is active", failures)
		var locked_uv: Vector2 = runtime.tod_preview.get("uv", Vector2.ZERO)
		_expect(is_equal_approx(locked_uv.x, 0.5) and is_equal_approx(locked_uv.y, 0.8),
			"preview keeps the dragged sun uv", failures)
	console.close_panel()
	await create_timer(0.25).timeout
	var calls_when_hidden := runtime.snapshot_calls
	await create_timer(0.62).timeout
	_expect(runtime.snapshot_calls == calls_when_hidden, "hidden polling stopped", failures)

	console.open_panel()
	await process_frame
	console.call("_on_gm_toggle_changed", true, "simulation.paused")
	var toggle: CheckBox = (console.get("_gm_toggle_buttons") as Dictionary).get("simulation.paused")
	_expect(toggle != null and not toggle.button_pressed, "toggle authoritative readback", failures)

	var input: LineEdit = console.get("_gm_command_input")
	input.text = "time.speed value=2"
	console.call("_submit_gm_command")
	var output: RichTextLabel = console.get("_gm_command_output")
	_expect(output.text.contains("测试错误"), "runtime error surfaced", failures)

	input.text = "country.rename country_handle=3 name=North"
	console.call("_submit_gm_command")
	var before_confirm := runtime.command_calls
	_expect(not (console.get("_gm_pending_command") as Dictionary).is_empty(),
		"destructive command pending confirmation", failures)
	_expect(runtime.command_calls == before_confirm, "no execution before confirmation", failures)
	console.call("_execute_pending_gm_command")
	_expect(runtime.command_calls == before_confirm + 1, "execution after confirmation", failures)

	var opened_log_dirs: Array[String] = []
	console.set("_log_dir_opener", func(path: String) -> Error:
		opened_log_dirs.append(path)
		return OK
	)
	var header_log_btn := console.find_child("GMHeaderOpenLogDirButton", true, false) as Button
	var page_log_btn := console.find_child("GMOpenLogDirButton", true, false) as Button
	_expect(header_log_btn != null and page_log_btn != null,
		"GM open log dir buttons exist in header and recording page", failures)
	if header_log_btn != null:
		header_log_btn.pressed.emit()
	if page_log_btn != null:
		page_log_btn.pressed.emit()
	var expected_log_dir := DebugConsole._resolve_log_output_dir()
	_expect(opened_log_dirs.size() == 2
		and opened_log_dirs[0] == expected_log_dir
		and opened_log_dirs[1] == expected_log_dir
		and DirAccess.dir_exists_absolute(expected_log_dir),
		"GM open log dir buttons ensure and open the resolved log directory", failures)
	_expect(output.text.contains("已打开日志文件夹"),
		"GM open log dir feedback recorded in output", failures)

	# Visual sandbox tab checks: country selector, Chinese filter, skip-confirm toggle, and dispatch.
	console.call("_on_gm_tab_selected", "sandbox")
	await process_frame
	var country_opt := console.find_child("GMSandboxCountryOption", true, false) as OptionButton
	var good_search := console.find_child("GMSandboxGoodSearch", true, false) as LineEdit
	var good_opt := console.find_child("GMSandboxGoodOption", true, false) as OptionButton
	var skip_confirm := console.find_child("GMSandboxSkipConfirm", true, false) as CheckBox
	var apply_era_btn := console.find_child("GMSandboxApplyEra", true, false) as Button
	var build_add_btn := console.find_child("GMSandboxBuildAdd", true, false) as Button
	_expect(country_opt != null and country_opt.item_count == 2,
		"sandbox country dropdown lists active countries", failures)
	_expect(skip_confirm != null and not skip_confirm.button_pressed,
		"sandbox skip-confirmation defaults to false", failures)
	if good_search != null and good_opt != null:
		good_search.text = "煤"
		good_search.text_changed.emit("煤")
		_expect(good_opt.item_count == 1 and good_opt.get_item_text(0).contains("煤炭"),
			"sandbox goods search filters by Chinese display name", failures)
	if apply_era_btn != null and skip_confirm != null:
		var before_era_calls := runtime.command_calls
		apply_era_btn.pressed.emit()
		_expect(runtime.command_calls == before_era_calls
			and not (console.get("_gm_pending_command") as Dictionary).is_empty(),
			"sandbox action requires confirmation when skip toggle is off", failures)
		(console.get("_gm_confirmation") as ConfirmationDialog).hide()
		console.set("_gm_pending_command", {})
		skip_confirm.button_pressed = true
		apply_era_btn.pressed.emit()
		_expect(runtime.command_calls == before_era_calls + 1,
			"sandbox action executes directly when skip toggle is on", failures)
	if build_add_btn != null:
		var before_build_calls := runtime.command_calls
		build_add_btn.pressed.emit()
		_expect(runtime.command_calls == before_build_calls + 1,
			"sandbox building add dispatches economy.adjust_building", failures)

	for failure in failures:
		push_error("[gm-panel-runtime] FAIL: %s" % failure)
	print("[gm-panel-runtime] %s" % ("PASS" if failures.is_empty() else "FAIL"))
	console.queue_free()
	runtime.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func _expect(condition: bool, label: String, failures: PackedStringArray) -> void:
	if not condition:
		failures.append(label)
