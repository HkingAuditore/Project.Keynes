extends SceneTree

## Verifies DistrictHoverGeometry unwraps horizontal-wrap districts cleanly so
## contours stay closed across the cylindrical map seam and centroids remain
## anchored to the district instead of jumping across the world.

const HoverGeometry = preload("res://scripts/rendering/district_hover_geometry.gd")
const HexUtilsScript = preload("res://scripts/geography/hex_utils.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	_test_baked_surface()
	print("district hover geometry: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("FAIL: %s" % label)


func _unit_hex() -> PackedVector2Array:
	var u := PackedVector2Array()
	u.resize(6)
	for i in range(6):
		var ang := deg_to_rad(60.0 * float(i) - 30.0)
		u[i] = Vector2(cos(ang), sin(ang))
	return u


func _build_cylindrical_grid(w: int, h: int, hex_size: float) -> Dictionary:
	var n := w * h
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	var raw_pos: Dictionary = {}
	var coord_to_idx: Dictionary = {}
	for r in range(h):
		for col in range(w):
			var idx := r * w + col
			var q := col - (r >> 1)
			raw_pos[idx] = HexUtilsScript.cube_to_world(q, r, hex_size)
			coord_to_idx[Vector2i(col, r)] = idx
	# Pointy-top odd-r neighbor table matching MapData/HexUtils direction order:
	# dir 0:(+1,0), 1:(+1,-1), 2:(0,-1), 3:(-1,0), 4:(-1,+1), 5:(0,+1) in axial (q, r)
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0),
		Vector2i(1, -1),
		Vector2i(0, -1),
		Vector2i(-1, 0),
		Vector2i(-1, 1),
		Vector2i(0, 1),
	]
	for r in range(h):
		for col in range(w):
			var idx := r * w + col
			var q := col - (r >> 1)
			for d in range(6):
				var nq := q + dirs[d].x
				var nr := r + dirs[d].y
				if nr < 0 or nr >= h:
					continue
				var ncol := posmod(nq + (nr >> 1), w)
				neighbors[idx * 6 + d] = int(coord_to_idx[Vector2i(ncol, nr)])
	return {
		"n": n,
		"neighbors": neighbors,
		"raw_pos": raw_pos,
		"period": HexUtilsScript.wrap_period_x(w, hex_size),
	}


func _run() -> void:
	var hex_size := 22.0
	var w := 12
	var h := 6
	var grid := _build_cylindrical_grid(w, h, hex_size)
	var n: int = grid.n
	var neighbors: PackedInt32Array = grid.neighbors
	var raw_pos: Dictionary = grid.raw_pos
	var period: float = grid.period
	var unit_hex := _unit_hex()
	var hex_dx := sqrt(3.0) * hex_size

	# --- Case 1: District straddling the east/west wrap seam (cols 10, 11, 0, 1 on rows 2..3) ---
	var members := PackedByteArray()
	members.resize(n)
	var member_indices := PackedInt32Array()
	for r: int in [2, 3]:
		for col: int in [10, 11, 0, 1]:
			var idx := r * w + col
			members[idx] = 1
			member_indices.append(idx)

	var unwrapped := HoverGeometry.unwrap_member_positions(
		member_indices, members, raw_pos, neighbors, period)
	var positions: Dictionary = unwrapped.get("positions", {})
	var centroid: Vector2 = unwrapped.get("centroid", Vector2.ZERO)
	var max_radius := float(unwrapped.get("max_radius", 0.0))

	var seam_left: Vector2 = positions[2 * w + 11]
	var seam_right: Vector2 = positions[2 * w + 0]
	_expect("adjacent seam cells stay 1 hex apart horizontally",
		absf((seam_right.x - seam_left.x) - hex_dx) < 0.01)
	_expect("unwrapped radius is compact (~2 hexes, not half the map)",
		max_radius < hex_dx * 3.0)
	_expect("centroid normalized into [0, period)",
		centroid.x >= 0.0 and centroid.x < period)

	var contour_res := HoverGeometry.collect_boundary_contours(
		member_indices, members, positions, neighbors, unit_hex, hex_size)
	var contours: Array = contour_res.get("contours", [])
	_expect("wrapped district produces 1 single contour", contours.size() == 1)
	if contours.size() == 1:
		_expect("wrapped district contour is closed", bool(contours[0].get("closed", false)))
	_expect("wrapped district contour can fill without seam break",
		bool(contour_res.get("contour_fill", false)))

	# --- Case 2: Multi-period wrap_delta_x ---
	_expect("wrap_delta_x handles multi-period negative delta",
		absf(HoverGeometry.wrap_delta_x(-155.0, 100.0) - 45.0) < 0.001)
	_expect("wrap_delta_x handles positive wrap delta",
		absf(HoverGeometry.wrap_delta_x(95.0, 100.0) - (-5.0)) < 0.001)

	# --- Case 3: District with a 1-hex hole keeps closed loops but falls back to hex fill ---
	var hole_members := PackedByteArray()
	hole_members.resize(n)
	var hole_indices := PackedInt32Array()
	var center_idx := 2 * w + 0  # centered on the wrap seam!
	for d in range(6):
		var nb := int(neighbors[center_idx * 6 + d])
		hole_members[nb] = 1
		hole_indices.append(nb)
	var hole_unwrapped := HoverGeometry.unwrap_member_positions(
		hole_indices, hole_members, raw_pos, neighbors, period)
	var hole_res := HoverGeometry.collect_boundary_contours(
		hole_indices, hole_members, hole_unwrapped.get("positions", {}), neighbors, unit_hex, hex_size)
	var hole_contours: Array = hole_res.get("contours", [])
	_expect("seam-centered ring produces 2 closed loops (outer + inner hole)",
		hole_contours.size() == 2 and bool(hole_contours[0].get("closed", false)) and bool(hole_contours[1].get("closed", false)))
	_expect("ring with hole disables contour_fill so hole is not painted over",
		not bool(hole_res.get("contour_fill", true)))


func _test_baked_surface() -> void:
	var map := MapData.new(8, 6)
	for row in 6:
		for col in 8:
			var cube := HexUtils.offset_to_cube(col, row)
			map.set_cell(HexCell.new(cube.x, cube.y))
	map.rebuild_soa_from_cells()
	map.visible_arr.fill(1)
	var layer := DistrictHoverLayer.new()
	layer._map = map
	layer._hex_size = 22.0
	layer._wrap_period_x = HexUtils.wrap_period_x(8, 22.0)
	layer._cell_dids.resize(map.cell_count())
	var center := map.get_cell_by_cube(HexUtils.offset_to_cube(0, 2))
	for d in 6:
		layer._cell_dids[map.neighbor_index(center.index, d)] = 7
	var geometry := layer._build_district_geometry(7)
	_expect("visible seam ring has a surface", geometry.has("surface"))
	if geometry.has("surface"):
		var arrays: Array = geometry.surface.surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		_expect("hole excluded from fill", uv.size() == 24)
		var count := 0
		for i in range(0, uv.size(), 4):
			var mask := roundi(absf(uv[i].x)) - 1
			for d in 6:
				count += (mask >> d) & 1
		_expect("shared edges removed, inner and outer edges kept", count == 24)
	var plan = preload("res://scripts/rendering/district_planning_preview_draw.gd").build(
		layer, {"abandoned_cells":PackedInt32Array([center.index])}, [])
	var marks: PackedVector2Array = plan.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	_expect("planning encodes six warped edges and dashed style", marks[0].abs() == Vector2(64,3))
	layer.free()
