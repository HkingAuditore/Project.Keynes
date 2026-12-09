class_name DistrictHoverLayer
extends Node2D

## 地图地块与行政区划悬停交互动效层（挂载于 %WorldRoot, top_level=true, z_index=8 < FogOfWarLayer 12）。
## 负责三项纯前台视觉反馈（只读已发布快照与迷雾可见性，不写任何模拟状态）：
## 1. 鼠标滑过或停驻地块：目标六角格精绘双线描边微缩落定动效；
##    格若落在已抬升的行政区内部，只描该格贴着区划外轮廓的边，不描区划内部的共用边；
## 2. 所在行政区划联动：整片行政区围绕质心剪纸抬升（向上位移 + 轻微放大 + 底部柔和投影），
##    填色与描边都只用外轮廓，同一行政区相邻地块之间不画分界；
##    在行政区划专题图下悬停外国区划时，柔和点亮其原本水彩色泽并淡显「国名 · 区名」详情纸签；
## 3. 设立/迁治选址三色分层预览（新增覆盖 / 邻区划拨 / 迁出退回散地）、点击落印涟漪与待生效虚线官印。

const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const PlanningPreviewDraw = preload("res://scripts/rendering/district_planning_preview_draw.gd")
const TagTexture: Texture2D = preload("res://assets/ui/paper_aux_v1/cut_tag_v1.tres")

const MIN_HOVER_ZOOM := 0.35
const LIFT_PIXELS := 5.2
const LIFT_SCALE := 1.028
const SHADOW_OFFSET_PX := Vector2(2.2, 6.0)
const CELL_SETTLE_START := 1.065
const BANNER_SEAT_CLEARANCE_RATIO := 1.38

var _source_viewport: Viewport = null
var _camera: MapCamera = null
var _map: MapData = null
var _country_facade = null
var _world_clock: WorldClock = null
var _hex_size: float = 22.0
var _wrap_period_x: float = 0.0
var _safe_area_cb: Callable
var _overlay_mode_cb: Callable

var _cached_day: int = -999
var _cached_player_slot: int = -1
var _cell_dids := PackedInt32Array()
var _cell_owners := PackedInt32Array()
var _bucket_by_did: Dictionary = {}
var _center_by_did: Dictionary = {}
var _slot_by_did: Dictionary = {}
var _name_by_did: Dictionary = {}
var _capital_cells: Dictionary = {}
var _country_name_by_slot: Dictionary = {}

var _last_mouse_screen := Vector2(-99999.0, -99999.0)
var _last_canvas_xform := Transform2D.IDENTITY
var _pointer_hover_cell: int = -1
var _panel_focus_did: int = -1

var _active_cell: int = -1
var _cell_anim_t: float = 0.0
var _cell_tween: Tween = null

var _active_did: int = -1
var _district_lift_t: float = 0.0
var _district_tween: Tween = null
var _active_geom: Dictionary = {}

var _planning_active: bool = false
var _planning_preview: Dictionary = {}
var _pending_seats: Array[Dictionary] = []

var _ripple_cell: int = -1
var _ripple_t: float = 0.0
var _ripple_tween: Tween = null
var _unit_hex := PackedVector2Array()
var _tag_style: StyleBoxTexture

func _ready() -> void:
	top_level = true
	z_index = 8
	_rebuild_unit_hex()

func _tag_stylebox() -> StyleBoxTexture:
	if _tag_style == null:
		_tag_style = StyleBoxTexture.new()
		_tag_style.texture = TagTexture
		_tag_style.texture_margin_left = 18.0
		_tag_style.texture_margin_top = 24.0
		_tag_style.texture_margin_right = 26.0
		_tag_style.texture_margin_bottom = 16.0
		_tag_style.expand_margin_left = 6.0
		_tag_style.expand_margin_top = 7.0
		_tag_style.expand_margin_right = 5.0
		_tag_style.expand_margin_bottom = 6.0
		_tag_style.content_margin_left = 2.0
		_tag_style.content_margin_top = 2.0
		_tag_style.content_margin_right = 2.0
		_tag_style.content_margin_bottom = 2.0
	return _tag_style

func _rebuild_unit_hex() -> void:
	_unit_hex.resize(6)
	for i in range(6):
		var ang := deg_to_rad(60.0 * float(i) - 30.0)
		_unit_hex[i] = Vector2(cos(ang), sin(ang))


func configure(source_viewport: Viewport, camera: MapCamera, safe_area_cb: Callable = Callable(),
		overlay_mode_cb: Callable = Callable()) -> void:
	_source_viewport = source_viewport
	_camera = camera
	_safe_area_cb = safe_area_cb
	_overlay_mode_cb = overlay_mode_cb


