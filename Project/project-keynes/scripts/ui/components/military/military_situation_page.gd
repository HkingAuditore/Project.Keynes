extends Control

## Which line needs me, and do I attack, hold or talk? At war: fronts on the
## left, one decision card on the right. At peace: the neighbours.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const FrontCard := preload("res://scripts/ui/components/military/military_front_card.gd")
const OpenFront := preload("res://scripts/ui/components/military/military_open_front_panel.gd")
const Neighbors := preload("res://scripts/ui/components/military/military_neighbors_panel.gd")
const OverviewBar := preload("res://scripts/ui/components/military/military_war_overview_bar.gd")
const OverviewCard := preload("res://scripts/ui/components/military/military_war_overview_card.gd")
const OVERVIEW := -2
const NEW_FRONT := -1

signal peace_requested(war: int)
signal map_requested(cells: PackedInt32Array)
signal corps_requested(id: int)
var submit: Callable:
	set(value):
		submit = value
		for part in [_card, _opening, _neighbors]:
			part.submit = value
var _vm: MilitaryViewModel
var _war := 0
var _front := 0
var _narrow := false
var _collapsed_wars := {}
var _war_root := Kit.vbox(6)
var _overview_bar := OverviewBar.new()
var _at_war := UIControlParts.box_container()
var _side := Kit.vbox(4)
var _alerts := Kit.vbox(2)
var _list := UIControlParts.box_container()
var _list_area: ScrollContainer
var _overview_card := OverviewCard.new()
var _card := FrontCard.new()
var _opening := OpenFront.new()
var _neighbors := Neighbors.new()


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_war_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_war_root)
	_overview_bar.war_selected.connect(show_war)
	_overview_bar.peace_requested.connect(peace_requested.emit)
	_war_root.add_child(_overview_bar)
	_at_war.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_at_war.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_at_war.add_theme_constant_override("separation", 18)
	_war_root.add_child(_at_war)
	_neighbors.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_neighbors)
	_at_war.add_child(_side)
	_side.add_child(_alerts)
	_list.add_theme_constant_override("separation", 4)
	_list_area = Kit.scroll(_list)
	_side.add_child(_list_area)
	_at_war.add_child(_overview_card)
	_at_war.add_child(_card)
	_at_war.add_child(_opening)
	_overview_card.front_selected.connect(func(fid: int):
		_front = fid
		_card.show_details(false)
		refresh(_vm))
	_opening.map_requested.connect(map_requested.emit)
	_opening.departed.connect(func():
		_front = OVERVIEW
		refresh(_vm))
	_card.corps_requested.connect(corps_requested.emit)
	_list.vertical = true
	resized.connect(_layout)
	_layout()


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _layout() -> void:
	var narrow := _narrow or size.x < 760.0
	_at_war.vertical = narrow
	_list.vertical = not narrow
	_list_area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
	_list_area.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if narrow else ScrollContainer.SCROLL_MODE_AUTO
	_list_area.size_flags_vertical = Control.SIZE_FILL if narrow else Control.SIZE_EXPAND_FILL
	_side.custom_minimum_size.x = 0.0 if narrow else (300.0 if size.x > 1400.0 else 226.0)
	_at_war.add_theme_constant_override("separation", 10 if narrow else 18)
	for row in _list.get_children():
		row.custom_minimum_size.x = 210.0 if narrow else 0.0
		if row is MarginContainer:
			row.add_theme_constant_override("margin_left", 0 if narrow else 14)
	_card.set_wide(not narrow and size.x > 1250.0)
	_fit.call_deferred()


func _fit() -> void:
	if _card.is_visible_in_tree() and not _at_war.vertical:
		var avail := _at_war.size.y if _at_war.size.y > 0.0 else maxf(0.0, size.y - _overview_bar.get_combined_minimum_size().y - 6.0)
		_card.fit(avail)
	else:
		_card.custom_minimum_size.y = 0.0
		_card.size_flags_vertical = Control.SIZE_EXPAND_FILL


func show_war(war: int) -> void:
	if war != _war:
		_war = war
		_front = 0
	if _vm != null: refresh(_vm)


func select_front(war: int, front: int, details := false) -> void:
	_war = war
	_front = front
	_card.show_details(details)
	if _vm != null: refresh(_vm)


func begin_opening(corps := 0) -> bool:
	if _vm == null or not Read.open_front_block_for_war(_vm.snapshot(), _war).is_empty():
		return false
	if corps: _opening.choose_corps(corps)
	_front = NEW_FRONT
	refresh(_vm)
	return true


func selected() -> Array:
	return [_war, _front]


func refresh(vm: MilitaryViewModel) -> void:
	_vm = vm
	var snap := vm.snapshot()
	var wars := vm.war_cards()
	_war_root.visible = not wars.is_empty()
	_neighbors.visible = wars.is_empty()
	if wars.is_empty():
		_war = 0
		_front = 0
		_neighbors.refresh(vm)
		return
	var war: Dictionary = {}
	for row in wars:
		if row.id == _war: war = row
	if war.is_empty():
		war = wars[0]
		_front = 0
	_war = war.id
	_overview_bar.refresh(war, wars)
	var names := Read.front_names(vm)
	var corps_names := Read.corps_names(snap)
	var all_lines := {}
	for line in snap.get("fronts", []):
		var wid := int(line.war_id)
		if not all_lines.has(wid): all_lines[wid] = {}
		all_lines[wid][int(line.front_id)] = line
	var lines: Dictionary = all_lines.get(_war, {})
	var block := Read.open_front_block_for_war(snap, _war)
	if (_front == NEW_FRONT and not block.is_empty()) or (_front != NEW_FRONT and _front != OVERVIEW and not lines.has(_front)):
		_front = _worst(lines) if not lines.is_empty() else OVERVIEW
	_show_alerts(vm, names, corps_names)
	_show_list(wars, all_lines, names, snap)
	_card.visible = lines.has(_front)
	_opening.visible = _front == NEW_FRONT
	_overview_card.visible = not _card.visible and not _opening.visible
	if _card.visible:
		_card.refresh(vm, lines[_front], names, corps_names)
	elif _opening.visible:
		_opening.refresh(vm, _war, corps_names)
	else:
		_overview_card.refresh(vm, war, lines, names)
	_layout()


