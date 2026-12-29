extends VBoxContainer

## How many more can I feed and arm, and what is running out? Mobilisation on
## top; below it supplies and training, or one of the two detail lists.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const MODES := [[0, "常备"], [3, "战时动员"]]
const ICONS := ["military.supply.ration", "military.supply.fodder", "military.good.ammunition",
	"military.supply.fuel", "military.supply.maintenance"]
const RULES := [
	["auto_retrain", "自动训练", "", &"military.config.auto_retrain"],
	["levy_enabled", "缺员征召", "", &"military.force.set_levy"],
	["auto_discharge", "超编退伍", "", &"military.force.set_auto_discharge"],
]

signal cell_requested(cell: int)
var submit: Callable
var _vm: MilitaryViewModel
var _pick := -1
var _view := ""
var _sent := {}  # key -> [value, first day it can show]
var _title := Kit.new_label("动员", Kit.TITLE, Kit.INK, "title")
var _now := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _mob_note := Kit.new_label("", Kit.NOTE, Kit.MUTED)
var _tiers := UIControlParts.grid_container()
var _tier_buttons: Array[Button] = []
var _ask := Kit.hbox(12)
var _ask_text := Kit.wrapped("", Kit.BODY, Kit.INK)
var _confirm := Kit.button("确认动员", true)
var _cancel := Kit.button("取消")
var _split := UIControlParts.box_container()
var _goods_box := Kit.vbox(4)
var _goods := Kit.vbox(4)
var _goods_note := Kit.wrapped("", Kit.BODY, Kit.MUTED)
var _school := Kit.vbox(8)
var _barracks_box := Kit.vbox(6)
var _barracks := Kit.vbox(0)
var _rules_box := Kit.vbox(8)
var _rules_area: ScrollContainer
var _rules := {}
var _reserve := Kit.select(120)
var _manning := Kit.Gauge.new(90)
var _show_barracks := Kit.button("兵营明细")
var _show_rules := Kit.button("高级条例")
var _note := Kit.wrapped("", Kit.BODY, Kit.MUTED)


class Tier extends Button:
	var labels: Array[Label] = []

	func _init() -> void:
		custom_minimum_size = Vector2(150, 88)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		clip_contents = true
		var block := UIControlParts.v_box_container()
		block.set_anchors_preset(Control.PRESET_FULL_RECT)
		block.offset_left = 14
		block.alignment = BoxContainer.ALIGNMENT_CENTER
		block.mouse_filter = Control.MOUSE_FILTER_IGNORE
		block.add_theme_constant_override("separation", 0)
		add_child(block)
		for size in [Kit.BODY, Kit.VALUE, Kit.NOTE]:
			var label := Kit.new_label("", size, Kit.INK, "body" if size == Kit.NOTE else "strong")
			block.add_child(label)
			labels.append(label)

	func display(texts: Array, on: bool, preview: bool) -> void:
		var paper := Kit.paper(Kit.INK if on else Color("fbf3dd"), 4)
		paper.border_color = Kit.INK if on or preview else Color(Kit.INK, 0.38)
		paper.set_border_width_all(3 if preview else 1)
		for state in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(state, paper)
		for index in 3:
			Kit.say(labels[index], texts[index], Color(Kit.PAPER if on else Kit.INK, 0.82 if index == 2 else 1.0))


