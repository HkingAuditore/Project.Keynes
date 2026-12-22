extends VBoxContainer

## How many more can I feed and arm, and what is running out? Mobilisation on
## top; below it supplies and training, or one of the two detail lists.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const TIERS := ["常备", "局部动员", "全国动员", "极限动员"]
const ICONS := ["military.supply.ration", "military.supply.fodder", "military.good.ammunition",
	"military.supply.fuel", "military.supply.maintenance"]
const RULES := [
	["auto_retrain", "自动换装", "有更好的装备时自动改训", &"military.config.auto_retrain"],
	["levy_enabled", "缺员征召", "缺员时从居民里强制征召", &"military.force.set_levy"],
	["auto_discharge", "超编退伍", "超过目标人数时让多余的人回家", &"military.force.set_auto_discharge"],
]

signal cell_requested(cell: int)
var submit: Callable
var _vm: MilitaryViewModel
var _pick := -1
var _view := ""
var _sent := {}  # key -> [value, first day it can show]
var _title := Kit.new_label("动员", Kit.TITLE, Kit.INK, "title")
var _now := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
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
var _quality: Array[Button] = []
var _rules := {}
var _reserve := Kit.select(120)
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
	head.add_child(_title)
	head.add_child(_now)
	add_child(head)
	_tiers.columns = 4
	_tiers.add_theme_constant_override("h_separation", 10)
	_tiers.add_theme_constant_override("v_separation", 8)
	for tier in TIERS.size():
		var item := Tier.new()
		item.pressed.connect(func():
			_pick = tier if tier != _current() else -1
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
	for _index in 4: _school.add_child(Kit.pair())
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
	var gear := Kit.hbox(8)
	gear.add_child(Kit.column(Kit.new_label("采购装备", Kit.BODY, Kit.INK, "strong"), 100))
	for policy in 2:
		var item := Kit.button(["优先品质", "优先省钱"][policy])
		item.pressed.connect(func():
			_send("quality_policy", policy, &"military.config.set_quality_policy", {"policy": policy})
			_show())
		gear.add_child(item)
		_quality.append(item)
	var top := Kit.flow(40)
	top.add_child(gear)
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
	_tiers.columns = 2 if narrow else 4
	_split.vertical = narrow
	_goods_box.visible = _view.is_empty() or roomy
	_school.visible = _view.is_empty() or roomy
	_barracks_box.visible = _view == "barracks"
	_rules_area.visible = _view == "rules"


func _current() -> int:
	return int(_value("mobilization", 0))


func _value(key: String, fallback) -> Variant:
	return _sent[key][0] if _sent.has(key) else _vm.snapshot().get(key, fallback)


func _send(key: String, value, op: StringName, args: Dictionary) -> bool:
	var result: Dictionary = submit.call(op, args)
	if result.get("ok", false):
		_sent[key] = [value, int(result.get("effective_day", _vm.published_day() + 1))]
		Kit.say(_note, "已下令，次日生效", Kit.MUTED)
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


func _show() -> void:
	var snap := _vm.snapshot()
	var tiers: Array = snap.get("mobilization_preview", [])
	var current := _current()
	var policy: bool = tiers.size() == TIERS.size()
	_now.text = ("复员中 · " if snap.get("demobilizing", false) else "") + "现有 %s 人" % Kit.heads(snap.get("soldiers_total", 0))
	_tiers.visible = policy
	if not policy or _pick == current: _pick = -1
	if policy:
		var each := int(snap.get("per_soldier_cost", 0))
		for tier in TIERS.size():
			_tier_buttons[tier].display([TIERS[tier] + (" · 当前" if tier == current else ""), "%s 人" % Kit.heads(tiers[tier].target),
				"每日 %s" % MilitaryViewModel._money_text(int(tiers[tier].target) * each) if each > 0 else ""], tier == current, tier == _pick)
	_ask.visible = _pick >= 0
	if _pick >= 0:
		var row: Dictionary = tiers[_pick]
		var parts := PackedStringArray()
		if int(row.recruits) > 0: parts.append("征召 %s 人" % Kit.heads(row.recruits))
		if int(row.employed) > 0: parts.append("其中 %s 人在职" % Kit.heads(row.employed))
		if int(row.release) > 0: parts.append("复员 %s 人" % Kit.heads(row.release))
		parts.append("每日军费 %s" % Kit.signed(MilitaryViewModel.money(row.daily_cost_delta), 1))
		if int(row.get("training_days", 0)) > 0 and int(row.recruits) > 0: parts.append("约 %d 天练成" % row.training_days)
		var lacks := PackedStringArray()
		for risk in [["posts_short", "兵营"], ["cash_short", "军费"], ["ration_short", "口粮"]]:
			if row[risk[0]]: lacks.append(risk[1])
		if not lacks.is_empty(): parts.append("、".join(lacks) + "不够")
		Kit.say(_ask_text, " · ".join(parts), Kit.WARN if not lacks.is_empty() else Kit.INK)
	_show_goods(snap)
	_show_school(snap)
	_show_barracks_rows(snap)
	for index in 2: Kit.choose(_quality[index], index == int(_value("quality_policy", 0)))
	for key in _rules: _rules[key].set_pressed_no_signal(bool(_value(key, false)))
	var stock := {}
	var days: PackedInt32Array = snap.get("reserve_options", PackedInt32Array())
	for tier in days.size(): stock[tier] = "%d 天" % days[tier]
	_reserve.get_parent().visible = not stock.is_empty()
	Kit.options(_reserve, stock, int(_value("reserve_policy", 0)))
	_layout()


## Shortest supply first. Goods with plenty left are only counted.
func _show_goods(snap: Dictionary) -> void:
	var why := {}
	for line in snap.get("fronts", []):
		for flow in line.get("supply_flow", []):
			for code in flow.get("reasons", {}):
				var sums: Dictionary = why.get_or_add(int(flow.class_id), {})
				sums[code] = int(sums.get(code, 0)) + int(flow.reasons[code])
	var rows := {}
	var fine := PackedStringArray()
	for row in snap.get("reserve_coverage", []):
		var short: bool = int(row.fulfilled) < int(row.daily_need)
		if not short and int(row.least_days) >= int(snap.get("reserve_target_days", 5)):
			fine.append(Read.SUPPLY[row.class_id])
		else:
			rows[int(row.class_id)] = row
	var keys := rows.keys()
	keys.sort_custom(func(a, b): return [int(rows[a].least_days), a] < [int(rows[b].least_days), b])
	Kit.rows(_goods, keys, func(cls: int):
			var line := Kit.hbox(10)
			line.custom_minimum_size.y = 38
			line.add_child(MilitaryPaperStyle.sticker(ICONS[mini(cls, ICONS.size() - 1)], 32))
			line.add_child(Kit.column(Kit.new_label(Read.SUPPLY[cls], Kit.BODY, Kit.INK, "strong"), 70))
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.INK, "strong"), 130))
			var reason := Kit.new_label("", Kit.BODY, Kit.MUTED)
			line.add_child(reason)
			return line,
		func(line: Control, cls: int):
			var row: Dictionary = rows[cls]
			var left := int(row.least_days)
			var short: bool = int(row.fulfilled) < int(row.daily_need)
			Kit.say(line.get_child(2), "今天就缺" if left <= 0 else "够用 %d 天" % left, Kit.FOE if left <= 2 else (Kit.WARN if left <= 6 or short else Kit.INK))
			var worst := ""
			for code in why.get(cls, {}):
				if worst.is_empty() or why[cls][code] > why[cls][worst]: worst = code
			Kit.say(line.get_child(3), Read.SHORTAGES.get(worst, "最少的是%s" % _vm.cell_name(int(row.weakest_cell)) if int(row.get("weakest_cell", -1)) >= 0 else ""), Kit.MUTED))
	_goods_note.text = "、".join(fine) + ("都充足" if fine.size() > 1 else "充足") if not fine.is_empty() else ("现在没有军需消耗" if rows.is_empty() else "")
	_goods_note.visible = not _goods_note.text.is_empty()


