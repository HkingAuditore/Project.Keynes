extends SceneTree

const Catalog = preload("res://scripts/economy/technology_catalog.gd")
const Signals = preload("res://scripts/research/research_signal_catalog.gd")
const PanelScene = preload("res://scenes/ui/country_panel.tscn")
const CardScene = preload("res://scenes/ui/technology_detail_card.tscn")
const ORE := "development.ore_metal_practice_542_180d"
var failed := false

class ChainHost extends RefCounted:
	var _country_panel: CountryPanel
	var _good_chain_dialog = null

	func open_country_section(section: String, chapter: String) -> void:
		_country_panel.show_section(section, {"available": false})
		_country_panel.focus_economy_chapter(chapter)



func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	var catalog := Catalog.compile_native_catalog()
	var defs := Catalog.public_definitions(catalog)
	var ids: PackedStringArray = catalog.technology_ids
	var index := ids.find("tech.tin_identification")
	var states := PackedInt32Array()
	states.resize(defs.size())
	states.fill(5)
	states[index] = 1
	var amounts := PackedInt64Array()
	amounts.resize(defs.size())
	var sample := {"current_value": 541, "consecutive_days": 24}
	var model := {"technology_definitions": defs, "technology_eras": Catalog.public_era_metadata(),
		"technology_domains": Catalog.public_domain_metadata(), "technology_visual_edges": Catalog.public_visual_edges(),
		"technology_lanes": Catalog.public_lane_metadata(), "research_signal_definitions": Signals.public_metadata(),
		"research": {"technology_states": states, "technology_progress": amounts,
			"queue_offsets": PackedInt32Array([0,0,0,0,0])},
		"development": {"progress_by_signal": {ORE: sample}}}
	root.size = Vector2i(1280, 720)
	var panel := PanelScene.instantiate() as CountryPanel
	panel.theme = load("res://assets/themes/player_session_theme.tres")
	var host := SubViewport.new()
	host.size = Vector2i(1440, 900)
	root.add_child(host)
	host.add_child(panel)
	panel.section_selected.connect(func(section): panel.show_section(section, model if section == "technology" else {"available": false}))
	panel.show_section("technology", model)
	var workspace := panel._technology_workspace as TechnologyWorkspace
	workspace._selected_technology = index
	workspace._refresh_detail()
	workspace._set_detail_open(true)
	var card := workspace._detail as TechnologyDetailCard
	await process_frame
	await process_frame
	var audited := 0
	var routes := 0
	var metrics := {}
	for i in defs.size():
		var items := workspace._condition_items(i, states)
		for item in items:
			check(not String(item.text).is_empty(), str(defs[i].id))
			if item.has("route"):
				routes += 1
			if item.has("development"):
				check(not item.development.is_empty(), "unresolved development in " + str(defs[i].id))
				metrics[item.development.signal_id] = true
		audited += 1
	print("Condition audit: ", audited, " definitions, ", routes, " routes, ", metrics.size(), " distinct metrics")
	var route: Dictionary = defs[index].research_routes[0].condition
	var signal_index := int(workspace._signal_indices[ORE])
	var proof := {signal_index: {"count": 1}}
	var blank := PackedInt32Array()
	blank.resize(states.size())
	check(not workspace._evaluate_condition(route, blank, proof).met, "ore alone cannot replace knowledge")
	check(not workspace._evaluate_condition(route, states, {}).met, "knowledge alone cannot replace ore")
	check(workspace._evaluate_condition(route, states, proof).met, "knowledge plus ore opens route")
	check(workspace.TechnologyDetails.public_subjects(workspace, blank).is_empty(), "no hidden catalog subjects")
	var rows: Array = card._conditions._rows
	var ore := {}
	for row in rows:
		if row.key == ORE:
			ore = row
	check(not ore.is_empty() and ore.label.text.contains("0.541 / 0.542"), "ore threshold")
	if ore.is_empty():
		quit(1)
		return
	ore.toggle.button_pressed = true
	sample.current_value = 542
	sample.consecutive_days = 25
	workspace.refresh_research(model)
	check(ore.label.text.contains("25 / 180") and ore.extra.visible, "live progress and open rules")
	var link := ore.extra.get_child(0) as Button
	check(link != null, "public good is linked")
	if link != null:
		await process_frame
		card._scroll.ensure_control_visible(link)
		await process_frame
		var scroll := card._scroll.scroll_vertical
		check(scroll > 0, "nonzero return position")
		print("Leaving: ", scroll, " y=", link.global_position.y, " size=", card.size, " fold=", ore.extra.visible)
		link.pressed.emit()
		check(panel.current_section() == "economy" and panel._technology_return.back.visible, "open economy")
		check(panel._economy_dossier.current_chapter() == "market", "open market chapter")
		check(panel._economy_dossier.page("market")._technology_subject == link.get_meta("subject_id"), "correct good")
		sample.consecutive_days = 26
		var chain := ChainHost.new()
		chain._country_panel = panel
		preload("res://scripts/ui/game_ui/good_chain_routes.gd").on_building_jump_requested(
			chain, "industry", 0, "copper_ore_collector", "extractive", "地表铜矿采集场")
		check(panel._economy_dossier.page("industry")._technology_subject == "copper_ore_collector", "chain targets exact producer")
		panel._technology_return.back.pressed.emit()
		for f in 5:
			await process_frame
		check(panel.current_section() == "technology" and workspace._selected_technology == index, "return to technology")
		print("Return: ", card._scroll.scroll_vertical, " y=", link.global_position.y, " size=", card.size, " fold=", ore.extra.visible)
		check(ore.extra.visible and absi(scroll - card._scroll.scroll_vertical) <= 2, "restore scroll and fold")
		check(not panel._technology_return.back.visible, "clear return destination")
		check(ore.label.text.contains("26 / 180"), "return uses updated frame")
		check(link.has_focus(), "focus restored to original link")
		workspace.subject_requested.emit("building", "copper_ore_collector", link)
		check(panel._economy_dossier.current_chapter() == "industry", "direct building")
		panel.close_from_player()
		await process_frame
		await process_frame
		check(panel.current_section() == "technology", "return from building")
		panel.show_section("economy", {"available": false})
		check(not panel._technology_return.back.visible, "ordinary economy entry has no technology back action")
	panel.hide()
	var items := workspace._condition_items(index, states)
	for width in [240, 320, 360]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(width, 720)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(viewport)
		var preview := CardScene.instantiate() as TechnologyDetailCard
		preview.theme = panel.theme
		var rail := PanelContainer.new()
		rail.theme = panel.theme
		rail.theme_type_variation = &"PKDossierRailRight"
		viewport.add_child(rail)
		rail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rail.add_child(preview)
		preview.subjects = card.subjects
		preview.show_unknown(items, 1, index)
		for row in preview._conditions._rows:
			if row.key == ORE:
				row.toggle.button_pressed = true
		for f in 5:
			await process_frame
		preview._scroll.scroll_vertical = 10000
		await process_frame
		check(preview.size.x <= width and preview._body.size.x <= width, "overflow at %d" % width)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var path := OS.get_environment("TEMP").path_join("pk_conditions_%d.png" % width)
			check(viewport.get_texture().get_image().save_png(path) == OK, "capture")
			print(path)
		viewport.queue_free()
	host.queue_free()
	await process_frame
	print("Technology navigation: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
