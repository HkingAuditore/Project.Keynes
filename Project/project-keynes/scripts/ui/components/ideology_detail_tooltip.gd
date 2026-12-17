extends PanelContainer

## Read-only presentation of catalog effects and committed native support facts.
const Art = preload("res://scripts/ui/components/ideology_art.gd")
const Formatter = preload("res://scripts/ui/components/ideology_effect_formatter.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const BREAKDOWN_ROW = preload("res://scenes/ui/ideology_breakdown_row.tscn")
const Q16 := 65536.0
const WIDTH := 448.0
const MIN_WIDTH := 260.0
const RULE_GOLD := Color(0.68, 0.48, 0.14)
## 手写体标题字用带随包 fallback 的 display_handwritten（web 无系统字体兜底）。
const TITLE_FONT = preload("res://assets/fonts/muyao/display_handwritten.tres")

var _column: VBoxContainer
var _scroll: ScrollContainer
var _content_width := WIDTH
var _max_scroll_height := 0.0
var _interactive := false


func _ready() -> void:
	# Godot wraps custom tooltips in its own panel. Keep one paper surface.
	var popup := get_parent() as PopupPanel
	if popup != null:
		popup.transparent_bg = true
		popup.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	call_deferred("_fit_scroll_height")


func setup(data: Dictionary, max_width := 0.0) -> void:
	name = "IdeologyDetailTooltip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", Art.paper_style(22.0))
	Art.attach_panel_shadow(self, 0.24, 22)
	_content_width = clampf(max_width - 56.0, MIN_WIDTH, WIDTH) if max_width > 0.0 else WIDTH

	_column = UIControlParts.v_box_container()
	_column.add_theme_constant_override("separation", 6)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_column)

	_header(data)
	_summary(String(data.get("detail", "")))

	var current_effects := Formatter.sort_lines(
		PackedStringArray(data.get("effects", PackedStringArray())))
	var level_badge := _level_badge_text(data)
	_effects_section("当前效果", level_badge, current_effects, false)

	var raw_next := PackedStringArray(data.get("next_effects", PackedStringArray()))
	if not raw_next.is_empty():
		_next_effects_section(String(data.get("next_level_label", "")), current_effects, raw_next)

	var progress: Dictionary = data.get("progress", {})
	if not progress.is_empty():
		_section_rule()
		_progress(progress, Art.school_color(String(data.get("school_id", ""))))

	var supports: Array = data.get("supports", [])
	if not supports.is_empty():
		_section_rule()
		_caption("操作条件")
		for support in supports:
			_support(support)

	var breakdown: Array = data.get("breakdown", [])
	if not breakdown.is_empty():
		var is_material := (breakdown[0] as Dictionary).has("delta_q16")
		_section_rule()
		_caption("阶层损益" if is_material else "各阶层态度")
		for row in breakdown:
			_breakdown_row(row)

	# Cell-level support: the same stance re-weighted by each hit cell's class mix.
	var local: Array = data.get("local_support", [])
	if not local.is_empty():
		_section_rule()
		_caption("地块支持")
		var total := 0
		var lowest := 1 << 30
		for row in local:
			var value := int((row as Dictionary).get("support_q16", 0))
			total += value
			lowest = mini(lowest, value)
		var count := maxi(1, local.size())
		_copy("命中 %d 格：平均 %+.2f，最低 %+.2f" % [local.size(),
			float(total) / float(count) / Q16, float(lowest) / Q16],
			14, Art.INK_MUTED)

	var notes: PackedStringArray = data.get("notes", PackedStringArray())
	if not notes.is_empty():
		_section_rule()
		_caption("关联与限制")
		for note in notes:
			_note_row(String(note))

	var tree := Engine.get_main_loop() as SceneTree
	var viewport_height := tree.root.get_visible_rect().size.y if tree != null else 720.0
	_max_scroll_height = maxf(240.0, viewport_height - 108.0)
	_scroll = UIControlParts.scroll_container()
	_scroll.name = "DetailScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(
		_content_width + 12.0, minf(_max_scroll_height, _estimate_height(data, current_effects)))
	_column.reparent(_scroll)
	add_child(_scroll)
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column.minimum_size_changed.connect(_fit_scroll_height)