func _init() -> void:
	add_theme_constant_override("separation", 9)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var head := Kit.hbox(14)
	head.add_child(MilitaryPaperStyle.sticker("military.army.organization", 32))
	head.add_child(_title)
	head.add_child(_now)
	head.add_child(_manning)
	head.add_child(_mob_note)
	add_child(head)
	_tiers.columns = 2
	_tiers.add_theme_constant_override("h_separation", 10)
	_tiers.add_theme_constant_override("v_separation", 8)
	for mode in MODES:
		var tier: int = mode[0]
		var item := Tier.new()
		item.pressed.connect(func():
			var active := _current() > 0
			_pick = tier if (tier > 0) != active else -1
			_show())
		_tiers.add_child(item)
		_tier_buttons.append(item)
	add_child(_tiers)
	_ask.add_child(_ask_text)
	_ask.add_child(_cancel)
	_ask.add_child(_confirm)
	_cancel.pressed.connect(func():
		_pick = -1
		_show())
	_confirm.pressed.connect(func():
		if _send("mobilization", _pick, &"military.set_mobilization", {"tier": _pick}): _pick = -1
		_show())
	add_child(_ask)
	add_child(Kit.Rule.new())
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", 40)
	add_child(_split)
	for box in [_goods_box, _school, _barracks_box]:
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_split.add_child(box)
	_rules_area = Kit.scroll(_rules_box)
	_split.add_child(_rules_area)
	_goods_box.add_child(Kit.new_label("军需", Kit.TITLE, Kit.INK, "title"))
	_goods_box.add_child(_goods)
	_goods_box.add_child(_goods_note)
	_school.add_child(Kit.new_label("训练与兵营", Kit.TITLE, Kit.INK, "title"))
	for key in ["military.plan.training", "military.supply.equipment", "military.unit.legionary", "military.building.barracks"]:
		var pair := Kit.pair()
		pair.custom_minimum_size.y = 38
		pair.add_child(MilitaryPaperStyle.sticker(key, 32))
		pair.move_child(pair.get_child(2), 0)
		_school.add_child(pair)
	Kit.illustrate(_show_barracks, &"military.building.barracks")
	Kit.illustrate(_show_rules, &"military.plan.quality")
	_barracks_box.size_flags_stretch_ratio = 1.4
	_barracks_box.add_child(Kit.new_label("兵营明细", Kit.TITLE, Kit.INK, "title"))
	_barracks_box.add_child(Kit.scroll(_barracks))
	_build_rules()
	var foot := Kit.hbox(10)
	for item in [_show_barracks, _show_rules]:
		item.toggle_mode = true
		foot.add_child(item)
	foot.add_child(_note)
	add_child(foot)
	_show_barracks.toggled.connect(func(on): _open("barracks" if on else ""))
	_show_rules.toggled.connect(func(on): _open("rules" if on else ""))
	resized.connect(_layout)


func _build_rules() -> void:
	_rules_box.add_child(Kit.new_label("高级条例", Kit.TITLE, Kit.INK, "title"))
	var top := Kit.flow(40)
	_rules_box.add_child(top)
	var stock := Kit.hbox(8)
	stock.add_child(Kit.new_label("军需储备", Kit.BODY, Kit.INK, "strong"))
	stock.add_child(_reserve)
	_reserve.item_selected.connect(func(index):
		var tier := int(_reserve.get_item_metadata(index))
		_send("reserve_policy", tier, &"military.policy.set_reserve", {"tier": tier})
		_show())
	top.add_child(stock)
	for rule in RULES:
		var line := Kit.hbox(8)
		var box := Kit.check(rule[1])
		box.custom_minimum_size.x = 130
		box.toggled.connect(func(on):
			_send(rule[0], on, rule[3], {"enabled": on})
			_show())
		line.add_child(box)
		if not String(rule[2]).is_empty():
			line.add_child(Kit.wrapped(rule[2], Kit.BODY, Kit.MUTED))
		_rules_box.add_child(line)
		_rules[rule[0]] = box


func _open(view: String) -> void:
	_view = view
	_show_barracks.set_pressed_no_signal(view == "barracks")
	_show_rules.set_pressed_no_signal(view == "rules")
	_layout()


## Tall windows have room for both; short ones swap the lists in.
func _layout() -> void:
	var narrow := size.x < 760.0 or ViewportProfile.is_portrait(self)
	var roomy := size.x > 1400.0
	_tiers.columns = 1 if narrow else 2
	_split.vertical = narrow
	_goods_box.visible = _view.is_empty() or roomy
	_school.visible = _view.is_empty() or roomy
	_barracks_box.visible = _view == "barracks"
	_rules_area.visible = _view == "rules"
	for line in _barracks.get_children():
		_layout_barracks_row(line, narrow)


func _layout_barracks_row(line: HBoxContainer, narrow: bool) -> void:
	line.add_theme_constant_override("separation", 6 if narrow else 10)
	(line.get_child(0) as Control).custom_minimum_size.x = 104.0 if narrow else 150.0
	(line.get_child(1) as Control).custom_minimum_size.x = 106.0 if narrow else 150.0
	(line.get_child(3) as Control).custom_minimum_size.x = 76.0 if narrow else 96.0


func _current() -> int:
	return int(_value("mobilization", 0))


func _value(key: String, fallback) -> Variant:
	return _sent[key][0] if _sent.has(key) else _vm.snapshot().get(key, fallback)


func _send(key: String, value, op: StringName, args: Dictionary) -> bool:
	var result: Dictionary = submit.call(op, args)
	if result.get("ok", false):
		_sent[key] = [value, int(result.get("effective_day", _vm.published_day() + 1))]
		Kit.say(_note, "", Kit.MUTED)
		return true
	rejected(String(result.get("message", "")))
	return false


