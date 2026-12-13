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
var _options: Array[Button] = []
var _title := Label.new()
var _detail := Label.new()
var _feedback := Label.new()
var _confirm := Button.new()
var _cancel := Button.new()


func _ready() -> void:
	visible = false
	content_margin = Vector4(14, 10, 14, 10)
	var body := VBoxContainer.new()
	add_child(body)
	MilitaryPaperStyle.title(_title)
	var title_strip := HBoxContainer.new()
	body.add_child(title_strip)
	title_strip.add_child(MilitaryPaperStyle.sticker("military.plan.target", 38))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	title_strip.add_child(_title)
	var choices := GridContainer.new()
	choices.columns = 2
	choices.add_theme_constant_override("h_separation", 22)
	choices.resized.connect(func(): choices.columns = 2 if choices.size.x >= 540 else 1)
	body.add_child(choices)
	for tier in TIERS.size():
		var button := Button.new()
		button.pressed.connect(_select.bind(tier))
		button.tooltip_text = "选择后预览征召与军费。确认只改变目标，不会立即增加兵员。"
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 48
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.flat = true
		for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			var paper := StyleBoxEmpty.new()
			paper.content_margin_bottom = 15
			button.add_theme_stylebox_override(state, paper)
		button.add_theme_color_override("font_disabled_color", UITokens.DOSSIER_OXBLOOD)
		button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_VERDIGRIS)
		button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)
		button.draw.connect(_draw_target.bind(button, tier))
		choices.add_child(button)
		_options.append(button)
	for label in [_detail, _feedback]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(label)
	var actions := HFlowContainer.new()
	body.add_child(actions)
	actions.add_child(_confirm)
	actions.add_child(_cancel)
	_confirm.theme_type_variation = &"PKSealPrimaryButton"
	_confirm.pressed.connect(_send)
	_cancel.text = "取消"
	_cancel.pressed.connect(_select.bind(-1))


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
		_feedback.text = "动员估算已变化，请重新选择档位。"
	_current = current
	_rows = rows
	if _pending >= 0 and int(snap.get("published_day", -1)) >= _due:
		_feedback.text = "" if current == _pending else "动员政策未生效"
		_pending = -1
	_title.text = "%s　·　实员 %d 人" % ["复员中" if snap.get("demobilizing", false) else "国家动员", snap.soldiers_total]
	if snap.get("local_muster_limit", 0) > 0:
		_title.text += "　·　本地民兵上限 %d 人（含留守）" % snap.local_muster_limit
	if snap.effective_target != rows[current].target: _title.text += "　目标 %d 人" % snap.effective_target
	if snap.get("enlisting_heads", 0): _title.text += "　·　待入伍 %d" % snap.enlisting_heads
	if snap.get("outgoing_heads", 0): _title.text += "　·　待退役 %d" % snap.outgoing_heads
	_draw_choice()


func _select(tier: int) -> void:
	if _pending >= 0 or not visible or tier == _current:
		return
	_choice = tier
	_feedback.text = ""
	_draw_choice()


func _draw_target(button: Button, tier: int) -> void:
	if tier >= _rows.size(): return
	var maximum := 1
	for row in _rows: maximum = maxi(maximum, row.target)
	var start := Vector2(0, button.size.y - 9)
	var span := Vector2(button.size.x, 0)
	var ink := UITokens.DOSSIER_SLATE
	if button.is_hovered() or tier == _choice: ink = UITokens.DOSSIER_VERDIGRIS
	if tier == _current: ink = UITokens.DOSSIER_OXBLOOD
	var end := start + span * float(_rows[tier].target) / maximum
	MilitaryPaperStyle.wobble_line(button, start, start + span, UITokens.DOSSIER_TRACK, 8, tier)
	MilitaryPaperStyle.wobble_line(button, start, end, ink, 8, tier)
	MilitaryPaperStyle.wobble_line(button, start + Vector2(1, 5), end + Vector2(0, 3), Color(ink, 0.6), 1.7, tier + 7)


func _draw_choice() -> void:
	for tier in TIERS.size():
		var marker := "当前" if tier == _current else ("预览" if tier == _choice else "")
		_options[tier].text = "%s　%d 人　%s" % [TIERS[tier], _rows[tier].target, marker]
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
	lines.append("预计征召 %d 人（在职 %d）　复员 %d 人" % [r.recruits, r.employed, r.release])
	lines.append("编组上限 %d 人（含留守）%s" % [r.field_limit,
		"　训练约 %d 天" % r.training_days if r.training_days else ""])
	lines.append("预计每日军费 %+.2f　口粮库存 %+d 份" % [MilitaryViewModel.money(r.daily_cost_delta), -r.ration_delta])
	var risks := PackedStringArray()
	if r.posts_short:
		risks.append("驻地空位不足")
	if r.cash_short:
		risks.append("国库不足一日军费")
	if r.ration_short:
		risks.append("口粮余量不足一日")
	if r.employed > 0:
		risks.append("在职征召可能影响生产")
	if not risks.is_empty():
		lines.append("风险：" + "；".join(risks))
	_detail.tooltip_text = "按当前驻地与人口估算，训练不含等待装备，口粮变化不含补给、地形及交战。实际人数以经济回执为准。"
	_detail.text = "\n".join(lines)


func _send() -> void:
	if not visible or _choice < 0 or _pending >= 0 or not submit.is_valid() or not _vm.available():
		return
	refresh(_vm)
	if _choice < 0:
		return
	var tier := _choice
	var ticket: Dictionary = submit.call(&"military.set_mobilization", {"tier": tier})
	_feedback.text = ticket.get("message", "调整未受理。")
	if ticket.get("ok", false) and ticket.has("effective_day"):
		_pending = tier
		_due = ticket.effective_day
		_choice = -1
	_draw_choice()