## Open on the line that needs a decision most.
static func _worst(lines: Dictionary) -> int:
	var rank := {"weak": 2, "behind": 3, "even": 4, "unknown": 5, "ahead": 6, "strong": 7}
	var best := 0
	var worst := 99
	for id in lines:
		var line: Dictionary = lines[id]
		var food := Read.ration_share(line)
		var level: int = 8 if not line.get("active", false) else (0 if line.get("uncovered", false)
			else (1 if food >= 0.0 and food < 0.5 else rank[line.get("assessment", {}).get("verdict", "unknown")]))
		if level < worst or (level == worst and id < best):
			worst = level
			best = id
	return best


func _show_alerts(vm: MilitaryViewModel, names: Dictionary, corps_names: Dictionary) -> void:
	var items := Read.alerts(vm, _war, names, corps_names)
	_alerts.visible = not items.is_empty()
	Kit.rows(_alerts, range(items.size()), func(_key):
			var row := Kit.row()
			row.custom_minimum_size.y = maxf(32.0, Kit.TouchUI.units(36.0))
			row.pressed.connect(func():
				var item: Dictionary = row.get_meta("item")
				if item.kind == "corps": corps_requested.emit(item.id)
				else: select_front(item.war, item.id))
			return row,
		func(row, index: int):
			row.set_meta("item", items[index])
			row.show_row(items[index].text, "！", Kit.FOE if items[index].level > 1 else Kit.WARN, false))


func _show_list(wars: Array, all_lines: Dictionary, names: Dictionary, snap: Dictionary) -> void:
	var narrow := _narrow or size.x < 760.0
	var war_by_id := {}
	var keys: Array = []
	for w in wars:
		var wid := int(w.id)
		war_by_id[wid] = w
		keys.append("war:%d" % wid)
		if _collapsed_wars.get(wid, false):
			continue
		var wlines: Dictionary = all_lines.get(wid, {})
		var line_keys := wlines.keys()
		line_keys.sort()
		for fid in line_keys:
			keys.append("front:%d:%d" % [wid, fid])
		keys.append("new:%d" % wid)
	Kit.rows(_list, keys, func(key: String):
			var row := Kit.row()
			var parts := key.split(":")
			var kind := parts[0]
			var wid := int(parts[1])
			if kind == "war":
				row.pressed.connect(func():
					if _war == wid and _front == OVERVIEW:
						_collapsed_wars[wid] = not bool(_collapsed_wars.get(wid, false))
					else:
						_war = wid
						_front = OVERVIEW
						_collapsed_wars[wid] = false
					_card.show_details(false)
					refresh(_vm))
				return row
			var fid := NEW_FRONT if kind == "new" else int(parts[2])
			row.pressed.connect(func():
				_war = wid
				_front = fid
				_card.show_details(false)
				refresh(_vm))
			var wrap := MarginContainer.new()
			wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wrap.add_theme_constant_override("margin_left", 0 if narrow else 14)
			wrap.add_child(row)
			wrap.set_meta("row", row)
			return wrap,
		func(node, key: String):
			var parts := key.split(":")
			var kind := parts[0]
			var wid := int(parts[1])
			var wlines: Dictionary = all_lines.get(wid, {})
			if kind == "war":
				var w: Dictionary = war_by_id[wid]
				var collapsed := bool(_collapsed_wars.get(wid, false))
				var glyph := "▸ " if collapsed else "▾ "
				var sc := float(w.get("war_score_q16", 0)) / 65536.0
				node.show_row(glyph + "对 %s 之战" % String(w.get("enemy", "")),
					"总览 · %d 条战线 · %s" % [wlines.size(), Read.signed_score(sc)],
					Kit.INK, wid == _war and _front == OVERVIEW)
				return
			var row = node.get_meta("row")
			if kind == "new":
				var wblock := Read.open_front_block_for_war(snap, wid)
				row.show_row("＋ 开辟新战线", wblock, Kit.MUTED, wid == _war and _front == NEW_FRONT, not wblock.is_empty())
			else:
				var fid := int(parts[2])
				var line: Dictionary = wlines[fid]
				var head := Read.headline(line)
				var push_pct := clampi(roundi(float(line.get("push_q16", 32768)) * 100.0 / 65536.0), 0, 100)
				var sc := float(line.get("front_score_total_q16", 0)) / 65536.0
				var subtitle := "%s · %d/%d · %s" % [head[0], push_pct, 100 - push_pct, Read.signed_score(sc)]
				row.show_row(names[fid], subtitle, head[1], wid == _war and fid == _front))


## True when the click belonged to the stretch picker.
func pick_map_cell(cell: int) -> bool:
	return is_visible_in_tree() and _opening.visible and _opening.pick_cell(cell)


func rejected(id: StringName, text: String) -> void:
	match id:
		&"military.war.declare": _neighbors.rejected(text)
		&"military.corps.open_front": _opening.rejected(text)
		_: _card.rejected(text)


func can_go_back() -> bool:
	return _front == NEW_FRONT or (_neighbors.visible and _neighbors.can_go_back())


func back() -> bool:
	if _neighbors.visible:
		return _neighbors.back()
	if _front == NEW_FRONT:
		_front = 0
		refresh(_vm)
		return true
	return false
