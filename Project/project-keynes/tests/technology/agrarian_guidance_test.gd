extends "res://tests/technology/technology_workspace_smoke_test.gd"


func _init() -> void:
	call_deferred("_check_guidance")


func _check_guidance() -> void:
	var catalog := TechnologyCatalogScript.compile_native_catalog()
	var definitions := TechnologyCatalogScript.public_definitions(catalog)
	var model := _model(definitions, TechnologyCatalogScript.public_era_metadata(),
		TechnologyCatalogScript.public_domain_metadata())
	var states: PackedInt32Array = model.research.technology_states
	states.fill(0)
	var spinning: int = catalog.technology_ids.find("tech.hand_spinning")
	states[spinning] = 1
	model.research.technology_states = states
	model.research.queue_offsets = PackedInt32Array([0, 0, 0, 0, 0])
	model.research.queue_technology_indices = PackedInt32Array()
	var workspace := WorkspaceScene.instantiate() as TechnologyWorkspace
	root.add_child(workspace)
	workspace.set_model(model)
	await process_frame
	var desk: TechnologyAvailableView = workspace._available
	var done := states.duplicate()
	done[spinning] = 5
	var either := {"operator": workspace.ResearchConditionScript.Operator.ANY_OF,
		"children": [{"kind": workspace.ResearchPredicateScript.Kind.TECH_COMPLETED, "id": "tech.hand_spinning"},
			{"kind": workspace.ResearchPredicateScript.Kind.TECH_COMPLETED, "id": "tech.fermentation"}]}
	var group := workspace._evaluate_condition(either, done, {})
	_expect("fulfilled alternatives stay visible but are not clues", group.met and group.items.size() == 3
		and not group.items[2].met and group.items[2].get("skip_clue", false))
	var report := desk.available_report()
	_expect("a clue cannot masquerade as an eligible technology", report.count == 0 and report.clue_count == 1)
	var tooltip := desk.list_canvas()._tooltip_for(0, "card")
	_expect("clue hides the unknown name and effect", not tooltip.is_empty() and not tooltip.contains("手工纺纱") and not tooltip.contains("布料"))
	workspace._on_search_submitted("布料")
	_expect("product search opens the masked production node", workspace._selected_technology == spinning and workspace._search.text == "布料")
	states[spinning] = 2
	desk.patch_states(states, model.research.technology_progress)
	_expect("newly eligible research replaces the clues", desk.available_report().count == 1 and desk.available_report().clue_count == 0)
	workspace.queue_free()
	var vm := EraIndicatorViewModel.new()
	var row := {"good_id": "cloth", "required": 1000, "in_treasury": 0, "ratio": 0.0,
		"production_knowledge": {"cloth": false, "beverages": false, "edible_oil": false}}
	var snapshot := {"ok": true, "current_era_index": 1, "next_era_index": 2, "costs": [row]}
	var notes: PackedStringArray = vm.present_advancement(snapshot).costs[0].route_notes
	_expect("missing production shows three alternatives", notes.size() == 4 and "亚麻" in notes[1])
	row.production_knowledge.cloth = true
	notes = vm.present_advancement(snapshot).costs[0].route_notes
	_expect("mastered production points to supply and budget", notes.size() == 2 and "预算" in notes[1])
	row.erase("production_knowledge")
	_expect("missing publication is not diagnosed as missing knowledge", vm.present_advancement(snapshot).costs[0].route_notes.is_empty())
	_finish()