func bind_world(map: MapData, country_facade, world_clock: WorldClock,
		hex_size: float = 22.0, wrap_period_x: float = 0.0, player_slot: int = -1) -> void:
	_map = map
	_country_facade = country_facade
	_world_clock = world_clock
	_hex_size = maxf(1.0, hex_size)
	_wrap_period_x = maxf(0.0, wrap_period_x)
	_cached_player_slot = player_slot
	_cached_day = -999
	_country_name_by_slot.clear()
	_pending_seats.clear()
	_planning_preview.clear()
	_pointer_hover_cell = -1
	_set_active_cell(-1)
	_set_active_district(-1)
	_refresh_district_cache(true)
	queue_redraw()


func set_player_slot(slot: int) -> void:
	if _cached_player_slot != slot:
		_cached_player_slot = slot
		_active_geom.clear()
		if _active_did > 0:
			_active_geom = _build_district_geometry(_active_did)
		queue_redraw()


func invalidate_cache() -> void:
	_cached_day = -999
	_refresh_district_cache(true)
	if _active_did > 0:
		_active_geom = _build_district_geometry(_active_did)
		if _active_geom.is_empty():
			_set_active_district(-1)
	var cur_day := _world_clock.day_index() if _world_clock != null else 0
	var kept: Array[Dictionary] = []
	for item in _pending_seats:
		var eff := int(item.get("effective_day", -1))
		var c := int(item.get("cell", -1))
		var already_center := false
		for center_c in _center_by_did.values():
			if int(center_c) == c:
				already_center = true
				break
		if not already_center and (eff < 0 or cur_day < eff):
			kept.append(item)
	_pending_seats = kept
	queue_redraw()


func set_panel_focus_district(district_id: int) -> void:
	var target := district_id if district_id > 0 else -1
	if _panel_focus_did == target:
		return
	_panel_focus_did = target
	_sync_effective_district()


func set_planning_mode(active: bool) -> void:
	_planning_active = active
	if not active:
		_planning_preview.clear()
	queue_redraw()


func set_planning_preview(preview: Dictionary) -> void:
	_planning_preview = preview.duplicate(false)
	queue_redraw()


func add_pending_seat(cell_idx: int, effective_day: int, label: String = "待设治所") -> void:
	if cell_idx < 0:
		return
	for item in _pending_seats:
		if int(item.get("cell", -1)) == cell_idx:
			item["effective_day"] = effective_day
			item["label"] = label
			queue_redraw()
			return
	_pending_seats.append({"cell": cell_idx, "effective_day": effective_day, "label": label})
	trigger_stamp_ripple(cell_idx)
	queue_redraw()


func remove_pending_seat(cell_idx: int) -> void:
	if cell_idx < 0 or _pending_seats.is_empty():
		return
	var kept: Array[Dictionary] = []
	for item in _pending_seats:
		if int(item.get("cell", -1)) != cell_idx:
			kept.append(item)
	if kept.size() != _pending_seats.size():
		_pending_seats = kept
		queue_redraw()


func trigger_stamp_ripple(cell_idx: int) -> void:
	if cell_idx < 0:
		return
	_ripple_cell = cell_idx
	if _ripple_tween != null and _ripple_tween.is_valid():
		_ripple_tween.kill()
	if UIAnimation.reduced_motion():
		_ripple_cell = -1
		_ripple_t = 0.0
		queue_redraw()
		return
	_ripple_t = 0.01
	_ripple_tween = create_tween()
	_ripple_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_ripple_tween.tween_method(func(v: float) -> void:
		_ripple_t = v
		queue_redraw()
	, 0.01, 1.0, 0.28)
	_ripple_tween.tween_callback(func() -> void:
		_ripple_cell = -1
		_ripple_t = 0.0
		queue_redraw())


func hovered_cell_index() -> int:
	return _active_cell


func lifted_district_id() -> int:
	return _active_did


func _process(_delta: float) -> void:
	if _map == null or _camera == null or _source_viewport == null:
		return
	var cur_day := _world_clock.day_index() if _world_clock != null else 0
	if cur_day != _cached_day:
		invalidate_cache()

	if not is_visible_in_tree() or get_tree().paused:
		if _pointer_hover_cell != -1:
			_pointer_hover_cell = -1
			_set_active_cell(-1)
			_sync_effective_district()
		return

	if _camera.is_panning() or _camera.is_zooming() or _camera.zoom.x < MIN_HOVER_ZOOM:
		if _pointer_hover_cell != -1:
			_pointer_hover_cell = -1
			_set_active_cell(-1)
			_sync_effective_district()
		return

	var mouse_pos := _source_viewport.get_mouse_position()
	var xform := _source_viewport.canvas_transform
	var hovered_ctrl := _source_viewport.gui_get_hovered_control()
	var blocked_by_ui := _is_blocking_control(hovered_ctrl)
	if blocked_by_ui or not _in_viewport_rect(mouse_pos):
		if _pointer_hover_cell != -1:
			_pointer_hover_cell = -1
			_set_active_cell(-1)
			_sync_effective_district()
		_last_mouse_screen = mouse_pos
		return

	if mouse_pos.distance_squared_to(_last_mouse_screen) < 0.25 and xform == _last_canvas_xform:
		return
	_last_mouse_screen = mouse_pos
	_last_canvas_xform = xform

	var world_pos := _camera.safe_screen_to_world(mouse_pos)
	var cell: HexCell = HexUtils.world_to_wrapped_cell(_map, world_pos, _hex_size)
	var idx := int(cell.index) if cell != null else -1
	if idx >= 0 and not _is_cell_visible(idx):
		idx = -1
	if idx != _pointer_hover_cell:
		_pointer_hover_cell = idx
		_set_active_cell(idx)
		_sync_effective_district()


