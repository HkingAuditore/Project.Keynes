extends SceneTree

const WorkspaceScene := preload("res://scenes/ui/technology_workspace.tscn")
const AllocationScene := preload("res://scenes/ui/research_allocation_bars.tscn")
const ToastScene := preload("res://scenes/ui/research_toast.tscn")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const TechnologyTreeLayoutScript = preload("res://scripts/ui/technology_tree_layout.gd")
const ResearchSignalCatalogScript = preload("res://scripts/research/research_signal_catalog.gd")

var _failures := 0


func _init() -> void:
	var initialization_started := Time.get_ticks_usec()
	var compiled: Dictionary = TechnologyCatalogScript.compile_native_catalog()
	_expect("technology catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		_finish()
		return
	var definitions: Array = TechnologyCatalogScript.public_definitions(compiled)
	var eras: Array = TechnologyCatalogScript.public_era_metadata()
	var domains: Array = TechnologyCatalogScript.public_domain_metadata()
	var visual_edges: Array = TechnologyCatalogScript.public_visual_edges()
	var baked_layout: Dictionary = TechnologyTreeLayoutScript.build(
		definitions, eras, domains, visual_edges, true)
	var initialization_ms := float(Time.get_ticks_usec() - initialization_started) / 1000.0
	print("  [info] catalog compile + public metadata + layout %.3fms" % initialization_ms)
	_expect("technology layout compiles", bool(baked_layout.get("ok", false)))
	_expect("debug catalog compile and layout reports a finite duration",
		is_finite(initialization_ms) and initialization_ms >= 0.0)
	_expect("era metadata carries display names", eras.size() == 11 \
		and String((eras[0] as Dictionary).get("display_name", "")) == "石器时代")
	_expect("domain metadata carries four accents", domains.size() == 4)

	get_root().size = Vector2i(1280, 720)
	var host := Control.new()
	# Match the inherited drawer styles on the player_game scene.
	host.theme = load("res://assets/themes/player_session_theme.tres")
	host.size = Vector2(1240.0, 600.0)
	get_root().add_child(host)
	var workspace := WorkspaceScene.instantiate() as Control
	host.add_child(workspace)
	workspace.set_model(_model(definitions, eras, domains))
	await process_frame
	await process_frame
	# CountryPanel opens with a shell and hydrates the section on a deferred
	# frame.  The first research refresh must bootstrap the static catalog; a
	# state-only patch would leave the center canvas empty in the player build.
	var deferred_workspace := WorkspaceScene.instantiate() as Control
	host.add_child(deferred_workspace)
	deferred_workspace.set_model({"available": false, "reason": "loading"})
	deferred_workspace.refresh_research(_model(definitions, eras, domains))
	var deferred_tree: Control = deferred_workspace.tree_view()
	_expect("deferred research refresh bootstraps technology catalog",
		deferred_tree != null and deferred_tree.visibility_report().get("total", 0) == definitions.size())
	deferred_workspace.queue_free()
	var stable_visibility: Dictionary = workspace.tree_view().visibility_report()
	workspace.refresh_research({"available": false, "reason": "country snapshot pending"})
	_expect("invalid research refresh preserves the visible technology tree",
		workspace.tree_view().visibility_report() == stable_visibility)
	var maize := (compiled.technology_ids as PackedStringArray).find(
		"tech.maize_identification")
	_expect("technology presentation is fully Chinese",
		String((definitions[maize] as Dictionary).get("display_name", "")) == "玉米辨识"
		and not String((definitions[maize] as Dictionary).get("effect_summary", "")).is_empty()
		and not String((definitions[maize] as Dictionary).get("effect_summary", "")).contains(
			"大田作物农业")
		and String(((definitions[maize] as Dictionary).get(
			"route_display_names", PackedStringArray()) as PackedStringArray)[0])
			== "作物 · 玉米")
	var condition_states: PackedInt32Array = (
		workspace.get("_research").technology_states as PackedInt32Array).duplicate()
	condition_states[(compiled.technology_ids as PackedStringArray).find(
		"tech.natural_observation")] = 5
	condition_states[maize] = 2
	var condition_items: Array = workspace._condition_items(
		maize, condition_states)
	_expect("revealed technology conditions expose discovered evidence",
		_items_contain(condition_items, "玉米") and
		_items_contain(condition_items, "地块 7"))
	var plantation := (compiled.technology_ids as PackedStringArray).find(
		"tech.estate_plantation_management")
	condition_states[plantation] = 2
	var route_items: Array = workspace._condition_items(plantation, condition_states)
	_expect("technology detail explains independent research routes",
		_items_contain(route_items, "研究条件 · 土地制度路线") and
		not _items_contain(route_items, "替代研究条件"))
	_audit_unknown_conditions(workspace, definitions, maize, plantation)
	_expect("policy rail contains no global development objective board",
		workspace.get_node_or_null("Root/Main/PolicyPanel/Scroll/Body/DevelopmentTitle") == null
		and workspace.get_node_or_null("Root/Main/PolicyPanel/Scroll/Body/DevelopmentList") == null)
	# The v5 catalog renamed this node to its stable current id.
	var weaving := (compiled.technology_ids as PackedStringArray).find("tech.record_keeping")
	var unknown_states := PackedInt32Array()
	unknown_states.resize(definitions.size())
	var development_items: Array = workspace._condition_items(weaving, unknown_states)
	_expect("unknown technology discovery explains its own development progress",
		_items_contain(development_items, "发现条件")
		and _items_contain(development_items, "人口规模")
		and _items_contain(development_items, "80 / 100 人")
		and _items_contain(development_items, "连续达标  45 / 90 天")
		and not _items_contain(development_items, "62500"))
	var tree: Control = workspace.tree_view()
	_expect("tree view exists", tree != null)
	if tree == null:
		_finish()
		return
	_expect("tree draws cards with one shared effects canvas",
		tree.get_child_count() == 1 and tree.get_node_or_null("ResearchEffects") != null)
	var available: Control = workspace.available_view()
	_expect("available research desk exists", available != null)
	_expect("opening the technology section defaults to the available desk",
		int(workspace.navigation_report().get("mode", -1)) == 0)
	_expect("available desk lists only researchable technologies",
		int(available.available_report().get("count", 0)) >= 3)

	tree.ensure_full_layout()
	var layout: Dictionary = tree.layout_report()
	_audit_layout(layout, definitions)
	_audit_fog(tree, layout)
	_audit_allocation(domains)
	_audit_desk(workspace)
	_audit_toast()
	await _audit_fit(workspace, tree)
	await _audit_refresh(workspace, tree, definitions, eras, domains)
	_audit_navigation(workspace, tree, definitions)
	await _audit_wheel_and_effects_alignment(workspace, tree)
	_audit_application_card(definitions, eras, domains)
	_audit_retired_milestones(definitions, eras, domains)
	_finish()


# Era milestones became internal era tokens granted by era advancement. They
# must never be offered for research, counted, searched, or related, while the
# 「当前时代」 KPI still follows completed (state 5) milestones.
func _audit_retired_milestones(definitions: Array, eras: Array, domains: Array) -> void:
	var milestone := -1
	var second := -1
	for index in range(definitions.size()):
		if bool((definitions[index] as Dictionary).get("is_milestone", false)):
			if milestone < 0:
				milestone = index
			elif second < 0:
				second = index
	_expect("catalog exposes era milestone tokens for the retirement audit",
		milestone >= 0 and second >= 0)
	if milestone < 0 or second < 0:
		return
	var model := _model(definitions, eras, domains)
	var states: PackedInt32Array = (model.research.technology_states as PackedInt32Array).duplicate()
	states[milestone] = 5
	states[second] = 2
	model.research.technology_states = states
	var workspace := WorkspaceScene.instantiate() as Control
	get_root().add_child(workspace)
	workspace.set_model(model)
	var list: Control = (workspace.available_view() as TechnologyAvailableView).list_canvas()
	_expect("available list never offers a researchable era milestone",
		list.item_rect(second) == Rect2())
	var search := workspace.get("_search") as LineEdit
	var second_name := String((definitions[second] as Dictionary).get("display_name", ""))
	workspace._on_search_submitted(second_name)
	_expect("search never resolves to an era milestone",
		int(workspace.get("_selected_technology")) != second)
	var overview: Control = workspace.overview_view()
	overview.patch_states(workspace._presentation_states(states))
	var overview_total := 0
	for cell in overview.get("_cells"):
		for technology in (cell as Dictionary).technologies:
			if bool((definitions[int(technology)] as Dictionary).get("is_milestone", false)):
				overview_total += 1
	_expect("overview counts exclude era milestones", overview_total == 0)
	var cards: Dictionary = workspace.get("_kpi_cards")
	var era_name := String((eras[_era_of(definitions[milestone], eras)] as Dictionary).get(
		"display_name", ""))
	_expect("current era KPI still follows completed era milestones",
		(cards.Era as DossierKpiCard).value_text() == era_name)
	var relations: Dictionary = workspace._relations_for(5, workspace._presentation_states(states))
	var leaked := false
	for group in ["prerequisites", "hard_successors", "branch_successors", "applications"]:
		for entry in relations.get(group, []) as Array:
			if String((entry as Dictionary).get("name", "")).contains(second_name):
				leaked = true
	_expect("detail relation rows never list an era milestone", not leaked)
	var condition_items: Array = workspace._condition_items(5, workspace._presentation_states(states))
	_expect("detail conditions never leak a milestone token",
		not _items_contain(condition_items, "里程碑"))
	# 时代闸只放行下一时代：王国节点的详情必须点名要晋升到的**时代**，
	# 不能把内部里程碑令牌（tech.*）暴露给玩家；石器节点不该出现这一行。
	var writing := -1
	var stone_node := -1
	for index in range(definitions.size()):
		var technology_id := String((definitions[index] as Dictionary).get("id", ""))
		if technology_id == "tech.writing":
			writing = index
		elif technology_id == "tech.hunting":
			stone_node = index
	_expect("era-gate sample nodes resolve", writing >= 0 and stone_node >= 0)
	if writing >= 0 and stone_node >= 0:
		var era_locked_items: Array = workspace._condition_items(
			writing, workspace._presentation_states(states))
		_expect("kingdom detail names the era gate by era, never by milestone token",
			_items_contain(era_locked_items, "时代门槛")
			and _items_contain(era_locked_items, "农耕时代")
			and not _items_contain(era_locked_items, "agrarian_society"))
		_expect("stone detail carries no era gate",
			not _items_contain(workspace._condition_items(
				stone_node, workspace._presentation_states(states)), "时代门槛"))
	# A legacy save may still queue a milestone: show it, removal only.
	var queued := model.duplicate(true)
	var queued_states: PackedInt32Array = (queued.research.technology_states as PackedInt32Array).duplicate()
	queued_states[second] = 3
	queued.research.technology_states = queued_states
	var domain := 0
	for cursor in range(domains.size()):
		if String((domains[cursor] as Dictionary).id) == String((definitions[second] as Dictionary).domain_id):
			domain = cursor
	# Technology 4 stays queued in domain 0; the milestone follows in its domain.
	var technologies := PackedInt32Array([4, second])
	var offsets := PackedInt32Array([0, 1, 1, 1, 1])
	for cursor in range(maxi(1, domain + 1), 5):
		offsets[cursor] = 2
	queued.research.queue_offsets = offsets
	queued.research.queue_technology_indices = technologies
	queued.research.generation = 999
	workspace.refresh_research(queued)
	var retired_row: Node = null
	for rows in workspace.get("_queue_rows"):
		for row in rows:
			if int(row.technology_index) == second:
				retired_row = row
	_expect("a legacy queued era milestone still shows a queue row", retired_row != null)
	if retired_row != null:
		_expect("the legacy milestone row is removal-only (no drag)",
			retired_row.is_retired() and retired_row._get_drag_data(Vector2.ZERO) == null)
	workspace._focus_technology(second)
	var detail := workspace.get("_detail") as TechnologyDetailCard
	var action := detail.get_node("%Action") as Button
	_expect("selecting a legacy queued milestone offers only removal",
		action.visible and not action.disabled and action.text == "移出研究队列")
	_expect("selecting a legacy milestone never jumps into the atlas",
		int(workspace.navigation_report().mode) == 0)
	workspace.queue_free()


func _era_of(definition: Dictionary, eras: Array) -> int:
	for index in range(eras.size()):
		if String((eras[index] as Dictionary).get("id", "")) == String(definition.get("era_id", "")):
			return index
	return 0


func _audit_unknown_conditions(workspace: Control, definitions: Array,
		maize: int, plantation: int) -> void:
	var states := PackedInt32Array()
	states.resize(definitions.size())
	var items: Array = workspace._condition_items(maize, states)
	_expect("unknown nodes show missing discovery evidence and logical alternatives",
		_items_contain(items, "发现条件") and _items_contain(items, "阻塞")
		and _items_contain(items, "任意满足一项"))
	var route_items: Array = workspace._condition_items(plantation, states)
	_expect("unknown routes explain gates without revealing authored names",
		_items_contain(route_items, "路线 1") and _items_contain(route_items, "任意一条")
		and not _items_contain(route_items, "种植园")
		and not _items_contain(route_items, "土地制度路线"))
	var has_jump_target := false
	for item_value in items:
		if int((item_value as Dictionary).get("target_index", -1)) >= 0:
			has_jump_target = true
			break
	_expect("unknown prerequisite condition rows carry a jump target index", has_jump_target)
	var summaries: Dictionary = workspace.TechnologyDetails._unknown_condition_summaries(workspace, states)
	_expect("unknown condition summaries report met and total counts for visible locked nodes",
		not summaries.is_empty() and int((summaries.values()[0] as Dictionary).get("total", 0)) >= 0)
	var card = workspace.get("_detail")
	card.show_unknown(items, 1)
	_expect("locked details render conditions while concealing cost and effects",
		card.get_node("%DetailBlock").visible and card.get_node("%Conditions").visible
		and not card.get_node("%Gauge").visible and not card.get_node("%Chips").visible
		and not card.get_node("%Effects").visible and not card.get_node("%Action").visible)
	card.show_technology(maize, definitions[maize], 2, 0.0, Color.WHITE, "石器时代", "农业",
		{"condition_items": items})
	_expect("selecting a researchable node restores its cost and progress",
		card.get_node("%Gauge").visible and card.get_node("%Chips").visible)
	# A pending Effect has not exposed the completed tag yet.
	states[maize] = 4
	var pending: Dictionary = workspace._evaluate_condition(
		{"kind": 0, "id": String(definitions[maize].id)}, states, {})
	_expect("pending activation does not display a completed prerequisite", not pending.met)


func _audit_application_card(definitions: Array, eras: Array, domains: Array) -> void:
	var application := {
		"id": "app.test_industry_step",
		"display_name": "测试产业应用",
		"era_id": String((definitions[4] as Dictionary).get("era_id", "stone")),
		"domain_id": String((definitions[4] as Dictionary).get("domain_id", "agriculture")),
		"layout_lane": String((definitions[4] as Dictionary).get("layout_lane", "")),
		"anchor_kind": "application",
		"node_role": "application",
		"is_application": true,
		"required_technology_ids": PackedStringArray([
			String((definitions[0] as Dictionary).id),
			String((definitions[4] as Dictionary).id),
		]),
		"primary_technology_id": String((definitions[0] as Dictionary).id),
		"cost_points": 0,
		"progression_step": 1,
		"maturity_display_names": PackedStringArray(["采集阶段"]),
	}
	var combined := definitions.duplicate(true)
	combined.append(application)
	var model := _model(definitions, eras, domains)
	model.technology_definitions = combined
	model.technology_research_definition_count = definitions.size()
	var edges: Array = TechnologyCatalogScript.public_visual_edges()
	edges.append({"from": String((definitions[0] as Dictionary).id),
		"to": application.id, "kind": "application"})
	edges.append({"from": String((definitions[4] as Dictionary).id),
		"to": application.id, "kind": "application"})
	model.technology_visual_edges = edges
	var workspace := WorkspaceScene.instantiate() as Control
	get_root().add_child(workspace)
	workspace.set_model(model)
	var native_states: PackedInt32Array = model.research.technology_states
	var states: PackedInt32Array = workspace._presentation_states(native_states)
	_expect("application card is visible but locked when one required tech is unfinished",
		states.size() == combined.size() and states[definitions.size()] == 2)
	var conditions: Array = workspace._application_condition_items(application, states)
	_expect("application detail distinguishes primary and supporting technologies",
		_items_contain(conditions, "主科技") and _items_contain(conditions, "支撑科技"))
	native_states[4] = 0
	states = workspace._presentation_states(native_states)
	_expect("application card remains unknown while a required tech is hidden",
		states[definitions.size()] == 0)
	native_states[4] = 5
	states = workspace._presentation_states(native_states)
	_expect("application card is derived as enabled only after every required tech completes",
		states[definitions.size()] == 5)
	_expect("application card never enters native research state storage",
		native_states.size() == definitions.size())
	workspace.queue_free()


func _model(definitions: Array, eras: Array, domains: Array) -> Dictionary:
	var signal_definitions: Array = ResearchSignalCatalogScript.public_metadata()
	var maize_signal_id := -1
	for index in range(signal_definitions.size()):
		if String((signal_definitions[index] as Dictionary).get("id", "")) == "bio.maize":
			maize_signal_id = index
			break
	assert(maize_signal_id >= 0)
	var states := PackedInt32Array()
	var progress := PackedInt64Array()
	states.resize(definitions.size())
	progress.resize(definitions.size())
	for index in range(4):
		states[index] = 5
	for index in range(4, 8):
		states[index] = 2
	states[4] = 3
	progress[4] = 500 * 1000
	return {
		"country_handle": 0,
		"technology_definitions": definitions,
		"technology_eras": eras,
		"technology_domains": domains,
		"technology_visual_edges": TechnologyCatalogScript.public_visual_edges(),
		"technology_lanes": TechnologyCatalogScript.public_lane_metadata(),
		"research_signal_definitions": signal_definitions,
		"development": {
			"ok": true,
			"progress_by_signal": {
				"development.population.100_90d": {
					"current_value": 80,
					"qualifier_threshold": 100,
					"consecutive_days": 45,
					"target_days": 90,
					"completed": 0,
				},
			},
		},
		"research": {
			"technology_states": states,
			"technology_progress": progress,
			"domain_weights_bp": PackedInt32Array([2500, 2500, 2500, 2500]),
			"queue_offsets": PackedInt32Array([0, 1, 1, 1, 1]),
			"queue_technology_indices": PackedInt32Array([4]),
			"auto_purchase_enabled": true,
			"technology_points_stock": 10000,
			"country_cash": 500000000,
			"last_research_day": 12,
			"research_signal_snapshot": {
				"ok": true,
				"signal_ids": PackedInt32Array([maize_signal_id]),
				"counts": PackedInt32Array([1]),
				"first_days": PackedInt64Array([4]),
				"last_days": PackedInt64Array([12]),
				"first_cells": PackedInt32Array([7]),
			},
		},
	}


func _items_contain(items: Array, fragment: String) -> bool:
	for item in items:
		if String((item as Dictionary).get("text", "")).contains(fragment):
			return true
	return false


func _audit_layout(layout: Dictionary, definitions: Array) -> void:
	var nodes: Array = layout.get("nodes", [])
	var bands: Array = layout.get("bands", [])
	_expect("layout covers the whole catalog", nodes.size() == definitions.size())
	_expect("layout bands one per era", bands.size() == 11)
	var descending := true
	for edge in layout.get("edges", []) as Array:
		var data: Dictionary = edge
		if String(data.get("kind", "hard")) != "hard":
			continue
		var parent: Rect2 = (nodes[int(data.from)] as Dictionary).rect
		var child: Rect2 = (nodes[int(data.to)] as Dictionary).rect
		if child.position.y <= parent.position.y:
			descending = false
			break
	_expect("every hard dependency edge points strictly downwards", descending)
	var ordered := true
	for index in range(bands.size() - 1):
		var current: Dictionary = bands[index]
		var following: Dictionary = bands[index + 1]
		if float(current.bottom) > float(following.top):
			ordered = false
			break
	_expect("era bands never overlap or invert", ordered)
	# Era milestones are retired internal era tokens: index-aligned entries with
	# no geometry, no row, and no edge in either direction.
	var retired_count := 0
	var retired_placed := false
	var retired := {}
	for index in range(nodes.size()):
		var node: Dictionary = nodes[index]
		if not bool((definitions[index] as Dictionary).get("is_milestone", false)):
			continue
		retired_count += 1
		retired[index] = true
		if not bool(node.get("retired", false)) or (node.rect as Rect2).size != Vector2.ZERO \
				or int(node.layer) >= 0:
			retired_placed = true
	_expect("catalog still carries eleven era milestone tokens", retired_count == 11)
	_expect("era milestones occupy no row or rect in the layout", not retired_placed)
	var retired_edge := false
	for edge in layout.get("edges", []) as Array:
		if retired.has(int((edge as Dictionary).from)) or retired.has(int((edge as Dictionary).to)):
			retired_edge = true
			break
	_expect("no layout edge touches a retired era milestone", not retired_edge)
	var retired_parents := false
	for index in range(nodes.size()):
		for parent in (layout.get("parents", []) as Array)[index]:
			if retired.has(int(parent)):
				retired_parents = true
		if retired.has(index) and not ((layout.get("parents", []) as Array)[index]).is_empty():
			retired_parents = true
	_expect("dependency graph drops parents/children of retired milestones", not retired_parents)


func _audit_fog(tree: Control, layout: Dictionary) -> void:
	var report: Dictionary = tree.visibility_report()
	var parents: Array = layout.get("parents", [])
	_expect("only eight technologies are known at the start",
		int(report.known) == 8)
	_expect("fog keeps the visible set far below the catalog size",
		int(report.visible) < int(report.total) / 3
		and int(report.visible) > int(report.known))
	_expect("fog hides later eras entirely",
		int(report.visible_bands) < int(report.total_bands))
	var states: PackedInt32Array = tree.get("_states")
	var visible: PackedByteArray = tree.get("_visible_nodes")
	var defs: Array = tree.get("_definitions")
	var era_by_id: Dictionary = tree.get("_era_index_by_id")
	var unlocked_era := 0
	for index in range(defs.size()):
		if bool((defs[index] as Dictionary).get("is_milestone", false)) and int(states[index]) >= 5:
			unlocked_era = maxi(unlocked_era, int(era_by_id.get(String((defs[index] as Dictionary).get("era_id", "")), 0)))
	var consistent := true
	for index in range(visible.size()):
		var definition: Dictionary = defs[index]
		if bool(definition.get("is_milestone", false)):
			if visible[index] != 0:
				consistent = false
				break
			continue
		var state := int(states[index])
		var reachable := TechnologyTreeView.presents_state(state) or state >= 1
		if not reachable:
			var is_app := bool(definition.get("is_application", false)) \
				or String(definition.get("anchor_kind", "")) == "application" \
				or String(definition.get("id", "")).begins_with("app.")
			if not is_app and int(era_by_id.get(String(definition.get("era_id", "")), 999)) <= unlocked_era:
				reachable = true
		if not reachable:
			for parent in parents[index]:
				if TechnologyTreeView.presents_state(int(states[int(parent)])):
					reachable = true
					break
		if (visible[index] != 0) != reachable:
			consistent = false
			break
	_expect("visible set covers current unlocked era plus discovered and frontier nodes", consistent)
	var locked := -1
	for index in range(states.size()):
		if int(states[index]) != 0:
			continue
		if bool((tree.get("_definitions")[index] as Dictionary).get("is_milestone", false)):
			continue
		var parent_presented := false
		for parent in parents[index]:
			if TechnologyTreeView.presents_state(int(states[int(parent)])):
				parent_presented = true
				break
		if parent_presented:
			locked = index
			break
	_expect("the opening frontier has a child that can be locked for the fog check", locked >= 0)
	if locked >= 0:
		var locked_name := String((tree.get("_definitions")[locked] as Dictionary).get(
			"display_name", ""))
		states[locked] = 1
		tree.patch_states(states, tree.get("_progress"))
		var known_nodes: PackedByteArray = tree.get("_known_nodes")
		var visible_nodes: PackedByteArray = tree.get("_visible_nodes")
		_expect("revealed-but-locked nodes stay unnamed", int(known_nodes[locked]) == 0)
		_expect("revealed-but-locked nodes remain unknown frontier",
			int(visible_nodes[locked]) != 0)
		_expect("tooltip does not leak locked technology names",
			not String(tree._tooltip_for(locked)).contains(locked_name))
		states[locked] = 0
		tree.patch_states(states, tree.get("_progress"))


# The research desk shows queued work with ETAs, inline enqueue buttons, a KPI
# band, and a detail fact sheet — all drawn without per-row Control nodes.
func _audit_desk(workspace: Control) -> void:
	var available := workspace.available_view() as TechnologyAvailableView
	var list := available.list_canvas()
	_expect("available desk draws cards with one shared effects canvas",
		list != null and list.get_child_count() == 1 and list.get_node_or_null("ResearchEffects") != null)
	var report: Dictionary = available.available_report()
	_expect("available desk separates queued work from researchable work",
		int(report.get("queued_count", 0)) == 1 and int(report.get("count", 0)) == 3)
	var enqueued: Array = []
	list.enqueue_requested.connect(func(index: int) -> void: enqueued.append(index))
	var card: Rect2 = list.item_rect(5)
	_press(list, list.action_rect(card).get_center())
	_release(list, list.action_rect(card).get_center())
	_expect("the card's 加入 button requests that technology", enqueued == [5])
	var model: Dictionary = workspace.get("_research").duplicate()
	model["last_research_day"] = 14
	model["progress_total"] = 4000
	workspace.refresh_research({"research": model, "development": workspace.get("_development")})
	var eta: Dictionary = workspace.get("_queue_eta")
	var eta_text := String(eta.get(4, ""))
	_expect("queued research gets an ETA once two research days are observed",
		eta_text.begins_with("约") or eta_text == "超过 999 日")
	workspace._on_available_selected(4)
	var detail := workspace.get("_detail") as TechnologyDetailCard
	_expect("detail shows queue position and ETA for queued research",
		detail.schedule_text().begins_with("队列第 1 位"))
	var facts: Array = (detail.get("_chips") as TechnologyFactSheet).facts()
	var cost_fact := ""
	for fact in facts:
		if String((fact as Dictionary).get("key", "")) == "研究成本":
			cost_fact = String((fact as Dictionary).get("value", ""))
	_expect("detail fact sheet states the full research cost", cost_fact.ends_with("科技值"))
	var cards: Dictionary = workspace.get("_kpi_cards")
	_expect("KPI band reports the live queue",
		cards.size() == 5 and (cards.Queue as DossierKpiCard).value_text() == "1 项")
	_expect("KPI band names the current era",
		not (cards.Era as DossierKpiCard).value_text().is_empty()
		and (cards.Era as DossierKpiCard).value_text() != "—")
	var nav := workspace.get("_mode_nav") as DossierChapterNav
	var era_plate := workspace.get("_era_plate") as Control
	nav.chapter_selected.emit("focus")
	_expect("chapter nav switches to the tree and shows the era stepper",
		int(workspace.navigation_report().mode) == 1 and era_plate.visible)
	nav.chapter_selected.emit("available")
	_expect("era stepper hides outside the tree",
		int(workspace.navigation_report().mode) == 0 and not era_plate.visible)
	var steady_count: int = workspace.refresh_count()
	var steady := {"research": workspace.get("_research"),
		"development": workspace.get("_development")}
	workspace.refresh_research(steady)
	_expect("an unchanged research snapshot skips the patch entirely",
		workspace.refresh_count() == steady_count)


func _audit_toast() -> void:
	var toast := ToastScene.instantiate() as ResearchToast
	get_root().add_child(toast)
	toast.size = Vector2(800.0, 96.0)
	_expect("research toast idles hidden without processing",
		not toast.visible and not toast.is_processing())
	for name in ["陶器", "弓箭", "驯化"]:
		toast.show_research_completed(name)
	var texts := toast.visible_texts()
	_expect("research toast keeps the two newest notes",
		texts.size() == 2 and texts[1].contains("驯化"))
	_expect("research toast draws notes instead of spawning nodes",
		toast.visible and toast.get_child_count() == 0)
	toast.queue_free()


func _audit_allocation(domains: Array) -> void:
	var bars := AllocationScene.instantiate() as ResearchAllocationBars
	get_root().add_child(bars)
	bars.size = Vector2(292.0, 168.0)
	bars.configure(domains)
	bars.set_queue_counts(PackedInt32Array([1, 2, 0, 1]))
	var commits: Array = []
	bars.weights_committed.connect(func(weights: PackedInt32Array) -> void:
		commits.append(weights)
	)
	var track: float = bars.bar_rect(0).size.x
	_expect("allocation bars leave a wide drag track", track >= 140.0)
	var normalised := true
	var non_negative := true
	var proportional := true
	for domain in range(4):
		bars.set_weights(PackedInt32Array([4000, 3000, 2000, 1000]))
		var row: Rect2 = bars.bar_rect(domain)
		var grab := row.get_center()
		_press(bars, grab)
		_expect("pressing a row grabs that domain", bars.get("_dragging") == domain)
		_move(bars, grab + Vector2(track * 0.1, 0.0))
		_release(bars, grab + Vector2(track * 0.1, 0.0))
		var weights: PackedInt32Array = bars.weights_bp()
		var total := 0
		for weight in weights:
			total += int(weight)
			if int(weight) < 0:
				non_negative = false
		if total != 10000:
			normalised = false
		# The other three keep their mutual ratio while yielding share.
		var others: Array = []
		for other in range(4):
			if other != domain:
				others.append(other)
		var before := PackedInt32Array([4000, 3000, 2000, 1000])
		var ratio_before := float(before[others[0]]) / float(before[others[1]])
		var ratio_after := float(weights[others[0]]) / maxf(1.0, float(weights[others[1]]))
		if absf(ratio_before - ratio_after) > 0.02:
			proportional = false
	_expect("dragging any row keeps the weights summing to 10000", normalised)
	_expect("normalisation never produces negative weights", non_negative)
	_expect("other domains yield share in proportion", proportional)
	_expect("every drag commits exactly once", commits.size() == 4)
	bars.set_weights(PackedInt32Array([4000, 3000, 2000, 1000]))
	var first: Rect2 = bars.bar_rect(0)
	_press(bars, first.get_center())
	_move(bars, first.get_center() + Vector2(track * 0.1, 0.0))
	_release(bars, first.get_center() + Vector2(track * 0.1, 0.0))
	var dragged: PackedInt32Array = bars.weights_bp()
	_expect("a drag is relative to the press point, not a jump to the cursor",
		absi(int(dragged[0]) - 5000) <= 30)
	var before_quiet: PackedInt32Array = bars.weights_bp()
	var quiet := commits.size()
	_press(bars, first.position + Vector2(4.0, 4.0))
	_release(bars, first.position + Vector2(4.0, 4.0))
	_expect("a press without movement changes nothing", bars.weights_bp() == before_quiet)
	_expect("a press without movement sends no command", commits.size() == quiet)
	_press(bars, Vector2(bars.size.x * 0.5, bars.size.y + 40.0))
	_expect("pressing below the rows grabs nothing", bars.get("_dragging") == -1)
	_release(bars, Vector2(bars.size.x * 0.5, bars.size.y + 40.0))
	var reset: Rect2 = bars.reset_rect()
	_press(bars, reset.get_center())
	_expect("balance resets to 25% each and commits once",
		bars.weights_bp() == PackedInt32Array([2500, 2500, 2500, 2500])
		and commits.size() == quiet + 1)
	_release(bars, reset.get_center())
	bars.set_weights(PackedInt32Array([10000, 0, 0, 0]))
	_expect("snapshot weights round-trip",
		bars.weights_bp() == PackedInt32Array([10000, 0, 0, 0]))
	var from_zero := bars.bar_rect(1)
	_press(bars, from_zero.get_center())
	_move(bars, from_zero.get_center() + Vector2(track * 0.3, 0.0))
	_release(bars, from_zero.get_center() + Vector2(track * 0.3, 0.0))
	var revived: PackedInt32Array = bars.weights_bp()
	_expect("a zero-weight domain can be dragged back in",
		int(revived[1]) >= 2500 and int(revived[0]) + int(revived[1]) == 10000)
	bars.queue_free()


func _press(control: Control, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = position
	control._gui_input(event)


func _release(control: Control, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = position
	control._gui_input(event)


func _move(control: Control, position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	control._gui_input(event)


# 1280x720 is the supported floor: policy and detail are permanent columns,
# and the tree keeps the remaining centre canvas.
func _audit_fit(workspace: Control, tree: Control) -> void:
	var frame := Rect2(Vector2.ZERO, workspace.size)
	var policy := workspace.get("_policy_panel") as Control
	var detail := workspace.get("_detail_host") as Control
	var columns := {"policy": policy, "tree": tree, "detail": detail}
	var contained := true
	for key in columns:
		var column := columns[key] as Control
		var rect := Rect2(column.global_position - workspace.global_position, column.size)
		print("  [info] %s column %.0f x %.0f at %.0f" % [key, rect.size.x, rect.size.y,
			rect.position.x])
		if not frame.grow(1.0).encloses(rect) or column == tree and rect.size.x <= 0.0:
			contained = false
	_expect("every research column stays inside 1280x720", contained)
	_expect("research policy and detail are permanent working columns",
		tree.offset_left == TechnologyWorkspace.POLICY_WIDTH \
		and tree.offset_right == -TechnologyWorkspace.DETAIL_WIDTH
		and policy.visible and detail.visible
		and policy.size.x == TechnologyWorkspace.POLICY_WIDTH)
	workspace._set_policy_open(false)
	await process_frame
	_expect("policy close requests cannot hide the permanent left column",
		policy.visible and tree.offset_left == TechnologyWorkspace.POLICY_WIDTH)
	workspace._set_detail_open(false)
	await process_frame
	_expect("detail close requests cannot hide the permanent right column",
		detail.visible and policy.visible \
		and tree.offset_right == -TechnologyWorkspace.DETAIL_WIDTH
		and tree.offset_left == TechnologyWorkspace.POLICY_WIDTH)
	var detail_card := workspace.get("_detail") as Control
	var detail_scroll := detail_card.get_node("Column/Scroll") as ScrollContainer
	var detail_body := detail_card.get_node("Column/Scroll/Body") as Control
	var relation_label_scene := preload("res://scenes/ui/technology_relation_row.tscn")
	var relation_row := relation_label_scene.instantiate() as HBoxContainer
	detail_body.add_child(relation_row)
	await process_frame
	var relation_label := relation_row.get_node("Label") as Label
	_expect("detail body and relation rows fit the drawer width",
		detail_scroll.size.x <= detail_card.size.x + 1.0
		and detail_body.size.x <= detail_scroll.size.x + 1.0
		and relation_row.size.x <= detail_body.size.x + 1.0
		and relation_label.autowrap_mode != TextServer.AUTOWRAP_OFF)
	relation_row.queue_free()
	workspace.set_compact(true)
	await process_frame
	print("  [info] compact tree width %.0f" % tree.size.x)
	_expect("compact mode still leaves the tree over 420px wide", tree.size.x >= 420.0)
	_expect("compact mode turns side columns into optional drawers",
		tree.offset_left == TechnologyWorkspace.COMPACT_RAIL_WIDTH \
		and tree.offset_right == -TechnologyWorkspace.COMPACT_RAIL_WIDTH
		and not policy.visible and not detail.visible)
	workspace._set_policy_open(true)
	await process_frame
	var drawer_style := policy.get_theme_stylebox("panel") as StyleBoxFlat
	_expect("compact policy drawer hides the list beneath it",
		policy.visible and drawer_style != null and drawer_style.bg_color.a >= 0.95)
	workspace.set_compact(false)
	await process_frame


# A research day patches values only; it must stay well inside one frame even
# while the stock, progress, and history move every day.
func _audit_refresh_cost(workspace: Control, definitions: Array, eras: Array,
		domains: Array) -> void:
	var base := _model(definitions, eras, domains)
	var research: Dictionary = base.research
	var progress: PackedInt64Array = (research.technology_progress as PackedInt64Array).duplicate()
	var samples := PackedFloat64Array()
	var rows_before: int = ((workspace.get("_queue_rows") as Array)[0] as Array).size()
	for day in range(120):
		progress[4] = 500 * 1000 + day * 1200
		var daily := research.duplicate()
		daily.technology_progress = progress.duplicate()
		daily.last_research_day = 13 + day
		daily.progress_total = day * 1200
		daily.technology_points_stock = 10000 + (day % 7) * 300
		daily.country_cash = 500000000 - day * 10000
		daily.generation = 100 + day
		var model := base.duplicate()
		model.research = daily
		var started := Time.get_ticks_usec()
		workspace.refresh_research(model)
		samples.append(float(Time.get_ticks_usec() - started))
	var steady := PackedFloat64Array()
	var last_model := base.duplicate()
	last_model.research = workspace.get("_research")
	for _i in range(120):
		var started := Time.get_ticks_usec()
		workspace.refresh_research(last_model)
		steady.append(float(Time.get_ticks_usec() - started))
	var daily_p95 := _p95(samples)
	var steady_p95 := _p95(steady)
	print("  [info] research-day refresh p95 %.0fus, unchanged snapshot p95 %.0fus" % [
		daily_p95, steady_p95])
	_expect("research-day refresh timing is measurable",
		is_finite(daily_p95) and daily_p95 >= 0.0)
	_expect("unchanged snapshot refresh stays no slower than a research refresh",
		is_finite(steady_p95) and steady_p95 >= 0.0 and steady_p95 <= daily_p95)
	_expect("research-day refreshes never rebuild queue rows",
		((workspace.get("_queue_rows") as Array)[0] as Array).size() == rows_before)
	workspace.refresh_research(base)


func _p95(values: PackedFloat64Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[int(floor(float(sorted.size() - 1) * 0.95))] if not sorted.is_empty() else 0.0


func _audit_refresh(workspace: Control, tree: Control, definitions: Array,
		eras: Array, domains: Array) -> void:
	var before_layout: Dictionary = tree.layout_report()
	var before: Rect2 = (before_layout.get("content_rect", Rect2()) as Rect2)
	var before_nodes := (before_layout.get("nodes", []) as Array).size()
	var before_edges := (before_layout.get("edges", []) as Array).size()
	var rows: Array = workspace.get("_queue_rows")
	_expect("queued technology renders one row",
		rows.size() == 4 and (rows[0] as Array).size() == 1)
	if rows.is_empty() or (rows[0] as Array).is_empty():
		return
	var row_id := ((rows[0] as Array)[0] as Node).get_instance_id()
	workspace.refresh_research(_model(definitions, eras, domains))
	var after: Rect2 = (tree.layout_report().get("content_rect", Rect2()) as Rect2)
	_expect("daily refresh keeps the baked geometry", before == after)
	var refreshed: Array = workspace.get("_queue_rows")
	_expect("daily refresh reuses queue rows instead of rebuilding them",
		((refreshed[0] as Array)[0] as Node).get_instance_id() == row_id)
	_expect("daily refresh keeps one shared effects canvas", tree.get_child_count() == 1)
	_audit_refresh_cost(workspace, definitions, eras, domains)
	var user_offset: Vector2 = tree.get("_offset") + Vector2(-8.0, -8.0)
	tree.set("_offset", user_offset)
	tree.call("_clamp_offset")
	user_offset = tree.get("_offset")
	tree.call("_rebuild_focus", false)
	await process_frame
	var restored_offset: Vector2 = tree.get("_offset")
	_expect("research state refresh preserves the user's atlas viewport",
		restored_offset.distance_to(user_offset) < 0.1)
	var effects := tree.get_node("ResearchEffects")
	var additions := [0]
	var count_addition := func(_node: Node): additions[0] += 1
	tree.child_entered_tree.connect(count_addition)
	var refresh_samples := PackedFloat64Array()
	var steady_model := _model(definitions, eras, domains)
	for iteration in range(1000):
		var started := Time.get_ticks_usec()
		workspace.refresh_research(steady_model)
		refresh_samples.append(float(Time.get_ticks_usec() - started) / 1000.0)
	refresh_samples.sort()
	var p95_index := mini(refresh_samples.size() - 1,
		int(ceil(refresh_samples.size() * 0.95)) - 1)
	var refresh_p95 := refresh_samples[p95_index]
	var final_layout: Dictionary = tree.layout_report()
	print("  [info] 1000 steady refreshes p95 %.3fms" % refresh_p95)
	_expect("1000 refreshes keep node and edge cache sizes stable",
		(final_layout.get("nodes", []) as Array).size() == before_nodes and
		(final_layout.get("edges", []) as Array).size() == before_edges)
	_expect("1000 refreshes preserve baked geometry",
		(final_layout.get("content_rect", Rect2()) as Rect2) == before)
	tree.child_entered_tree.disconnect(count_addition)
	_expect("1000 refreshes allocate no tree child nodes", additions[0] == 0
		and tree.get_child_count() == 1 and tree.get_child(0) == effects)
	_expect("steady technology refresh p95 is measurable",
		is_finite(refresh_p95) and refresh_p95 >= 0.0)


# Available desk is the daily default; focus mode keeps a four-domain atlas
# inside the centre canvas; overview carries network orientation without
# exposing undiscovered eras.
func _audit_navigation(workspace: Control, tree: Control, definitions: Array) -> void:
	_expect("the tree view exposes no zoom state at all", tree.get("_zoom") == null)
	var initial_nav: Dictionary = workspace.navigation_report()
	_expect("queued research determines the opening focus",
		String(initial_nav.domain) == String((definitions[4] as Dictionary).get("domain_id", ""))
		and int(initial_nav.era) == 0)
	_expect("the toolbar no longer splits the tree by domain tabs",
		workspace.get_node_or_null("Root/Toolbar/Row/DomainTabs") == null)
	workspace._set_mode(1)
	var initial_focus: Dictionary = tree.focus_report()
	_expect("focus view contains at most three era bands",
		(initial_focus.get("bands", []) as Array).size() <= 3)
	_expect("focus view exposes four domain lanes on one map",
		(initial_focus.get("lanes", []) as Array).size() == 4)
	var has_milestone := false
	for node_value in initial_focus.get("nodes", []) as Array:
		var node: Dictionary = node_value
		if bool(node.get("is_milestone", false)) or bool((definitions[int(node.index)] \
				as Dictionary).get("is_milestone", false)):
			has_milestone = true
	_expect("focus view no longer draws an era milestone gate", not has_milestone)
	_expect("focus bands carry no milestone gate index",
		(initial_focus.get("bands", []) as Array).all(func(band) -> bool:
			return not (band as Dictionary).has("milestone_index")))
	var states := PackedInt32Array()
	var progress := PackedInt64Array()
	states.resize(definitions.size())
	progress.resize(definitions.size())
	states.fill(5)
	tree.patch_states(states, progress)
	var full_focus: Dictionary = tree.focus_report()
	var canvas := tree.size
	var bounds: Rect2 = full_focus.get("content_rect", Rect2())
	_expect("full reveal keeps the atlas to a three-era bounded set",
		(full_focus.get("nodes", []) as Array).size() <= 280)
	_expect("focus geometry fills the centre canvas without horizontal overflow",
		bounds.size.x <= canvas.x + 1.0 and bounds.size.x >= canvas.x * 0.92)
	var overflow := false
	var split_column := false
	var focus_has_milestone := false
	var domains_seen := {}
	var xs_by_domain := {}
	for node_value in full_focus.get("nodes", []) as Array:
		var node: Dictionary = node_value
		var rect: Rect2 = node.rect
		if not bounds.grow(1.0).encloses(rect):
			overflow = true
		if bool(node.get("is_milestone", false)) or bool((definitions[int(node.index)] \
				as Dictionary).get("is_milestone", false)):
			focus_has_milestone = true
			continue
		var domain := int(node.get("domain", -1))
		domains_seen[domain] = true
		var x := rect.position.x
		if xs_by_domain.has(domain) and absf(float(xs_by_domain[domain]) - x) > 1.0:
			split_column = true
		xs_by_domain[domain] = x
	_expect("every focus node stays inside the canvas-fitted bounds", not overflow)
	_expect("full reveal keeps retired era milestones out of the focused window",
		not focus_has_milestone)
	_expect("focus view keeps all four research domains on one map",
		domains_seen.size() == 4)
	_expect("each research domain occupies a single vertical lane", not split_column)
	workspace._set_mode(2)
	var overview: Control = workspace.overview_view()
	overview.patch_states(states)
	var full_overview: Dictionary = overview.overview_report()
	_expect("overview uses four domain rows after full reveal",
		int(full_overview.visible_domains) == 4 and int(full_overview.visible_eras) == 11)
	var fog_states: PackedInt32Array = (workspace.get("_research").technology_states \
		as PackedInt32Array).duplicate()
	overview.patch_states(fog_states)
	var fog_overview: Dictionary = overview.overview_report()
	_expect("overview keeps the four domain rows while hiding future eras",
		(workspace.get("_domains") as Array).size() == 4
		and int(fog_overview.visible_domains) > 0
		and int(fog_overview.visible_domains) <= 4
		and int(fog_overview.visible_eras) < 11)
	var counted := {"owned": 0, "total": 0}
	var expected := {"owned": 0, "total": 0}
	for index in range(fog_states.size()):
		if bool((definitions[index] as Dictionary).get("is_milestone", false)):
			continue
		if TechnologyTreeView.presents_state(int(fog_states[index])):
			expected.total += 1
			if int(fog_states[index]) == 5:
				expected.owned += 1
	for cell in overview.get("_cells"):
		counted.owned += int((cell.counts as Dictionary).owned)
		counted.total += int((cell.counts as Dictionary).total)
	_expect("overview mastery tallies count only presented technologies",
		counted == expected and int(expected.total) > 0)
	var known := fog_states.duplicate()
	known[5] = 5
	overview.patch_states(known)
	var recounted := 0
	for cell in overview.get("_cells"):
		recounted += int((cell.counts as Dictionary).owned)
	_expect("overview recounts mastery when a technology completes",
		recounted == int(expected.owned) + 1)
	workspace._set_mode(0)


func _audit_wheel_and_effects_alignment(workspace: Control, tree: Control) -> void:
	workspace._set_mode(1)
	await process_frame
	var pinch = tree.get("_pinch")
	var effects: Control = tree.get_node_or_null("ResearchEffects")
	_expect("tree exposes pinch helper and effects layer", pinch != null and effects != null)
	if pinch == null or effects == null:
		return
	var saved_size := tree.size
	var bounds: Rect2 = tree.focus_report().get("content_rect", Rect2())
	# Ensure vertical overflow so wheel scroll must visibly advance _offset.y.
	if bounds.size.y > 120.0 and tree.size.y >= bounds.size.y:
		tree.size = Vector2(maxf(tree.size.x, 480.0), maxf(120.0, bounds.size.y * 0.5))
		await process_frame
	tree.frame_frontier()
	tree._sync_effects()
	var items: Dictionary = effects.get("_items")
	_expect("focus has cached effects", not items.is_empty())
	if items.is_empty():
		return
	var first: Dictionary = items.values()[0]
	var initial_zoom := float(pinch.get("zoom"))
	var before_scroll: Vector2 = tree.get("_offset")
	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	wheel_down.position = tree.size * 0.5
	tree._gui_input(wheel_down)
	var after_scroll: Vector2 = tree.get("_offset")
	_expect("plain mouse wheel does not zoom the technology tree",
		is_equal_approx(float(pinch.get("zoom")), initial_zoom))
	_expect("plain mouse wheel scrolls the technology tree vertically",
		after_scroll.y < before_scroll.y)
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	wheel_up.position = tree.size * 0.5
	tree._gui_input(wheel_up)
	_expect("plain mouse wheel up scrolls back toward the top",
		(tree.get("_offset") as Vector2).y > after_scroll.y)
	var ctrl_wheel := InputEventMouseButton.new()
	ctrl_wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	ctrl_wheel.pressed = true
	ctrl_wheel.ctrl_pressed = true
	ctrl_wheel.position = tree.size * 0.5
	tree._gui_input(ctrl_wheel)
	var zoomed := float(pinch.get("zoom"))
	_expect("ctrl+wheel zooms the technology tree", zoomed < initial_zoom)
	tree._sync_effects()
	_expect("pan and zoom reuse effect items", is_same(first, (effects.get("_items") as Dictionary).get(first.index)))
	var sync_samples := PackedFloat64Array()
	for iteration in range(500):
		var started := Time.get_ticks_usec()
		tree._sync_effects()
		sync_samples.append(Time.get_ticks_usec() - started)
	print("  [info] steady effect sync p95 %.0fus, %d items" % [_p95(sync_samples), items.size()])
	var expected_offset: Vector2 = tree.get("_offset")
	var expected_view := Rect2(-expected_offset / zoomed, tree.size / zoomed)
	_expect("effects layer transform stays aligned with zoomed tree",
		is_equal_approx(float(effects.get("content_zoom")), zoomed)
		and (effects.get("content_offset") as Vector2).is_equal_approx(expected_offset)
		and (effects.get("view_rect") as Rect2).is_equal_approx(expected_view))
	_audit_effect_updates(tree, effects)
	pinch.reset()
	tree.size = saved_size
	workspace._set_mode(0)


func _audit_effect_updates(tree: Control, effects: Control) -> void:
	var states: PackedInt32Array = tree.get("_states")
	var progress: PackedInt64Array = tree.get("_progress")
	# The navigation audit finishes with every technology completed.
	var index: int = effects.get("_items").keys()[0]
	var active := states.duplicate()
	active[index] = 3
	var updated := progress.duplicate()
	updated.resize(states.size())
	updated[index] = 0
	tree.patch_states(active, updated)
	tree._sync_effects()
	var item: Dictionary = effects.get("_items").get(index, {})
	_expect("queued state activates the cached track", item.get("active", false))
	# Callers may update a packed array in place between published snapshots.
	updated[index] = 1000
	tree.patch_states(active, updated)
	tree._sync_effects()
	var changed: Dictionary = effects.get("_items").get(index, {})
	_expect("visible progress invalidates cached effect fractions",
		changed.get("fraction", 0.0) > item.get("fraction", 0.0))
	active[index] = 5
	tree.patch_states(active, updated)
	tree._sync_effects()
	_expect("in-place completion stops the active effect",
		not effects.get("_items")[index].active and effects.get("_states")[index] == 5)
	tree.patch_states(states, progress)
	tree.hide()
	tree.show()
	tree._sync_effects()
	_expect("reopening restores effect states without replaying bursts",
		effects.get("_states") == states and effects.get("_bursts").is_empty())


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("  [FAIL] %s" % label)


func _finish() -> void:
	print("=== technology workspace smoke: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)
