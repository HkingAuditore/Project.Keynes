extends PanelContainer
class_name EraRewardChoice

signal selected()
signal hover_changed(hovered: bool)

const ARCHETYPE_COLORS := {
	"农本精耕": Color(0.18, 0.39, 0.22, 0.95),
	"商贸枢纽": Color(0.58, 0.36, 0.10, 0.95),
	"重工集群": Color(0.52, 0.22, 0.14, 0.95),
	"学院科研": Color(0.16, 0.30, 0.50, 0.95),
	"军事动员": Color(0.58, 0.14, 0.14, 0.95),
	"理念协同": Color(0.38, 0.20, 0.48, 0.95),
	"社会基建": Color(0.36, 0.26, 0.16, 0.95),
	"能源革命": Color(0.12, 0.40, 0.42, 0.95),
	"边疆开拓": Color(0.32, 0.34, 0.16, 0.95),
}

const POSITIVE_COLOR := Color(0.10, 0.42, 0.18, 1.0)
const NEGATIVE_COLOR := Color(0.66, 0.16, 0.12, 1.0)

@onready var _paper: TextureRect = %PaperFrame
@onready var _front: Control = %CardFront
@onready var _back: CanvasItem = %CardBack
@onready var _sheen: ColorRect = %Sheen
@onready var _burst: TextureRect = %PaperBurst
@onready var _stamp: Control = %StampBadge
@onready var _sparks: CPUParticles2D = %FlipSparks
@onready var _icon: IconBadge = %Icon
@onready var _title: Label = %Title
@onready var _flavor: Label = %Flavor
@onready var _archetype_badge: PanelContainer = %ArchetypeBadge
@onready var _archetype: Label = %Archetype
@onready var _mechanism_badge: PanelContainer = %MechanismBadge
@onready var _mechanism_tag: Label = %MechanismTag
@onready var _positive_box: VBoxContainer = %PositiveBox
@onready var _negative_box: VBoxContainer = %NegativeBox
@onready var _description: Label = %Description
@onready var _choose: Button = %Choose

var _option_empty := true
var _paper_motion: Tween
var _entering := false
var _hovered := false
var _dimmed := false
var _press_active := false
var _press_pos := Vector2.ZERO
var _press_dragged := false
var _base_border_color := Color(0.66, 0.50, 0.25, 0.92)


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_choose.visible = false
	_choose.focus_mode = Control.FOCUS_NONE
	_choose.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choose.pressed.connect(func() -> void: selected.emit())
	_ignore_child_clicks(self)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(_on_hover.bind(true))
	focus_exited.connect(_on_hover.bind(false))
	resized.connect(_sync_pivots)
	var arch_style := _archetype_badge.get_theme_stylebox("panel")
	if arch_style != null:
		_archetype_badge.add_theme_stylebox_override("panel", arch_style.duplicate())


func _sync_pivots() -> void:
	pivot_offset = size * 0.5
	if _stamp != null:
		_stamp.pivot_offset = _stamp.size * 0.5
	if _burst != null:
		_burst.pivot_offset = _burst.size * 0.5
	if _sparks != null:
		_sparks.position = Vector2(size.x * 0.5, size.y * 0.42)