func _in_viewport_rect(pos: Vector2) -> bool:
	var vp_rect := _source_viewport.get_visible_rect()
	return vp_rect.has_point(pos)


static func _is_blocking_control(ctrl: Control) -> bool:
	var node: Node = ctrl
	while node != null:
		if node is Control:
			var c := node as Control
			if c.is_visible_in_tree() and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				return true
		node = node.get_parent()
	return false


func _is_cell_visible(idx: int) -> bool:
	if _map == null or idx < 0 or idx >= _map.cell_count():
		return false
	if not VisionSolver.displayed_fields_available(_map):
		return true
	return VisionSolver.displayed_cell_visible(_map, idx)


func _current_overlay_mode() -> int:
	if _overlay_mode_cb.is_valid():
		return int(_overlay_mode_cb.call())
	return OverlayMode.MODE.NONE


func _refresh_district_cache(force: bool = false) -> void:
	var cur_day := _world_clock.day_index() if _world_clock != null else 0
	if not force and cur_day == _cached_day:
		return
	_cached_day = cur_day
	_cell_dids = PackedInt32Array()
	_cell_owners = PackedInt32Array()
	_bucket_by_did.clear()
	_center_by_did.clear()
	_slot_by_did.clear()
	_name_by_did.clear()
	_capital_cells.clear()
	if _map == null or _country_facade == null \
			or not _country_facade.has_method("world_district_overlay_snapshot"):
		return
	var snap: Dictionary = _country_facade.world_district_overlay_snapshot()
	if not bool(snap.get("ok", false)):
		return
	_cell_dids = snap.get("cell_district_id", PackedInt32Array())
	_cell_owners = snap.get("cell_owner_slot", PackedInt32Array())
	if _cell_owners.size() < _map.cell_count() and _map.country_slot_arr.size() > 0:
		_cell_owners = _map.country_slot_arr
	_bucket_by_did = Palette.assign_buckets_from_world_snapshot(_map, snap)
	var dids: PackedInt32Array = snap.get("district_ids", PackedInt32Array())
	var slots: PackedInt32Array = snap.get("district_country_slots", PackedInt32Array())
	var centers: PackedInt32Array = snap.get("district_center_cells", PackedInt32Array())
	var names: PackedStringArray = snap.get("district_name_overrides", PackedStringArray())
	var caps: PackedInt32Array = snap.get("country_capital_cells", PackedInt32Array())
	for i in range(dids.size()):
		var did := int(dids[i])
		if did <= 0:
			continue
		if i < slots.size():
			_slot_by_did[did] = int(slots[i])
		if i < centers.size():
			_center_by_did[did] = int(centers[i])
		if i < names.size():
			_name_by_did[did] = String(names[i]).strip_edges()
	for cap_c in caps:
		if int(cap_c) >= 0:
			_capital_cells[int(cap_c)] = true


func _sync_effective_district() -> void:
	var wanted_did := -1
	if _panel_focus_did > 0:
		wanted_did = _panel_focus_did
	elif not _planning_active and _pointer_hover_cell >= 0 and _pointer_hover_cell < _cell_dids.size():
		var did := int(_cell_dids[_pointer_hover_cell])
		if did > 0:
			var owner_slot := int(_slot_by_did.get(did, -1))
			var is_foreign := _cached_player_slot >= 0 and owner_slot >= 0 and owner_slot != _cached_player_slot
			# 本国行政区在常规地图与专题图下均可悬停抬升；外国行政区在行政专题图或常规可见视野下柔和抬升，仅专题图下额外浮现外国区划名牌。
			if not is_foreign or _current_overlay_mode() == OverlayMode.MODE.ADMIN_DISTRICTS or _is_cell_visible(_pointer_hover_cell):
				wanted_did = did
	_set_active_district(wanted_did)


