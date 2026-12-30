extends "res://tests/economy/satisfaction_runtime_test.gd"


func _init() -> void:
	call_deferred("_run_ui")


func _run_ui() -> void:
	root.size = Vector2i(1280, 720)
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var runtime := _configured_world(compiled, 4020, true, false,
		{"funds": 20000000000, "fixed_demand": true, "full_grade": true, "no_luxury": true})
	_run_cycle(runtime, 0)
	var snapshot: Dictionary = runtime.get_population_cell_snapshot(0)
	var explained: Dictionary = runtime.explain_cohort_satisfaction(snapshot.handles[0])
	var dims: PackedInt32Array = explained.dim_values_q16
	_expect("fully supplied households without luxury demand reach 小康", int(explained.living_standard_level) == 4)
	var vm := CellInspectorViewModel.new()
	var rows: Array = vm._satisfaction_dimension_rows(dims, 8, 0, int(explained.worst_dimension_id))
	var values: PackedFloat32Array = vm._cohort_satisfaction_dims_float(dims, 8, 0)
	_expect("an absent consumption tier is N/A in the detail rows", rows[3].value == "不适用")
	_expect("an absent consumption tier stays absent in radar data", values[3] == -1.0)
	_expect("comfort tooltip explains realized consumption", "实际享受" in String(rows[2].tooltip))
	var combined := dims.duplicate()
	combined.append_array(dims)
	combined[2] = 65535
	combined[10] = -1
	var averages: PackedFloat32Array = vm._compute_cell_avg_satisfaction_dims(
		PackedInt64Array([4, 100]), combined, 8)
	_expect("inapplicable population does not dilute dimension averages", averages[2] > 0.999)
	var row := {
		"population": "400 人", "population_raw": 400, "employed_raw": 0,
		"wealth": "人均 5000", "living_level": int(explained.living_standard_level), "living_standard": "小康",
		"satisfaction": "%.1f%%" % (float(explained.composite_q16) * 100.0 / 65536.0),
		"satisfaction_float": float(explained.composite_q16) / 65536.0,
		"satisfaction_rows": rows, "satisfaction_dims_float": values,
		"cell_reference_dims_float": values, "worst_dimension": rows[int(explained.worst_dimension_id)].name,
		"income": "0", "expense": "0", "net": "0",
	}
	var model: Dictionary = CellInspectorViewModel.cohort_dossier_model(row)
	_expect("the dossier preserves N/A instead of fabricating a percentage",
		model.dimension_bars[3].text == "不适用" and model.radar_values[3] == -1.0)
	var zero_weights := PackedInt32Array([45875, 39322, 0, 0, 45875, 32768, 45875, 26214])
	var dims_with_zero_comfort := dims.duplicate()
	dims_with_zero_comfort[2] = 0
	var rows_zero: Array = vm._satisfaction_dimension_rows(dims_with_zero_comfort, 8, 0, 2, zero_weights)
	_expect("zero-weight applicable dimension displays 不计入 instead of worst shortfall",
		rows_zero[2].value == "不计入" and not bool(rows_zero[2].counted) and
		not bool(rows_zero[2].worst) and "0.0%" in String(rows_zero[2].tooltip))
	var reason_row := row.duplicate(true)
	reason_row["satisfaction_rows"] = rows_zero
	reason_row["living_reason"] = "卡在舒适 0.0%（升贫困需 ≥10%）"
	reason_row["demand_groups"] = vm._PopulationMarket_delegate._group_demand_rows_by_usage(vm, [
		{
			"name": "衣物", "visible": true, "quantity_raw": 90, "daily_cost_raw": 22500,
			"need_names": ["衣着", "家庭用品"],
			"need_satisfaction_q16": 27525, "need_coverage_q16": 27525, "need_quality_grade_q16": 65536,
			"need_bonus_ratio_q16": 0,
			"need_breakdown": [
				{"id": "clothing", "name": "衣着", "satisfaction_q16": 55050},
				{"id": "household_goods", "name": "家庭用品", "satisfaction_q16": 0},
			],
		},
	])
	var reason_model: Dictionary = CellInspectorViewModel.cohort_dossier_model(reason_row)
	_expect("dossier KPI surfaces living blocker reason and mutes uncounted dim",
		reason_model.kpis[1].caption == "卡在舒适 0.0%（升贫困需 ≥10%）" and
		reason_model.dimension_bars[2].text == "不计入" and
		reason_model.dimension_bars[2].marker == -1.0 and
		"家庭用品 0%" in String(reason_model.demand_tier_bars[0].tooltip) and
		"衣着 84%" in String(reason_model.demand_tier_bars[0].tooltip))
	var container := Control.new()
	container.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	root.add_child(container)
	container.position = Vector2(330, 12)
	container.size = Vector2(620, 696)
	var paper := ColorRect.new()
	paper.color = UITokens.DOSSIER_PAPER
	container.add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dialog := load("res://scenes/ui/object_detail_dialog.tscn").instantiate() as ObjectDetailDialog
	container.add_child(dialog)
	dialog.set_embedded(true)
	dialog.show_details({"kind": "cohort", "name": "猎人", "subtitle": "有储蓄，舒适消费缺货",
		"icon": "profession.hunter", "row": row})
	await process_frame
	await process_frame
	_expect("the rendered dossier keeps eight dimension rows", dialog._cohort_refs.dimension_bars.row_count() == 8)
	if "--screenshot" in OS.get_cmdline_user_args():
		await create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_expect("the screenshot saves", image.save_png("res://tmp/consumption_satisfaction_ui.png") == OK)
	container.queue_free()
	await process_frame
	print("=== consumption satisfaction UI %s: checks=%d failures=%d ===" % [
		"PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