func _ignore_child_clicks(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_child_clicks(child)


func _gui_input(event: InputEvent) -> void:
	if _option_empty or _choose.disabled:
		return
	if event.is_action_pressed("ui_accept"):
		selected.emit()
		accept_event()
		return
	if event is InputEventMouseMotion:
		if _press_active and (event as InputEventMouseMotion).position.distance_to(_press_pos) > 10.0:
			_press_dragged = true
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if button.pressed:
			_press_active = true
			_press_pos = button.position
			_press_dragged = false
		else:
			var fire := _press_active and not _press_dragged \
				and button.position.distance_to(_press_pos) <= 10.0 \
				and Rect2(Vector2.ZERO, size).has_point(button.position)
			_press_active = false
			_press_dragged = false
			if fire:
				selected.emit()


func play_reveal(delay: float) -> void:
	if _paper_motion != null and _paper_motion.is_valid():
		_paper_motion.kill()
	_sync_pivots()
	rotation = 0.0
	scale = Vector2.ONE
	modulate = Color.WHITE
	_stamp.visible = false
	_sheen.visible = false
	_burst.visible = false
	_dimmed = false
	if UIAnimation.reduced_motion():
		_show_face(true)
		_entering = false
		return
	_entering = true
	_show_face(false)
	modulate.a = 0.0
	scale = Vector2(0.84, 0.84)
	rotation = deg_to_rad(-2.2)
	_paper_motion = create_tween()
	_paper_motion.tween_interval(delay)
	# Phase 1: deal card face-down into slot.
	_paper_motion.tween_property(self, "modulate:a", 1.0, 0.14)
	_paper_motion.parallel().tween_property(self, "scale", Vector2.ONE, 0.24) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_paper_motion.parallel().tween_property(self, "rotation", 0.0, 0.22) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# Phase 2: horizontal flip from CardBack -> CardFront.
	_paper_motion.tween_interval(0.08)
	_paper_motion.tween_property(self, "scale:x", 0.02, 0.13) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_paper_motion.tween_callback(_reveal_front_face)
	_paper_motion.tween_property(self, "scale:x", 1.0, 0.17) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_paper_motion.tween_callback(func() -> void: _entering = false)


func _show_face(front_visible: bool) -> void:
	_front.visible = front_visible
	_paper.visible = front_visible
	_back.visible = not front_visible


func _reveal_front_face() -> void:
	_show_face(true)
	_play_sheen()
	_play_burst()


func _play_sheen() -> void:
	if _sheen == null or UIAnimation.reduced_motion():
		return
	_sheen.visible = true
	_sheen.color = Color(1.0, 0.95, 0.72, 0.42)
	var sheen_tween := create_tween()
	sheen_tween.tween_property(_sheen, "color:a", 0.0, 0.34) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	sheen_tween.tween_callback(func() -> void: _sheen.visible = false)


func set_sibling_dimmed(dimmed: bool) -> void:
	if _entering or _choose.disabled or _dimmed == dimmed:
		return
	_dimmed = dimmed
	if UIAnimation.reduced_motion():
		modulate = Color(0.82, 0.80, 0.78, 1.0) if dimmed else Color.WHITE
		return
	var t := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "modulate",
		Color(0.78, 0.76, 0.74, 1.0) if dimmed else Color.WHITE, 0.14)
	if not _hovered:
		t.tween_property(self, "scale", Vector2.ONE * (0.97 if dimmed else 1.0), 0.14)


func _on_hover(hovered: bool) -> void:
	if _hovered == hovered:
		return
	_hovered = hovered
	if _entering or _choose.disabled:
		return
	hover_changed.emit(hovered)
	_set_border_highlight(hovered)
	if UIAnimation.reduced_motion():
		return
	if _paper_motion != null and _paper_motion.is_valid():
		_paper_motion.kill()
	_sync_pivots()
	_paper_motion = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_paper_motion.tween_property(self, "scale",
		Vector2.ONE * (1.045 if hovered else (0.97 if _dimmed else 1.0)), 0.14)
	_paper_motion.tween_property(self, "rotation",
		deg_to_rad(-1.4) if hovered else 0.0, 0.14)
	_paper_motion.tween_property(self, "modulate",
		Color.WHITE if hovered or not _dimmed else Color(0.78, 0.76, 0.74, 1.0), 0.14)


func _set_border_highlight(highlighted: bool) -> void:
	if _paper != null:
		_paper.modulate = Color(1.08, 1.03, 0.9, 1.0) if highlighted else Color.WHITE