func _set_active_cell(cell_idx: int) -> void:
	if _active_cell == cell_idx:
		return
	_active_cell = cell_idx
	if _cell_tween != null and _cell_tween.is_valid():
		_cell_tween.kill()
	if cell_idx < 0:
		_cell_anim_t = 0.0
		queue_redraw()
		return
	if UIAnimation.reduced_motion():
		_cell_anim_t = 1.0
		queue_redraw()
		return
	_cell_anim_t = 0.0
	_cell_tween = create_tween()
	_cell_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_cell_tween.tween_method(func(v: float) -> void:
		_cell_anim_t = v
		queue_redraw()
	, 0.0, 1.0, 0.11)


func _set_active_district(did: int) -> void:
	if _active_did == did:
		return
	if _district_tween != null and _district_tween.is_valid():
		_district_tween.kill()
	if did <= 0:
		if _active_did <= 0 or UIAnimation.reduced_motion():
			_active_did = -1
			_district_lift_t = 0.0
			_active_geom.clear()
			queue_redraw()
			return
		var start_v := _district_lift_t
		_district_tween = create_tween()
		_district_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_district_tween.tween_method(func(v: float) -> void:
			_district_lift_t = v
			queue_redraw()
		, start_v, 0.0, 0.11)
		_district_tween.tween_callback(func() -> void:
			_active_did = -1
			_active_geom.clear()
			queue_redraw())
		return

	_active_did = did
	_active_geom = _build_district_geometry(did)
	if _active_geom.is_empty():
		_active_did = -1
		_district_lift_t = 0.0
		queue_redraw()
		return
	if UIAnimation.reduced_motion():
		_district_lift_t = 1.0
		queue_redraw()
		return
	_district_lift_t = 0.12
	_district_tween = create_tween()
	_district_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_district_tween.tween_method(func(v: float) -> void:
		_district_lift_t = v
		queue_redraw()
	, 0.12, 1.0, 0.17)


func _build_district_geometry(did: int) -> Dictionary:
	if _map == null or did <= 0 or _cell_dids.is_empty():
		return {}
	var cells: Array = _map.iter_cells()
	var n := mini(cells.size(), _cell_dids.size())
	var neighbors: PackedInt32Array = _map.neighbor_indices_packed()
	if n <= 0 or neighbors.size() < n * 6:
		return {}

	var members := PackedByteArray()
	members.resize(n)
	var hex_centers := PackedVector2Array()
	var sum_pos := Vector2.ZERO
	for idx in range(n):
		if int(_cell_dids[idx]) != did:
			continue
		if not _is_cell_visible(idx):
			continue
		var c = cells[idx]
		if c == null:
			continue
		var pos := HexUtils.cube_to_world(c.q, c.r, _hex_size)
		members[idx] = 1
		hex_centers.append(pos)
		sum_pos += pos

	if hex_centers.is_empty():
		return {}
	var centroid := sum_pos / float(hex_centers.size())

	# 只收集「一侧在本区可见范围、另一侧不是」的边。两侧都在同一行政区内的共用边不是区划边界。
	var boundary_a := PackedVector2Array()
	var boundary_b := PackedVector2Array()
	for idx in range(n):
		if members[idx] == 0:
			continue
		var cell = cells[idx]
		if cell == null:
			continue
		var center := HexUtils.cube_to_world(cell.q, cell.r, _hex_size)
		var base_n := idx * 6
		for d in range(6):
			var nb := int(neighbors[base_n + d])
			if nb >= 0 and nb < n and members[nb] != 0:
				continue
			var va := (6 - d) % 6
			var p0 := center + _unit_hex[va] * _hex_size
			var p1 := center + _unit_hex[(va + 1) % 6] * _hex_size
			boundary_a.append(p0)
			boundary_b.append(p1)
	var contours: Array = _chain_boundary_edges(boundary_a, boundary_b)
	var contour_fill := _contours_can_fill(contours)

	var owner_slot := int(_slot_by_did.get(did, 0))
	var is_foreign := _cached_player_slot >= 0 and owner_slot >= 0 and owner_slot != _cached_player_slot
	var bucket := int(_bucket_by_did.get(did, Palette.fallback_bucket(did, owner_slot)))
	var color := Palette.color_for_bucket(bucket)
	var seat_cell := int(_center_by_did.get(did, -1))
	var has_visible_seat := seat_cell >= 0 and seat_cell < n and members[seat_cell] != 0
	var seat_pos := centroid
	if has_visible_seat:
		var seat = cells[seat_cell]
		if seat != null:
			seat_pos = HexUtils.cube_to_world(seat.q, seat.r, _hex_size)
	var is_cap := _capital_cells.has(seat_cell)
	var sample_cell := seat_cell if has_visible_seat else -1
	if sample_cell < 0:
		for idx in range(n):
			if members[idx] != 0:
				sample_cell = idx
				break

	var banner_title := ""
	if is_foreign:
		var cname := _resolve_country_name(owner_slot, sample_cell)
		var dname := String(_name_by_did.get(did, ""))
		if dname.is_empty():
			dname = "首都直辖区" if is_cap else ("第 %d 行政区" % did)
		banner_title = ("%s · %s" % [cname, dname]) if not cname.is_empty() else dname

	return {
		"did": did,
		"centroid": centroid,
		"hex_centers": hex_centers,
		"members": members,
		"contours": contours,
		"contour_fill": contour_fill,
		"color": color,
		"is_foreign": is_foreign,
		"is_capital": is_cap,
		"has_seat": has_visible_seat,
		"seat_pos": seat_pos,
		"foreign_banner": banner_title,
	}


