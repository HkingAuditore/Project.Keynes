extends MilitaryFramePanel

const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")

signal front_selected(front_id: int)

class Balance extends Control:
	var score := 0.0

	func _draw() -> void:
		var middle := Vector2(size.x * 0.5, 9)
		var end := middle + Vector2(middle.x * clampf(score / 100.0, -1, 1), 0)
		var ink := Kit.OURS if score > 0 else (Kit.FOE if score < 0 else Kit.INK)
		draw_line(Vector2(0, 9), Vector2(size.x, 9), Color(Kit.MUTED, 0.24), 5)
		draw_line(middle, end, ink, 5)
		for i in 11:
			var point := Vector2(size.x * i / 10.0, 9)
			var tick := Vector2(0, 7 if i == 5 else 4)
			draw_line(point - tick, point + tick, Color(Kit.INK, 0.45))
		draw_circle(end, 5, ink, true, -1, true)


var _root := Kit.vbox(4)
var _scroll := Kit.scroll(_root)
var _ours := Kit.new_label("", Kit.VALUE, Kit.OURS, "title")
var _enemy := Kit.new_label("", Kit.VALUE, Kit.FOE, "title")
var _score := Kit.new_label("", Kit.TITLE, Kit.INK, "strong")
var _axis := Balance.new()
var _aim := Kit.wrapped("", Kit.BODY, Kit.INK, "strong")
var _summary := Kit.flow(16)
var _narrow := false
var _progress := Kit.Gauge.new(70)
var _aim_pct := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
const Versus := preload("res://scripts/ui/components/military/military_force_versus.gd")
var _has_score := false
var _table := Kit.vbox(0)
var _empty := Kit.wrapped("尚无接触战线", Kit.BODY, Kit.MUTED)
var _tabs := Kit.flow(6)
var _current := Kit.vbox(4)
var _battle_header := Kit.hbox(8)
var _clashes := Kit.vbox(4)
var _journal_title := Kit.new_label("近期战报", Kit.NOTE, Kit.MUTED, "strong")
var _journal := Kit.vbox(4)
var _fronts := Kit.vbox(0)
var _battles := Kit.vbox(6)
var _archive := preload("res://scripts/ui/components/military/military_campaign_summary.gd").new()
var _chapter := 0
var _events := Kit.vbox(4)
var _war_id := 0
var command := preload("res://scripts/ui/components/military/military_war_command.gd").new()


