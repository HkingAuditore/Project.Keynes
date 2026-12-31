extends RefCounted

## Builds and animates the draw tray, waiting deck, and offer candidates.

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")


static func _log_draw_step(step: String, detail: Dictionary = {}) -> void:
	print("[ideology-draw] %s %s" % [step, JSON.stringify(detail)])
	SessionDiagnosticsScript.record_breadcrumb(step, detail)


static func _play_reveal_sfx(audio: Node, index: int) -> void:
	_log_draw_step("ideology_reveal_sfx_before", {"index": index})
	var played := bool(audio.call("play_event_cue", &"ideology_reveal"))
	_log_draw_step("ideology_reveal_sfx_after", {"index": index, "played": played})


static func _offer_slot_count(owner: IdeologyWorkspace) -> int:
	var ids: PackedInt32Array = owner._snapshot.get("offer_ids", PackedInt32Array())
	if bool(owner._snapshot.get("offer_active", false)) and ids.size() > 3:
		return ids.size()
	return 3


static func _offer_card_separation(owner: IdeologyWorkspace, slot_count: int) -> int:
	if slot_count >= 5:
		return 10 if owner._compact else 16
	if slot_count == 4:
		return 14 if owner._compact else 20
	return 18 if owner._compact else 28


static func _stage_card_size(owner: IdeologyWorkspace) -> Vector2:
	# The tray is modal over the workspace, not the whole game viewport. Measuring
	# the workspace height here was what pushed the action row below 720p.
	var view_height := owner._offer_layer.size.y if owner._offer_layer != null \
		and owner._offer_layer.size.y > 0.0 else owner.size.y if owner.size.y > 0.0 else 576.0
	var view_width := owner._offer_layer.size.x if owner._offer_layer != null \
		and owner._offer_layer.size.x > 0.0 else (owner.size.x if owner.size.x > 0.0 \
			else IdeologyWorkspace.ViewportProfile.safe_size_for(owner).x)
	var base_chrome := IdeologyWorkspace.STAGE_CHROME_HEIGHT_COMPACT if owner._compact else IdeologyWorkspace.STAGE_CHROME_HEIGHT
	var action_min_y := maxf(32.0, IdeologyWorkspace.TouchUI.min_units())
	if owner._state.offer_actions != null:
		action_min_y = maxf(action_min_y, owner._state.offer_actions.get_combined_minimum_size().y)
	var extra_actions_height := maxf(0.0, action_min_y - 32.0)
	var chrome_height := base_chrome + extra_actions_height
	owner._state.stage_available_height = maxf(0.0,
		view_height - IdeologyWorkspace.STAGE_OUTER_INSET * 2.0 - chrome_height)
	var min_height := 118.0 if owner._compact else IdeologyWorkspace.STAGE_CARD_MIN_HEIGHT
	var height := clampf(owner._state.stage_available_height, min_height,
		IdeologyWorkspace.STAGE_CARD_MAX_HEIGHT)
	var slot_count := _offer_slot_count(owner)
	var separation := float(_offer_card_separation(owner, slot_count))
	if view_width > 0.0:
		var gutter := (26.0 if owner._compact else 80.0) + separation * float(slot_count - 1)
		height = minf(height, ((view_width - gutter) / float(slot_count)) / IdeologyWorkspace.CardScript.CARD_ASPECT)
	height = maxf(height, 118.0)
	return Vector2(roundf(height * IdeologyWorkspace.CardScript.CARD_ASPECT), roundf(height))