func scroll_by(pixels: int) -> void:
	if _scroll != null:
		_scroll.scroll_vertical += pixels


func enable_interactive(max_height := 0.0) -> void:
	_interactive = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _scroll != null:
		_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
		TouchUI.widen_scrollbars(_scroll)
		if max_height > 0.0:
			_max_scroll_height = maxf(160.0, max_height)
			_scroll.custom_minimum_size.y = minf(
				_scroll.custom_minimum_size.y, _max_scroll_height)
	call_deferred("_fit_scroll_height")


func detail_scroll() -> ScrollContainer:
	return _scroll


func _fit_scroll_height() -> void:
	if _scroll == null or _column == null or not is_inside_tree():
		return
	var measured := _column.get_combined_minimum_size().y
	if measured <= 1.0:
		return
	var cap := _max_scroll_height if _max_scroll_height > 0.0 else 600.0
	var target := clampf(ceilf(measured) + 4.0, 120.0, cap)
	if absf(target - _scroll.custom_minimum_size.y) >= 1.0:
		_scroll.custom_minimum_size.y = target


func _estimate_height(data: Dictionary, current_effects: PackedStringArray) -> float:
	var font := UITokens.dossier_font("sans")
	var height := 62.0
	var summary := String(data.get("detail", "")).strip_edges()
	if not summary.is_empty():
		height += font.get_multiline_string_size(
			summary, HORIZONTAL_ALIGNMENT_LEFT, _content_width, 14).y + 12.0
	height += _estimate_effects_height(font, current_effects)
	var raw_next := PackedStringArray(data.get("next_effects", PackedStringArray()))
	if not raw_next.is_empty():
		var diff := Formatter.diff_next_effects(current_effects, raw_next)
		if bool(diff.get("identical", false)):
			height += 40.0
		else:
			height += _estimate_effects_height(font,
				PackedStringArray(diff.get("changed", PackedStringArray())))
	if not (data.get("progress", {}) as Dictionary).is_empty():
		height += 48.0
	var supports: Array = data.get("supports", [])
	if not supports.is_empty():
		height += 36.0
		for support in supports:
			var avail := bool((support as Dictionary).get("available", false))
			height += 86.0 if avail else 26.0
	var breakdown: Array = data.get("breakdown", [])
	if not breakdown.is_empty():
		height += 42.0 + 26.0 * breakdown.size()
	if not (data.get("local_support", []) as Array).is_empty():
		height += 58.0
	var notes: PackedStringArray = data.get("notes", PackedStringArray())
	if not notes.is_empty():
		height += 36.0
		for note in notes:
			height += font.get_multiline_string_size(
				String(note), HORIZONTAL_ALIGNMENT_LEFT, _content_width, 14).y + 8.0
	return height


func _estimate_effects_height(font: Font, lines: PackedStringArray) -> float:
	if lines.is_empty():
		return 0.0
	var height := 36.0
	var text_w := maxf(160.0, _content_width - 20.0)
	for raw in lines:
		var entry := Formatter.parse_entry(String(raw), false)
		var headline := String(entry.get("headline", ""))
		var subtext := String(entry.get("subtext", ""))
		height += font.get_multiline_string_size(
			headline, HORIZONTAL_ALIGNMENT_LEFT, text_w, 15).y + 8.0
		if not subtext.is_empty():
			height += font.get_multiline_string_size(
				subtext, HORIZONTAL_ALIGNMENT_LEFT, text_w, 13).y + 6.0
	return height


