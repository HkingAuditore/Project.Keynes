extends VBoxContainer

## Only the pinned country's recent settlements. Paging never submits commands.
var _title := UIControlParts.label()
var _people := UIControlParts.label()
var _terms := UIControlParts.label()
var _aim := UIControlParts.label()
var _older := UIControlParts.button()
var _newer := UIControlParts.button()
var _country := 0
var _rows: Array = []
var _index := 0
var _vm


func _ready() -> void:
	visible = false
	add_theme_constant_override("separation", 4)
	var header := UIControlParts.h_box_container()
	header.add_theme_constant_override("separation", 8)
	add_child(header)
	_title.theme_type_variation = &"PKDossierKicker"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_title)
	_newer.text = "较新"
	_older.text = "较早"
	_newer.pressed.connect(_turn.bind(-1))
	_older.pressed.connect(_turn.bind(1))
	for button in [_newer, _older]:
		MilitaryPaperStyle.ink_link(button)
		header.add_child(button)
	_people.theme_type_variation = &"PKDossierCaption"
	for label in [_aim, _terms, _people]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_people.tooltip_text = "人员按实损与到队统计；费用含本场战争分摊的军饷、采购与维护。"
	_terms.tooltip_text = "领土、现金与物资赔偿仅计国家已确认到账的转移。"


func refresh(vm) -> void:
	_vm = vm
	var snap: Dictionary = vm.snapshot()
	var owner := int(snap.get("country", 0))
	var selected := 0
	if owner == _country and _index > 0 and _index < _rows.size():
		selected = _rows[_index].war_id
	_country = owner
	_rows = snap.get("war_summaries", []) if owner and vm.available() else []
	visible = not _rows.is_empty()
	_index = 0
	if not visible:
		_title.text = ""
		_aim.text = ""
		_set_line(_people, [])
		_set_line(_terms, [])
		_newer.hide()
		_older.hide()
		return
	for i in _rows.size():
		if _rows[i].war_id == selected:
			_index = i
			break
	_turn(0)


func _turn(delta: int) -> void:
	if _rows.is_empty():
		return
	_index = clampi(_index + delta, 0, _rows.size() - 1)
	_newer.disabled = _index == 0
	_older.disabled = _index == _rows.size() - 1
	_newer.visible = not _newer.disabled
	_older.visible = not _older.disabled
	var row: Dictionary = _rows[_index]
	var enemy: String = _vm.country_name(row.enemy_slot) if row.enemy_slot >= 0 else "原交战国"
	_title.text = "战报 · 对%s · 第 %d 日结束 · 历时 %d 天" % [enemy, row.end_day, row.days]
	var costs: Array[String] = []
	if row.losses:
		costs.append("损失 %d 人" % row.losses)
	if row.joined:
		costs.append("补员到队 %d 人" % row.joined)
	if row.spending:
		costs.append("分摊实付 %s" % _money(row.spending))
	if row.consumed:
		costs.append("消耗物资 %s" % _goods(row.consumed))
	_set_line(_people, costs)

	var terms: Array[String] = []
	if row.gained:
		terms.append("领土取得 %d 格" % row.gained)
	if row.lost:
		terms.append("领土失去 %d 格" % row.lost)
	if row.cash_in or row.due_in:
		terms.append(_cash("实收", row.cash_in, row.due_in))
	if row.cash_out or row.due_out:
		terms.append(_cash("实付", row.cash_out, row.due_out))
	if row.goods_in:
		terms.append("实物赔偿收 %s" % _goods(row.goods_in))
	if row.goods_out:
		terms.append("实物赔偿付 %s" % _goods(row.goods_out))
	if row.get("installments_left", 0) > 0:
		terms.append("分期赔款：%s %d 期，每期 %s" % ["待付" if row.installment_paying else "待收",
			row.installments_left, _money(row.installment_amount)])
		if row.installment_pending:
			terms.append("本期待确认 %s" % _money(row.installment_pending))
		else:
			terms.append("下期第 %d 日" % row.installment_due_day)
		if row.installment_arrears:
			terms.append("已逾期 %s" % _money(row.installment_arrears))
	_set_line(_terms, terms)

	var goal: String = ["恢复本土控制", "取得指定领土", "吞并对方", "取得赔款"][row.aim]
	if row.aim == 1:
		goal += " · " + _vm.cell_name(row.aim_value)
	elif row.aim == 3:
		goal += " %d" % row.aim_value
	var result := "已达成" if row.achieved else "未达成"
	if row.pending:
		result = "结算中 · %d 项待确认" % row.pending
		if row.unconfirmed:
			result += " · 部分条款未确认"
	elif row.unconfirmed:
		result = "部分条款未确认"
	elif row.aim == 3 and not row.achieved and row.due_in > row.cash_in:
		result = "未达成 · 尚未足额到账"
	_aim.text = "战争目标：%s　%s" % [goal, result]


static func _set_line(label: Label, parts: Array[String]) -> void:
	label.text = "　".join(parts)
	label.visible = not parts.is_empty()


static func _cash(direction: String, actual: int, promised: int) -> String:
	var text := "赔款%s %s" % [direction, _money(actual)]
	if promised and promised != actual:
		text += " / 约定 %s" % _money(promised)
	return text


static func _money(raw: int) -> String:
	# Keep sub-cent receipts distinguishable from an unpaid promise.
	if raw != 0 and absi(raw) < MilitaryViewModel.MONEY_SCALE / 100:
		return String.num(float(raw) / MilitaryViewModel.MONEY_SCALE, 4)
	return MilitaryViewModel._money_text(raw)


static func _goods(raw: int) -> String:
	return String.num(float(raw) / MilitaryViewModel.GOODS_SCALE, 3)
