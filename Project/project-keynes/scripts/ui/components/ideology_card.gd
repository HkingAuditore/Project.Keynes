class_name IdeologyCard
extends Control

const Ornaments = preload("res://scripts/ui/components/ideology_card_ornaments.gd")
const CardAura = Ornaments.CardAura
const CardOrnament = Ornaments.CardOrnament
const RarityGems = Ornaments.RarityGems
const GlossSweep = Ornaments.GlossSweep

## One physical papercut ideology card. Pure presentation: the workspace feeds a
## card dictionary and listens to `activated`; drag-and-drop carries the stable
## idea id and location.
##
## Rarity is carried by the authored frame, gem count and reveal choreography,
## not by a line of explanatory text. The face reserves its text for the road's
## name and the effect a player is actually choosing.

signal activated(ideology_id: int)
signal locate_requested(ideology_id: int)
signal detail_requested(ideology_id: int)
signal drag_started(ideology_id: int)

const ArtScript = preload("res://scripts/ui/components/ideology_art.gd")
const EffectFormatter = preload("res://scripts/ui/components/ideology_effect_formatter.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchHitButtonScript = preload("res://scripts/ui/components/touch_hit_button.gd")
## 手写体标题字用带随包 fallback 的 display_handwritten：Muyao 只收 6890 字形，
## 缺 "·" 等字符时 web 导出没有系统字体兜底，会渲染成方块。
const TITLE_FONT: Font = preload("res://assets/fonts/muyao/display_handwritten.tres")
const BODY_FONT: FontFile = UITokens.UI_FONT
const UI_FONT: FontFile = UITokens.UI_FONT

const CARD_SIZE := Vector2(196.0, 260.0)
const CARD_SIZE_COMPACT := Vector2(146.0, 194.0)
## Fallback offer size until the tray reports its own height.
const CARD_SIZE_STAGE := Vector2(208.0, 276.0)
const CARD_ASPECT := 0.754

var ideology_id := -1
var location := 0
var draggable := true
## Offer cards take a plain left click; slots and collection rows keep the
## deliberate double click so browsing never equips by accident.
var activate_on_single_click := false
var _offer_press_position := Vector2.ZERO
var _offer_press_valid := false
var _data: Dictionary = {}
var _face_up := true
var _compact := false
var _stage := false
var _stage_size := Vector2.ZERO
var stage_rest_offset := Vector2.ZERO
var stage_rest_rotation := 0.0
var _hover_tween: Tween
var _deal_tween: Tween
var _motion_locked := false
var _level := 0
var _level_count := 3
var _rarity := 1
var _pip_size := Vector2(10, 2)

var _pivot: Control
var _aura: CardAura
var _shadow: NinePatchRect
var _frame: NinePatchRect
var _ornament: CardOrnament
var _face: MarginContainer
var _column: VBoxContainer
var _top_row: HBoxContainer
var _rarity_gems: RarityGems
var _detail_button: Button
var _edition: Label
var _edge: Panel
var _emblem: TextureRect
var _name: Label
var _subtitle: Label
var _rule: Control
var _effects_caption: Label
var _effects_primary: RichTextLabel
var _effects_more: RichTextLabel
var _primary_plain_text := ""
var _effect_scroll: ScrollContainer
var _effect_column: VBoxContainer
var _footer: HBoxContainer
var _level_row: HBoxContainer
var _level_label: Label
var _back: TextureRect
var _gloss_layer: Control
var _gloss: GlossSweep
var _stamp_root: Control
var _stamp_seal: TextureRect
var _stamp: Label


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build()
	_apply_metrics()


func _build() -> void:
	_pivot = Control.new()
	_pivot.mouse_filter = Control.MOUSE_FILTER_PASS
	_pivot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.clip_contents = false
	add_child(_pivot)

	_aura = CardAura.new()
	_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_aura.offset_left = -10.0
	_aura.offset_top = -10.0
	_aura.offset_right = 10.0
	_aura.offset_bottom = 10.0
	_pivot.add_child(_aura)

	_shadow = NinePatchRect.new()
	_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shadow.modulate = Color(0.08, 0.055, 0.035, 0.32)
	_pivot.add_child(_shadow)
	_shadow.visible = false
	ArtScript.attach_paper_shadow(_pivot, 0.18)

	_frame = NinePatchRect.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.add_child(_frame)
	_edge = Panel.new()
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.add_child(_edge)

	_ornament = CardOrnament.new()
	_ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ornament.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.add_child(_ornament)

	_face = MarginContainer.new()
	_face.mouse_filter = Control.MOUSE_FILTER_PASS
	_face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.add_child(_face)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 2)
	_column.mouse_filter = Control.MOUSE_FILTER_PASS
	_face.add_child(_column)

	_top_row = HBoxContainer.new()
	_top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_row.add_theme_constant_override("separation", 4)
	_top_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_column.add_child(_top_row)
	_detail_button = TouchHitButtonScript.new()
	_detail_button.name = "DetailButton"
	_detail_button.text = "详情"
	_detail_button.tooltip_text = "查看下一境效果与关联条件"
	_detail_button.theme_type_variation = &"PKDossierRowButton"
	_detail_button.custom_minimum_size = Vector2(54, 36)
	_detail_button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_detail_button.add_theme_font_size_override("font_size", 15)
	_detail_button.focus_mode = Control.FOCUS_NONE
	_detail_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail_button.call("set_touch_padding", Vector2(8.0, 12.0))
	_detail_button.visible = false
	_detail_button.pressed.connect(func() -> void:
		if ideology_id >= 0:
			detail_requested.emit(ideology_id))
	_top_row.add_child(_detail_button)
	_rarity_gems = RarityGems.new()
	_rarity_gems.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rarity_gems.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rarity_gems.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row.add_child(_rarity_gems)
	_rarity_gems.visible = false
	_edition = ArtScript.label("", 14, ArtScript.INK_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_edition.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row.add_child(_edition)

	_emblem = TextureRect.new()
	_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_emblem)

	_name = ArtScript.label("", 22, ArtScript.INK)
	_name.add_theme_font_override("font", TITLE_FONT)
	_name.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_name.max_lines_visible = 2
	_name.clip_text = true
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_column.add_child(_name)

	_subtitle = ArtScript.label("", 14, ArtScript.INK_MUTED)
	_subtitle.add_theme_font_override("font", BODY_FONT)
	_subtitle.clip_text = true
	_subtitle.max_lines_visible = 1
	_column.add_child(_subtitle)

	_rule = Control.new()
	_rule.custom_minimum_size = Vector2(0, 4)
	_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_rule)

	_effects_caption = ArtScript.label("", 14, ArtScript.INK_MUTED,
		HORIZONTAL_ALIGNMENT_LEFT)
	_effects_caption.add_theme_font_override("font", UI_FONT)
	_effects_caption.clip_text = true
	_effects_caption.max_lines_visible = 1
	_column.add_child(_effects_caption)

	_effects_primary = UIControlParts.rich_text_label()
	_effects_primary.bbcode_enabled = true
	_effects_primary.fit_content = true
	_effects_primary.scroll_active = false
	_effects_primary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effects_primary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effects_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effect_scroll = ScrollContainer.new()
	_effect_scroll.name = "EffectScroll"
	_effect_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_effect_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_effect_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(_effect_scroll)
	_effect_column = VBoxContainer.new()
	_effect_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effect_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect_column.add_theme_constant_override("separation", 6)
	_effect_scroll.add_child(_effect_column)
	_effect_column.add_child(_effects_primary)

	_effects_more = UIControlParts.rich_text_label()
	_effects_more.bbcode_enabled = true
	_effects_more.fit_content = true
	_effects_more.scroll_active = false
	_effects_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effects_more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effects_more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_effect_column.add_child(_effects_more)

	_footer = HBoxContainer.new()
	_footer.alignment = BoxContainer.ALIGNMENT_CENTER
	_footer.add_theme_constant_override("separation", 5)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.custom_minimum_size = Vector2(0, 13)
	_column.add_child(_footer)
	_level_label = ArtScript.label("", 14, ArtScript.INK_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	_level_label.add_theme_font_override("font", BODY_FONT)
	_level_label.clip_text = true
	_level_label.max_lines_visible = 1
	_level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(_level_label)
	_level_row = HBoxContainer.new()
	_level_row.alignment = BoxContainer.ALIGNMENT_END
	_level_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_row.add_theme_constant_override("separation", 3)
	_level_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer.add_child(_level_row)

	_gloss_layer = Control.new()
	_gloss_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gloss_layer.clip_contents = true
	_gloss_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pivot.add_child(_gloss_layer)
	_gloss = GlossSweep.new()
	_gloss.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gloss.modulate.a = 0.0
	var gloss_material := CanvasItemMaterial.new()
	gloss_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_gloss.material = gloss_material
	_gloss_layer.add_child(_gloss)

	_stamp_root = Control.new()
	_stamp_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_root.rotation = deg_to_rad(-7.0)
	_pivot.add_child(_stamp_root)
	_stamp_seal = TextureRect.new()
	_stamp_seal.texture = ArtScript.texture(ArtScript.RED_SEAL)
	_stamp_seal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stamp_seal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_stamp_seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_seal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stamp_root.add_child(_stamp_seal)
	_stamp = ArtScript.label("", 14, Color(1.0, 0.91, 0.67),
		HORIZONTAL_ALIGNMENT_CENTER)
	_stamp.add_theme_font_override("font", BODY_FONT)
	_stamp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stamp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp_root.add_child(_stamp)
	_stamp_root.visible = false

	_back = TextureRect.new()
	_back.texture = ArtScript.card_back()
	_back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back.stretch_mode = TextureRect.STRETCH_SCALE
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_back.visible = false
	_pivot.add_child(_back)

	resized.connect(_on_resized)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	focus_entered.connect(_set_hover.bind(true))
	focus_exited.connect(_set_hover.bind(false))


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	_apply_metrics()


## Offer cards are drawn larger so the mechanical effect lines stay readable.
func set_stage(stage: bool) -> void:
	if _stage == stage:
		return
	_stage = stage
	_apply_metrics()


## The offer tray sizes its cards from the panel height; text scales with it.
func set_stage_size(card_size: Vector2) -> void:
	if _stage and _stage_size.is_equal_approx(card_size):
		return
	_stage = true
	_stage_size = card_size
	_apply_metrics()


func is_stage() -> bool:
	return _stage


func _apply_metrics() -> void:
	var card_size := _stage_size if _stage and _stage_size.y > 0 else CARD_SIZE_STAGE
	if _compact and not _stage:
		card_size = CARD_SIZE_COMPACT
	var small := card_size.y < 350
	var pad := (16.0 if small else 22.0) + (8.0 if _rarity >= 2 else 0.0)
	var body_size := 17
	custom_minimum_size = card_size
	_face.offset_left = pad
	_face.offset_right = -pad
	_face.offset_top = pad
	_face.offset_bottom = -pad
	_column.add_theme_constant_override("separation", 5)
	_top_row.custom_minimum_size.y = 22
	_emblem.custom_minimum_size.y = roundf(card_size.y * 0.16)
	_name.add_theme_font_size_override("font_size", 21 if small else 25)
	_name.custom_minimum_size.y = 34 if small else 42
	_subtitle.visible = false
	_rule.visible = false
	_effects_caption.visible = false
	for rich in [_effects_primary, _effects_more]:
		rich.add_theme_font_override("normal_font", UITokens.dossier_font("sans"))
		rich.add_theme_font_override("bold_font", UITokens.dossier_font("sans_strong"))
		rich.add_theme_font_size_override("normal_font_size", body_size)
		rich.add_theme_font_size_override("bold_font_size", body_size)
		rich.add_theme_color_override("default_color", ArtScript.INK)
		rich.custom_minimum_size.y = 0
		rich.size_flags_vertical = Control.SIZE_FILL
	_effect_scroll.custom_minimum_size.y = 32
	TouchUI.widen_scrollbars(_effect_scroll)
	if _detail_button != null:
		_detail_button.visible = _stage and _face_up
	_level_label.add_theme_font_size_override("font_size", 15)
	_footer.custom_minimum_size.y = 22
	_rarity_gems.custom_minimum_size = Vector2(40, 22)
	_rarity_gems.configure(_rarity, ArtScript.rarity_accent(_rarity), 22)
	_pip_size = Vector2(10, 3)
	_layout_decorations(card_size)
	_rebuild_level_pips()


func set_card(data: Dictionary) -> void:
	if _data == data:
		return
	_data = data
	ideology_id = int(data.get("ideology_id", -1))
	location = int(data.get("location", 0))
	_rarity = clampi(int(data.get("rarity", 1)), 1, 3)
	var school_id := String(data.get("school_id", ""))
	_frame.texture = ArtScript.frame_for(_rarity)
	_frame.self_modulate = ArtScript.paper_tint(_rarity)
	_edition.text = String(ArtScript.RARITY_NAMES[_rarity])
	_edition.add_theme_color_override("font_color", ArtScript.rarity_accent(_rarity))
	_edge.visible = _rarity >= 2
	if _rarity >= 2:
		_edge.add_theme_stylebox_override("panel", ArtScript.edition_style(_rarity))
	_shadow.texture = _frame.texture
	_emblem.texture = ArtScript.emblem_for(school_id)
	_name.text = String(data.get("display_name", "未命名道路"))
	_rarity_gems.configure(_rarity, ArtScript.rarity_accent(_rarity),
		int(_top_row.custom_minimum_size.y))
	_apply_effects(data.get("effects", PackedStringArray()))
	_level = int(data.get("level", 0))
	_level_count = int(data.get("level_count", 3))
	_rebuild_level_pips()
	var level_label := String(data.get("level_label", ""))
	if level_label.is_empty():
		level_label = "境界 %d / %d" % [_level, _level_count]
	_level_label.text = level_label
	_level_label.text += " · 第%d境" % (_level + 1)
	var stamp := String(data.get("stamp_text", ""))
	_stamp_root.visible = not stamp.is_empty()
	_stamp.text = stamp
	_place_stamp()
	tooltip_text = String(data.get("tooltip", ""))
	modulate = Color(1, 1, 1, 0.70) if bool(data.get("dimmed", false)) else Color.WHITE
	_apply_metrics()


func _apply_effects(effect_values: Variant) -> void:
	var effects: PackedStringArray
	if effect_values is PackedStringArray:
		effects = effect_values
	elif effect_values is Array:
		effects = PackedStringArray(effect_values)
	else:
		effects = PackedStringArray()
	var clean := PackedStringArray()
	for value in effects:
		var text := String(value).strip_edges()
		if not text.is_empty():
			clean.append(text)
	clean = EffectFormatter.sort_lines(clean)
	_primary_plain_text = clean[0] if not clean.is_empty() else "尚待践行"
	if clean.is_empty():
		_effects_primary.text = "尚待践行"
		_effects_more.text = ""
		_effects_more.visible = false
		return
	_effects_primary.text = EffectFormatter.format_card_bbcode(
		PackedStringArray([clean[0]]), 13)
	var rest := PackedStringArray()
	for index in range(1, clean.size()):
		rest.append(clean[index])
	_effects_more.text = EffectFormatter.format_card_bbcode(rest, 13) if not rest.is_empty() else ""
	_effects_more.visible = not rest.is_empty()


func card_data() -> Dictionary:
	return _data


func summary_text() -> String:
	return "%s：%s" % [_name.text, _primary_plain_text]


func rarity_tier() -> int:
	return _rarity


func _rebuild_level_pips() -> void:
	if _level_row == null:
		return
	for child in _level_row.get_children():
		_level_row.remove_child(child)
		child.queue_free()
	var reached := ArtScript.rarity_accent(_rarity)
	for index in maxi(1, _level_count):
		var pip := ColorRect.new()
		pip.custom_minimum_size = _pip_size
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pip.color = reached if index <= _level else Color(0.36, 0.27, 0.18, 0.24)
		_level_row.add_child(pip)


func set_face_up(face_up: bool) -> void:
	_face_up = face_up
	_back.visible = not face_up
	_face.visible = face_up
	_frame.visible = face_up
	_edge.visible = face_up and _rarity >= 2
	_ornament.visible = false
	_stamp_root.visible = face_up and not _stamp.text.is_empty()
	if _detail_button != null:
		_detail_button.visible = face_up and _stage


func detail_button() -> Button:
	return _detail_button


func is_face_up() -> bool:
	return _face_up


## Horizontal squash flip: back -> face. Returns the tween for chaining.
func flip_to_face(duration := 0.24) -> Tween:
	var tween := create_tween()
	tween.tween_property(_pivot, "scale:x", 0.0, duration * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(set_face_up.bind(true))
	tween.tween_property(_pivot, "scale:x", 1.0, duration * 0.5) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween


## Gold-leaf sweep across the face; legendary cards sweep twice.
func play_gloss(times := 1) -> void:
	var tween := create_tween()
	for _i in times:
		tween.tween_property(_gloss, "modulate:a", 0.68, 0.0)
		tween.tween_property(_gloss, "position:x", -_gloss.size.x - 16.0, 0.0)
		tween.tween_property(_gloss, "position:x", size.x + 20.0, 0.5) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(_gloss, "modulate:a", 0.0, 0.08)


## Card falls onto the table from above after `delay` seconds.
func play_drop(delay: float, height := 64.0) -> Tween:
	_motion_locked = true
	_pivot.position = stage_rest_offset + Vector2(0.0, -height)
	_pivot.rotation = stage_rest_rotation
	_pivot.modulate.a = 0.0
	var tween := create_tween()
	_deal_tween = tween
	tween.tween_interval(maxf(0.0, delay))
	tween.tween_property(_pivot, "modulate:a", 1.0, 0.09)
	tween.parallel().tween_property(_pivot, "position:y", stage_rest_offset.y, 0.34) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_pivot, "rotation", stage_rest_rotation, 0.26) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _motion_locked = false)
	return tween


