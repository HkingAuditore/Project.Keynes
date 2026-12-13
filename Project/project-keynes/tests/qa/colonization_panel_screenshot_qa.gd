extends SceneTree

## 开拓面板的版面回归：家风特性、偏好榜与家族效果三段都要有可读的正文。
## 用 450 条「全部建筑」偏好复现玩家截图里的展开情形，确认榜上只剩前几项。
## 产物写到 res://tmp/（已忽略），需要真实渲染设备，所以和同目录的其他 QA 一样手动跑。

const WIDTHS := [1600, 1280]
const HEIGHT := 2100
const OUTPUT_TEMPLATE := "res://tmp/colonization_panel_qa_%d.png"


class Stub extends RefCounted:
	signal colonization_quotes_ready()
	func dispatch_cell_display_name(cell: int) -> String:
		return "白桥堡" if cell == 3 else "地块 696"
	func get_family_expeditions(_offset: int, _limit: int) -> Dictionary:
		return {"ok": true, "total": 0}
	func get_family_dispatch_candidates(source: int, _offset: int, _limit: int) -> Dictionary:
		return {"ok": true, "cell_idx": source, "total": 1, "has_more": false,
			"family_handles": PackedInt64Array([11]), "populations": PackedInt64Array([36]),
			"local_populations": PackedInt64Array([36]), "dispatchable_populations": PackedInt64Array([35]),
			"family_names": PackedStringArray(["白桥堡黄氏"]),
			"prestige_levels": PackedInt32Array([2]), "owned_buildings": PackedInt64Array([1]),
			"cash_claims": PackedInt64Array([363700])}
	func get_family_dispatch_preview(_handle: int, _source: int) -> Dictionary:
		var rows: Array = [
			{"id": "2:luxury", "axis": 2, "axis_name": "需求", "name": "奢侈消费",
				"factor_percent": 156.3, "delta_text": "+56%", "deviation": 56.3,
				"available": true, "availability_known": true},
			{"id": "2:status_goods", "axis": 2, "axis_name": "需求", "name": "身份消费",
				"factor_percent": 156.3, "delta_text": "+56%", "deviation": 56.3,
				"available": true, "availability_known": true},
		]
		for index in range(450):
			rows.append({"id": "0:building_%d" % index, "axis": 0, "axis_name": "投资",
				"name": "建筑 %03d" % index,
				"factor_percent": 138.7, "delta_text": "+39%", "deviation": 38.7,
				"available": index % 3 != 0, "availability_known": true})
		var output_tiers := PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：本城总体产出提高1%。",
			"威望Ⅱ：该家族分支所在的本地块会持续获得以下效果：本城总体产出提高2%。",
			"威望Ⅲ：该家族分支所在的本地块会持续获得以下效果：本城总体产出提高3%。"])
		var route_tiers := PackedStringArray([
			"威望Ⅰ：该家族分支所在的本地块会持续获得以下效果：商路人口奖励提高2%。",
			"威望Ⅱ：该家族分支所在的本地块会持续获得以下效果：商路人口奖励提高4%。",
			"威望Ⅲ：该家族分支所在的本地块会持续获得以下效果：商路人口奖励提高6%。"])
		var frontier_tiers := PackedStringArray([
			"威望Ⅰ：成功开拓时，新地块会获得以下效果：初始人口增加20。",
			"威望Ⅱ：成功开拓时，新地块会获得以下效果：初始人口增加30。"])
		return {"ok": true, "branch": {"populations": 36, "cash_claims": 363700,
				"owned_buildings": 1, "prestige_levels": 2},
			"behavior_rows": rows,
			"traits": {"display_names": PackedStringArray(["奢靡", "拓荒者", "听床师"]),
				"core": PackedByteArray([1, 1, 0]),
				"descriptions": PackedStringArray([
					"奢侈消费与身份消费的偏好权重提高 56.3%。",
					"本地人口低于 500 时，投资所有合法建筑的候选权重提高 38.7%。",
					"投资决策对当地税收与补贴的敏感度提高 20%。"]),
				"owned_effect_display_names": PackedStringArray([
					"本城总体产出加成", "商路人脉", "边疆开拓"]),
				"owned_effect_prestige_descriptions": [
					output_tiers, route_tiers, frontier_tiers]},
			"effects": {"ok": true, "prestige_level": 2,
				"effect_display_names": PackedStringArray(["本城总体产出加成", "商路人脉"]),
				"effect_current_descriptions": PackedStringArray([
					"当地当前威望档：本城总体产出提高 2%。",
					"当地当前威望档：商路人口奖励提高 4%。"]),
				"effect_prestige_descriptions": [output_tiers, route_tiers]}}
	func get_family_colonization_quotes(_target: int, _family: int, source: int,
			_offset: int, _limit: int) -> Dictionary:
		return {"ok": true, "kind": "colonize", "total": 1, "has_more": false,
			"family_handles": PackedInt64Array([11]), "source_cells": PackedInt32Array([source]),
			"maximum_populations": PackedInt64Array([35]), "quote_tokens": PackedInt64Array([1]),
			"source_settlement_names": PackedStringArray(["白桥堡"]),
			"surnames": PackedStringArray(["黄"])}
	func get_family_colonization_quote_detail(_token: int, _people: int) -> Dictionary:
		return {"ok": true, "travel_days": 12, "kit_place_buildings": true,
			"kit_building_ids": PackedInt32Array([1, 2, 3]),
			"kit_building_counts": PackedInt64Array([1, 1, 10]),
			"kit_building_display_names": PackedStringArray(["枯枝采集营地", "早期商栈", "采集营地"]),
			"kit_supported_population": 80, "kit_food_coverage_q16": 65536,
			"kit_partial": false}
	func get_colonization_target_prospect(cell_idx: int) -> Dictionary:
		return {
			"ok": true, "cell_index": cell_idx, "title": "冲积平原 · 温带草原",
			"region": "区域 14, 9", "ownership": "无主之地", "owned": false,
			"geo_summary": "平原 · 温带草原 · 临河", "climate_text": "温带 · 温和湿润",
			"has_river": true, "habitability": 0.84, "habitability_caption": "优良",
			"carrying_k_eff": 480, "population": 0,
			"resources": [
				{"id": "fertile_soil", "name": "肥沃土壤", "density_level": 5, "density_name": "丰饶", "reserve": 420000.0},
				{"id": "timber", "name": "木材", "density_level": 4, "density_name": "富集", "reserve": 180000.0},
				{"id": "copper_ore", "name": "铜矿", "density_level": 3, "density_name": "可采", "reserve": 65000.0},
			],
			"resource_gated": false,
			"species": [{"text": "野麦"}, {"text": "鹿群"}],
		}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tmp"))
	var failures := PackedStringArray()
	for width in WIDTHS:
		failures.append_array(await _capture(int(width)))
	for failure in failures:
		push_error(failure)
	print("[colonization-panel-qa] %s" % ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)


