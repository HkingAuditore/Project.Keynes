extends Button
class_name ColonizationFamilyRow

@onready var _crest = get_node("Margin/Line/Crest")
var _crest_id := 0
var _charter := ""
var _people_text := ""
var _icon: IconBadge
var _name: Label
var _badges: BadgeRow
var _effect: Label
var _population: Label
var _population_icon: IconBadge
var _family_name := ""
var _hovered := false
var _prestige_level := -1
var _tag_text := ""
var _tag_color := UITokens.DOSSIER_BRASS
var _bar_ratio := 0.0
var _bar_color := UITokens.DOSSIER_VERDIGRIS
var _empty_style := StyleBoxEmpty.new()
var _preview_loaded := false
var _base_summary := ""


func _ready() -> void:
	if _name != null:
		return
	_crest.custom_minimum_size = Vector2(26, 26)
	_icon = get_node("Margin/Line/Icon") as IconBadge
	_name = get_node("Margin/Line/Info/Name") as Label
	_badges = get_node("Margin/Line/Info/Badges") as BadgeRow
	_effect = get_node("Margin/Line/Info/Effect") as Label
	_population = get_node("Margin/Line/Population") as Label
	_population_icon = get_node_or_null("Margin/Line/PopulationIcon") as IconBadge
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state_name in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		add_theme_stylebox_override(state_name, _empty_style)
	_population.add_theme_font_override("font", UITokens.font_with_weight(650))
	_population.add_theme_font_size_override("font_size", 15)
	_population.add_theme_color_override("font_color", UITokens.ARCHIVE_INK)
	if _population_icon != null:
		_population_icon.set_semantic(&"family.metric.population", UITokens.DOSSIER_OXBLOOD)
	_name.add_theme_font_size_override("font_size", 15)
	mouse_entered.connect(func() -> void:
		_hovered = true
		_sync_visual_state()
		queue_redraw())
	mouse_exited.connect(func() -> void:
		_hovered = false
		_sync_visual_state()
		queue_redraw())
	focus_entered.connect(func() -> void:
		_sync_visual_state()
		queue_redraw())
	focus_exited.connect(func() -> void:
		_sync_visual_state()
		queue_redraw())
	toggled.connect(func(_pressed: bool) -> void:
		_sync_visual_state()
		queue_redraw())


func set_row(data: Dictionary) -> void:
	if _name == null:
		_ready()
	_prestige_level = int(data.get("prestige_level", -1))
	var accent: Color = data.get("accent",
		UITokens.DOSSIER_OXBLOOD if _prestige_level >= 3 else (
			UITokens.DOSSIER_BRASS if _prestige_level >= 1 else UITokens.ACCENT))
	var default_icon := &"family.workspace.crest" if _prestige_level >= 1 else &"family.house"
	var icon_key := StringName(data.get("icon", default_icon))
	_icon.visible = true
	_icon.set_semantic(icon_key, accent)
	_family_name = String(data.get("name", "家族"))
	_name.text = _family_name
	var badges: Array = data.get("badges", [])
	_badges.visible = not badges.is_empty()
	_badges.mouse_filter = Control.MOUSE_FILTER_PASS
	_badges.set_badges(badges)
	var effect := String(data.get("effect", "")).strip_edges()
	_effect.text = _metric_copy(effect)
	_effect.visible = not effect.is_empty()
	_base_summary = effect
	_effect.visible = true
	var pop_text := String(data.get("population_text", ""))
	if pop_text.is_empty():
		pop_text = UITokens.format_compact_number_cn(
			float(data.get("population", 0)), 0)
	_people_text = pop_text
	_population.text = pop_text
	_population.tooltip_text = ""
	if _population_icon != null:
		_population_icon.visible = not pop_text.is_empty()
	tooltip_text = String(data.get("tooltip", ""))
	_tag_text = String(data.get("tag_text", ""))
	_tag_color = data.get("tag_color", accent) as Color
	_bar_ratio = clampf(float(data.get("bar_ratio", 0.0)), 0.0, 1.0)
	_bar_color = data.get("bar_color", UITokens.DOSSIER_VERDIGRIS) as Color
	_sync_visual_state()
	queue_redraw()


func display_name() -> String:
	return _family_name