## Unchosen offer cards fold vertically and fade out.
func fold_away(duration := 0.22) -> Tween:
	var tween := create_tween()
	tween.tween_property(_pivot, "scale:y", 0.04, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(_pivot, "modulate:a", 0.0, duration)
	return tween


## Seal impact: brief overscale that settles back with a springy ease.
func stamp_punch() -> Tween:
	var tween := create_tween()
	tween.tween_property(_pivot, "scale", Vector2(1.025, 1.025), 0.07) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_pivot, "scale", Vector2.ONE, 0.2) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween


## Restore every animated channel (used when motion is reduced or reset).
func reset_motion() -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	if _deal_tween != null and _deal_tween.is_valid():
		_deal_tween.kill()
	_motion_locked = false
	_pivot.position = stage_rest_offset
	_pivot.scale = Vector2.ONE
	_pivot.rotation = stage_rest_rotation
	_pivot.modulate = Color.WHITE
	_gloss.modulate.a = 0.0
	_aura.set_glow(0.0)
	_layout_stage_hit_box()


func frame_texture() -> Texture2D:
	return _frame.texture


func _on_resized() -> void:
	_pivot.pivot_offset = size * 0.5
	pivot_offset = size * 0.5
	_layout_decorations(size)
	_place_stamp()
	_layout_stage_hit_box()


