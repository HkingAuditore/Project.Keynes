extends VBoxContainer

## The roster belongs to one published war. Only the selection is a local draft.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const STRATEGIES := {0: "全面防御", 1: "稳健推进", 2: "积极进攻", 3: "全力进攻"}
const HINTS := ["守住现有战线，不主动开辟新战线。", "自动寻找战线，遇到劣势或缺粮时转入防守。",
	"主动开辟新战线，优势时强攻。", "向可达战线投入全部兵力，强攻可能造成更多伤亡。"]
var submit: Callable
var _war := 0
var _day := 0
var _due := -1
var _choice := Kit.select(148)
var _total := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _hint := Kit.wrapped("", Kit.NOTE, Kit.MUTED)
var _notice := Kit.wrapped("", Kit.NOTE, Kit.OURS)
var _restore := Kit.button("恢复自动攻防")
var _all := Kit.button("指派全部空闲军团", true)
var _pick := Kit.button("选择军团")
var _send := Kit.button("确认指派", true)
var _assigned := Kit.vbox(2)
var _pool := Kit.vbox(2)
var _available := PackedInt64Array()
var _selected := {}


func _init() -> void:
	var header := Kit.flow(8)
	add_child(header)
	for item in [_total, _choice, _all, _pick, _send, _restore]: header.add_child(item)
	add_child(_hint)
	add_child(_notice)
	add_child(_pool)
	add_child(_assigned)
	_pool.hide()
	_pick.pressed.connect(func():
		_pool.visible = not _pool.visible
		_update_pick())
	_all.pressed.connect(func(): _assign(_available))
	_send.pressed.connect(func(): _assign(PackedInt64Array(_selected.keys())))
	_choice.item_selected.connect(func(_index): _strategy())
	_restore.pressed.connect(_strategy)
	_choice.tooltip_text = "更改策略后，本场战争的战线恢复自动攻防，军团锁定不变。"


func _strategy() -> void:
	_issue(&"military.war.set_strategy", {"war_id": _war, "strategy": Kit.chosen(_choice, 1)})


func _assign(ids: PackedInt64Array) -> void:
	var sorted := ids.duplicate()
	sorted.sort()
	_issue(&"military.corps.assign_war", {"war_id": _war, "corps_ids": sorted})


func _issue(op: StringName, args: Dictionary) -> void:
	if not submit.is_valid() or _due >= 0: return
	var result: Dictionary = submit.call(op, args)
	if not result.get("ok", false):
		rejected(result.get("message", "命令未被接受"))
		return
	_due = int(result.get("effective_day", _day + 1))
	_selected.clear()
	_pool.hide()
	_update_pick()
	Kit.say(_notice, "命令已提交，等待 %s执行。" % WorldClock.date_text_for_day(_due), Kit.OURS)
	_notice.show()


func rejected(message: String) -> void:
	_due = -1
	Kit.say(_notice, message, Kit.FOE)
	_notice.show()
	_update_pick()


func _update_pick() -> void:
	_choice.disabled = _due >= 0
	_restore.disabled = _due >= 0
	_pick.disabled = _due >= 0 or _available.is_empty()
	_pick.text = "收起选择" if _pool.visible else "选择军团"
	_all.visible = not _pool.visible
	_all.disabled = _pick.disabled or _available.size() > 256
	_send.visible = _pool.visible
	_send.disabled = _selected.is_empty() or _selected.size() > 256
	_send.text = "指派所选（%d）" % _selected.size()
	for row in _assigned.get_children():
		for child in row.get_children():
			if child is Button: child.disabled = _due >= 0


func _make_member(id: int) -> HBoxContainer:
	var box := Kit.hbox(6)
	var label := Kit.wrapped("", Kit.BODY, Kit.INK)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var toggle := Kit.button("恢复自动")
	var recall := Kit.button("撤回")
	for child in [label, toggle, recall]: box.add_child(child)
	toggle.pressed.connect(func():
		var front := int(toggle.get_meta("lock_target", 0))
		if front:
			_issue(&"military.corps.assign_front", {"corps_id": id, "front_id": front})
		else:
			_assign(PackedInt64Array([id])))
	recall.pressed.connect(func(): _issue(&"military.corps.recall", {"corps_id": id}))
	return box


func refresh(snap: Dictionary, war: Dictionary, lines: Dictionary, names: Dictionary, day: int) -> void:
	_day = day
	if _war != war.id:
		_war = war.id
		_selected.clear()
		_pool.hide()
		_choice.get_popup().hide()
		_due = -1
		_notice.hide()
	if _due >= 0 and day >= _due:
		_due = -1
		_notice.hide()
	var strategy := int(war.get("strategy", 1))
	Kit.options(_choice, STRATEGIES, strategy)
	_restore.visible = lines.values().any(func(line): return line.get("manual_order", false))
	var titles := Read.corps_names(snap)
	var active := {}
	var idle := {}
	var heads := 0
	for group in snap.get("corps", []):
		if group.get("closing", false) or group.get("recalling", false): continue
		var id := int(group.id)
		var front := int(group.get("front_id", 0))
		var assigned := int(group.get("assigned_war", 0))
		var opening := int(group.get("opening", 0))
		var count := int(group.get("actual_heads", 0))
		var title := "%s  ·  %s 人" % [titles[id], Kit.heads(count)]
		if assigned == _war or lines.has(front) or (opening >> 32) == _war:
			var locked := bool(group.get("manual_front", false)) or not assigned
			var status := String(Read.corps_status(group, names)[0])
			var activity := int(group.get("activity", 0))
			if front and activity in [1, 2, 3, 4, 9]: status += " · " + Read.ACTIVITY[activity]
			if not front and not opening and count > 0 and activity == 0: status = "战略预备队"
			if activity == 8: status = "规划路线中"
			active[id] = {"title": title + "    " + ("手动 · " if locked else "自动 · ") + status,
				"locked": locked, "front": front}
			heads += count
		elif not assigned and not front and not opening and not group.get("scouting_heads", 0):
			idle[id] = title
	_available = PackedInt64Array(idle.keys())
	for id in _selected.keys():
		if not idle.has(id): _selected.erase(id)
	if idle.is_empty(): _pool.hide()
	_total.text = "参战军团 %d  ·  %s 人" % [active.size(), Kit.heads(heads)]
	_hint.text = HINTS[strategy] + (" 暂无空闲军团。" if idle.is_empty() else " 空闲 %d 个军团。" % idle.size())
	Kit.rows(_assigned, active.keys(), _make_member, func(box, id):
		box.get_child(0).text = active[id].title
		var toggle: Button = box.get_child(1)
		toggle.visible = active[id].locked or active[id].front > 0
		toggle.text = "恢复自动" if active[id].locked else "锁定战线"
		toggle.set_meta("lock_target", 0 if active[id].locked else active[id].front))
	Kit.rows(_pool, idle.keys(), func(id):
		var check := Kit.check("")
		check.toggled.connect(func(on):
			if on: _selected[id] = true
			else: _selected.erase(id)
			_update_pick())
		return check, func(check, id):
			check.text = idle[id]
			check.set_pressed_no_signal(_selected.has(id)))
	_update_pick()
