extends VBoxContainer

## Only the pinned country's recent settlements. Paging never submits commands.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
var expanded := false
var _ledger := Kit.vbox(5)
var _title := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _goal := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _receipt := Kit.wrapped("", Kit.NOTE, Kit.MUTED)
var _terms_row := Kit.hbox(10)
var _cost_row := Kit.hbox(10)
var _people := UIControlParts.label()
var _terms := UIControlParts.label()
var _aim := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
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
	add_child(Kit.Rule.new())
	add_child(header)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(MilitaryPaperStyle.sticker("military.war.truce", 28))
	header.add_child(_title)
	_newer.text = "较新"
	_older.text = "较早"
	_newer.pressed.connect(_turn.bind(-1))
	_older.pressed.connect(_turn.bind(1))
	for button in [_newer, _older]:
		MilitaryPaperStyle.ink_link(button)
		header.add_child(button)
	var head := Kit.hbox(10)
	head.add_child(MilitaryPaperStyle.sticker("military.plan.target", 26))
	head.add_child(_goal)
	head.add_child(_aim)
	add_child(head)
	for spec in [[_terms_row, "条约履行", _terms], [_cost_row, "人员物资", _people]]:
		var line: HBoxContainer = spec[0]
		line.add_child(MilitaryPaperStyle.sticker("military.war.peace" if line == _terms_row else "military.ledger.wage", 26))
		line.add_child(Kit.new_label(spec[1], Kit.NOTE, Kit.MUTED, "strong"))
		var label: Label = spec[2]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", Kit.BODY)
		label.add_theme_color_override("font_color", Kit.INK)
		line.add_child(label)
		add_child(line)
	add_child(_receipt)
	add_child(_ledger)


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
		_goal.text = ""
		_ledger.hide()
		_receipt.text = ""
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
	_title.text = "对%s之战　·　%s议和　·　历时 %d 天" % [enemy, WorldClock.date_text_for_day(int(row.end_day)), row.days]
	var costs: Array[String] = []
	if row.losses:
		costs.append("损失 %d 人" % row.losses)
	if row.joined:
		costs.append("补员到队 %d 人" % row.joined)
	if row.spending:
		costs.append("分摊实付 %s" % _money(row.spending))
	if row.consumed:
		costs.append("消耗物资 %s" % _goods(row.consumed))
	if int(row.get("buildings_lost", 0)) > 0:
		costs.append("建筑被毁 %d 座" % int(row.get("buildings_lost", 0)))
	if int(row.get("civilians_lost", 0)) > 0:
		costs.append("平民死亡 %d 人" % int(row.get("civilians_lost", 0)))
	if int(row.get("loot_cash_in", 0)) > 0:
		costs.append("掠夺资金 %s" % _money(int(row.get("loot_cash_in", 0))))
	if int(row.get("loot_goods_in", 0)) > 0:
		costs.append("回收建材 %s" % _goods(int(row.get("loot_goods_in", 0))))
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
		if not row.installment_pending:
			terms.append("下期 %s" % WorldClock.date_text_for_day(int(row.installment_due_day)))
		if row.installment_arrears:
			terms.append("已逾期 %s" % _money(row.installment_arrears))
	_set_line(_terms, terms)

	_terms_row.visible = _terms.visible and not expanded
	_cost_row.visible = _people.visible and not expanded
	_ledger.visible = expanded
	if expanded:
		var entries := []
		for term in terms:
			entries.append(["条约履行" if entries.is_empty() else "", term])
		for i in costs.size():
			entries.append(["战争代价" if i == 0 else "", costs[i]])
		Kit.rows(_ledger, range(entries.size()), func(_k):
			var line := Kit.hbox(16)
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.MUTED, "strong"), 88))
			line.add_child(MilitaryPaperStyle.sticker("military.war.peace", 26))
			line.add_child(Kit.wrapped("", Kit.BODY, Kit.INK))
			return line,
			func(line, i):
				line.get_child(0).text = entries[i][0]
				var value: String = entries[i][1]
				var key := "military.war.peace"
				if value.begins_with("领土"): key = "military.war.front"
				elif value.begins_with("损失"): key = "military.army.morale"
				elif value.begins_with("补员"): key = "military.unit.legionary"
				elif value.begins_with("消耗"): key = "military.army.supply"
				elif "赔款" in value or "实付" in value: key = "military.army.pay"
				line.get_child(1).set_icon(key)
				line.get_child(2).text = value)
	var goal := ""
	match int(row.aim):
		0: goal = "保全本土"
		1: goal = "取得" + _vm.cell_name(int(row.aim_value))
		2: goal = "吞并" + enemy
		3: goal = "索赔 %d" % int(row.aim_value)
	_goal.text = "战争诉求　" + goal if not goal.is_empty() else ""
	# Settlement and objective success are independent. An unpaid cash term
	# cannot explain a territorial defeat or invalidate a confirmed cession.
	_receipt.text = "条约执行结果尚未确认" if row.unconfirmed else ("条约交割中" if row.pending else "")
	_receipt.visible = not _receipt.text.is_empty()
	_aim.visible = not row.pending and not row.unconfirmed and not goal.is_empty()
	if not _aim.visible:
		_aim.text = ""
	elif row.achieved:
		Kit.say(_aim, "已达成", Kit.OURS)
	elif row.aim == 3 and row.due_in > row.cash_in:
		Kit.say(_aim, "尚未足额到账", Kit.WARN)
	else:
		Kit.say(_aim, "未达成", Kit.FOE)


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