## The visual rest pose is tilted and lifted, so its hit rect and aura need the
## same inset. Otherwise a left-click can land on empty space beside a card.
func _layout_stage_hit_box() -> void:
	if _pivot == null:
		return
	_pivot.pivot_offset = size * 0.5
	_pivot.position = stage_rest_offset
	_pivot.rotation = stage_rest_rotation


func _layout_decorations(card_size: Vector2) -> void:
	if _frame == null or _frame.texture == null:
		return
	for node in [_frame, _shadow]:
		var patch := node as NinePatchRect
		patch.patch_margin_left = 12
		patch.patch_margin_right = 12
		patch.patch_margin_top = 12
		patch.patch_margin_bottom = 12
	_shadow.size = card_size
	_shadow.position = Vector2(4.0, 6.0)
	_gloss.size = Vector2(maxf(18.0, card_size.x * 0.085), card_size.y * 1.65)
	_gloss.position = Vector2(-_gloss.size.x - 16.0, -card_size.y * 0.3)
	_gloss.rotation = deg_to_rad(13.0)
	_aura.accent = ArtScript.rarity_glow(_rarity)
	_aura.visible = false
	_ornament.visible = false


## The state stamp is a free-standing label, so it owns its own size: a preset
## anchor alone left it 0x0 and therefore invisible.
func _place_stamp() -> void:
	if _stamp_root == null:
		return
	var seal_width := maxf(38.0, size.x * (0.30 if _compact and not _stage else 0.25))
	var seal_height := seal_width * 1.18
	_stamp_root.size = Vector2(seal_width, seal_height)
	_stamp_root.position = Vector2(
		maxf(3.0, size.x * 0.035),
		maxf(3.0, size.y - seal_height + seal_width * 0.12))
	_stamp.position = Vector2(seal_width * 0.20, seal_height * 0.14)
	_stamp.size = Vector2(seal_width * 0.60, seal_height * 0.46)
	_stamp.add_theme_font_size_override("font_size",
		clampi(int(round(seal_width * 0.22)), 14, 16))