func set_compact_summary(data: Dictionary) -> void:
	set_row(data)
	custom_minimum_size.y = 48.0
	focus_mode = Control.FOCUS_ALL
	_icon.visible = true
	_icon.custom_minimum_size = Vector2(22.0, 22.0)
	_badges.visible = false
	_name.add_theme_font_size_override("font_size", 14)
	_population.add_theme_font_size_override("font_size", 14)
	_population.add_theme_color_override("font_color", UITokens.ARCHIVE_INK)
	_population.custom_minimum_size.x = 36.0
	if _population_icon != null:
		_population_icon.custom_minimum_size = Vector2(16.0, 16.0)
		_population_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect.add_theme_font_size_override("font_size", 14)
	_effect.autowrap_mode = TextServer.AUTOWRAP_OFF
	_effect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_effect.max_lines_visible = 1
	var margin := get_node("Margin") as MarginContainer
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_right", 8)
	$Margin/Line.add_theme_constant_override("separation", 5)
	margin.add_theme_constant_override("margin_bottom", 3)
	# The compact directory reserves its second line for family identity, not a
	# floating prestige chip that can collide with long names.
	_tag_text = ""
	_preview_loaded = false
	_sync_visual_state()
	queue_redraw()


func set_selected_state(selected: bool) -> void:
	set_pressed_no_signal(selected)
	_sync_visual_state()
	queue_redraw()


func apply_preview_summary(_traits: Dictionary, _effects: Dictionary) -> void:
	if _name == null:
		_ready()
	_preview_loaded = true
	var lines := preload("res://scripts/family/family_build_copy.gd").build_lines(_effects.get("build", {}))
	var names: PackedStringArray = _effects.get("effect_display_names", [])
	if not names.is_empty(): lines.insert(0, " · ".join(names))
	lines.append_array(_effects.get("effect_current_descriptions", []))
	lines.append_array(_traits.get("descriptions", []))
	tooltip_text = "\n".join(lines)
	_sync_visual_state()
	queue_redraw()


func has_preview_summary() -> bool:
	return _preview_loaded


func show_source_branch(branch: Dictionary) -> void:
	var stable := int(branch.get("stable_id", 0))
	var tier := int(branch.get("prestige", 0))
	if stable != 0 and (_crest_id != stable or _crest.prestige != tier):
		_crest.configure({"stable_id":stable, "prestige_level":tier})
	_crest_id = stable
	_crest.visible = stable != 0
	_icon.visible = stable == 0
	_charter = ""
	tooltip_text = ""
	var compact: bool = stable != 0 and not branch.names.is_empty()
	var quote: Dictionary = get_meta("quote", {})
	_population.text = "可派 " + UITokens.format_compact_number_cn(float(quote.get("maximum_population", 0)), 0) if compact else _people_text
	_population_icon.visible = not compact and not _people_text.is_empty()
	if compact:
		_charter = String(branch.names[0])
		if branch.names.size() > 1: _charter += " +%d" % (branch.names.size() - 1)
		if tier == 0 and branch.names.size() == 1:
			var captions: PackedStringArray = branch.get("base_captions", [])
			_charter += "·" + (captions[0] if not captions.is_empty() and not captions[0].is_empty() else "未晋升")
		var lines := preload("res://scripts/family/family_build_copy.gd").branch_lines(
			PackedStringArray(branch.names), branch.get("descriptions", PackedStringArray()),
			branch.get("preview", PackedStringArray()), tier)
		tooltip_text = "\n".join([branch.name + " · " + _base_summary, "\n".join(lines), " · ".join(branch.trait_names)])
	_effect.text = _metric_copy(_default_compact_effect())


func _is_city_header() -> bool:
	return bool(get_meta("source_header", false))


func _sync_visual_state() -> void:
	if _name == null or _effect == null or _population == null:
		return
	var active := button_pressed and toggle_mode and not disabled
	var is_header := _is_city_header()
	var margin := get_node_or_null("Margin") as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_left", 8 if is_header else 14)
	_effect.visible = true
	if disabled:
		var muted := Color(UITokens.ARCHIVE_INK_MUTED, 0.72)
		_name.add_theme_color_override("font_color", muted)
		_effect.add_theme_color_override("font_color", Color(UITokens.ARCHIVE_INK_MUTED, 0.62))
		_population.add_theme_color_override("font_color", muted)
		if _population_icon != null:
			_population_icon.modulate = Color(1.0, 1.0, 1.0, 0.45)
	elif is_header:
		_name.add_theme_color_override("font_color",
			UITokens.DOSSIER_OXBLOOD if active else UITokens.ARCHIVE_INK)
		_effect.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
		_population.add_theme_color_override("font_color",
			UITokens.DOSSIER_OXBLOOD if active else UITokens.ARCHIVE_INK)
		if _population_icon != null:
			_population_icon.modulate = Color(1.0, 1.0, 1.0, 0.88)
	else:
		_name.add_theme_color_override("font_color",
			UITokens.DOSSIER_OXBLOOD if active else UITokens.ARCHIVE_INK)
		_effect.add_theme_color_override("font_color",
			UITokens.ARCHIVE_INK if active else UITokens.ARCHIVE_INK_MUTED)
		_population.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		if _population_icon != null:
			_population_icon.modulate = Color(1.0, 1.0, 1.0, 0.94 if active else 0.82)
	_effect.text = _metric_copy(_default_compact_effect())