static func _apply_stage_metrics(owner: IdeologyWorkspace) -> void:
	owner._apply_offer_layer_insets()
	var cards: HBoxContainer = null
	if owner._choice_0 != null:
		cards = owner._choice_0.get_parent() as HBoxContainer
	var slot_count := _offer_slot_count(owner)
	var separation := _offer_card_separation(owner, slot_count)
	var card_size := _stage_card_size(owner)
	owner._state.stage_card_applied = card_size
	owner._state.stage_slot_count_applied = slot_count
	if owner._offer != null and owner._offer_layer != null and owner._offer_layer.theme != null:
		var base_panel := owner._offer_layer.theme.get_stylebox(&"panel", &"PKIdeologyStage")
		var panel := base_panel.duplicate() as StyleBox if base_panel != null else StyleBoxEmpty.new()
		if owner._compact and panel != null:
			panel.content_margin_top = 6.0
			panel.content_margin_bottom = 6.0
		owner._offer.add_theme_stylebox_override(&"panel", panel)
		var chrome_width := panel.get_minimum_size().x + (20.0 if owner._compact else 32.0)
		var desired_width := card_size.x * float(slot_count) + float(separation * (slot_count - 1)) + chrome_width
		# 矮屏上卡牌缩小后，底部三个操作仍尽量保持同一行。
		if owner._state.offer_actions != null:
			var action_width := 0.0
			for button in owner._state.offer_actions.get_children():
				if button is Button:
					action_width += button.get_combined_minimum_size().x
			desired_width = maxf(desired_width, action_width + 24.0 + chrome_width)
		var layer_w: float = float(owner._offer_layer.size.x) if owner._offer_layer != null \
			and float(owner._offer_layer.size.x) > 0.0 else IdeologyWorkspace.ViewportProfile.safe_size_for(owner).x
		owner._offer.custom_minimum_size = Vector2(
			maxf(240.0, minf(layer_w - IdeologyWorkspace.STAGE_OUTER_INSET * 2.0, desired_width)), 0)
	if cards != null:
		# 720p keeps the offer cards and their actions inside one viewport.
		cards.add_theme_constant_override("separation", separation)
		var column := cards.get_parent() as VBoxContainer
		if column != null:
			column.add_theme_constant_override("separation", 4 if owner._compact else 7)
		# Reserve the card row even while the deck shuffles, so the tray does
		# not jump in size when the offer lands.
		cards.custom_minimum_size.x = card_size.x * float(slot_count) + float(separation * (slot_count - 1))
		cards.custom_minimum_size.y = card_size.y
	if owner._state.offer_title != null:
		owner._state.offer_title.add_theme_font_size_override("font_size", 22 if owner._compact else 28)
		if owner._compact:
			owner._state.offer_title.theme_type_variation = IdeologyWorkspace.COMPACT_TITLE_STYLE
			owner._state.offer_title.custom_minimum_size = Vector2.ZERO
		else:
			owner._state.offer_title.theme_type_variation = &"Label"
			owner._state.offer_title.custom_minimum_size = Vector2(0, 34)
	if owner._state.offer_header != null:
		owner._state.offer_header.add_theme_constant_override("separation", 0)
	if owner._state.offer_hint != null:
		owner._state.offer_hint.add_theme_font_size_override("font_size", 14)
		owner._state.offer_hint.visible = true
	var button_min_y := maxf(30.0 if owner._compact else 32.0, IdeologyWorkspace.TouchUI.min_units())
	if owner._state.offer_actions != null:
		owner._state.offer_actions.add_theme_constant_override("h_separation", 8 if owner._compact else 12)
		for button in owner._state.offer_actions.get_children():
			if button is Button:
				(button as Button).custom_minimum_size.y = maxf(
					(button as Button).custom_minimum_size.y, button_min_y)
		button_min_y = maxf(button_min_y, owner._state.offer_actions.get_combined_minimum_size().y)
	if owner._state.offer_footer != null:
		owner._state.offer_footer.add_theme_constant_override("separation", 0 if owner._compact else 2)
		owner._state.offer_footer.custom_minimum_size.y = maxf(48.0 if owner._compact else 52.0, button_min_y + 20.0)
	if owner._state.offer_body != null:
		var inset := 10 if owner._compact else 16
		owner._state.offer_body.add_theme_constant_override("margin_left", inset)
		owner._state.offer_body.add_theme_constant_override("margin_right", inset)
		owner._state.offer_body.add_theme_constant_override("margin_top", 6 if owner._compact else 10)
		owner._state.offer_body.add_theme_constant_override("margin_bottom", 6 if owner._compact else 10)
	for index in owner._choices.size():
		var card := owner._choice(index)
		if card == null:
			continue
		# Stage text follows the actual offer size, not the collection compact
		# style. Otherwise a 145px 720p card still uses 16px frame padding.
		card.call("set_compact", false)
		card.set("stage_rest_offset", Vector2.ZERO)
		card.set("stage_rest_rotation", 0.0)
		card.call("reset_motion")
		card.call("set_stage_size", card_size)
	if owner._draw_stack != null:
		owner._draw_stack.set_card_size(card_size)


static func _ensure_choice_count(owner: IdeologyWorkspace, count: int) -> void:
	if owner._state.offer_cards == null:
		return
	while owner._choices.size() < count:
		var index := owner._choices.size()
		var card := Control.new()
		card.name = "Choice%d" % index
		card.custom_minimum_size = Vector2(208, 276)
		card.visible = false
		card.set_script(IdeologyWorkspace.CardScript)
		owner._state.offer_cards.add_child(card)
		owner._choices.append(card)
		owner._configure_choice_card(card, index)
		if owner._state.stage_card_applied != Vector2.ZERO:
			card.call("set_compact", false)
			card.set("stage_rest_offset", Vector2.ZERO)
			card.set("stage_rest_rotation", 0.0)
			card.call("reset_motion")
			card.call("set_stage_size", owner._state.stage_card_applied)