static func _chain_boundary_edges(edge_a: PackedVector2Array, edge_b: PackedVector2Array) -> Array:
	var result: Array = []
	var count := edge_a.size()
	if count == 0 or edge_b.size() != count:
		return result
	var starts: Dictionary = {}
	for i in count:
		var key := _point_key(edge_a[i])
		var bucket: Array = starts.get(key, [])
		bucket.append(i)
		starts[key] = bucket
	var visited := PackedByteArray()
	visited.resize(count)
	for start_i in count:
		if visited[start_i] != 0:
			continue
		var pts := PackedVector2Array()
		var cursor := start_i
		var last := start_i
		var closed := false
		var guard := 0
		while guard <= count:
			guard += 1
			if visited[cursor] != 0:
				closed = pts.size() >= 3 and _point_key(edge_a[cursor]) == _point_key(pts[0])
				break
			visited[cursor] = 1
			pts.append(edge_a[cursor])
			last = cursor
			var end_key := _point_key(edge_b[cursor])
			var next_bucket: Array = starts.get(end_key, [])
			var nxt := _pick_continuation(edge_a[cursor], edge_b[cursor], next_bucket, edge_b, visited)
			if nxt < 0:
				closed = pts.size() >= 3 and end_key == _point_key(pts[0])
				break
			cursor = nxt
		if not closed:
			pts.append(edge_b[last])
		if pts.size() >= 2:
			result.append({"pts": pts, "closed": closed})
	return result


static func _pick_continuation(a: Vector2, b: Vector2, bucket: Array, edge_b: PackedVector2Array, visited: PackedByteArray) -> int:
	var incoming := b - a
	var best := -1
	var best_turn := INF
	for item in bucket:
		var idx := int(item)
		if idx < 0 or idx >= visited.size() or visited[idx] != 0:
			continue
		var turn := _clockwise_turn(incoming, edge_b[idx] - b)
		if turn < best_turn:
			best_turn = turn
			best = idx
	return best


static func _clockwise_turn(incoming: Vector2, outgoing: Vector2) -> float:
	var ang := atan2(incoming.cross(outgoing), incoming.dot(outgoing))
	if ang < 0.0:
		ang += TAU
	return ang


static func _point_key(p: Vector2) -> Vector2i:
	return Vector2i(int(round(p.x * 16.0)), int(round(p.y * 16.0)))


static func _signed_area(loop: PackedVector2Array) -> float:
	var area := 0.0
	var n := loop.size()
	for i in n:
		var p := loop[i]
		var q := loop[(i + 1) % n]
		area += p.x * q.y - q.x * p.y
	return area * 0.5


static func _contours_can_fill(contours: Array) -> bool:
	if contours.is_empty():
		return false
	for chain_v in contours:
		var chain: Dictionary = chain_v
		var pts: PackedVector2Array = chain.get("pts", PackedVector2Array())
		if not bool(chain.get("closed", false)) or pts.size() < 3:
			return false
		# 负面积是被围住的飞地孔。外轮廓填色会把孔一起涂上，这种情况退回按格填充。
		if _signed_area(pts) <= 0.0:
			return false
		if Geometry2D.triangulate_polygon(pts).is_empty():
			return false
	return true


func _draw_contour_fill(contours: Array, shift: Vector2, centroid: Vector2, lift_t: float, zc: float, color: Color, lifted: bool) -> void:
	for chain_v in contours:
		var chain: Dictionary = chain_v
		if not bool(chain.get("closed", false)):
			continue
		var src: PackedVector2Array = chain.get("pts", PackedVector2Array())
		if src.size() < 3:
			continue
		var pts := PackedVector2Array()
		pts.resize(src.size())
		for i in src.size():
			var p := src[i] + shift
			if lifted:
				p = _transform_lifted(p, centroid, lift_t, zc)
			pts[i] = p
		draw_colored_polygon(pts, color)