func mark_selected(selected_choice: bool) -> void:
	if _paper_motion != null and _paper_motion.is_valid():
		_paper_motion.kill()
	_entering = false
	_hovered = false
	_sync_pivots()
	rotation = 0.0
	_set_border_highlight(selected_choice)
	if selected_choice:
		_stamp.visible = true
		_stamp.rotation = deg_to_rad(-10.0)
		_play_sheen()
		_play_burst()
		if not UIAnimation.reduced_motion():
			_stamp.scale = Vector2(1.9, 1.9)
			_stamp.modulate.a = 0.0
			_paper_motion = create_tween().set_parallel(true)
			_paper_motion.tween_property(self, "scale", Vector2(1.06, 1.06), 0.18) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_paper_motion.tween_property(self, "modulate", Color.WHITE, 0.12)
			_paper_motion.tween_property(_stamp, "scale", Vector2.ONE, 0.20) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_paper_motion.tween_property(_stamp, "modulate:a", 1.0, 0.12)
		else:
			scale = Vector2.ONE
			modulate = Color.WHITE
			_stamp.scale = Vector2.ONE
			_stamp.modulate.a = 1.0
	else:
		_stamp.visible = false
		if UIAnimation.reduced_motion():
			modulate = Color(0.7, 0.7, 0.7, 0.35)
			scale = Vector2(0.95, 0.95)
		else:
			_paper_motion = create_tween().set_parallel(true)
			_paper_motion.tween_property(self, "modulate:a", 0.28, 0.22)
			_paper_motion.tween_property(self, "scale", Vector2(0.93, 0.93), 0.22) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func set_option(option: Dictionary) -> void:
	_option_empty = option.is_empty()
	visible = not _option_empty
	_stamp.visible = false
	_sheen.visible = false
	_burst.visible = false
	_show_face(true)
	var icon_key := StringName(option.get("icon_key", "system.unknown"))
	_icon.set_semantic(icon_key, UITokens.ARCHIVE_BRASS)
	_title.text = String(option.get("title", ""))
	var arch_text := String(option.get("archetype", ""))
	if arch_text.is_empty():
		arch_text = String(option.get("category", "时代方案"))
	_archetype.text = arch_text
	_apply_archetype_color(arch_text)
	var mech_text := String(option.get("mechanism_tag", ""))
	_mechanism_badge.visible = not mech_text.is_empty()
	_mechanism_tag.text = mech_text
	var flavor_text := String(option.get("flavor", ""))
	_flavor.text = flavor_text
	_flavor.visible = not flavor_text.is_empty()
	var pos_lines: PackedStringArray = PackedStringArray(option.get("positive_lines", PackedStringArray()))
	var neg_lines: PackedStringArray = PackedStringArray(option.get("negative_lines", PackedStringArray()))
	_rebuild_effect_rows(_positive_box, pos_lines, "▲ ", POSITIVE_COLOR)
	_rebuild_effect_rows(_negative_box, neg_lines, "▼ ", NEGATIVE_COLOR)
	var desc := String(option.get("description", ""))
	_description.text = desc
	_description.visible = pos_lines.is_empty() and neg_lines.is_empty() and not desc.is_empty()
	_choose.disabled = _option_empty
	focus_mode = Control.FOCUS_NONE if _option_empty else Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_ARROW if _option_empty \
		else Control.CURSOR_POINTING_HAND
	var reasons: PackedStringArray = PackedStringArray(option.get("reasons", PackedStringArray()))
	tooltip_text = "%s\n作用对象：%s" % [
		String(option.get("category", arch_text)),
		String(option.get("target_summary", "玩家国家"))]
	if not reasons.is_empty():
		tooltip_text += "\n适配：" + "；".join(reasons)
	var synergy := String(option.get("synergy_hint", ""))
	if not synergy.is_empty():
		tooltip_text += "\n" + synergy
	_choose.tooltip_text = ""


func _play_burst() -> void:
	if _burst == null or UIAnimation.reduced_motion():
		return
	_sync_pivots()
	_burst.visible = true
	_burst.scale = Vector2(0.42, 0.42)
	_burst.modulate = Color(1, 1, 1, 0.0)
	_burst.rotation = deg_to_rad(-12.0)
	var burst := create_tween().set_parallel(true)
	burst.tween_property(_burst, "modulate:a", 1.0, 0.08)
	burst.tween_property(_burst, "scale", Vector2(1.08, 1.08), 0.28) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	burst.tween_property(_burst, "rotation", deg_to_rad(8.0), 0.32)
	burst.chain().tween_property(_burst, "modulate:a", 0.0, 0.18)
	burst.tween_callback(func() -> void:
		if is_instance_valid(_burst):
			_burst.visible = false)


func _apply_archetype_color(archetype_name: String) -> void:
	var color: Color = ARCHETYPE_COLORS.get(archetype_name, Color(0.42, 0.28, 0.14, 1.0))
	var pill := _archetype_badge.get_theme_stylebox("panel")
	if pill is StyleBoxTexture:
		var tint := Color(0.97, 0.91, 0.78, 1.0).lerp(color, 0.34)
		tint.a = 1.0
		(pill as StyleBoxTexture).modulate_color = tint
	elif pill is StyleBoxFlat:
		(pill as StyleBoxFlat).bg_color = color
	_archetype.add_theme_color_override("font_color", color.darkened(0.42))


func _rebuild_effect_rows(container: VBoxContainer, lines: PackedStringArray,
		prefix: String, font_color: Color) -> void:
	for child in container.get_children():
		child.queue_free()
	container.visible = not lines.is_empty()
	for line in lines:
		var lbl := UIControlParts.label()
		lbl.text = prefix + line
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_color_override("font_color", font_color)
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container.add_child(lbl)


func choose_button() -> Button:
	return _choose


func set_pending(pending: bool) -> void:
	_choose.disabled = pending or _option_empty


func option_empty() -> bool:
	return _option_empty