static func _rebuild_offer(owner: IdeologyWorkspace) -> void:
	if owner._offer_anim_busy:
		return
	var active := bool(owner._snapshot.get("offer_active", false))
	var generation := int(owner._snapshot.get("offer_generation", 0))
	var waiting := owner._draw_waiting()
	var chosen := active and generation == owner._state.chosen_generation
	var dismissed := active and generation == owner._state.dismissed_generation and not waiting
	if (not active and not waiting) or chosen or dismissed:
		_clear_armed_offer(owner)
		owner._set_stage_visible(false)
		owner._set_draw_stack(false)
		for card in owner._choices:
			if card != null:
				card.visible = false
		if not active:
			owner._state.chosen_generation = -1
		# The stage is closed: never leave the paper cover or a face-down card
		# armed for the next reveal.
		return
	owner._set_stage_visible(true)
	var ids: PackedInt32Array = owner._snapshot.get("offer_ids", PackedInt32Array())
	var fresh := active and generation > owner._state.revealed_generation and not waiting
	if waiting and not fresh:
		# Draw submitted; the one-day settlement has not published yet. Showing
		# three face-down frames here is what read as a placeholder image before
		# the reveal, so only the shuffled deck is on stage.
		owner._render_draw_waiting()
		return
	owner._set_draw_stack(false)
	_ensure_choice_count(owner, ids.size())
	var desired_slots := maxi(3, ids.size())
	if desired_slots != owner._state.stage_slot_count_applied:
		owner._apply_stage_metrics()
	if owner._state.armed_offer_identity != _offer_identity(owner):
		_clear_armed_offer(owner)
	owner._state.offer_title.text = "选择国策"
	for index in owner._choices.size():
		var card := owner._choice(index)
		if card == null:
			continue
		var show := index < ids.size()
		card.visible = show
		if show:
			var ideology_id := int(ids[index])
			var meta: Dictionary = owner._state.metadata.get(ideology_id, {})
			var view := CountryViewModel.present_ideology_card(meta, 0)
			card.call("set_card", {
				"ideology_id": ideology_id,
				"display_name": owner._display_name(meta, ideology_id),
				"school_id": String(meta.get("school_id", "")),
				"rarity": int(meta.get("rarity", 1)),
				"rarity_label": String(meta.get("rarity_label", "")),
				"effects": view.get("effect_lines", PackedStringArray()),
				"level": 0,
				"level_count": int(view.get("level_count", 3)),
				"level_label": String(view.get("level_label", "")),
				"tooltip": String(view.get("tooltip", "")),
				"detail_model": owner._detail_data(ideology_id, true),
			})
			owner._apply_offer_card_tilt(card, index, int(meta.get("rarity", 1)))
	if owner._state.armed_offer_index >= 0:
		_arm_offer(owner, owner._state.armed_offer_index)
	var reroll_cost := String(owner._presentation.get("reroll_cost_text", ""))
	owner._reroll_button.text = "重抽 · %s" % reroll_cost
	owner._reroll_button.disabled = not bool(owner._presentation.get("can_reroll", false))
	owner._reroll_button.tooltip_text = "花费 %s 理念点重抽" % reroll_cost
	owner._dismiss_button.disabled = false
	if fresh:
		owner._state.revealed_generation = generation
		owner._play_reveal(mini(ids.size(), owner._choices.size()))
	else:
		for card in owner._choices:
			if card != null and card.visible:
				card.call("set_face_up", true)



static func _render_draw_waiting(owner: IdeologyWorkspace) -> void:
	_log_draw_step("ideology_draw_waiting", {"generation": int(owner._snapshot.get("offer_generation", 0))})
	_clear_armed_offer(owner)
	owner._state.offer_title.text = "正在抽取"
	owner._state.offer_hint.text = "正在整理候选国策…"
	for card in owner._choices:
		if card == null:
			continue
		card.visible = false
		card.call("reset_motion")
	owner._reroll_button.disabled = true
	owner._dismiss_button.disabled = true
	owner._set_draw_stack(true)



