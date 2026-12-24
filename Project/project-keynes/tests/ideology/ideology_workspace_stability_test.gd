extends SceneTree

const WorkspaceScene = preload("res://scenes/ui/ideology_workspace.tscn")
const CountryViewModelScript = preload("res://scripts/ui/country_view_model.gd")
const IdeologyCatalogScript = preload("res://scripts/ideology/ideology_catalog.gd")
const TouchUIScript = preload("res://scripts/ui/touch_ui.gd")
const PlayerCommandValidationScript = preload("res://scripts/game/player_command_validation.gd")


class PromotionController extends RefCounted:
	var commands: Array[Dictionary] = []

	func request_command(command: StringName, args: Dictionary) -> Dictionary:
		commands.append({"command": command, "args": args})
		return {"ok": true}


class FakeIdeologyFacade extends RefCounted:
	var explain_calls := 0
	var allowed := true
	var effect_instance_count := 0

	func explain_ideologies(_handle: int, ideology_ids: PackedInt32Array) -> Dictionary:
		explain_calls += 1
		var count := ideology_ids.size()
		var supports := PackedInt32Array()
		var thresholds := PackedInt32Array()
		var blockers := PackedInt32Array()
		var available := PackedByteArray()
		var support_allowed := PackedByteArray()
		var equip_allowed := PackedByteArray()
		var unequip_allowed := PackedByteArray()
		var promote_allowed := PackedByteArray()
		var stance_offsets := PackedInt32Array([0])
		for _index in count:
			for _direction in 3:
				supports.append(32768)
				thresholds.append(0)
				blockers.append(-1)
				available.append(1)
				support_allowed.append(1 if allowed else 0)
			equip_allowed.append(1 if allowed else 0)
			unequip_allowed.append(1 if allowed else 0)
			promote_allowed.append(1 if allowed else 0)
			stance_offsets.append(stance_offsets[stance_offsets.size() - 1])
		return {
			"ok": true,
			"ideology_ids": ideology_ids,
			"support_q16": supports,
			"support_thresholds_q16": thresholds,
			"support_blocking_classes": blockers,
			"support_available": available,
			"support_allowed": support_allowed,
			"equip_allowed": equip_allowed,
			"unequip_allowed": unequip_allowed,
			"promote_allowed": promote_allowed,
			"stance_offsets": stance_offsets,
			"stance_class_indices": PackedInt32Array(),
			"class_influence": PackedInt64Array(),
			"adopt_contributions": PackedInt64Array(),
			"repeal_contributions": PackedInt64Array(),
			"promote_contributions": PackedInt64Array(),
		}

	func effect_instances(_handle: int) -> Dictionary:
		var idea_ids := PackedInt64Array()
		var idea_levels := PackedInt64Array()
		var target_handles := PackedInt64Array()
		var target_domains := PackedInt32Array()
		var present := PackedByteArray()
		for _index in effect_instance_count:
			idea_ids.append(0)
			idea_levels.append(0)
			target_handles.append(12)
			target_domains.append(2)
			present.append(1)
		return {"ok": true, "idea_ids": idea_ids,
			"idea_levels": idea_levels, "instance_ids": PackedInt64Array(),
			"generations": PackedInt64Array(), "program_hashes": PackedInt64Array(),
			"target_handles": target_handles,
			"target_generations": PackedInt32Array(),
			"target_domains": target_domains, "present": present}