func _metric_copy(value: String) -> String:
	var parts := value.split("·", false)
	if parts.size() != 3:
		return value
	return " · ".join(parts)


func _draw() -> void:
	var is_header := _is_city_header()
	var left_inset := 1.0 if is_header else 7.0
	var rect := Rect2(Vector2(left_inset, 1.0), Vector2(maxf(2.0, size.x - left_inset - 1.0), maxf(2.0, size.y - 2.0)))
	var active := button_pressed and toggle_mode and not disabled
	var bg := Color(UITokens.DOSSIER_PAPER, 0.78)
	var border := Color(UITokens.DOSSIER_RULE, 0.42)
	var border_w := 1.0
	if disabled:
		bg = Color(UITokens.DOSSIER_PAPER_DEEP, 0.48)
		border = Color(UITokens.DOSSIER_RULE, 0.24)
	elif is_header:
		bg = Color(0.935, 0.895, 0.815, 0.94) if active else Color(0.955, 0.925, 0.855, 0.88)
		border = Color(UITokens.DOSSIER_BRASS, 0.72) if active else Color(UITokens.DOSSIER_RULE, 0.55)
		border_w = 1.2 if active else 1.0
	elif active:
		bg = Color(0.975, 0.92, 0.80, 0.98)
		border = UITokens.DOSSIER_OXBLOOD
		border_w = 1.4
	elif _hovered or has_focus():
		bg = Color(0.985, 0.945, 0.855, 0.96)
		border = UITokens.DOSSIER_BRASS
		border_w = 1.1
	draw_rect(rect, bg, true)
	draw_rect(rect, border, false, border_w)

	if is_header:
		if active:
			draw_rect(Rect2(Vector2(left_inset, 2.0), Vector2(3.5, maxf(2.0, size.y - 4.0))),
				UITokens.DOSSIER_BRASS, true)
	elif active:
		draw_rect(Rect2(Vector2(left_inset, 2.0), Vector2(4.0, maxf(2.0, size.y - 4.0))),
			UITokens.DOSSIER_OXBLOOD, true)
	elif _hovered or has_focus():
		draw_rect(Rect2(Vector2(left_inset, 4.0), Vector2(3.0, maxf(2.0, size.y - 8.0))),
			UITokens.DOSSIER_BRASS, true)
	elif _prestige_level >= 1:
		var p_col := UITokens.DOSSIER_OXBLOOD if _prestige_level >= 3 else UITokens.DOSSIER_BRASS
		draw_rect(Rect2(Vector2(left_inset, 6.0), Vector2(2.5, maxf(2.0, size.y - 12.0))),
			Color(p_col, 0.72), true)

	if _bar_ratio > 0.001:
		var bar_left := left_inset + 38.0
		var bar_w := maxf(16.0, size.x - bar_left - 10.0)
		var bar_y := size.y - 4.0
		draw_rect(Rect2(Vector2(bar_left, bar_y), Vector2(bar_w, 2.0)),
			UITokens.DOSSIER_TRACK, true)
		var fill_c := UITokens.DOSSIER_OXBLOOD if (active and not is_header) else _bar_color
		draw_rect(Rect2(Vector2(bar_left, bar_y), Vector2(bar_w * _bar_ratio, 2.0)),
			Color(fill_c, 0.85), true)

	if not _tag_text.is_empty() and _name != null and size.x >= 200.0 and not active:
		var font := UITokens.dossier_font("sans_strong")
		var name_w := font.get_string_size(_family_name, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14).x
		var tag_w := font.get_string_size(_tag_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10).x + 10.0
		var tag_x := 44.0 + name_w + 8.0
		var max_tag_right := size.x - 68.0
		if tag_x + tag_w <= max_tag_right:
			var pill_rect := Rect2(Vector2(tag_x, 6.0), Vector2(tag_w, 15.0))
			draw_rect(pill_rect, Color(_tag_color, 0.15), true)
			draw_rect(pill_rect, Color(_tag_color, 0.55), false, 1.0)
			draw_string(font, Vector2(tag_x + 5.0, 17.5), _tag_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, _tag_color.lerp(UITokens.DOSSIER_INK, 0.25))


func _default_compact_effect() -> String:
	return _base_summary if _charter.is_empty() else _charter
