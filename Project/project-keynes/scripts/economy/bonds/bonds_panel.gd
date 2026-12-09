extends Control
## 国债面板：自包含的纸感窗口，外加右上角一个入口按钮。
##
## 它只认 `country_bonds.gd` 的 `status()/issue()/repay()` 和三个信号，
## 不认识 UIManager，也不改任何既有界面；删掉这个文件，国债玩法照常运行，
## 只是没有可点的窗口。

const ChartAdapter = preload("res://scripts/ui/chart_adapter.gd")
const MONEY_SCALE := 10000.0
const ISSUE_LOTS := [100, 500]
const WINDOW_SIZE := Vector2(492.0, 540.0)
const HISTORY_MAX := 60

var _debt_history: Array = []
var _debt_chart = null
var _bonds: Node = null
var _toggle: Button = null
var _backdrop: ColorRect = null
var _window: PanelContainer = null
var _title: Label = null
var _rating: Label = null
var _penalty: Label = null
var _facts: Dictionary = {}
var _list: VBoxContainer = null
var _hint: Label = null
var _issue_buttons: Array = []
var _open := false


func bind(bonds: Node) -> void:
	_bonds = bonds
	if _bonds == null:
		return
	if not _bonds.changed.is_connected(_refresh):
		_bonds.changed.connect(_refresh)
	if not _bonds.settled.is_connected(_on_settled):
		_bonds.settled.connect(_on_settled)
	if not _bonds.failed.is_connected(_on_failed):
		_bonds.failed.connect(_on_failed)
	_refresh()


func configure_layout() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_toggle()
	_build_window()
	visible = true
	_window.visible = false
	_backdrop.visible = false


func _build_toggle() -> void:
	_toggle = Button.new()
	_toggle.text = "国债"
	_toggle.tooltip_text = "国债：以未来财政收入为担保，向本国居民借款"
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.custom_minimum_size = Vector2(76.0, 30.0)
	# 左下角是唯一不会压住顶栏、右侧详情栏和底部工具条的空位。
	_toggle.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_toggle.offset_left = 16.0
	_toggle.offset_top = -56.0
	_toggle.offset_right = 92.0
	_toggle.offset_bottom = -26.0
	_toggle.pressed.connect(_toggle_open)
	add_child(_toggle)