var _failures := PackedStringArray()
var _checks := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var workspace := WorkspaceScene.instantiate() as Control
	root.add_child(workspace)
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var facade := FakeIdeologyFacade.new()
	var catalog := _catalog()
	var snapshot := _snapshot()
	workspace.call("set_model", _model(facade, catalog, snapshot, 1))
	await process_frame
	var entries: Dictionary = workspace.get("_collection_entries")
	var card := entries.get(0) as Control
	var card_id := card.get_instance_id() if card != null else 0
	_expect("all authored cards are present", entries.size() == _card_count() and card_id != 0)
	_expect("initial explanation is queried once", facade.explain_calls == 1)

	var progress_snapshot := _snapshot()
	progress_snapshot["understanding_q16"] = PackedInt64Array([50])
	workspace.call("refresh_model", _model(facade, catalog, progress_snapshot, 1))
	_expect("understanding refresh preserves card node", _card_id(workspace) == card_id)
	var meter: Control = card.call("level_meter")
	_expect("understanding refresh updates its meter", int(meter.get("understanding_q16")) == 50)
	_expect("understanding refresh reuses support explanation", facade.explain_calls == 1)

	var pending_snapshot := _snapshot()
	pending_snapshot["transition_pending"] = PackedByteArray([1])
	workspace.call("refresh_model", _model(facade, catalog, pending_snapshot, 1))
	_expect("pending refresh preserves card node", _card_id(workspace) == card_id)
	_expect("pending refresh disables action without re-explaining support",
		(_button(card, "推行") as Button).disabled and facade.explain_calls == 1)

	var next_day := _snapshot()
	facade.effect_instance_count = 1
	workspace.call("refresh_model", _model(facade, catalog, next_day, 2))
	_expect("daily refresh preserves card node", _card_id(workspace) == card_id)
	_expect("daily effect report refreshes the changed card face",
		String(card.tooltip_text).contains("效果实例 1 处"))
	_expect("daily refresh does not re-explain support", facade.explain_calls == 1)
	facade.effect_instance_count = 0
	var following_day := _snapshot()
	workspace.call("refresh_model", _model(facade, catalog, following_day, 3))
	_expect("effect report removes stale target details",
		not String(card.tooltip_text).contains("效果实例 1 处"))

	var synergy_snapshot := _snapshot()
	synergy_snapshot["active_synergy_ids"] = PackedInt32Array([0])
	workspace.call("refresh_model", _model(facade, catalog, synergy_snapshot, 3))
	_expect("synergy change preserves card nodes", _card_id(workspace) == card_id)
	_expect("synergy change does not re-explain support", facade.explain_calls == 1)

	facade.allowed = false
	for revision in range(2, 102):
		var revised_snapshot := _snapshot()
		revised_snapshot["support_revision"] = revision
		workspace.call("refresh_model", _model(facade, catalog, revised_snapshot, 2))
	_expect("100 support revisions preserve card node", _card_id(workspace) == card_id)
	_expect("100 support revisions refresh explanation once each",
		facade.explain_calls == 101)
	_expect("support revision updates action availability",
		(_button(card, "推行") as Button).disabled)
	workspace.call("_on_sort_selected", 3)
	var leveled_snapshot := _snapshot()
	var sorted_levels: PackedInt32Array = leveled_snapshot["levels"]
	sorted_levels[112] = 1
	leveled_snapshot["levels"] = sorted_levels
	workspace.call("refresh_model", _model(facade, catalog, leveled_snapshot, 2))
	var sorted_entries: Dictionary = workspace.get("_collection_entries")
	var first_sorted_id := -1
	for idea_id in sorted_entries:
		if (sorted_entries[idea_id] as Control).get_index() == 0:
			first_sorted_id = int(idea_id)
			break
	_expect("level sort reorders cards after a level change",
		first_sorted_id == 112)
	await _check_spirit_promotion(workspace, facade, catalog)
	await _check_offer_confirmation(workspace, facade, catalog)

	workspace.queue_free()
	await process_frame
	for failure in _failures:
		push_error(failure)
	print("[ideology-workspace-stability] %d checks, %d failures" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _check_offer_confirmation(workspace: Control, facade: FakeIdeologyFacade, catalog: Dictionary) -> void:
	var controller := PromotionController.new()
	workspace.call("set_player_controller", controller)
	var snapshot := _snapshot()
	snapshot["offer_active"] = true
	snapshot["offer_generation"] = 0
	snapshot["offer_ids"] = PackedInt32Array([0, 1, 2])
	workspace.call("refresh_model", _model(facade, catalog, snapshot, 5))
	await process_frame
	var state = workspace.get("_state")
	var confirm: Button = state.confirm_offer_button
	_expect("confirmation is visible and disabled before selection", confirm.is_visible_in_tree() and confirm.disabled)
	var first_card: Control = workspace.get("_choice_0")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(20, 20)
	first_card.call("_gui_input", down)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(60, 20)
	first_card.call("_gui_input", drag)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = down.position
	first_card.call("_gui_input", up)
	_expect("dragging a card does not select it", confirm.disabled)
	var layer: Control = workspace.get("_offer_layer")
	_expect("confirmation fits offer bounds with a 48-unit target",
		confirm.size.y >= 48.0 and layer.get_global_rect().encloses(confirm.get_global_rect()))
	root.content_scale_size = Vector2i(908, 274)
	root.size = Vector2i(908, 274)
	workspace.call("set_compact", true)
	await process_frame
	await process_frame
	print("[offer-compact] layer=", layer.get_global_rect(), " confirm=", confirm.get_global_rect(),
		" dismiss=", (workspace.get("_dismiss_button") as Button).get_global_rect(),
		" tray=", (workspace.get("_offer") as Control).get_global_rect(),
		" card=", first_card.size, " footer=", state.offer_footer.size)
	_expect("compact offer keeps confirmation and dismissal inside its bounds",
		layer.get_global_rect().encloses(confirm.get_global_rect()) and
		layer.get_global_rect().encloses((workspace.get("_dismiss_button") as Button).get_global_rect()))
	confirm.pressed.emit()
	_expect("unselected confirmation sends no command", controller.commands.is_empty())
	workspace.call("_on_choice_activated", 0, 0)
	workspace.call("_on_choice_activated", 0, 0)
	_expect("repeated card taps only preview", controller.commands.is_empty() and not confirm.disabled)
	workspace.call("_on_choice_activated", 1, 1)
	workspace.call("refresh_model", _model(facade, catalog, snapshot, 5))
	_expect("selection survives same-offer refresh", state.armed_offer_index == 1 and not confirm.disabled)
	var replacement := snapshot.duplicate(true)
	replacement["offer_ids"] = PackedInt32Array([2, 1, 0])
	workspace.call("refresh_model", _model(facade, catalog, replacement, 5))
	_expect("replacement offer clears preview", state.armed_offer_index == -1 and confirm.disabled)
	workspace.call("_on_choice_activated", 2, 0)
	confirm.pressed.emit()
	confirm.pressed.emit()
	_expect("confirmation sends exactly one choice", controller.commands.size() == 1
		and controller.commands[0].args.get("choice_index") == 0)
	workspace.call("_finish_choose_animation")
	# Regression: offer_choice_bonus can expand offers up to 5 cards.
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	workspace.call("set_compact", false)
	await process_frame
	var four_card := _snapshot()
	four_card["offer_active"] = true
	four_card["offer_generation"] = 2
	four_card["offer_ids"] = PackedInt32Array([0, 1, 2, 3])
	workspace.call("refresh_model", _model(facade, catalog, four_card, 6))
	await process_frame
	workspace.call("_finish_offer_animation")
	_expect("four-card offer renders all four choices",
		workspace.call("offer_choice_summaries").size() == 4
		and workspace.call("_choice", 3) != null
		and workspace.call("_choice", 3).visible)
	workspace.call("_on_choice_activated", 3, 3)
	confirm.pressed.emit()
	_expect("four-card offer submits fourth choice index",
		controller.commands.size() == 2
		and controller.commands[1].args.get("choice_index") == 3)
	workspace.call("_finish_choose_animation")
	var five_card := _snapshot()
	five_card["offer_active"] = true
	five_card["offer_generation"] = 3
	five_card["offer_ids"] = PackedInt32Array([0, 1, 2, 3, 4])
	workspace.call("refresh_model", _model(facade, catalog, five_card, 7))
	await process_frame
	workspace.call("_finish_offer_animation")
	_expect("five-card offer renders all five choices",
		workspace.call("offer_choice_summaries").size() == 5
		and workspace.call("_choice", 4) != null
		and workspace.call("_choice", 4).visible)
	workspace.call("_on_choice_activated", 4, 4)
	confirm.pressed.emit()
	_expect("five-card offer submits fifth choice index",
		controller.commands.size() == 3
		and controller.commands[2].args.get("choice_index") == 4)
	var valid_3: Dictionary = PlayerCommandValidationScript._validate_command_args(
		null, facade, Callable(), PlayerCommandValidationScript.COMMAND_IDEOLOGY_CHOOSE,
		{"offer_generation": 2, "choice_index": 3})
	var valid_4: Dictionary = PlayerCommandValidationScript._validate_command_args(
		null, facade, Callable(), PlayerCommandValidationScript.COMMAND_IDEOLOGY_CHOOSE,
		{"offer_generation": 3, "choice_index": 4})
	var invalid_5: Dictionary = PlayerCommandValidationScript._validate_command_args(
		null, facade, Callable(), PlayerCommandValidationScript.COMMAND_IDEOLOGY_CHOOSE,
		{"offer_generation": 3, "choice_index": 5})
	var invalid_neg: Dictionary = PlayerCommandValidationScript._validate_command_args(
		null, facade, Callable(), PlayerCommandValidationScript.COMMAND_IDEOLOGY_CHOOSE,
		{"offer_generation": 3, "choice_index": -1})
	_expect("command validation accepts choice indices 3 and 4 and refuses -1 and 5",
		bool(valid_3.get("ok", false)) and bool(valid_4.get("ok", false))
		and not bool(invalid_5.get("ok", false)) and not bool(invalid_neg.get("ok", false)))


func _check_spirit_promotion(workspace: Control, facade: FakeIdeologyFacade, catalog: Dictionary) -> void:
	var controller := PromotionController.new()
	workspace.call("set_player_controller", controller)
	facade.allowed = true
	var equipped := _snapshot()
	equipped.locations[0] = 1
	equipped.levels[0] = 2
	workspace.call("refresh_model", _model(facade, catalog, equipped, 4))
	await process_frame
	await process_frame
	var state = workspace.get("_state")
	var row: Control = state.ideology_slots.get_child(0)
	var promote := row.get("_promote") as Button
	var card_button := _button(workspace.get("_collection_entries")[0], "晋升")
	_expect("equipped idea can be promoted from either view", not promote.disabled and not card_button.disabled)
	promote.pressed.emit()
	_expect("promotion opens confirmation for the selected idea",
		state.pending_promotion_id == 0 and state.promotion_confirm.is_visible_in_tree()
		and controller.commands.is_empty())
	state.promotion_confirm.pressed.emit()
	_expect("confirmation submits one promotion for the selected idea",
		controller.commands == [{"command": &"ideology.promote", "args": {"ideology_id": 0}}])
	var touches: Array[bool] = []
	promote.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			touches.append(event.pressed))
	var touch := InputEventScreenTouch.new()
	touch.position = promote.get_global_rect().get_center()
	touch.pressed = true
	root.push_input(touch, true)
	_expect("touch targets the promotion button", touches == [true])
	var promoted := equipped.duplicate(true)
	promoted.locations[0] = 2
	workspace.call("refresh_model", _model(facade, catalog, promoted, 5))
	_expect("old promotion controls remain in tree but hidden until touch release",
		promote.is_inside_tree() and not promote.is_visible_in_tree()
		and card_button.is_inside_tree() and not card_button.is_visible_in_tree())
	touch.pressed = false
	root.push_input(touch, true)
	_expect("retired button ignores touch release", touches == [true] and controller.commands.size() == 1)
	await process_frame
	_expect("promotion releases old controls and moves the idea into the spirit slot",
		not is_instance_valid(promote) and not is_instance_valid(card_button)
		and state.spirit_slots.get_child(0).occupied_id == 0 and state.ideology_slots.get_child(0).is_empty_slot())
	# ScrollContainer wrapping IdeologyWorkspace (like PoliticsWorkspace/IdeologyScroll)
	# must not downgrade CanvasLayer modal controls to MOUSE_FILTER_PASS.
	var outer_scroll := ScrollContainer.new()
	outer_scroll.size = Vector2(1200, 800)
	root.add_child(outer_scroll)
	workspace.reparent(outer_scroll)
	TouchUIScript._prepare_scroll_touch(outer_scroll)
	var promo_layer: Control = workspace.get("_promotion_layer")
	var promo_veil := promo_layer.get_node("PromotionVeil") as Control
	_expect("TouchUI scroll preparation stops at CanvasLayer boundary for promotion modal",
		promo_layer.mouse_filter == Control.MOUSE_FILTER_STOP
		and promo_veil.mouse_filter == Control.MOUSE_FILTER_STOP
		and state.promotion_sheet.mouse_filter == Control.MOUSE_FILTER_STOP
		and state.promotion_cancel.mouse_filter == Control.MOUSE_FILTER_STOP
		and state.promotion_confirm.mouse_filter == Control.MOUSE_FILTER_STOP)
	workspace.call("_request_promotion", 0)
	_expect("promotion modal opens inside outer scroll container", promo_layer.visible)
	var veil_tap := InputEventScreenTouch.new()
	veil_tap.position = Vector2(8.0, 8.0)
	veil_tap.pressed = true
	promo_veil.gui_input.emit(veil_tap)
	_expect("tapping promotion veil closes promotion modal", not promo_layer.visible)
	workspace.call("_request_promotion", 0)
	workspace.visible = false
	_expect("hiding workspace closes promotion modal", not promo_layer.visible)
	workspace.visible = true