func _draw_contour_stroke(contours: Array, shift: Vector2, centroid: Vector2, lift_t: float, zc: float, color: Color, width: float, lifted: bool) -> void:
	for chain_v in contours:
		var chain: Dictionary = chain_v
		var src: PackedVector2Array = chain.get("pts", PackedVector2Array())
		if src.size() < 2:
			continue
		var closed := bool(chain.get("closed", false))
		var pts := PackedVector2Array()
		pts.resize(src.size() + (1 if closed else 0))
		for i in src.size():
			var p := src[i] + shift
			if lifted:
				p = _transform_lifted(p, centroid, lift_t, zc)
			pts[i] = p
		if closed:
			pts[src.size()] = pts[0]
		draw_polyline(pts, color, width, true)


func _resolve_country_name(slot: int, sample_cell: int) -> String:
	if _country_name_by_slot.has(slot):
		return String(_country_name_by_slot[slot])
	if _country_facade != null and sample_cell >= 0 and _country_facade.has_method("cell_summary"):
		var s: Dictionary = _country_facade.cell_summary(sample_cell)
		if bool(s.get("ok", false)):
			var nm := String(s.get("country_name", "")).strip_edges()
			if not nm.is_empty():
				_country_name_by_slot[slot] = nm
				return nm
	return ""


func _tile_offsets() -> PackedFloat32Array:
	if _wrap_period_x > 0.0001:
		return PackedFloat32Array([-_wrap_period_x, 0.0, _wrap_period_x])
	return PackedFloat32Array([0.0])


func _zoom_comp() -> float:
	if _camera == null:
		return 1.0
	return clampf(_camera.zoom.x, 0.45, 2.4)


func _transform_lifted(pt: Vector2, centroid: Vector2, lift_t: float, zc: float) -> Vector2:
	var s := lerpf(1.0, LIFT_SCALE, lift_t)
	var dy := -LIFT_PIXELS * lift_t / zc
	return centroid + (pt - centroid) * s + Vector2(0.0, dy)


func _draw() -> void:
	if _map == null:
		return
	var offsets := _tile_offsets()
	var zc := _zoom_comp()

	if _active_did > 0 and _district_lift_t > 0.005 and not _active_geom.is_empty():
		_draw_lifted_district(offsets, zc)

	if _planning_active and not _planning_preview.is_empty():
		_draw_planning_preview(offsets, zc)

	if not _pending_seats.is_empty():
		_draw_pending_seats(offsets, zc)

	if _active_cell >= 0 and _cell_anim_t > 0.005:
		_draw_hovered_cell(offsets, zc)

	if _ripple_cell >= 0 and _ripple_t > 0.005:
		_draw_stamp_ripple(offsets, zc)


