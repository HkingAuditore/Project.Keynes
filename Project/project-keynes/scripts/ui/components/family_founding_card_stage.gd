extends RefCounted

## Handles card chrome, reveal flip, sheen sweep, hover highlight,
## confirmation seal stamp, and fold-away transitions for FamilyFoundingCard.

const FoundingFx = preload("res://scripts/ui/components/family_founding_fx.gd")
const UIAudioFeedbackScript = preload("res://scripts/ui/ui_audio_feedback.gd")
const IconScene = preload("res://scenes/ui/icon_badge.tscn")


static func install_chrome(owner: FamilyFoundingCard) -> void:
	owner._accent_backdrop = FoundingFx.CardAccentBackdrop.new()
	owner._accent_backdrop.name = "CardAccentBackdrop"
	owner._accent_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(owner._accent_backdrop)
	owner.move_child(owner._accent_backdrop, 0)
	owner._accent_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# PanelContainer overrides direct Control children's rect on sort. Placing
	# overlay FX under a plain Control keeps seal size/position and card-back
	# isolation completely intact.
	owner._effects_layer = UIControlParts.control()
	owner._effects_layer.name = "EffectsLayer"
	owner._effects_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(owner._effects_layer)
	owner._effects_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	owner._sheen_clip = UIControlParts.control()
	owner._sheen_clip.name = "SheenClip"
	owner._sheen_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner._sheen_clip.clip_contents = true
	owner._effects_layer.add_child(owner._sheen_clip)
	owner._sheen_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	owner._sheen = FoundingFx.SheenSweep.new()
	owner._sheen_clip.add_child(owner._sheen)

	owner._card_back = UIControlParts.panel_container()
	owner._card_back.name = "CardBackSleeve"
	owner._card_back.visible = false
	owner._card_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner._card_back.theme_type_variation = &"PKArchivePanel"
	owner._effects_layer.add_child(owner._card_back)
	owner._card_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var back_center := UIControlParts.center_container()
	back_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner._card_back.add_child(back_center)
	var back_col := UIControlParts.v_box_container()
	back_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back_col.alignment = BoxContainer.ALIGNMENT_CENTER
	back_col.add_theme_constant_override("separation", 8)
	back_center.add_child(back_col)
	var back_icon := IconScene.instantiate() as IconBadge
	back_icon.custom_minimum_size = Vector2(48.0, 48.0)
	back_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back_col.add_child(back_icon)
	back_icon.set_semantic(&"family.workspace.crest", UITokens.DOSSIER_OXBLOOD)
	var back_label := UIControlParts.label()
	back_label.text = "望族名帖"
	back_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	back_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back_label.add_theme_font_override("font", FoundingFx.HANDWRITTEN_FONT)
	back_label.add_theme_font_size_override("font_size", 20)
	back_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	back_col.add_child(back_label)

	owner._confirm_seal = FoundingFx.ConfirmationSeal.new()
	owner._effects_layer.add_child(owner._confirm_seal)


static func layout_chrome(owner: FamilyFoundingCard) -> void:
	owner.pivot_offset = owner.size * 0.5
	var layer_size := owner._effects_layer.size if owner._effects_layer != null \
		and owner._effects_layer.size.x > 1.0 and owner._effects_layer.size.y > 1.0 \
		else owner.size
	if owner._sheen != null:
		owner._sheen.size = Vector2(maxf(28.0, layer_size.x * 0.18), layer_size.y * 1.65)
		owner._sheen.position = Vector2(-owner._sheen.size.x - 24.0, -layer_size.y * 0.30)
		owner._sheen.rotation = deg_to_rad(14.0)
	if owner._confirm_seal != null:
		var seal_dim := clampf(minf(layer_size.x, layer_size.y) * 0.36, 72.0, 92.0)
		owner._confirm_seal.custom_minimum_size = Vector2(seal_dim, seal_dim)
		owner._confirm_seal.size = Vector2(seal_dim, seal_dim)
		owner._confirm_seal.position = Vector2(
			maxf(10.0, layer_size.x - seal_dim - 14.0),
			maxf(12.0, layer_size.y * 0.42 - seal_dim * 0.5))


static func update_highlight(owner: FamilyFoundingCard, hovered: bool) -> void:
	var active := not owner._candidate_empty and (hovered or owner._details_expanded
		or owner._choose.has_focus() or owner._details_toggle.has_focus())
	if not owner._stage_locked and not UIAnimation.reduced_motion():
		if owner._hover_tween != null: owner._hover_tween.kill()
		owner.pivot_offset = owner.size * 0.5
		owner._hover_tween = owner.create_tween()
		owner._hover_tween.tween_property(owner, "scale", Vector2.ONE * (1.018 if hovered else 1.0), 0.12)
	if owner._accent_backdrop != null:
		owner._accent_backdrop.set_glow(1.0 if owner._details_expanded else (0.75 if active else 0.0))


static func set_stage_dimmed(owner: FamilyFoundingCard, dimmed: bool) -> void:
	if owner._stage_locked or owner._candidate_empty:
		return
	var target := Color(0.94, 0.92, 0.89, 0.90) if dimmed else Color.WHITE
	if UIAnimation.reduced_motion():
		owner.modulate = target
		return
	UIAnimation.tween_modulate(owner, target, UITokens.ANIM_FAST)