func _catalog() -> Dictionary:
	var ideologies: Array[Dictionary] = []
	for ideology_id in _card_count():
		ideologies.append({
			"dense_id": ideology_id,
			"id": "idea.test_%d" % ideology_id,
			"display_name": "测试理念 %d" % ideology_id,
			"school_id": "agrarian",
			"rarity": 1,
			"level_labels": PackedStringArray(["初境", "中境", "高境"]),
			"level_thresholds_q16": PackedInt64Array([0, 100, 200]),
			"level_effect_lines": [PackedStringArray(["效果提高 1%"]),
				PackedStringArray(["效果提高 2%"]), PackedStringArray(["效果提高 3%"])],
			"min_spirit_level": 2,
		})
	return {
		"ok": true,
		"ideology_capacity": 1,
		"national_spirit_capacity": 1,
		"political_class_ids": PackedStringArray(),
		"ideologies": ideologies,
		"synergies": [{"dense_id": 0, "school_id": "agrarian",
			"min_count": 1, "tooltip": "测试共鸣"}],
	}


func _snapshot() -> Dictionary:
	var known := PackedInt32Array()
	var levels := PackedInt32Array()
	var understanding := PackedInt64Array()
	var locations := PackedInt32Array()
	var pending := PackedByteArray()
	for ideology_id in _card_count():
		known.append(ideology_id)
		levels.append(0)
		understanding.append(0)
		locations.append(0)
		pending.append(0)
	return {
		"ok": true,
		"materialized": true,
		"known_ids": known,
		"idea_ids": known,
		"understanding_q16": understanding,
		"levels": levels,
		"locations": locations,
		"transition_pending": pending,
		"active_synergy_ids": PackedInt32Array(),
		"support_revision": 1,
		"ideology_slots_capacity": 1,
		"national_spirit_slots_capacity": 1,
		"offer_active": false,
		"ideology_points_q16": 0,
		"point_baseline_ready": true,
	}


func _card_count() -> int:
	var catalog := IdeologyCatalogScript.load_default()
	return catalog.definitions.size() if catalog != null else 0


func _model(facade: FakeIdeologyFacade, catalog: Dictionary,
		snapshot: Dictionary, day: int) -> Dictionary:
	var presentation := CountryViewModelScript.present_ideology(snapshot, catalog)
	return {"country_handle": 10, "current_day": day,
		"ideology": {"available": true, "facade": facade,
			"catalog": catalog, "snapshot": snapshot,
			"presentation": presentation}}


func _card_id(workspace: Control) -> int:
	var entries: Dictionary = workspace.get("_collection_entries")
	var card := entries.get(0) as Control
	return card.get_instance_id() if card != null else 0


func _button(card: Control, label: String) -> Button:
	var footer := card.call("footer") as HBoxContainer
	for child in footer.get_children():
		if child is Button and (child as Button).text == label:
			return child as Button
	return null


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("[%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)
