extends Node2D
## z=10 战事反馈层：会战弹窗与冲锋、占领扫色、被占地块上的旗。
## 只画交给它的已发布战报；没有进行中的特效且无占领时不处理。

## 当日战报（会战与占领变化）。地名和合并提示由 UI 补。
signal war_report(report: Dictionary)

const Z_INDEX := 10
const BATTLE_SECONDS := 4.0
const SWEEP_SECONDS := 1.6
const CHARGE_SECONDS := 1.0
const CAP := 24
const FLAG_CAP := 512

var _map
var _notices := preload("res://scripts/rendering/military_war_notices.gd").new()
var _camera: Camera2D
var _hex_size := 22.0
var _wrap := 0.0
var _player := -1
var _enabled := true
var _flags := PackedInt32Array()
var _flag_slots := PackedInt32Array()
var _effects: Array[Dictionary] = []
var _clock := 0.0
var _view := Vector3(INF, INF, INF)


func _ready() -> void:
	z_index = Z_INDEX
	top_level = true
	set_process(false)


func configure(map, camera: Camera2D, hex_size: float, wrap_period_x: float) -> void:
	_map = map
	_camera = camera
	_hex_size = maxf(4.0, hex_size)
	_wrap = maxf(0.0, wrap_period_x)
	clear()


func set_player_slot(slot: int) -> void:
	_player = slot


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	visible = enabled


func clear() -> void:
	_notices.reset()
	_effects.clear()
	_flags = PackedInt32Array()
	_flag_slots = PackedInt32Array()
	set_process(false)
	queue_redraw()


## 每次读到快照后调用：更新占领旗，有新战事时发出当日战报。
func ingest(feed, map, player: int, shown: bool) -> void:
	set_enabled(shown)
	if map == null or not feed.ok:
		return
	var owners: PackedInt32Array = map.country_slot_arr
	var cells := PackedInt32Array()
	var slots := PackedInt32Array()
	for i in mini(feed.controller_cells.size(), feed.controller_slots.size()):
		var cell: int = feed.controller_cells[i]
		var slot: int = feed.controller_slots[i]
		if slot == player or (cell >= 0 and cell < owners.size() and owners[cell] == player):
			cells.append(cell)
			slots.append(slot)
	set_player_slot(player)
	set_flags(cells, slots)
	var report: Dictionary = _notices.observe(int(feed.published_day), player, feed.front_map,
		feed.controller_cells, feed.controller_slots, owners, map.neighbor_indices_packed())
	if not report.is_empty():
		war_report.emit(report)


func set_flags(cells: PackedInt32Array, slots: PackedInt32Array) -> void:
	if cells == _flags and slots == _flag_slots:
		return
	_flags = cells
	_flag_slots = slots
	set_process(true)
	queue_redraw()


## battles 里每项另带 title（地名与胜负）和 detail（双方损失）。
func play(report: Dictionary) -> void:
	_player = int(report.get("player", _player))
	var seconds := BATTLE_SECONDS
	for capture in report.get("captures", []):
		_effects.append({"kind": "sweep", "cell": capture.cell, "from": capture.from,
			"slot": capture.slot, "start": _clock, "until": _clock + SWEEP_SECONDS})
	for battle in report.get("battles", []):
		_effects.append({"kind": "battle", "cell": battle.cell, "toward": battle.toward,
			"won": battle.won, "title": battle.get("title", ""), "detail": battle.get("detail", ""),
			"start": _clock, "until": _clock + seconds})
	while _effects.size() > CAP:
		_effects.pop_front()
	set_process(true)
	queue_redraw()


func active_effects() -> int:
	return _effects.size()


func _process(delta: float) -> void:
	_clock += delta
	var live := _effects.size()
	_effects = _effects.filter(func(effect): return _clock < effect.until)
	var view := Vector3.ZERO
	if is_instance_valid(_camera):
		view = Vector3(_camera.global_position.x if _wrap > 0.0 else 0.0, _zoom(), 0.0)
	if live > 0 or view != _view:
		_view = view
		queue_redraw()
	if _effects.is_empty() and _flags.is_empty():
		set_process(false)


func _zoom() -> float:
	var viewport := get_viewport()
	return maxf(0.0001, viewport.get_canvas_transform().get_scale().x) if viewport != null else 1.0


func _center(cell: int) -> Vector2:
	var item = _map.cell_at(cell) if _map != null and cell >= 0 and cell < _map.cell_count() else null
	if item == null:
		return Vector2.INF
	var at := HexUtils.cube_to_world(item.q, item.r, _hex_size)
	if _wrap > 0.0001 and is_instance_valid(_camera):
		at = HexUtils.nearest_display_world(at, _camera.global_position.x, _wrap)
	return at