func _draw_lifted_district(offsets: PackedFloat32Array, zc: float) -> void:
	var t := clampf(_district_lift_t, 0.0, 1.2)
	var alpha_t := clampf(t, 0.0, 1.0)
	var base_centroid: Vector2 = _active_geom.centroid
	var hex_centers: PackedVector2Array = _active_geom.hex_centers
	var contours: Array = _active_geom.get("contours", [])
	var contour_fill := bool(_active_geom.get("contour_fill", false))
	var swatch: Color = _active_geom.color
	var is_foreign: bool = bool(_active_geom.is_foreign)
	var is_admin_mode := _current_overlay_mode() == OverlayMode.MODE.ADMIN_DISTRICTS

	var shadow_shift := SHADOW_OFFSET_PX * t / zc
	var shadow_fill := Color(0.07, 0.05, 0.03, 0.22 * alpha_t)
	var shadow_rim := Color(0.06, 0.04, 0.02, 0.34 * alpha_t)

	var fill_alpha := (0.44 if is_foreign else 0.24) if is_admin_mode else 0.15
	var bright_swatch := swatch.lerp(Color(0.98, 0.95, 0.88), 0.22)
	var lifted_fill := Color(bright_swatch.r, bright_swatch.g, bright_swatch.b, fill_alpha * alpha_t)
	var outer_ink := Color(0.14, 0.09, 0.05, 0.92 * alpha_t)
	var inner_rim := swatch.lerp(Color(1.0, 0.94, 0.78), 0.55)
	inner_rim.a = 0.95 * alpha_t

	var outer_w := maxf(1.8, 3.0 / zc)
	var inner_w := maxf(1.1, 1.7 / zc)
	var hex_r := _hex_size * lerpf(1.0, LIFT_SCALE, t)

	for ox in offsets:
		var tile_v := Vector2(float(ox), 0.0)
		var c_world := base_centroid + tile_v

		# 1. 底部投影。能合成外轮廓时按整片行政区画，避免半透明六角在共用边上叠出内部界线。
		if contour_fill:
			_draw_contour_fill(contours, tile_v + shadow_shift, c_world, 0.0, zc, shadow_fill, false)
		else:
			for hc in hex_centers:
				var sp := hc + tile_v + shadow_shift
				_draw_hex_poly(sp, _hex_size, shadow_fill)
		_draw_contour_stroke(contours, tile_v + shadow_shift, c_world, 0.0, zc, shadow_rim, outer_w * 1.35, false)

		# 2. 抬升并轻微放大的剪纸省区牌面（外轮廓一块，不按地块切开）
		if contour_fill:
			_draw_contour_fill(contours, tile_v, c_world, t, zc, lifted_fill, true)
		else:
			for hc in hex_centers:
				var lp := _transform_lifted(hc + tile_v, c_world, t, zc)
				_draw_hex_poly(lp, hex_r, lifted_fill)

		# 3. 抬升外轮廓双线描边（外层深墨卡边 + 内层亮色纸缘高光）
		_draw_contour_stroke(contours, tile_v, c_world, t, zc, outer_ink, outer_w, true)
		_draw_contour_stroke(contours, tile_v, c_world, t, zc, inner_rim, inner_w, true)

		# 4. 抬升面上的治所剪纸印章
		if bool(_active_geom.has_seat):
			var sp0: Vector2 = _active_geom.seat_pos + tile_v
			var lsp := _transform_lifted(sp0, c_world, t, zc)
			var seat_size := _hex_size * (1.46 if bool(_active_geom.is_capital) else 1.30) \
				* lerpf(1.0, LIFT_SCALE, t)
			IconCatalog.draw_icon(self, &"map.admin_district_center",
				Rect2(lsp - Vector2.ONE * seat_size * 0.5, Vector2.ONE * seat_size), alpha_t)

		# 5. 行政专题图下悬停外国区划时，柔和淡显外国「国名 · 区划名」纸签
		if is_foreign and is_admin_mode:
			var f_banner := String(_active_geom.get("foreign_banner", ""))
			if not f_banner.is_empty():
				var bpos := _transform_lifted(c_world, c_world, t, zc)
				if bool(_active_geom.has_seat):
					var lsp2 := _transform_lifted(_active_geom.seat_pos + tile_v, c_world, t, zc)
					if bpos.distance_to(lsp2) < _hex_size * 0.95:
						bpos = lsp2 + Vector2(0.0, _hex_size * BANNER_SEAT_CLEARANCE_RATIO)
				_draw_papercut_banner(bpos, f_banner, swatch, alpha_t)


func _draw_hovered_cell(offsets: PackedFloat32Array, zc: float) -> void:
	var cell := _map.cell_at(_active_cell)
	if cell == null:
		return
	var base_pos := HexUtils.cube_to_world(cell.q, cell.r, _hex_size)
	var members: PackedByteArray = _active_geom.get("members", PackedByteArray())
	var in_lifted := _active_did > 0 and _district_lift_t > 0.005 \
		and _active_cell >= 0 and _active_cell < members.size() and members[_active_cell] != 0
	var neighbors := _map.neighbor_indices_packed() if in_lifted else PackedInt32Array()
	var clip_internal := in_lifted and neighbors.size() >= (_active_cell + 1) * 6
	var scale_settle := lerpf(CELL_SETTLE_START, 1.0, clampf(_cell_anim_t, 0.0, 1.0))
	var alpha := clampf(_cell_anim_t, 0.0, 1.0)

	var accent := Color(0.96, 0.84, 0.48, 0.96 * alpha)
	if in_lifted:
		var sw: Color = _active_geom.get("color", Color(0.92, 0.78, 0.44))
		accent = sw.lerp(Color(1.0, 0.95, 0.80), 0.62)
		accent.a = 0.98 * alpha

	var outer_w := maxf(1.8, 3.2 / zc)
	var inner_w := maxf(1.2, 1.9 / zc)

	for ox in offsets:
		var tile_v := Vector2(float(ox), 0.0)
		var center := base_pos + tile_v
		var r := _hex_size * scale_settle
		if in_lifted:
			var c_world: Vector2 = _active_geom.centroid + tile_v
			center = _transform_lifted(center, c_world, _district_lift_t, zc)
			r *= lerpf(1.0, LIFT_SCALE, _district_lift_t)

		var pts := PackedVector2Array()
		pts.resize(6)
		for i in range(6):
			pts[i] = center + _unit_hex[i] * r
		draw_colored_polygon(pts, Color(1.0, 0.96, 0.86, 0.08 * alpha))
		var pin_r := maxf(1.2, 1.9 / zc)
		var ink := Color(0.10, 0.07, 0.04, 0.72 * alpha)
		if not clip_internal:
			var ring := pts.duplicate()
			ring.append(pts[0])
			draw_polyline(ring, ink, outer_w, true)
			draw_polyline(ring, accent, inner_w, true)
			for i in range(6):
				draw_circle(pts[i], pin_r, accent)
		else:
			# 与本区其它可见地块共用的边留在区划内部，不描。
			var base_n := _active_cell * 6
			for d in range(6):
				var nb := int(neighbors[base_n + d])
				if nb >= 0 and nb < members.size() and members[nb] != 0:
					continue
				var va := (6 - d) % 6
				var p0 := pts[va]
				var p1 := pts[(va + 1) % 6]
				draw_line(p0, p1, ink, outer_w, true)
				draw_line(p0, p1, accent, inner_w, true)
				draw_circle(p0, pin_r, accent)
				draw_circle(p1, pin_r, accent)