func _build_window() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.016, 0.012, 0.55)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_window = PanelContainer.new()
	_window.custom_minimum_size = WINDOW_SIZE
	_window.add_theme_stylebox_override("panel", _paper_box())
	center.add_child(_window)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 18)
	_window.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)
	_title = _label("国债", UITokens.UI_FONT_BOLD, 22, UITokens.CHRONICLE_INK)
	header.add_child(_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_rating = _label("—", UITokens.UI_FONT_BOLD, 18, UITokens.CHRONICLE_BRASS)
	header.add_child(_rating)
	var close := Button.new()
	close.text = "×"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(28.0, 28.0)
	close.pressed.connect(_close_window)
	header.add_child(close)

	column.add_child(_label("以未来财政收入为担保，向本国居民借款；每 90 日付息一次。",
		UITokens.UI_FONT, 13, UITokens.CHRONICLE_MUTED))
	_penalty = _label("", UITokens.UI_FONT_BOLD, 13, UITokens.CHRONICLE_MUTED)
	_penalty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_penalty)
	column.add_child(_rule())

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	column.add_child(grid)
	for spec in [["outstanding", "未偿本金"], ["coupon", "年息支出"],
			["next_due", "下次付息"], ["cap", "债务上限"],
			["cash", "国库现金"], ["rating_detail", "偿付记录"]]:
		grid.add_child(_label(String(spec[1]), UITokens.UI_FONT, 13, UITokens.CHRONICLE_MUTED))
		var value := _label("—", UITokens.UI_FONT_BOLD, 15, UITokens.CHRONICLE_INK)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(value)
		_facts[String(spec[0])] = value

	# 未偿本金逐日走势：用游戏原生 sparkline，纸感配色，直观看到债务累积/偿还。
	_debt_chart = ChartAdapter.make_sparkline(
		"未偿本金走势", [], UITokens.CHRONICLE_RED, 0.0, NAN, HISTORY_MAX, "")
	_debt_chart.paper_mode = true
	_debt_chart.custom_minimum_size = Vector2(420.0, 108.0)
	_debt_chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_debt_chart)

	column.add_child(_rule())
	var list_title := _label("未偿债券", UITokens.UI_FONT_BOLD, 14, UITokens.CHRONICLE_INK)
	column.add_child(list_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 104.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)

	_hint = _label("", UITokens.UI_FONT, 12, UITokens.CHRONICLE_MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_hint)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)
	for lot in ISSUE_LOTS:
		var button := Button.new()
		button.text = "发行 %d" % int(lot)
		button.tooltip_text = "向本国居民发行 %d 货币单位的国债" % int(lot)
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(104.0, 30.0)
		button.set_meta("lot", int(lot))
		button.pressed.connect(_issue.bind(int(lot)))
		actions.add_child(button)
		_issue_buttons.append(button)
	var hint := _label("1 货币单位 = %d" % int(MONEY_SCALE), UITokens.UI_FONT, 11,
		UITokens.CHRONICLE_MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	actions.add_child(hint)


func _paper_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.CHRONICLE_SHEET_LIGHT
	box.border_color = UITokens.CHRONICLE_SHEET_EDGE
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.shadow_color = Color(0.05, 0.04, 0.03, 0.45)
	box.shadow_size = 14
	box.set_content_margin_all(2)
	return box


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = UITokens.CHRONICLE_RULE
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	return rule


func _label(text_value: String, font: Font, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _toggle_open() -> void:
	if _open:
		_close_window()
	else:
		_open = true
		_backdrop.visible = true
		_window.visible = true
		_refresh()


func _close_window() -> void:
	_open = false
	_backdrop.visible = false
	_window.visible = false


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_window()


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		_close_window()
		get_viewport().set_input_as_handled()


func _issue(lot: int) -> void:
	if _bonds == null:
		return
	var result: Dictionary = _bonds.issue(int(lot) * int(MONEY_SCALE))
	if not bool(result.get("ok", false)):
		_set_hint("发行失败：%s" % _explain(String(result.get("code", ""))))
	else:
		_set_hint("已发行 %s，实收 %s。" % [
			_money(int(result.get("requested", 0))), _money(int(result.get("actual", 0)))])
	_refresh()


func _repay(tranche_id: int) -> void:
	if _bonds == null:
		return
	var result: Dictionary = _bonds.repay(tranche_id)
	if not bool(result.get("ok", false)):
		_set_hint("偿还失败：%s" % _explain(String(result.get("code", ""))))
	else:
		_set_hint("已偿还本金 %s。" % _money(int(result.get("principal", 0))))
	_refresh()


func _on_settled(event: Dictionary) -> void:
	var kind := String(event.get("kind", ""))
	var amount := _money(int(event.get("amount", 0)))
	if kind == "paid":
		_set_hint("第 %d 日付息 %s。" % [int(event.get("day", 0)), amount])
	elif kind == "miss":
		_set_hint("第 %d 日国库不足，本期利息展期。" % int(event.get("day", 0)))
	elif kind == "default":
		_set_hint("第 %d 日违约：票息上浮，且全国产出 -10%%、贸易 -15%%、满意度 -10 点（12 个月）。" \
			% int(event.get("day", 0)))
	_refresh()


func _on_failed(code: String, detail: String) -> void:
	_set_hint("%s：%s" % [_explain(code), detail])


func _refresh() -> void:
	if not _open or _bonds == null:
		return
	var status: Dictionary = _bonds.status()
	var outstanding := int(status.get("outstanding", 0))
	_facts["outstanding"].text = _money(outstanding)
	# 采样债务走势（按未偿本金变化追加，避免重复日重复点）。
	if _debt_chart != null:
		if _debt_history.is_empty() or int(_debt_history[_debt_history.size() - 1]) != outstanding:
			_debt_history.append(outstanding)
			if _debt_history.size() > HISTORY_MAX:
				_debt_history.pop_front()
		# window_size 用当前点数（至少 2），让少量样本时也铺满整幅，而不是挤在左角。
		_debt_chart.set_data("未偿本金走势", _debt_history, UITokens.CHRONICLE_RED,
			0.0, NAN, maxi(_debt_history.size(), 2), _money(outstanding))
	var annual := 0
	var tranches: Array = status.get("tranches", [])
	for tranche in tranches:
		annual += int(round(float(tranche["principal"]) * float(tranche["coupon_bp"]) / 10000.0))
	_facts["coupon"].text = _money(annual) if annual > 0 else "—"
	var next_due := int(status.get("next_due_day", -1))
	_facts["next_due"].text = "第 %d 日" % next_due if next_due >= 0 else "—"
	var cap := int(status.get("debt_cap", 0))
	_facts["cap"].text = _money(cap) if cap > 0 else "待财政数据"
	_facts["cash"].text = _money(int(status.get("treasury_cash", 0)))
	var defaults := int(status.get("defaults", 0))
	var misses := int(status.get("misses", 0))
	_facts["rating_detail"].text = "违约 %d 次 · 展期 %d 次" % [defaults, misses]
	_rating.text = "%s" % String(status.get("rating", "—"))
	_rating.add_theme_color_override("font_color",
		UITokens.CHRONICLE_RED if defaults > 0 else UITokens.CHRONICLE_BRASS)

	if _penalty != null:
		var consequence: Dictionary = {}
		if _bonds.has_method("consequence_status"):
			consequence = _bonds.consequence_status()
		if bool(consequence.get("active", false)):
			_penalty.text = "主权违约生效中：产出 -10% · 贸易 -15% · 满意度 -10 点，剩余 %d 日" \
				% maxi(int(consequence.get("days_left", 0)), 0)
			_penalty.add_theme_color_override("font_color", UITokens.CHRONICLE_RED)
		elif int(consequence.get("last_default_day", -1)) >= 0:
			_penalty.text = "已恢复信用：上次违约第 %d 日，负面效果已结束。" \
				% int(consequence.get("last_default_day", 0))
			_penalty.add_theme_color_override("font_color", UITokens.FAMILY_GREEN)
		else:
			_penalty.text = "按时付息可维持信用；一旦违约，全国产出、贸易和满意度都会下降。"
			_penalty.add_theme_color_override("font_color", UITokens.CHRONICLE_MUTED)

	for child in _list.get_children():
		child.queue_free()
	if tranches.is_empty():
		_list.add_child(_label("尚未发行国债。", UITokens.UI_FONT, 13, UITokens.CHRONICLE_MUTED))
	else:
		var cash := int(status.get("treasury_cash", 0))
		for tranche in tranches:
			_list.add_child(_tranche_row(tranche, cash))

	var ready := bool(status.get("ok", false)) and int(status.get("annual_base", 0)) > 0
	var debt := int(status.get("outstanding", 0))
	for button in _issue_buttons:
		var lot := int(button.get_meta("lot", 0)) * int(MONEY_SCALE)
		button.disabled = not ready or (cap > 0 and debt + lot > cap)
	if not ready:
		_set_hint("经济数据尚未就绪，稍后再试。")


func _tranche_row(tranche: Dictionary, cash: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var principal := int(tranche["principal"])
	var text := "本金 %s · 年息 %.2f%% · 第 %d 日付息" % [
		_money(principal), float(tranche["coupon_bp"]) / 100.0,
		int(tranche["next_due_day"])]
	var label := _label(text, UITokens.UI_FONT, 13, UITokens.CHRONICLE_INK)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var repay := Button.new()
	repay.text = "偿还"
	repay.focus_mode = Control.FOCUS_NONE
	repay.custom_minimum_size = Vector2(60.0, 24.0)
	repay.disabled = cash < principal
	repay.tooltip_text = "一次性还本 %s" % _money(principal) if cash >= principal \
		else "国库现金不足"
	repay.pressed.connect(_repay.bind(int(tranche["id"])))
	row.add_child(repay)
	return row


func _set_hint(text_value: String) -> void:
	if _hint != null:
		_hint.text = text_value


## 原始单位（1 货币单位 = 10000）转成人能读的金额。
func _money(value: int) -> String:
	var units := float(value) / MONEY_SCALE
	if absi(value) < 100 and value != 0:
		return "%.4f" % units
	return UITokens.format_compact_number_cn(units, 2)


func _explain(code: String) -> String:
	match code:
		"not_ready": return "国债模块尚未就绪"
		"counterparty_missing": return "找不到可认购的居民群体"
		"counterparty_cash": return "该居民群体没有可用现金"
		"warming_up": return "经济数据尚未就绪"
		"debt_cap": return "超过债务上限"
		"tranche_limit": return "未偿债券已达上限"
		"treasury_cash": return "国库现金不足"
		"tranche_missing": return "这笔债券不存在"
		"command_rejected": return "转账命令被经济系统拒绝"
	return code
