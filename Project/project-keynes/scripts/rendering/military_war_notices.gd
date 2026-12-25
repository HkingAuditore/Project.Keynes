extends RefCounted
## 把相邻两次已发布快照的差别整理成当日战报。只用前台拿到的数据：玩家自己的
## 战线行和控制者表。首帧（开局、读档、换视角）只记基线，不补播旧事。

const KEEP_DAYS := 5

var _day := -1
var _player := -1
var _at_war := false
var _control := {}
var _battles := {}


func reset() -> void:
	_day = -1


## 返回 {} 表示没有新事；否则 {player, battles:[{cell, toward, won, ours, enemy}],
## captures:[{cell, from, slot, gained}]}。toward/from 是相邻格，取不到为 -1。
func observe(day: int, player: int, front_map: Dictionary, control_cells: PackedInt32Array,
		control_slots: PackedInt32Array, owners: PackedInt32Array,
		neighbors: PackedInt32Array) -> Dictionary:
	if player < 0 or day < 0:
		reset()
		return {}
	var baseline := _day < 0 or player != _player or day < _day
	if baseline:
		_battles.clear()
	var control := {}
	for i in mini(control_cells.size(), control_slots.size()):
		control[control_cells[i]] = control_slots[i]

	var battles := []
	var cells: PackedInt32Array = front_map.get("battle_cell", PackedInt32Array())
	for i in cells.size():
		var cell := cells[i]
		if cell < 0:
			continue
		var key := Vector2i(cell, day - int(front_map.battle_age[i]))
		if not baseline and not _battles.has(key):
			battles.append({"cell": cell, "toward": _across(cell, player, control, owners, neighbors),
				"won": int(front_map.battle_won[i]) != 0, "ours": int(front_map.battle_our_losses[i]),
				"enemy": int(front_map.battle_enemy_losses[i])})
		_battles[key] = true
	for key in _battles.keys():
		if day - key.y > KEEP_DAYS:
			_battles.erase(key)

	var at_war: bool = not front_map.get("id", PackedInt64Array()).is_empty()
	var captures := []
	# 和约割地也会改控制者表；只在交战时把变化算作占领。
	if not baseline and (at_war or _at_war):
		var changed := control.duplicate()
		changed.merge(_control)
		for cell in changed:
			if cell < 0 or cell >= owners.size():
				continue
			var before: int = _control.get(cell, owners[cell])
			var after: int = control.get(cell, owners[cell])
			if before == after or (before != player and after != player and owners[cell] != player):
				continue
			var from := -1
			for dir in 6:
				var next := _neighbor(neighbors, cell, dir)
				if next >= 0 and next < owners.size() and int(control.get(next, owners[next])) == after:
					from = next
					break
			captures.append({"cell": cell, "from": from, "slot": after, "gained": after == player})

	_day = day
	_player = player
	_at_war = at_war
	_control = control
	if battles.is_empty() and captures.is_empty():
		return {}
	return {"player": player, "battles": battles, "captures": captures}


## 会战格对面的敌方（或我方）相邻格，用来定冲锋方向。
static func _across(cell: int, player: int, control: Dictionary, owners: PackedInt32Array,
		neighbors: PackedInt32Array) -> int:
	if cell >= owners.size():
		return -1
	var here: int = control.get(cell, owners[cell])
	for dir in 6:
		var next := _neighbor(neighbors, cell, dir)
		if next < 0 or next >= owners.size():
			continue
		var there: int = control.get(next, owners[next])
		if there != here and there >= 0 and (there == player or here == player):
			return next
	return -1


static func _neighbor(neighbors: PackedInt32Array, cell: int, dir: int) -> int:
	var index := cell * 6 + dir
	return neighbors[index] if index >= 0 and index < neighbors.size() else -1