func _draw_planning_preview(offsets: PackedFloat32Array, zc: float) -> void:
	PlanningPreviewDraw.draw(self, _planning_preview, offsets, zc)


func _draw_pending_seats(offsets: PackedFloat32Array, zc: float) -> void:
	var lw := maxf(1.3, 2.0 / zc)
	for item in _pending_seats:
		var c_idx := int(item.get("cell", -1))
		var cell := _map.cell_at(c_idx)
		if cell == null:
			continue
		var base_pos := HexUtils.cube_to_world(cell.q, cell.r, _hex_size)
		for ox in offsets:
			var pos := base_pos + Vector2(float(ox), 0.0)
			_draw_hex_dashed(pos, _hex_size * 0.92, Color(0.82, 0.28, 0.20, 0.88), lw)
			IconCatalog.draw_icon(self, &"map.admin_district_center",
				Rect2(pos - Vector2.ONE * _hex_size * 0.55,
					Vector2.ONE * _hex_size * 1.10), 0.62)


func _draw_stamp_ripple(offsets: PackedFloat32Array, zc: float) -> void:
	var cell := _map.cell_at(_ripple_cell)
	if cell == null:
		return
	var base_pos := HexUtils.cube_to_world(cell.q, cell.r, _hex_size)
	var fade := 1.0 - clampf(_ripple_t, 0.0, 1.0)
	var radius := _hex_size * lerpf(0.55, 2.35, _ripple_t)
	var lw := maxf(1.5, (3.2 * fade + 1.0) / zc)
	for ox in offsets:
		var pos := base_pos + Vector2(float(ox), 0.0)
		draw_arc(pos, radius, 0.0, TAU, 36, Color(0.82, 0.26, 0.18, 0.85 * fade), lw, true)
		draw_arc(pos, radius * 0.72, 0.0, TAU, 32, Color(0.98, 0.84, 0.42, 0.65 * fade), lw * 0.7, true)


func _draw_hex_poly(center: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	pts.resize(6)
	for i in range(6):
		pts[i] = center + _unit_hex[i] * r
	draw_colored_polygon(pts, col)


func _draw_hex_ring(center: Vector2, r: float, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	pts.resize(7)
	for i in range(6):
		pts[i] = center + _unit_hex[i] * r
	pts[6] = pts[0]
	draw_polyline(pts, col, width, true)


func _draw_hex_dashed(center: Vector2, r: float, col: Color, width: float) -> void:
	for i in range(6):
		var a := center + _unit_hex[i] * r
		var b := center + _unit_hex[(i + 1) % 6] * r
		var m1 := a.lerp(b, 0.36)
		var m2 := a.lerp(b, 0.64)
		draw_line(a, m1, col, width, true)
		draw_line(m2, b, col, width, true)


func _draw_papercut_banner(pos: Vector2, text: String, swatch: Color, alpha: float) -> void:
	if text.is_empty():
		return
	var font: Font = UITokens.UI_FONT_BOLD
	var font_size := 15
	var text_sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var inv_z := 1.0 / _zoom_comp()
	var content_w := text_sz.x + 20.0
	var content_h := maxf(text_sz.y, float(font_size)) + 8.0
	var rect := Rect2(Vector2(-content_w * 0.5 - 11.0, -content_h * 0.5 - 13.0),
		Vector2(content_w + 22.0, content_h + 26.0))
	var paper := _tag_stylebox().duplicate() as StyleBoxTexture
	paper.modulate_color = Color(1.0, 1.0, 1.0, alpha)
	draw_set_transform(pos, 0.0, Vector2.ONE * inv_z)
	draw_style_box(paper, rect)
	var dot_c := Vector2(rect.position.x + 24.0, rect.position.y + rect.size.y * 0.5)
	draw_circle(dot_c, 3.6, Color(UITokens.DOSSIER_INK, 0.85 * alpha))
	draw_circle(dot_c, 2.7, Color(swatch, alpha))
	var baseline := Vector2(rect.position.x + 31.0,
		rect.position.y + rect.size.y * 0.5 + font.get_ascent(font_size) * 0.5
			- font.get_descent(font_size) * 0.5 - 1.0)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		Color(UITokens.DOSSIER_INK, 0.96 * alpha))
	draw_set_transform(Vector2.ZERO)