func rejected(text: String) -> void:
	_sent.clear()
	Kit.say(_note, "未执行：" + text if not text.is_empty() else "没能下达，请重试", Kit.FOE)
	if _vm != null: _show()


func refresh(vm: MilitaryViewModel) -> void:
	_vm = vm
	var waiting := not _sent.is_empty()
	for key in _sent.keys():
		if vm.published_day() >= _sent[key][1]: _sent.erase(key)
	if waiting and _sent.is_empty(): _note.text = ""
	_show()


func _conscript_quota(snap: Dictionary) -> int:
	var units: Array = _vm.catalog().get("units", [])
	var total := 0
	for row in snap.get("corps", []):
		if row.get("closing", false): continue
		var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
		for i in range(0, pairs.size(), 2):
			var u := int(pairs[i])
			if u >= 0 and u < units.size() and bool(units[u].get("mobilized", false)):
				total += int(pairs[i + 1])
	return total


func _show() -> void:
	var snap := _vm.snapshot()
	var at_war: bool = not snap.get("wars", []).is_empty()
	_title.text = "战时体制" if at_war else ("复员中" if snap.get("demobilizing", false) else "和平体制")
	var have := int(snap.get("soldiers_total", 0))
	var target := int(snap.get("effective_target", 0))
	_now.text = "%s / %s 人" % [Kit.heads(have), Kit.heads(target)]
	_manning.visible = target > 0
	_manning.display(float(have) / maxi(1, target))
	_mob_note.text = "按预算" if int(snap.get("target_mode", 0)) == 1 else ("定额" if int(snap.get("target_value", 0)) > 0 else "按编制")
	_mob_note.mouse_filter = Control.MOUSE_FILTER_PASS
	_mob_note.tooltip_text = "平时 / 战时\n民兵　0% / 100%\n征召　50% / 100%\n常备　100% / 100%"
	_tiers.visible = false
	_pick = -1
	_ask.visible = false
	_show_goods(snap)
	_show_school(snap)
	_show_barracks_rows(snap)
	for key in _rules: _rules[key].set_pressed_no_signal(bool(_value(key, false)))
	var stock := {}
	var days: PackedInt32Array = snap.get("reserve_options", PackedInt32Array())
	for tier in days.size(): stock[tier] = "%d 天" % days[tier]
	_reserve.get_parent().visible = not stock.is_empty()
	Kit.options(_reserve, stock, int(_value("reserve_policy", 0)))
	_layout()


## Lowest fulfillment first. Show each active supply class's daily need and fulfillment.
func _show_goods(snap: Dictionary) -> void:
	var why := {}
	for line in snap.get("fronts", []):
		for flow in line.get("supply_flow", []):
			for code in flow.get("reasons", {}):
				var sums: Dictionary = why.get_or_add(int(flow.class_id), {})
				sums[code] = int(sums.get(code, 0)) + int(flow.reasons[code])
	var rows := {}
	for row in snap.get("reserve_coverage", []):
		if int(row.get("daily_need", 0)) > 0:
			rows[int(row.class_id)] = row
	var keys := rows.keys()
	keys.sort_custom(func(a, b):
		var ra: Dictionary = rows[a]
		var rb: Dictionary = rows[b]
		var lhs := clampf(float(ra.fulfilled) / float(ra.daily_need), 0.0, 1.0)
		var rhs := clampf(float(rb.fulfilled) / float(rb.daily_need), 0.0, 1.0)
		if lhs != rhs: return lhs < rhs
		return a < b)
	Kit.rows(_goods, keys, func(cls: int):
			var line := Kit.hbox(10)
			line.custom_minimum_size.y = 38
			line.add_child(MilitaryPaperStyle.sticker(ICONS[mini(cls, ICONS.size() - 1)], 32))
			line.add_child(Kit.column(Kit.new_label(Read.SUPPLY[cls], Kit.BODY, Kit.INK, "strong"), 54))
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.INK, "strong"), 80))
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.INK, "strong"), 48))
			var reason := Kit.new_label("", Kit.BODY, Kit.MUTED)
			reason.custom_minimum_size.x = 72
			line.add_child(reason)
			line.add_child(Kit.Gauge.new(48))
			line.move_child(line.get_child(5), 3)
			return line,
		func(line: Control, cls: int):
			var row: Dictionary = rows[cls]
			var need := int(row.daily_need)
			var met := int(row.fulfilled)
			var short := met < need
			var pct := clampi(floori(100.0 * float(met) / float(need)), 0, 100)
			var daily := UITokens.format_compact_number_cn(float(need) / MilitaryViewModel.GOODS_SCALE, 3)
			Kit.say(line.get_child(2), "每日 %s" % daily, Kit.INK)
			var ink := Kit.FOE if pct < 50 else (Kit.WARN if short else Kit.OURS)
			line.get_child(3).display(float(met) / need, ink)
			Kit.say(line.get_child(4), "%d%%" % pct, ink)
			var worst := ""
			if short:
				for code in why.get(cls, {}):
					if worst.is_empty() or why[cls][code] > why[cls][worst]: worst = code
			Kit.say(line.get_child(5), Read.SHORTAGES.get(worst, ""), Kit.MUTED))
	_goods_note.text = ""
	_goods_note.visible = false