func _init() -> void:
	super()
	content_margin = Vector4(18, 12, 18, 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var body := Kit.vbox(6)
	add_child(body)
	body.add_child(_tabs)
	body.add_child(_scroll)
	_root.add_child(_current)
	var head := Kit.hbox(8)
	_current.add_child(head)
	for label in [_ours, _score, _enemy]:
		head.add_child(label)
		if label != _score:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_enemy.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_axis.custom_minimum_size.y = 18
	_current.add_child(_axis)
	_summary.alignment = FlowContainer.ALIGNMENT_CENTER
	_current.add_child(_summary)
	var goal := Kit.hbox(10)
	goal.add_child(MilitaryPaperStyle.sticker("military.plan.target", 28))
	goal.add_child(_aim)
	goal.add_child(_progress)
	goal.add_child(_aim_pct)
	_current.add_child(goal)
	_current.add_child(Kit.Rule.new())
	_current.add_child(command)
	_current.add_child(Kit.Rule.new())
	_battles.add_child(_battle_header)
	_battle_columns(_battle_header)
	_battles.add_child(_clashes)
	_battles.add_child(_journal_title)
	_battles.add_child(_journal)
	_archive.expanded = true
	for caption in ["战线", "会战", "战争历程", "战后档案"]:
		var button := Kit.button(caption)
		Kit.illustrate(button, [&"military.war.front", &"military.war.battle", &"military.war.score", &"military.war.truce"][_tabs.get_child_count()])
		button.pressed.connect(_select.bind(_tabs.get_child_count()))
		_tabs.add_child(button)
	_fronts.add_child(_row(0))
	_fronts.add_child(_table)
	_fronts.add_child(_empty)
	for section in [_fronts, _battles, _events, _archive]:
		_root.add_child(section)
	resized.connect(_layout)
	_layout()
	_select(0)


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _is_narrow() -> bool:
	return _narrow or (size.x > 0.0 and size.x < 680.0)


func _layout() -> void:
	var narrow := _is_narrow()
	content_margin = Vector4(10, 8, 10, 8) if narrow else Vector4(18, 12, 18, 12)
	_layout_battle_row(_battle_header, narrow)
	for row in _clashes.get_children():
		_layout_battle_row(row, narrow)
	if _fronts.get_child_count() > 0:
		_layout_front_row(_fronts.get_child(0), narrow)
	for row in _table.get_children():
		_layout_front_row(row, narrow)


func _layout_battle_row(row: HBoxContainer, narrow: bool) -> void:
	row.add_theme_constant_override("separation", 4 if narrow else 8)
	var widths := [0.0, 44.0, 58.0, 58.0, 82.0] if narrow else [0.0, 68.0, 78.0, 78.0, 118.0]
	row.get_child(3).visible = not narrow
	var indices := [0, 1, 2, 4, 5]
	for i in indices.size():
		(row.get_child(indices[i]) as Control).custom_minimum_size.x = widths[i]


func _layout_front_row(row: Button, narrow: bool) -> void:
	var balance: Control = row.get_meta("balance")
	balance.visible = not narrow
	var widths := {"own": 48.0, "enemy": 54.0, "score": 44.0, "order": 52.0} if narrow else {"own": 64.0, "enemy": 76.0, "score": 56.0, "order": 72.0}
	for key in widths:
		(row.get_meta(key) as Control).custom_minimum_size.x = widths[key]


func _select(index: int) -> void:
	if index != _chapter:
		_scroll.scroll_vertical = 0
	_chapter = index
	_current.visible = index == 0
	for i in _tabs.get_child_count():
		Kit.choose(_tabs.get_child(i), i == index)
	_fronts.visible = index == 0
	_battles.visible = index == 1
	_events.visible = index == 2
	_archive.visible = index == 3


func _battle_columns(box: HBoxContainer) -> void:
	for spec in [["会战", 0], ["结果", 68], ["我方伤亡", 78], ["敌方伤亡", 78], ["推进变化", 118]]:
		var label := Kit.column(Kit.new_label(spec[0], Kit.NOTE, Kit.MUTED, "strong"), spec[1])
		if spec[1]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		else:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(label)
	var losses := Versus.new()
	losses.custom_minimum_size.x = 95
	losses.size_flags_horizontal = Control.SIZE_FILL
	losses.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(losses)
	box.move_child(losses, 3)
	losses.modulate.a = 0.0 if box == _battle_header else 1.0


func _battle_row(_id: int) -> HBoxContainer:
	var row := Kit.hbox(8)
	_battle_columns(row)
	_layout_battle_row(row, _is_narrow())
	return row


func _show_battles(vm: MilitaryViewModel, lines: Dictionary, keys: Array, log: Array) -> void:
	var records := keys.filter(func(fid): return not lines[fid].get("last_battle", {}).is_empty())
	records.sort_custom(func(a, b): return lines[a].last_battle.days_ago < lines[b].last_battle.days_ago)
	_battle_header.visible = not records.is_empty()
	_clashes.visible = _battle_header.visible
	Kit.rows(_clashes, records, _battle_row, func(row, fid):
		var battle: Dictionary = lines[fid].last_battle
		var day := vm.published_day() - int(battle.days_ago)
		var delta := float(battle.delta_q16) * 100.0 / 65536.0
		var place := "%s　%s" % [WorldClock.date_text_for_day(day), vm.cell_name(battle.cell)]
		row.custom_minimum_size.y = 38
		row.get_child(3).display(int(battle.our_losses), int(battle.enemy_losses), "full")
		row.tooltip_text = place
		Kit.say(row.get_child(0), place)
		Kit.say(row.get_child(1), "获胜" if battle.won else "失利", Kit.OURS if battle.won else Kit.FOE)
		Kit.say(row.get_child(2), "%s 人" % Kit.heads(battle.our_losses))
		Kit.say(row.get_child(4), "%s 人" % Kit.heads(battle.enemy_losses))
		Kit.say(row.get_child(5), "%+.1f 个百分点" % delta, Kit.OURS if delta > 0 else (Kit.FOE if delta < 0 else Kit.MUTED)))
	# The event ring only has losses of the defeated army. Avoid matching by
	# date and place alone: several clashes may share a cell and day.
	var journal := log.filter(func(event): return event.type == MilitaryViewModel.EVENT_BATTLE_RESOLVED)
	_journal_title.visible = not journal.is_empty()
	_journal.visible = _journal_title.visible
	_tabs.get_child(1).visible = not records.is_empty() or not journal.is_empty()
	Kit.rows(_journal, range(journal.size()), func(_k): return Kit.wrapped("", Kit.BODY, Kit.INK),
		func(label, i):
			var event: Dictionary = journal[i]
			var scored := "　·　已计分" if not event.detail.is_empty() else ""
			Kit.say(label, "%s　%s%s" % [WorldClock.date_text_for_day(event.day), event.text, scored],
				Kit.OURS if event.team == "我方" else Kit.FOE))


func _row(fid: int) -> Button:
	var row := Kit.row()
	row.status.visible = false
	row.title.text = "战线"
	var box := row.title.get_parent() as HBoxContainer
	for spec in [["我方", 64, "own"], ["敌方", 76, "enemy"], ["战果", 56, "score"], ["命令", 72, "order"]]:
		var label := Kit.column(Kit.new_label(spec[0], Kit.NOTE, Kit.MUTED, "strong"), spec[1])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.add_child(label)
		row.set_meta(spec[2], label)
	var strength := Versus.new()
	strength.custom_minimum_size.x = 120
	strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strength.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(strength)
	box.move_child(strength, row.get_meta("enemy").get_index())
	row.set_meta("balance", strength)
	if fid:
		row.pressed.connect(func(): front_selected.emit(fid))
	else:
		strength.modulate.a = 0.0
		row.custom_minimum_size.y = 26
		row.disabled = true
		row.focus_mode = Control.FOCUS_NONE
	_layout_front_row(row, _is_narrow())
	return row


func _show_row(row: Button, line: Dictionary, title: String) -> void:
	var view: Dictionary = line.get("assessment", {})
	var head := Read.headline(line)
	var score := float(line.get("front_score_total_q16", 0)) / 65536.0
	var enemy := "未知"
	var known := String(view.get("enemy_known", "none"))
	if known in ["partial", "full"] and view.has("enemy_heads_min"):
		enemy = ("≥" if known == "partial" else "") + Kit.heads(view.enemy_heads_min)
	row.get_meta("balance").display(int(view.get("own_heads", 0)), int(view.get("enemy_heads_min", 0)), known)
	row.title.text = title
	row.tooltip_text = title + " · " + head[0] + "\n" + Read.own_text(view) + " · 敌方" + Read.enemy_text(view)
	Kit.say(row.get_meta("own"), Kit.heads(view.own_heads) if view.has("own_heads") else "—", Kit.OURS)
	Kit.say(row.get_meta("enemy"), enemy, Kit.FOE if enemy != "未知" else Kit.MUTED)
	row.title.add_theme_color_override("font_color", head[1])
	row.get_meta("score").visible = _has_score
	Kit.say(row.get_meta("score"), Read.signed_score(score) if line.has("front_score_total_q16") else "—", Kit.OURS if score > 0 else (Kit.FOE if score < 0 else Kit.MUTED))
	Kit.say(row.get_meta("order"), Read.ORDERS[int(line.order)] if line.has("order") else "—")


func refresh(vm: MilitaryViewModel, war: Dictionary, lines: Dictionary, names: Dictionary) -> void:
	if _war_id != war.id:
		_war_id = war.id
		_scroll.scroll_vertical = 0
		_select(0)
	command.refresh(vm.snapshot(), war, lines, names, vm.published_day())
	_ours.text = war.own_name
	_enemy.text = war.enemy_name
	Kit.say(_score, "战争分 " + war.score_text, Kit.OURS if war.score > 0 else (Kit.FOE if war.score < 0 else Kit.INK))
	_axis.score = war.score
	_axis.queue_redraw()
	var parts := PackedStringArray()
	for part in war.score_parts:
		parts.append("%s %s" % [part.label, part.text])
	_score.tooltip_text = "\n".join(parts)
	_score.mouse_filter = Control.MOUSE_FILTER_PASS
	Kit.rows(_summary, range(parts.size()), func(_i): return Kit.metric("military.war.score", ""),
		func(box, i):
			var part: Dictionary = war.score_parts[i]
			box.get_child(0).set_icon({"会战":"military.war.battle", "占领":"military.war.front", "伤亡":"military.army.morale"}.get(part.label, "military.war.score"))
			box.tooltip_text = parts[i]
			Kit.say(box.get_child(1), parts[i], Kit.FOE if String(part.text).begins_with("-") else Kit.INK))
	_summary.visible = not parts.is_empty()
	_aim.text = war.role
	var goal := ""
	match int(war.aim):
		0: goal = "保全本土"
		1: goal = "取得" + vm.cell_name(int(war.aim_value))
		2: goal = "吞并" + war.enemy_name
		3: goal = "索赔 %s" % str(war.aim_value)
	_progress.visible = not goal.is_empty() and not war.aim_obsolete and war.aim_progress_bp >= 0
	_aim_pct.visible = _progress.visible
	if not goal.is_empty():
		_aim.text += "　" + goal
		if war.aim_obsolete:
			_aim.text += "（已失效）"
		elif war.aim_progress_bp >= 0:
			var metric: String = ["本土控制", "已控制", "占领", "索赔接受进度"][int(war.aim)]
			_progress.display(war.aim_progress_bp / 10000.0)
			_aim_pct.text = "%s %.1f%%" % [metric, war.aim_progress_bp / 100.0]
	var keys := lines.keys()
	keys.sort()
	_empty.visible = keys.is_empty()
	_has_score = keys.any(func(fid): return lines[fid].has("front_score_total_q16"))
	_fronts.get_child(0).get_meta("score").visible = _has_score
	Kit.rows(_table, keys, _row, func(row, fid): _show_row(row, lines[fid], names.get(fid, "战线")))
	var log := vm.war_log(_war_id)
	_show_battles(vm, lines, keys, log)
	_tabs.get_child(2).visible = not log.is_empty()
	_archive.refresh(vm)
	_tabs.get_child(3).visible = _archive.visible
	_select(_chapter if _tabs.get_child(_chapter).visible else 0)
	Kit.rows(_events, range(log.size()), func(_k): return Kit.wrapped("", Kit.NOTE, Kit.MUTED),
		func(label, i): label.text = "%s　%s" % [WorldClock.date_text_for_day(int(log[i].day)), log[i].text])
