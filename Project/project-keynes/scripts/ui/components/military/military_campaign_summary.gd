extends VBoxContainer

## Only the pinned country's recent settlements. Paging never submits commands.
var _title := Label.new()
var _people := Label.new()
var _terms := Label.new()
var _aim := Label.new()
var _older := Button.new()
var _newer := Button.new()
var _country := 0
var _rows: Array = []
var _index := 0
var _vm


func _ready() -> void:
	visible = false
	var header := HFlowContainer.new()
	add_child(header)
	_title.theme_type_variation = &"PKDossierKicker"
	header.add_child(_title)
	_newer.text = "较新"
	_older.text = "较早"
	_newer.pressed.connect(_turn.bind(-1))
	_older.pressed.connect(_turn.bind(1))
	for button in [_newer, _older]:
		header.add_child(button)
	for label in [_people, _terms, _aim]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_people.tooltip_text = "人员按实损与到队统计。实付含军饷、采购和维护；物资按实际消耗计。多场战争并行时，全国两项费用按战争均分，余数按战争编号分配。"
	_terms.tooltip_text = "领土、现金与物资赔偿只计国家已确认的转移。占领、签约和待付分期不计作到账。"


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
	_newer.visible = _rows.size() > 1
	_older.visible = _rows.size() > 1
	var row: Dictionary = _rows[_index]
	var enemy: String = _vm.country_name(row.enemy_slot) if row.enemy_slot >= 0 else "原交战国"
	_title.text = "战后总结  ·  对%s  ·  第 %d 日结束  /  历时 %d 天" % [enemy, row.end_day, row.days]
	_people.text = "损失 %d 人　补员到队 %d 人　分摊实付 %s　消耗物资 %s" % [row.losses, row.joined,
		MilitaryViewModel._money_text(row.spending), _goods(row.consumed)]
	_terms.text = "领土取得 %d 格、失去 %d 格　赔款实收 %s / 约定 %s　实付 %s / 约定 %s" % [row.gained,
		row.lost, MilitaryViewModel._money_text(row.cash_in), MilitaryViewModel._money_text(row.due_in),
		MilitaryViewModel._money_text(row.cash_out), MilitaryViewModel._money_text(row.due_out)]
	if row.goods_in or row.goods_out:
		_terms.text += "　实物赔偿收 %s、付 %s" % [_goods(row.goods_in), _goods(row.goods_out)]
	if row.get("installments_left", 0) > 0:
		_terms.text += "\n分期赔款：%s %d 期，每期 %s" % ["待付" if row.installment_paying else "待收",
			row.installments_left, MilitaryViewModel._money_text(row.installment_amount)]
		if row.installment_pending:
			_terms.text += "　本期待确认 %s" % MilitaryViewModel._money_text(row.installment_pending)
		else:
			_terms.text += "　下期第 %d 日" % row.installment_due_day
		if row.installment_arrears:
			_terms.text += "　已逾期 %s" % MilitaryViewModel._money_text(row.installment_arrears)
	var goal: String = ["恢复本土控制", "取得指定领土", "吞并对方", "取得赔款"][row.aim]
	if row.aim == 1:
		goal += " · " + _vm.cell_name(row.aim_value)
	elif row.aim == 3:
		goal += " %d" % row.aim_value
	var result := "已达成" if row.achieved else "未达成"
	if row.pending:
		result = "结算中 · %d 项待确认" % row.pending
	elif row.unconfirmed:
		result = "部分条款未确认"
	elif row.aim == 3 and not row.achieved and row.due_in > row.cash_in:
		result = "未达成 · 尚未足额到账"
	_aim.text = "战争目标：%s　%s" % [goal, result]


static func _goods(raw: int) -> String:
	return String.num(float(raw) / MilitaryViewModel.GOODS_SCALE, 3)