static func _apply_offer_card_tilt(owner: IdeologyWorkspace, card: Control, _index: int, _rarity: int) -> void:
	card.set("stage_rest_offset", Vector2.ZERO)
	card.set("stage_rest_rotation", 0.0)



static func _set_draw_stack(owner: IdeologyWorkspace, show: bool) -> void:
	if owner._draw_stack == null:
		return
	# These are alternative views of one card-height area, never two VBox rows.
	owner._state.offer_cards.visible = not show
	owner._state.offer_actions.visible = not show
	if not show and owner._state.offer_hint != null:
		owner._state.offer_hint.text = "选择卡牌后，点击确认选择"
	if show:
		owner._draw_stack.set_card_size(owner._stage_card_size())
		if not owner._draw_stack.visible:
			owner._draw_stack.visible = true
			owner._draw_stack.play(not IdeologyWorkspace.motion_reduced())
	else:
		owner._draw_stack.stop()
		owner._draw_stack.visible = false


## The offer tray is a modal layer over the workspace: a scrim plus the centred
## paper stage. Showing it fades in; hiding is instant so the closing beat of the
## choose animation is never covered by a lingering scrim.
static func _set_stage_visible(owner: IdeologyWorkspace, show: bool) -> void:
	if owner._offer != null:
		owner._offer.visible = show
	if owner._offer_layer == null:
		return
	if not show:
		if owner._offer_layer.visible:
			owner._offer_layer.visible = false
			owner._offer_layer.modulate.a = 1.0
		return
	if owner._offer_layer.visible:
		return
	owner._offer_layer.visible = true
	owner._apply_stage_metrics()
	owner.call_deferred("_apply_stage_metrics")
	# Avoid full-layer offscreen alpha compositing over multiple ShaderMaterials on Android.
	if IdeologyWorkspace.motion_reduced() or OS.has_feature("android"):
		owner._offer_layer.modulate.a = 1.0
		return
	owner._offer_layer.modulate.a = 0.0
	var tween := owner._offer_layer.create_tween()
	tween.tween_property(owner._offer_layer, "modulate:a", 1.0, UITokens.ANIM_FAST)


## Fully open the unroll mask and lift the torn paper. Used whenever the stage
## is shown without a reveal, so a previous cover can never linger.
static func _play_reveal(owner: IdeologyWorkspace, count: int) -> void:
	var reveal_count := mini(count, owner._choices.size())
	var is_android := OS.has_feature("android")
	var reduced := IdeologyWorkspace.motion_reduced()
	_log_draw_step("ideology_reveal_start", {
		"count": reveal_count,
		"android": is_android,
		"reduced_motion": reduced,
		"visible": owner.is_visible_in_tree(),
	})
	if reduced or not owner.is_visible_in_tree():
		for index in reveal_count:
			var card := owner._choice(index)
			if card == null:
				continue
			card.call("reset_motion")
			card.call("set_face_up", true)
		_log_draw_step("ideology_reveal_done", {"count": reveal_count, "instant": true})
		return
	owner._offer_anim_busy = true
	var audio: Node = owner.get_node_or_null("/root/GameAudio")
	for index in reveal_count:
		var card := owner._choice(index)
		if card == null:
			continue
		card.call("reset_motion")
		card.call("set_face_up", true)
		card.call("play_drop", index * 0.07, 16.0)
		if audio != null and audio.has_method("play_event_cue"):
			var reveal_sfx := owner.create_tween()
			reveal_sfx.tween_interval(index * 0.095)
			reveal_sfx.tween_callback(_play_reveal_sfx.bind(audio, index))
		if not is_android and int(card.get("_rarity")) > 1:
			var sheen := owner.create_tween()
			sheen.tween_interval(0.30 + index * 0.07)
			sheen.tween_callback(card.call.bind("play_gloss", 1))
	var tween := owner.create_tween()
	tween.tween_interval(0.45 + maxf(0, reveal_count - 1) * 0.07)
	tween.tween_callback(owner._finish_offer_animation)



static func _finish_offer_animation(owner: IdeologyWorkspace) -> void:
	owner._offer_anim_busy = false
	for card in owner._choices:
		if card != null and card.visible:
			card.call("set_face_up", true)
	if owner.is_visible_in_tree() and owner._choice_0 != null:
		owner._choice_0.grab_focus()
	_log_draw_step("ideology_reveal_done", {"generation": int(owner._snapshot.get("offer_generation", 0))})
	owner._rebuild_offer()