static func prepare_deal_reveal(owner: FamilyFoundingCard) -> void:
	reset_motion(owner)
	if owner._candidate_empty or UIAnimation.reduced_motion():
		return
	owner._stage_locked = true
	owner.modulate.a = 0.0
	if owner._card_back != null:
		owner._card_back.visible = true


static func play_deal_reveal(owner: FamilyFoundingCard, delay: float, index: int) -> void:
	owner._card_index = index
	reset_motion(owner)
	if owner._candidate_empty or UIAnimation.reduced_motion():
		return
	layout_chrome(owner)
	owner._stage_locked = true
	owner.pivot_offset = owner.size * 0.5
	owner.modulate.a = 0.0
	owner.scale = Vector2(0.92, 0.92)
	owner.rotation = (index - 1) * 0.065
	if owner._card_back != null:
		owner._card_back.visible = true
	owner._stage_tween = owner.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if delay > 0.0:
		owner._stage_tween.tween_interval(delay)
	owner._stage_tween.tween_property(owner, "modulate:a", 1.0, 0.14)
	owner._stage_tween.parallel().tween_property(owner, "rotation", 0.0, 0.20)
	owner._stage_tween.parallel().tween_property(owner, "scale", Vector2.ONE, 0.13) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	owner._stage_tween.tween_interval(0.22 + 0.13 * index)
	owner._stage_tween.tween_callback(func() -> void:
		UIAudioFeedbackScript.play_for(owner, StringName("family_turn_%d" % index)))
	owner._stage_tween.tween_property(owner, "scale:x", 0.04, 0.095) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	owner._stage_tween.tween_callback(func() -> void:
		if owner._card_back != null:
			owner._card_back.visible = false)
	owner._stage_tween.tween_property(owner, "scale:x", 1.0, 0.125) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	owner._stage_tween.tween_callback(func() -> void:
		owner._stage_locked = false
		play_sheen(owner)
		if not owner._candidate.get("build_connections", []).is_empty():
			UIAudioFeedbackScript.play_for(owner, &"family_link"))


static func play_sheen(owner: FamilyFoundingCard) -> void:
	if owner._sheen == null or UIAnimation.reduced_motion() or not owner.is_inside_tree():
		return
	layout_chrome(owner)
	if owner._sheen_tween != null and owner._sheen_tween.is_valid():
		owner._sheen_tween.kill()
	owner._sheen.position.x = -owner._sheen.size.x - 24.0
	owner._sheen.modulate.a = 0.0
	owner._sheen_tween = owner.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	owner._sheen_tween.tween_property(owner._sheen, "modulate:a", 0.68, 0.05)
	owner._sheen_tween.parallel().tween_property(owner._sheen, "position:x", owner.size.x + 28.0, 0.40) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	owner._sheen_tween.tween_property(owner._sheen, "modulate:a", 0.0, 0.08)


static func play_confirm_stamp(owner: FamilyFoundingCard, stamp_text: String = "立族") -> void:
	owner._stage_locked = true
	if owner._hover_tween != null and owner._hover_tween.is_valid():
		owner._hover_tween.kill()
	if owner._stage_tween != null and owner._stage_tween.is_valid():
		owner._stage_tween.kill()
	if owner._card_back != null:
		owner._card_back.visible = false
	layout_chrome(owner)
	owner.modulate = Color.WHITE
	owner.rotation = 0.0
	owner.pivot_offset = owner.size * 0.5
	if owner._accent_backdrop != null:
		owner._accent_backdrop.set_glow(1.0)
	if owner._confirm_seal != null:
		owner._confirm_seal.stamp(stamp_text)
	play_sheen(owner)
	if UIAnimation.reduced_motion():
		owner.scale = Vector2.ONE
		return
	owner._stage_tween = owner.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	owner._stage_tween.tween_property(owner, "scale", Vector2(1.028, 1.028), 0.08) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	owner._stage_tween.tween_property(owner, "scale", Vector2.ONE, 0.20) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func play_fold_away(owner: FamilyFoundingCard) -> void:
	owner._stage_locked = true
	if owner._hover_tween != null and owner._hover_tween.is_valid():
		owner._hover_tween.kill()
	if owner._stage_tween != null and owner._stage_tween.is_valid():
		owner._stage_tween.kill()
	if owner._card_back != null:
		owner._card_back.visible = false
	owner.pivot_offset = owner.size * 0.5
	if UIAnimation.reduced_motion():
		owner.modulate.a = 0.35
		return
	owner._stage_tween = owner.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	owner._stage_tween.set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	owner._stage_tween.tween_property(owner, "scale", Vector2(0.95, 0.95), 0.18)
	owner._stage_tween.tween_property(owner, "modulate:a", 0.32, 0.18)


static func reset_motion(owner: FamilyFoundingCard) -> void:
	owner._stage_locked = false
	if owner._stage_tween != null and owner._stage_tween.is_valid():
		owner._stage_tween.kill()
	if owner._hover_tween != null and owner._hover_tween.is_valid():
		owner._hover_tween.kill()
	if owner._sheen_tween != null and owner._sheen_tween.is_valid():
		owner._sheen_tween.kill()
	owner.scale = Vector2.ONE
	owner.rotation = 0.0
	owner.modulate = Color.WHITE
	if owner._card_back != null:
		owner._card_back.visible = false
	if owner._sheen != null:
		owner._sheen.modulate.a = 0.0
	if owner._confirm_seal != null:
		owner._confirm_seal.reset()
