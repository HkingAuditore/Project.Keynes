extends MilitaryFramePanel

## The executive owns eligibility and forecasts. Selecting a tier only opens a
## comparison. A changed publication must not confirm a stale cost or country.
const TIERS := ["常备", "局部动员", "全国动员", "极限动员"]
var submit: Callable
var _vm
var _country := 0
var _current := -1
var _choice := -1
var _pending := -1
var _due := -1
var _rows: Array = []
var _choices: GridContainer = null
var _options: Array[Button] = []
var _title := Label.new()
var _meta := Label.new()
var _detail := Label.new()
var _feedback := Label.new()
var _confirm := Button.new()
var _cancel := Button.new()


func _ready() -> void:
	visible = false
	content_margin = Vector4(16, 12, 16, 12)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	var title_strip := HFlowContainer.new()
	title_strip.add_theme_constant_override("h_separation", 10)
	body.add_child(title_strip)
	title_strip.add_child(MilitaryPaperStyle.sticker("military.plan.target", 34))
	MilitaryPaperStyle.title(_title, 22)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_strip.add_child(_title)
	_meta.theme_type_variation = &"PKDossierCaption"
	_meta.size_flags_horizontal = SIZE_EXPAND_FILL
	_meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_strip.add_child(_meta)
	var choices := GridContainer.new()
	_choices = choices
	choices.columns = 2
	choices.add_theme_constant_override("h_separation", 10)
	choices.add_theme_constant_override("v_separation", 8)
	choices.resized.connect(_update_choice_columns)
	body.add_child(choices)
	for tier in TIERS.size():
		var button := Button.new()
		button.pressed.connect(_select.bind(tier))
		button.tooltip_text = "点击预览该档位的征召规模、军费与潜在风险。"
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(120, 56)
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.flat = true
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			var paper := StyleBoxEmpty.new()
			paper.content_margin_left = 14
			paper.content_margin_right = 10
			paper.content_margin_top = 4
			paper.content_margin_bottom = 18
			button.add_theme_stylebox_override(state, paper)
		button.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
		button.add_theme_color_override("font_disabled_color", UITokens.DOSSIER_OXBLOOD)
		button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_VERDIGRIS)
		button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)
		button.draw.connect(_draw_target.bind(button, tier))
		choices.add_child(button)
		_options.append(button)
	for label in [_detail, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.theme_type_variation = &"PKDossierCaption"
		body.add_child(label)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 10)
	body.add_child(actions)
	actions.add_child(_confirm)
	actions.add_child(_cancel)
	_confirm.theme_type_variation = &"PKSealPrimaryButton"
	_confirm.pressed.connect(_send)
	_cancel.text = "取消"
	MilitaryPaperStyle.ink_link(_cancel)
	_cancel.pressed.connect(_select.bind(-1))
	_update_choice_columns()


func _available_choice_width() -> float:
	var bound := ViewportProfile.safe_size_for(self).x - 48.0
	var cur: Node = get_parent()
	while cur != null:
		if cur is ScrollContainer and (cur as Control).size.x > 1.0:
			bound = minf(bound, (cur as Control).size.x - 40.0)
			break
		cur = cur.get_parent()
	if _choices != null and _choices.size.x > 1.0:
		return minf(_choices.size.x, bound) if bound > 1.0 else _choices.size.x
	return maxf(bound, 240.0)


func _update_choice_columns() -> void:
	if _choices == null:
		return
	var avail := _available_choice_width()
	var portrait := ViewportProfile.is_portrait(self)
	_choices.columns = 4 if (not portrait and avail >= 720.0) else (2 if avail >= 320.0 else 1)


func refresh(vm) -> void:
	_vm = vm
	var snap: Dictionary = vm.snapshot()
	var rows: Array = snap.get("mobilization_preview", [])
	var country := int(snap.get("country", 0))
	var current := int(snap.get("mobilization", -1))
	visible = rows.size() == TIERS.size() and current >= 0 and current < TIERS.size() and country != 0
	if _country != country or not visible:
		_pending = -1
		_choice = -1
		_feedback.text = ""
	_country = country
	if not visible:
		return
	if _choice >= 0 and (_current != current or rows[_choice] != _rows[_choice]):
		_choice = -1
		_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS)
		_feedback.text = "动员估算已更新，请重新确认档位。"
	_current = current
	_rows = rows
	if _pending >= 0 and int(snap.get("published_day", -1)) >= _due:
		_feedback.text = "" if current == _pending else "动员政策未生效"
		if not _feedback.text.is_empty():
			_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		_pending = -1
	_title.text = "复员中" if snap.get("demobilizing", false) else "国家动员"
	var meta_parts := PackedStringArray([
		"实员 %s 人" % UITokens.format_compact_number_cn(float(snap.soldiers_total), 1)])
	if snap.get("local_muster_limit", 0) > 0:
		meta_parts.append("本地民兵上限 %s" % UITokens.format_compact_number_cn(float(snap.local_muster_limit), 1))
	if snap.effective_target != rows[current].target:
		meta_parts.append("有效目标 %s" % UITokens.format_compact_number_cn(float(snap.effective_target), 1))
	if snap.get("enlisting_heads", 0):
		meta_parts.append("待入伍 %s" % UITokens.format_compact_number_cn(float(snap.enlisting_heads), 0))
	if snap.get("outgoing_heads", 0):
		meta_parts.append("待退役 %s" % UITokens.format_compact_number_cn(float(snap.outgoing_heads), 0))
	_meta.text = "　·　".join(meta_parts)
	_update_choice_columns()
	_draw_choice()


