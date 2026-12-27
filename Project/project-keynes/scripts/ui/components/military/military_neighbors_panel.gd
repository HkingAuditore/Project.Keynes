extends VBoxContainer

## The page without a war: who lives next door, how we compare, and what a
## declaration would cost before anyone signs it.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const Campaigns := preload("res://scripts/ui/components/military/military_campaign_summary.gd")
const WIDTHS := [180.0, 150.0, 130.0]

var submit: Callable
var _vm: MilitaryViewModel
var _picked := 0
var _due := -1
var _force := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _title := Kit.new_label("目前没有战争", Kit.TITLE, Kit.INK, "title")
var _table := Kit.vbox(6)
var _rows := Kit.vbox(0)
var _empty := Kit.new_label("周围没有可以开战的国家", Kit.BODY, Kit.MUTED)
var _campaigns := Campaigns.new()
var _card := Kit.sheet()
var _card_title := Kit.new_label("", Kit.TITLE, Kit.INK, "title")
var _facts := Kit.vbox(6)
var _note := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _confirm := Kit.button("宣战", true)
var _cancel := Kit.button("取消")


func _init() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var head := Kit.hbox(14)
	head.add_child(MilitaryPaperStyle.sticker("military.war.peace", 32))
	head.add_child(_title)
	head.add_child(Kit.gap())
	head.add_child(_force)
	add_child(head)
	add_child(Kit.Rule.new())
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_table)
	var columns := Kit.hbox(12)
	for index in 4:
		var label := Kit.new_label(["邻国", "已见兵力", "评估", "关系"][index], Kit.NOTE, Kit.MUTED, "strong")
		if index < 3: Kit.column(label, WIDTHS[index])
		columns.add_child(label)
	columns.name = "Columns"
	_table.add_child(columns)
	_table.add_child(_empty)
	_table.add_child(Kit.scroll(_rows))
	_table.add_child(_campaigns)
	add_child(_card)
	_card.visible = false
	var body := Kit.vbox(10)
	_card.add_child(body)
	body.add_child(_card_title)
	body.add_child(_facts)
	var space := Kit.gap()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(space)
	var foot := Kit.hbox(12)
	foot.add_child(_note)
	foot.add_child(_cancel)
	foot.add_child(_confirm)
	body.add_child(foot)
	_cancel.pressed.connect(func():
		_picked = 0
		_show())
	_confirm.pressed.connect(_declare)


func refresh(vm: MilitaryViewModel) -> void:
	_vm = vm
	if _due >= 0 and vm.published_day() >= _due:
		_due = -1
		_note.text = ""
	_show()


func _show() -> void:
	if _vm == null or not _vm.available():
		return
	var snap := _vm.snapshot()
	var free := Read.available_corps(snap)
	var rows := Read.neighbors(_vm)
	var by_id := {}
	for row in rows: by_id[row.id] = row
	if not by_id.has(_picked) or not by_id[_picked].can_declare:
		_picked = 0
	_force.text = "可派军团 %d 支 · %s 人" % [free[0], Kit.heads(free[1])] if free[0] else "没有可派的军团"
	_table.visible = _picked == 0
	_card.visible = _picked != 0
	_empty.visible = rows.is_empty()
	_table.get_node("Columns").visible = not rows.is_empty()
	_campaigns.refresh(_vm)
	Kit.rows(_rows, by_id.keys(), _make_row, func(line: Control, id: int):
		var row: Dictionary = by_id[id]
		var labels: Array = line.get_meta("labels")
		line.get_meta("balance").visible = row.can_declare
		line.get_meta("balance").display(int(free[1]), int(row.heads), row.sight)
		Kit.say(labels[0], row.name)
		Kit.say(labels[1], row.seen)
		Kit.say(labels[2], row.judgement, Read.verdict_color(row.verdict))
		Kit.say(labels[3], row.relation)
		(line.get_meta("open") as Button).visible = row.can_declare)
	if _picked:
		_show_card(by_id[_picked], free, snap)


func _make_row(id: int) -> Control:
	var box := Kit.vbox(0)
	var line := Kit.hbox(12)
	line.custom_minimum_size.y = 46
	var labels := []
	for index in 4:
		var label := Kit.new_label("", Kit.BODY, Kit.INK, "strong" if index in [0, 2] else "body")
		if index < 3: Kit.column(label, WIDTHS[index])
		else:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(label)
		labels.append(label)
	var balance := preload("res://scripts/ui/components/military/military_force_versus.gd").new()
	balance.custom_minimum_size.x = 96
	balance.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(balance)
	balance.visible = false
	box.set_meta("balance", balance)
	var open := Kit.button("查看宣战")
	Kit.illustrate(open, &"military.war.battle")
	open.pressed.connect(func():
		_picked = id
		_note.text = ""
		_show()
		_cancel.grab_focus())
	line.add_child(open)
	box.add_child(line)
	box.add_child(Kit.Rule.new())
	box.set_meta("labels", labels)
	box.set_meta("open", open)
	return box


func _show_card(row: Dictionary, free: Array, snap: Dictionary) -> void:
	_card_title.text = "对%s宣战" % row.name
	var facts := [["对方已见兵力", row.seen, Kit.INK], ["评估", row.judgement, Read.verdict_color(row.verdict)],
		["可派军团", "%d 支 · %s 人" % [free[0], Kit.heads(free[1])],
			Kit.INK if free[0] else Kit.FOE]]
	var tiers: Array = snap.get("mobilization_preview", [])
	var now := int(snap.get("mobilization", 0))
	if now + 1 < tiers.size():
		facts.append(["若再提高一档动员", "多 %s 人 · 每日军费 %s" % [Kit.heads(int(tiers[now + 1].target) - int(tiers[now].target)),
			Kit.signed(MilitaryViewModel.money(tiers[now + 1].daily_cost_delta))], Kit.INK])
	Kit.rows(_facts, range(facts.size()), func(_key): return Kit.pair(),
		func(pair, index: int): pair.show_pair(facts[index][0], facts[index][1], facts[index][2]))
	_confirm.disabled = _due >= 0


func _declare() -> void:
	for row in Read.neighbors(_vm):
		if row.id != _picked or not row.can_declare:
			continue
		var result: Dictionary = submit.call(&"military.war.declare", {"target": row.handle, "aim": 0, "aim_value": 0})
		if result.get("ok", false):
			_due = int(result.get("effective_day", _vm.published_day() + 1))
			Kit.say(_note, "", Kit.MUTED)
			_confirm.disabled = true
		else:
			rejected(String(result.get("message", "")))
		return


func rejected(text: String) -> void:
	_due = -1
	_confirm.disabled = false
	Kit.say(_note, "未执行：" + text if not text.is_empty() else "没能下达，请重试", Kit.FOE)


func can_go_back() -> bool:
	return _picked != 0


func back() -> bool:
	if not _picked:
		return false
	_picked = 0
	_show()
	return true