func _set_hover(on: bool) -> void:
	if _motion_locked:
		return
	if UIAnimation.reduced_motion():
		_frame.modulate = Color(1.02, 1.01, 0.97) if on else Color.WHITE
		return
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = create_tween().set_parallel(true)
	_hover_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var target_y := stage_rest_offset.y - 6.0 if on else stage_rest_offset.y
	_hover_tween.tween_property(_pivot, "position:y", target_y, 0.13)
	_hover_tween.tween_property(_pivot, "rotation",
		stage_rest_rotation - deg_to_rad(0.45) if on else stage_rest_rotation, 0.13)
	_frame.modulate = Color(1.02, 1.01, 0.97) if on else Color.WHITE


func _make_custom_tooltip(for_text: String) -> Object:
	return ArtScript.detail_tooltip(for_text, _data.get("detail_model", {}))


func _gui_input(event: InputEvent) -> void:
	if ArtScript.scroll_detail(event):
		accept_event()
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_RIGHT:
			# Press and release both arrive here; answering once on press keeps
			# the map from being re-framed twice for one click.
			if mouse.pressed:
				locate_requested.emit(ideology_id)
				accept_event()
			return
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		if activate_on_single_click:
			# 拖动或从其他控件抬起手指时，不预选候选卡。
			if mouse.pressed:
				_offer_press_position = mouse.position
				_offer_press_valid = true
			elif _offer_press_valid and mouse.position.distance_to(_offer_press_position) <= 8.0 \
					and Rect2(Vector2.ZERO, size).has_point(mouse.position):
				grab_focus()
				activated.emit(ideology_id)
				accept_event()
			if not mouse.pressed:
				_offer_press_valid = false
		elif mouse.pressed and mouse.double_click:
			activated.emit(ideology_id)
			accept_event()
	elif event is InputEventMouseMotion and activate_on_single_click:
		if event.position.distance_to(_offer_press_position) > 8.0:
			_offer_press_valid = false
	elif event.is_action_pressed(&"ui_accept"):
		activated.emit(ideology_id)
		accept_event()


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not draggable or TouchUI.is_touch() or ideology_id < 0 or bool(_data.get("pending", false)):
		return null
	var holder := Control.new()
	var preview_size := size * 0.76
	var preview := NinePatchRect.new()
	preview.texture = _frame.texture
	preview.size = preview_size
	preview.patch_margin_left = int(_frame.patch_margin_left * 0.76)
	preview.patch_margin_right = int(_frame.patch_margin_right * 0.76)
	preview.patch_margin_top = int(_frame.patch_margin_top * 0.76)
	preview.patch_margin_bottom = int(_frame.patch_margin_bottom * 0.76)
	preview.modulate = Color(1, 1, 1, 0.86)
	preview.rotation = -0.045
	preview.position = -preview_size * 0.5
	holder.add_child(preview)
	var emblem := TextureRect.new()
	emblem.texture = _emblem.texture
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.size = Vector2(preview_size.x * 0.52, preview_size.x * 0.52)
	emblem.position = -preview_size * 0.5 + Vector2(
		(preview_size.x - emblem.size.x) * 0.5, preview_size.y * 0.12)
	holder.add_child(emblem)
	var title := Label.new()
	title.text = _name.text
	title.add_theme_font_override("font", TITLE_FONT)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", ArtScript.INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = -preview_size * 0.5 + Vector2(0, preview_size.y * 0.64)
	title.size = Vector2(preview_size.x, 24)
	holder.add_child(title)
	var label := Label.new()
	label.text = "拖至槽位"
	label.add_theme_font_override("font", BODY_FONT)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", ArtScript.VERMILION)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(-preview_size.x * 0.5, preview_size.y * 0.5 + 6.0)
	label.size = Vector2(preview_size.x, 20)
	holder.add_child(label)
	set_drag_preview(holder)
	drag_started.emit(ideology_id)
	return {"ideology_card": ideology_id, "location": location}