func _show_school(snap: Dictionary) -> void:
	var waiting := 0
	var soonest := -1
	var ready := 0
	for order in snap.get("training", []):
		if order.days_done == order.days_total:
			ready += int(order.count)
			continue
		if not order.equipment_ready: waiting += int(order.count)
		else:
			var left := maxi(0, int(order.days_total) - int(order.days_done))
			soonest = left if soonest < 0 else mini(soonest, left)
	var training := maxi(0, int(snap.get("soldiers_training", 0)) - ready)
	var open := 0
	for row in snap.get("barracks", []): open += int(row.open)
	var posts := int(snap.get("post_count", 0))
	var pairs := [["训练中", "%s 人" % Kit.heads(training) + (" · 最快 %d 天" % soonest if soonest >= 0 else ""), Kit.INK],
		["等待装备", "%s 人" % Kit.heads(waiting) if waiting else "", Kit.WARN],
		["完训待入伍", "%s 人" % Kit.heads(ready) if ready else "", Kit.INK],
		["兵营空位", "%s / %s" % [Kit.heads(open), Kit.heads(posts)] if posts else "还没有兵营", Kit.INK if posts else Kit.WARN]]
	for index in pairs.size():
		var row = _school.get_child(index + 1)
		row.show_pair(pairs[index][0], pairs[index][1], pairs[index][2])
		row.visible = not String(pairs[index][1]).is_empty()


func _show_barracks_rows(snap: Dictionary) -> void:
	var rows := {}
	for row in _vm.barracks_rows(snap.get("barracks", [])): rows[int(row.cell)] = row
	_show_barracks.disabled = rows.is_empty()
	if rows.is_empty() and _view == "barracks": _open("")
	Kit.rows(_barracks, rows.keys(), func(cell: int):
			var line := Kit.hbox(10)
			line.custom_minimum_size.y = 42
			var place := Kit.button("")
			place.flat = true
			place.alignment = HORIZONTAL_ALIGNMENT_LEFT
			place.clip_text = true
			place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			place.custom_minimum_size.x = 150
			place.pressed.connect(func(): cell_requested.emit(cell))
			line.add_child(place)
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.INK), 150))
			var status := Kit.new_label("", Kit.BODY, Kit.MUTED)
			status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			line.add_child(status)
			var pause := Kit.button("")
			pause.pressed.connect(func():
				var on: bool = not pause.get_meta("paused", false)
				_send("barracks_%d" % cell, on, &"military.barracks.pause", {"cell": cell, "paused": on})
				_show())
			line.add_child(pause)
			_layout_barracks_row(line, size.x < 760.0 or ViewportProfile.is_portrait(self))
			return line,
		func(line: Control, cell: int):
			var row: Dictionary = rows[cell]
			var paused := bool(_sent["barracks_%d" % cell][0]) if _sent.has("barracks_%d" % cell) else bool(row.paused)
			line.get_child(0).text = row.name
			line.get_child(1).text = "%s / %s 个名额" % [Kit.heads(row.present), Kit.heads(row.posts)]
			Kit.say(line.get_child(2), "失修" if row.disrepair else ("暂停招募" if paused else "招募中"), Kit.FOE if row.disrepair else Kit.MUTED)
			var pause: Button = line.get_child(3)
			pause.set_meta("paused", paused)
			pause.text = "恢复招募" if paused else "暂停招募")


func back() -> bool:
	if _pick >= 0:
		_pick = -1
		_show()
		return true
	if _view.is_empty():
		return false
	_open("")
	return true