func _select(tier: int) -> void:
	if _pending >= 0 or not visible or tier == _current:
		return
	_choice = tier
	_feedback.text = ""
	_draw_choice()


func _draw_target(button: Button, tier: int) -> void:
	if tier >= _rows.size():
		return
	var maximum := 1
	for row in _rows:
		maximum = maxi(maximum, int(row.target))
	var rect := Rect2(Vector2.ZERO, button.size)
	var is_cur := tier == _current
	var is_pick := tier == _choice
	var is_hov := button.is_hovered() and not button.disabled
	var accent := UITokens.DOSSIER_OXBLOOD if is_cur else (
		UITokens.DOSSIER_VERDIGRIS if (is_pick or is_hov) else UITokens.DOSSIER_SLATE)
	var bg := Color(UITokens.DOSSIER_OXBLOOD, 0.10) if is_cur else (
		Color(UITokens.DOSSIER_VERDIGRIS, 0.10) if is_pick else (
			Color(UITokens.DOSSIER_PAPER_DEEP, 0.56 if is_hov else 0.34)))
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = accent if (is_cur or is_pick) else Color(UITokens.DOSSIER_RULE, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	button.draw_style_box(style, rect)
	button.draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)), accent)
	var bar_x := 14.0
	var bar_w := maxf(24.0, rect.size.x - 24.0)
	var bar_rect := Rect2(Vector2(bar_x, rect.size.y - 13.0), Vector2(bar_w, 6.0))
	MilitaryPaperStyle.paper_bar(button, bar_rect, UITokens.DOSSIER_TRACK, tier, 3.0)
	var ratio := clampf(float(_rows[tier].target) / float(maximum), 0.0, 1.0)
	if ratio > 0.001:
		MilitaryPaperStyle.paper_bar(button, Rect2(bar_rect.position, Vector2(bar_w * ratio, 6.0)),
			accent, tier + 13, 3.0)


func _draw_choice() -> void:
	for tier in TIERS.size():
		var marker := " · 当前" if tier == _current else (" · 预览" if tier == _choice else "")
		var count_str := UITokens.format_compact_number_cn(float(_rows[tier].target), 1)
		_options[tier].text = "%s　%s人%s" % [TIERS[tier], count_str, marker]
		_options[tier].queue_redraw()
		_options[tier].disabled = tier == _current or tier == _choice or _pending >= 0
	_feedback.visible = not _feedback.text.is_empty()
	_confirm.visible = _choice >= 0
	_cancel.visible = _confirm.visible
	_detail.visible = _choice >= 0
	if _choice < 0:
		_detail.text = ""
		return
	var r: Dictionary = _rows[_choice]
	_confirm.text = "确认调整为%s" % TIERS[_choice]
	var lines := PackedStringArray()
	lines.append("预计征召 %s 人（在职 %s）　·　复员 %s 人　·　编组上限 %s 人%s" % [
		UITokens.format_compact_number_cn(float(r.recruits), 1),
		UITokens.format_compact_number_cn(float(r.employed), 1),
		UITokens.format_compact_number_cn(float(r.release), 1),
		UITokens.format_compact_number_cn(float(r.field_limit), 1),
		"　·　训练约 %d 天" % r.training_days if r.training_days else ""])
	lines.append("预计每日军费 %+.2f　·　口粮变动 %+d 份" % [MilitaryViewModel.money(r.daily_cost_delta), -r.ration_delta])
	var risks := PackedStringArray()
	if r.posts_short:
		risks.append("驻地空位不足")
	if r.cash_short:
		risks.append("国库不足一日军费")
	if r.ration_short:
		risks.append("口粮余量不足一日")
	if r.employed > 0:
		risks.append("在职征召将影响生产")
	if not risks.is_empty():
		lines.append("注意：" + "、".join(risks))
	_detail.tooltip_text = "按当前驻地与人口估算，未计装备等待时间与战时损耗。"
	_detail.text = "\n".join(lines)


func _send() -> void:
	if not visible or _choice < 0 or _pending >= 0 or not submit.is_valid() or not _vm.available():
		return
	refresh(_vm)
	if _choice < 0:
		return
	var tier := _choice
	var ticket: Dictionary = submit.call(&"military.set_mobilization", {"tier": tier})
	if ticket.get("ok", false):
		_feedback.text = ""
		if ticket.has("effective_day"):
			_pending = tier
			_due = ticket.effective_day
			_choice = -1
	else:
		_feedback.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		var msg := String(ticket.get("message", ""))
		_feedback.text = msg if not msg.is_empty() else "未能调整动员档位。"
	_draw_choice()