func _header(data: Dictionary) -> void:
	var head := UIControlParts.h_box_container()
	head.add_theme_constant_override("separation", 12)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(head)

	var school_id := String(data.get("school_id", ""))
	var emblem := UIControlParts.texture_rect()
	emblem.texture = Art.emblem_for(school_id)
	emblem.custom_minimum_size = Vector2(42, 42)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(emblem)

	var identity := UIControlParts.v_box_container()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation", 2)
	identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(identity)

	var title := Art.label(String(data.get("name", "")), 24, Art.INK, HORIZONTAL_ALIGNMENT_LEFT)
	title.name = "DetailTitle"
	title.add_theme_font_override("font", TITLE_FONT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	identity.add_child(title)

	var meta_row := UIControlParts.h_box_container()
	meta_row.add_theme_constant_override("separation", 6)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	identity.add_child(meta_row)

	var school_label := Art.label(
		Art.school_name(school_id), 14, Art.school_color(school_id), HORIZONTAL_ALIGNMENT_LEFT)
	school_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	meta_row.add_child(school_label)

	var rarity := int(data.get("rarity", 1))
	var rarity_name := String(Art.RARITY_NAMES.get(rarity, ""))
	if not rarity_name.is_empty():
		meta_row.add_child(Art.label("·", 14, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		var rarity_label := Art.label(
			rarity_name, 14, Art.rarity_accent(rarity), HORIZONTAL_ALIGNMENT_LEFT)
		meta_row.add_child(rarity_label)

	var instances := int(data.get("effect_instances", 0))
	if instances > 0:
		meta_row.add_child(Art.label("·", 14, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		var hit_label := Art.label(
			"生效 %d 处" % instances, 13, Art.school_color("harmony"), HORIZONTAL_ALIGNMENT_LEFT)
		meta_row.add_child(hit_label)

	var status := String(data.get("status", ""))
	if not status.is_empty():
		head.add_child(_status_pill(status))


func _status_pill(status: String) -> PanelContainer:
	var pill := UIControlParts.panel_container()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tone := Art.INK_MUTED
	if status == "推行中":
		tone = Art.school_color("harmony")
	elif status == "民族精神":
		tone = Art.VERMILION
	elif status == "候选理念":
		tone = RULE_GOLD
	var style := StyleBoxFlat.new()
	style.bg_color = Color(tone.r, tone.g, tone.b, 0.10)
	style.border_color = Color(tone.r, tone.g, tone.b, 0.42)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	pill.add_theme_stylebox_override("panel", style)
	var label := Art.label(status, 13, tone, HORIZONTAL_ALIGNMENT_CENTER)
	label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	pill.add_child(label)
	return pill


func _summary(detail: String) -> void:
	var cleaned := detail.strip_edges()
	if cleaned.is_empty() or cleaned.contains("."):
		return
	var margin := UIControlParts.margin_container()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 2)
	var copy := Art.label(cleaned, 14, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	margin.add_child(copy)
	_column.add_child(margin)


func _level_badge_text(data: Dictionary) -> String:
	var label := String(data.get("level_label", "")).strip_edges()
	var num := int(data.get("level_number", 0))
	if not label.is_empty() and num > 0:
		return "%s · 第 %d 境" % [label, num]
	return label


func _effects_section(title: String, right_hint: String, lines: PackedStringArray,
		future: bool, new_flags: Array[bool] = []) -> void:
	if lines.is_empty():
		return
	_section_rule()
	_caption(title, right_hint)
	var rows := UIControlParts.v_box_container()
	rows.name = "NextEffects" if future else "CurrentEffects"
	rows.add_theme_constant_override("separation", 9)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(rows)
	var attitude_lines := PackedStringArray()
	var shock_indices := PackedInt32Array()
	for index in lines.size():
		var line := String(lines[index])
		var kind := Formatter.classify(line)
		if kind == "attitude":
			attitude_lines.append(line)
			continue
		if kind == "shock":
			shock_indices.append(index)
			continue
		var is_new := index < new_flags.size() and bool(new_flags[index])
		rows.add_child(_effect_item(line, future, is_new))
	if not attitude_lines.is_empty():
		rows.add_child(_attitude_group_item(attitude_lines, future))
	for index in shock_indices:
		var is_new := index < new_flags.size() and bool(new_flags[index])
		rows.add_child(_effect_item(String(lines[index]), future, is_new))


func _next_effects_section(next_label: String, current_effects: PackedStringArray,
		raw_next: PackedStringArray) -> void:
	var heading := "下一境 · %s" % next_label if not next_label.is_empty() else "下一境"
	var diff := Formatter.diff_next_effects(current_effects, raw_next)
	if bool(diff.get("identical", false)):
		_section_rule()
		_caption(heading)
		_copy("效果数值不变（继续积累以晋升民族精神）", 13, Art.INK_MUTED)
		return
	var changed: PackedStringArray = diff.get("changed", PackedStringArray())
	var is_new: Array[bool] = diff.get("is_new", [])
	var unchanged_count := int(diff.get("unchanged_count", 0))
	var right_hint := "其余 %d 项不变" % unchanged_count if unchanged_count > 0 else ""
	_effects_section(heading, right_hint, changed, true, is_new)


func _effect_item(raw_line: String, future: bool, is_new: bool) -> HBoxContainer:
	var entry := Formatter.parse_entry(raw_line, future)
	var kind := String(entry.get("kind", "benefit"))
	var row := UIControlParts.h_box_container()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var mark := UIControlParts.color_rect()
	mark.custom_minimum_size = Vector2(3, 18)
	mark.size_flags_vertical = Control.SIZE_FILL
	mark.color = _accent_for_kind(kind, future)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark)

	var body := UIControlParts.v_box_container()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(body)

	var prefix := ""
	if is_new:
		prefix = "[color=%s][b]新增[/b][/color] · " % Formatter.COLOR_RULE
	elif kind == "rule":
		prefix = "[color=%s][b]规则[/b][/color] · " % Formatter.COLOR_RULE
	elif kind == "milestone":
		prefix = "[color=%s][b]首次奖励[/b][/color] · " % Formatter.COLOR_RULE
	elif kind == "cost":
		prefix = "[color=%s][b]代价[/b][/color] · " % Formatter.COLOR_COST
	elif kind == "shock":
		prefix = "[color=%s][b]首次冲击[/b][/color] · " % Formatter.COLOR_SHOCK

	var font_sz := 14 if kind == "shock" else 15
	var headline := _make_rich_copy(
		prefix + String(entry.get("headline_bbcode", "")),
		font_sz, Art.INK_MUTED if future else Art.INK)
	body.add_child(headline)

	var subtext := String(entry.get("subtext", "")).strip_edges()
	if not subtext.is_empty():
		var sub := Art.label(subtext, 13, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(sub)
	return row


func _attitude_group_item(attitude_lines: PackedStringArray, future: bool) -> HBoxContainer:
	var row := UIControlParts.h_box_container()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := UIControlParts.color_rect()
	mark.custom_minimum_size = Vector2(3, 18)
	mark.size_flags_vertical = Control.SIZE_FILL
	mark.color = Color(Art.INK_MUTED, 0.35 if future else 0.55)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark)
	var body := UIControlParts.v_box_container()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(body)
	var bb := "[color=%s]常驻阶层满意度[/color] · %s" % [
		Formatter.COLOR_MUTED,
		Formatter.compact_attitude_bbcode(attitude_lines, future),
	]
	body.add_child(_make_rich_copy(bb, 14, Art.INK_MUTED if future else Art.INK))
	return row


func _accent_for_kind(kind: String, future: bool) -> Color:
	var base := Art.school_color("harmony")
	if kind == "cost":
		base = Art.VERMILION
	elif kind == "shock":
		base = Color(0.64, 0.28, 0.11)
	elif kind == "rule" or kind == "milestone":
		base = RULE_GOLD
	elif kind == "attitude":
		base = Art.INK_MUTED
	return Color(base.r, base.g, base.b, 0.45) if future else base


func _make_rich_copy(bbcode: String, font_size: int, color: Color) -> RichTextLabel:
	var copy := UIControlParts.rich_text_label()
	copy.bbcode_enabled = true
	copy.fit_content = true
	copy.scroll_active = false
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.add_theme_font_override("normal_font", UITokens.dossier_font("sans"))
	copy.add_theme_font_override("bold_font", UITokens.dossier_font("sans_strong"))
	copy.add_theme_font_size_override("normal_font_size", font_size)
	copy.add_theme_font_size_override("bold_font_size", font_size)
	copy.add_theme_color_override("default_color", color)
	copy.text = bbcode
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return copy


func _progress(data: Dictionary, accent: Color) -> void:
	var line := UIControlParts.h_box_container()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := Art.label("境界 · %s" % String(data.get("level_label", "")),
		14, Art.INK, HORIZONTAL_ALIGNMENT_LEFT)
	title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	line.add_child(title)
	var amount := Art.label("已至最高境界" if bool(data.get("maxed", false)) else "理解度 %s / %s" % [
		Art.q16(int(data.get("understanding_q16", 0))),
		Art.q16(int(data.get("threshold_q16", 0)))], 13, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(amount)
	_column.add_child(line)
	var bar := UIControlParts.progress_bar()
	bar.name = "UnderstandingProgress"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = float(data.get("progress", 0))
	bar.custom_minimum_size.y = 6
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.38, 0.29, 0.18, 0.14)
	background.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	_column.add_child(bar)


func _breakdown_row(data: Dictionary) -> void:
	var row := BREAKDOWN_ROW.instantiate() as HBoxContainer
	row.add_theme_constant_override("separation", 8)
	var label := row.get_node("ClassLabel") as Label
	label.text = String(data.get("label", ""))
	label.add_theme_font_size_override("font_size", maxi(UITokens.FONT_SMALL, 14))
	label.add_theme_font_override("font", UITokens.dossier_font("sans"))
	label.add_theme_color_override("font_color", Art.INK)
	var copy := row.get_node("Figures") as Label
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var stance := int(data.get("stance_q16", 0))
	var tone: Color
	if data.has("delta_q16"):
		var delta := int(data.get("delta_q16", 0))
		tone = Art.school_color("harmony") if delta > 0 \
			else (Art.VERMILION if delta < 0 else Art.INK_MUTED)
		copy.text = "收入 %+.1f%% · 立场 %+.2f · 影响力 %d" % [
			float(delta) / Q16 * 100.0, float(stance) / Q16,
			int(data.get("influence", 0))]
	else:
		var inf := int(data.get("influence", 0))
		var share_pct := int(data.get("share_pct", 0))
		var contrib := int(data.get("contribution_q16", 0))
		var attitude := "赞成" if stance > 0 else ("反对" if stance < 0 else "中立")
		tone = Art.school_color("harmony") if stance > 0 \
			else (Art.VERMILION if stance < 0 else Art.INK_MUTED)
		if inf <= 0:
			tone = Art.INK_MUTED
			copy.text = "%s · 立场 %+.2f · 占比 0%%" % [
				attitude, float(stance) / Q16]
		else:
			copy.text = "%s · 立场 %+.2f · 占比 %d%% · 贡献 %+.2f" % [
				attitude, float(stance) / Q16, share_pct, float(contrib) / Q16]
	copy.add_theme_font_size_override("font_size", maxi(UITokens.FONT_SMALL, 13))
	copy.add_theme_font_override("font", UITokens.dossier_font("sans"))
	copy.add_theme_color_override("font_color", tone)
	_column.add_child(row)


func _support(data: Dictionary) -> void:
	var available := bool(data.get("available", false))
	var passed := bool(data.get("allowed", false))
	var accent := Art.school_color("harmony") if passed else Art.VERMILION
	var row := UIControlParts.h_box_container()
	row.name = "SupportRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var action := Art.label(String(data.get("action", "")), 14, Art.INK,
		HORIZONTAL_ALIGNMENT_LEFT)
	action.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	action.custom_minimum_size.x = 48
	row.add_child(action)
	var result := Art.label("支持达标" if passed else "支持不足", 14, accent,
		HORIZONTAL_ALIGNMENT_RIGHT)
	result.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not available:
		result.text = "支持度待定"
		result.add_theme_color_override("font_color", Art.INK_MUTED)
	row.add_child(result)
	_column.add_child(row)
	if not available:
		return
	var metrics := UIControlParts.h_box_container()
	metrics.add_theme_constant_override("separation", 12)
	metrics.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var score := int(data.get("support_q16", 0))
	var threshold := int(data.get("threshold_q16", 0))
	metrics.add_child(Art.label("当前评分 %+.2f" % (score / Q16), 13, accent,
		HORIZONTAL_ALIGNMENT_LEFT))
	var floor_label := Art.label("门槛 ≥ %+.2f" % (threshold / Q16),
		13, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	floor_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	metrics.add_child(floor_label)
	_column.add_child(metrics)
	var gauge := SupportGauge.new()
	gauge.name = "SupportGauge"
	gauge.custom_minimum_size.y = 14
	gauge.score = float(score) / Q16
	gauge.threshold = float(threshold) / Q16
	gauge.accent = accent
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(gauge)
	var scale_row := UIControlParts.h_box_container()
	scale_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scale_row.add_child(Art.label("-1.0", 12, Color(Art.INK_MUTED, 0.72), HORIZONTAL_ALIGNMENT_LEFT))
	var zero_lbl := Art.label("0", 12, Color(Art.INK_MUTED, 0.72), HORIZONTAL_ALIGNMENT_CENTER)
	zero_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scale_row.add_child(zero_lbl)
	scale_row.add_child(Art.label("+1.0", 12, Color(Art.INK_MUTED, 0.72), HORIZONTAL_ALIGNMENT_RIGHT))
	_column.add_child(scale_row)
	var reason := String(data.get("reason", ""))
	if not reason.is_empty():
		_copy(reason, 13, Art.VERMILION)


func _note_row(note: String) -> void:
	_column.add_child(_make_rich_copy(Formatter.format_note_bbcode(note), 14, Art.INK_MUTED))


func _caption(text: String, right_hint := "") -> void:
	var row := UIControlParts.h_box_container()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Art.label(text, 15, Art.INK, HORIZONTAL_ALIGNMENT_LEFT)
	label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	row.add_child(label)
	if not right_hint.is_empty():
		var hint := Art.label(right_hint, 13, Art.INK_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hint)
	_column.add_child(row)


func _copy(text: String, font_size: int, color: Color) -> void:
	var label := Art.label(text, font_size, color, HORIZONTAL_ALIGNMENT_LEFT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(label)


func _section_rule() -> void:
	var wrap := UIControlParts.margin_container()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_theme_constant_override("margin_top", 5)
	wrap.add_theme_constant_override("margin_bottom", 2)
	var line := UIControlParts.h_separator()
	var style := StyleBoxLine.new()
	style.color = Color(0.38, 0.26, 0.14, 0.20)
	style.thickness = 1
	line.add_theme_stylebox_override("separator", style)
	wrap.add_child(line)
	_column.add_child(wrap)


class SupportGauge:
	extends Control
	var score := 0.0
	var threshold := 0.0
	var accent := Color(0.2, 0.4, 0.3)

	func _draw() -> void:
		var y := size.y * 0.5
		var left := 4.0
		var width := maxf(1.0, size.x - 8.0)
		var zero_x := left + width * 0.5
		draw_line(Vector2(left, y), Vector2(left + width, y),
			Color(0.38, 0.29, 0.18, 0.18), 4, true)
		draw_line(Vector2(zero_x, 2), Vector2(zero_x, size.y - 2),
			Color(0.38, 0.29, 0.18, 0.45), 1, true)
		var score_x := left + width * (clampf(score, -1.0, 1.0) + 1.0) * 0.5
		var threshold_x := left + width * (clampf(threshold, -1.0, 1.0) + 1.0) * 0.5
		draw_line(Vector2(zero_x, y), Vector2(score_x, y), accent, 4, true)
		draw_line(Vector2(threshold_x, 1), Vector2(threshold_x, size.y - 1), Art.INK, 1.5, true)
		draw_circle(Vector2(score_x, y), 4, accent)