func _color(slot: int) -> Color:
	return CountryBorderLayer.country_color(slot, _player, Color(0.90, 0.73, 0.38))


func _draw() -> void:
	if _map == null:
		return
	var still := UIAnimation.reduced_motion()
	for i in mini(_flags.size(), FLAG_CAP):
		var at := _center(_flags[i])
		if at.is_finite():
			_draw_flag(at, _color(_flag_slots[i]))
	for effect in _effects:
		if effect.kind == "sweep" and not still:
			_draw_sweep(effect)
	for effect in _effects:
		if effect.kind == "battle":
			_draw_battle(effect, still)


func _draw_flag(at: Vector2, color: Color) -> void:
	var unit := _hex_size * 0.16
	var foot := at + Vector2(unit * 1.8, unit)
	var top := foot - Vector2(0.0, unit * 3.2)
	draw_line(foot, top, Color(0.12, 0.09, 0.06, 0.9), unit * 0.35)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(unit * 2.0, unit * 0.6),
		top + Vector2(0.0, unit * 1.3)]), color)


## 占领方颜色从来犯一侧漫过整格。
func _draw_sweep(effect: Dictionary) -> void:
	var at := _center(effect.cell)
	if not at.is_finite():
		return
	var t := clampf((_clock - effect.start) / SWEEP_SECONDS, 0.0, 1.0)
	var origin := at
	var from := _center(effect.from)
	if from.is_finite():
		if _wrap > 0.0001:
			from = HexUtils.nearest_display_world(from, at.x, _wrap)
		origin = (at + from) * 0.5
	var grow := minf(1.0, t / 0.6)
	var points := PackedVector2Array()
	for i in 6:
		var angle := deg_to_rad(60.0 * i - 30.0)
		points.append(origin.lerp(at + Vector2(cos(angle), sin(angle)) * _hex_size, maxf(0.05, grow)))
	var color := _color(effect.slot)
	color.a = 0.55 * (1.0 - maxf(0.0, t - 0.6) / 0.4)
	draw_colored_polygon(points, color)


func _draw_battle(effect: Dictionary, still: bool) -> void:
	var at := _center(effect.cell)
	if not at.is_finite():
		return
	var age: float = _clock - effect.start
	var tone := UITokens.DOSSIER_VERDIGRIS if effect.won else UITokens.DOSSIER_OXBLOOD
	var other := _center(effect.toward)
	if other.is_finite() and not still and age < CHARGE_SECONDS:
		if _wrap > 0.0001:
			other = HexUtils.nearest_display_world(other, at.x, _wrap)
		# 胜方压向败方：胜了从会战格冲出去，败了从对面冲进来。
		var start: Vector2 = at if effect.won else other
		var finish: Vector2 = other if effect.won else at
		var along := (finish - start).normalized()
		var side := along.orthogonal()
		var unit := _hex_size * 0.22
		for rank in 3:
			var t := clampf(age / CHARGE_SECONDS * 1.5 - rank * 0.2, 0.0, 1.0)
			for file in range(-1, 2):
				var tip := start.lerp(finish, t) + side * (file * unit * 2.2)
				draw_polyline(PackedVector2Array([tip - along * unit + side * unit, tip,
					tip - along * unit - side * unit]), Color(tone, 1.0 - t * 0.6), unit * 0.45)
	var scale_by := 1.0 / _zoom()
	var font := UITokens.UI_FONT
	var width := maxf(font.get_string_size(effect.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x,
		font.get_string_size(effect.detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x) + 24.0
	var rise := 0.0 if still else 8.0 * (1.0 - minf(1.0, age / 0.25))
	var alpha := 1.0 if still else clampf((effect.until - _clock) / 0.4, 0.0, 1.0)
	draw_set_transform(at - Vector2(0.0, _hex_size * 0.8), 0.0, Vector2(scale_by, scale_by))
	var box := Rect2(-width * 0.5, -48.0 + rise, width, 44.0)
	draw_rect(box, Color(UITokens.DOSSIER_PAPER, 0.96 * alpha))
	draw_rect(box, Color(tone, alpha), false, 2.0)
	draw_string(font, box.position + Vector2(12.0, 19.0), effect.title,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(tone, alpha))
	draw_string(font, box.position + Vector2(12.0, 37.0), effect.detail,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(UITokens.DOSSIER_INK, alpha))
	draw_set_transform(Vector2.ZERO)