func _show_school(snap: Dictionary) -> void:
	var waiting := 0
	var soonest := -1
	for order in snap.get("training", []):
		if not order.equipment_ready: waiting += int(order.count)
		else:
			var left := maxi(0, int(order.days_total) - int(order.days_done))
			soonest = left if soonest < 0 else mini(soonest, left)
	var training := int(snap.get("soldiers_training", 0))
	var open := 0
	for row in snap.get("barracks", []): open += int(row.open)
	var posts := int(snap.get("post_count", 0))
	var pairs := [["训练中", "%s 人" % Kit.heads(training) + (" · 最快 %d 天" % soonest if soonest >= 0 else ""), Kit.INK],
		["等待装备", "%s 人" % Kit.heads(waiting) if waiting else "", Kit.WARN],
		["等待入伍", "%s 人" % Kit.heads(snap.get("enlisting_heads", 0)) if int(snap.get("enlisting_heads", 0)) else "", Kit.INK],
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
			place.custom_minimum_size.x = 150
			place.pressed.connect(func(): cell_requested.emit(cell))
			line.add_child(place)
			line.add_child(Kit.column(Kit.new_label("", Kit.BODY, Kit.INK), 150))
			var status := Kit.new_label("", Kit.BODY, Kit.MUTED)
			status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(status)
			var pause := Kit.button("")
			pause.pressed.connect(func():
				var on: bool = not pause.get_meta("paused", false)
				_send("barracks_%d" % cell, on, &"military.barracks.pause", {"cell": cell, "paused": on})
				_show())
			line.add_child(pause)
			return line,
		func(line: Control, cell: int):
			var row: Dictionary = rows[cell]
			var paused := bool(_sent["barracks_%d" % cell][0]) if _sent.has("barracks_%d" % cell) else bool(row.paused)
			line.get_child(0).text = row.name
			line.get_child(1).text = "%s / %s 人" % [Kit.heads(row.present), Kit.heads(row.posts)]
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