func _capture(width: int) -> PackedStringArray:
	var failures := PackedStringArray()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(width, HEIGHT)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(viewport)
	var host := Control.new()
	host.size = Vector2(viewport.size)
	host.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	viewport.add_child(host)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color("#9eb0b2")
	host.add_child(backdrop)
	var panel := (load("res://scenes/ui/colonization_planner_panel.tscn") as PackedScene) \
		.instantiate() as ColonizationPlannerPanel
	host.add_child(panel)
	panel.set_player_controller(Stub.new())
	panel.visible = true
	# 面板自己按视口宽度排版（45% 宽、紧凑档至少 560），夹具不覆盖它的尺寸。
	panel.open_source(3, 11)
	panel.try_target_cell(22)
	for index in range(8):
		await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	image.save_png(ProjectSettings.globalize_path(OUTPUT_TEMPLATE % width))
	if panel._state.trait_rows.row_count() != 3:
		failures.append("%d: traits should list every trait row" % width)
	if panel._state.trait_rows.row_details()[0].strip_edges().is_empty():
		failures.append("%d: trait rows should carry their description" % width)
	if panel._state.pref_rows.row_count() != 5:
		failures.append("%d: preferences should collapse to the top five" % width)
	if panel._state.effect_rows.row_count() != 3:
		failures.append("%d: effects should list active and not-yet-active rows" % width)
	if panel._state.effect_rows.row_values()[2] != "当地未生效":
		failures.append("%d: the trait-only effect should be marked as not active here" % width)
	if (panel.find_child("PrefKicker", true, false) as Label).text.find("447 项未显示") < 0:
		failures.append("%d: preference caption should report the folded remainder" % width)
	viewport.queue_free()
	await process_frame
	return failures