static func _on_choice_input(owner: IdeologyWorkspace, event: InputEvent, index: int) -> void:
	# Press moves keyboard/gamepad focus onto the card; the selection itself
	# arrives through `activated` on release.
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var card := owner._choice(index)
		if card != null:
			card.grab_focus()



static func _on_choice_activated(owner: IdeologyWorkspace, ideology_id: int, index: int) -> void:
	var ids: PackedInt32Array = owner._snapshot.get("offer_ids", PackedInt32Array())
	if owner._offer_anim_busy or owner._draw_waiting() or not owner._offer_layer.is_visible_in_tree():
		return
	if not bool(owner._snapshot.get("offer_active", false)) or index < 0 or index >= ids.size():
		return
	if ids[index] == ideology_id:
		_arm_offer(owner, index)


static func _offer_identity(owner: IdeologyWorkspace) -> Array:
	return [owner._country_handle, int(owner._snapshot.get("offer_generation", 0)),
		owner._snapshot.get("offer_ids", PackedInt32Array())]


static func _arm_offer(owner: IdeologyWorkspace, index: int) -> void:
	owner._state.armed_offer_index = index
	owner._state.armed_offer_identity = _offer_identity(owner)
	for i in owner._choices.size():
		var card := owner._choice(i)
		if card == null:
			continue
		card.modulate = Color(1.04, 1.02, 0.96, 1.0) if i == index else Color(0.88, 0.86, 0.82, 0.92)
	var chosen_card := owner._choice(index)
	var card_name := ""
	if chosen_card != null and chosen_card.has_method("card_data"):
		card_name = String((chosen_card.call("card_data") as Dictionary).get("display_name", ""))
	if owner._state.confirm_offer_button != null:
		owner._state.confirm_offer_button.disabled = false
	if owner._state.offer_hint != null:
		owner._state.offer_hint.text = "已选中「%s」" % card_name


static func _clear_armed_offer(owner: IdeologyWorkspace) -> void:
	owner._state.armed_offer_index = -1
	owner._state.armed_offer_identity.clear()
	for card in owner._choices:
		if card != null:
			card.modulate = Color.WHITE
	if owner._state.confirm_offer_button != null:
		owner._state.confirm_offer_button.disabled = true
	if owner._state.offer_hint != null:
		owner._state.offer_hint.text = "选择卡牌后，点击确认选择"



static func _on_choice_detail_requested(owner: IdeologyWorkspace, ideology_id: int) -> void:
	owner._open_detail_modal(ideology_id, true)



static func _choose_offer(owner: IdeologyWorkspace, choice_index: int) -> void:
	if owner._player_controller == null or owner._offer_anim_busy or owner._draw_waiting():
		return
	if not owner._offer_layer.is_visible_in_tree() or not bool(owner._snapshot.get("offer_active", false)):
		return
	if choice_index < 0 or choice_index != owner._state.armed_offer_index \
			or owner._state.armed_offer_identity != _offer_identity(owner):
		return
	var generation := int(owner._snapshot.get("offer_generation", 0))
	_log_draw_step("ideology_choose_tap", {"generation": generation, "choice_index": choice_index})
	var result: Dictionary = owner._player_controller.request_command(
		IdeologyWorkspace.PlayerControllerScript.COMMAND_IDEOLOGY_CHOOSE, {
			"offer_generation": generation,
			"choice_index": choice_index,
		})
	owner._show_result(result)
	if not bool(result.get("ok", false)):
		return
	owner._flash_hint("")
	owner._state.chosen_generation = generation
	_clear_armed_offer(owner)
	owner._play_choose(choice_index)



static func _play_choose(owner: IdeologyWorkspace, choice_index: int) -> void:
	if IdeologyWorkspace.motion_reduced() or not owner.is_visible_in_tree():
		owner._rebuild_offer()
		return
	owner._offer_anim_busy = true
	for index in owner._choices.size():
		var card := owner._choice(index)
		if index != choice_index and card != null and card.visible:
			card.call("fold_away", 0.18)
	var chosen_card := owner._choice(choice_index)
	if chosen_card != null:
		chosen_card.call("stamp_punch")
	var tween := owner.create_tween()
	tween.tween_interval(0.32)
	tween.tween_property(owner._offer_layer, "modulate:a", 0.0, 0.16)
	tween.tween_callback(owner._finish_choose_animation)



static func _finish_choose_animation(owner: IdeologyWorkspace) -> void:
	owner._offer_anim_busy = false
	for card in owner._choices:
		if card != null:
			card.call("reset_motion")
	owner._rebuild_offer()
	if owner.is_visible_in_tree():
		owner._offer_button.grab_focus()
