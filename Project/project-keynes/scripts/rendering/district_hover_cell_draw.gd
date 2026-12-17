extends RefCounted

static func draw(layer: DistrictHoverLayer, offsets: PackedFloat32Array, zc: float) -> void:
	var cell := layer._map.cell_at(layer._active_cell)
	if cell == null:
		return
	var base_pos := HexUtils.cube_to_world(cell.q, cell.r, layer._hex_size)
	var members: PackedByteArray = layer._active_geom.get("members", PackedByteArray())
	var in_lifted := layer._active_did > 0 and layer._district_lift_t > 0.005 \
		and layer._active_cell >= 0 and layer._active_cell < members.size() and members[layer._active_cell] != 0
	var neighbors := layer._map.neighbor_indices_packed() if in_lifted else PackedInt32Array()
	var clip_internal := in_lifted and neighbors.size() >= (layer._active_cell + 1) * 6
	var scale_settle := lerpf(layer.CELL_SETTLE_START, 1.0, clampf(layer._cell_anim_t, 0.0, 1.0))
	var alpha := clampf(layer._cell_anim_t, 0.0, 1.0)

	var accent := Color(0.96, 0.84, 0.48, 0.96 * alpha)
	if in_lifted:
		var sw: Color = layer._active_geom.get("color", Color(0.92, 0.78, 0.44))
		accent = sw.lerp(Color(1.0, 0.95, 0.80), 0.62)
		accent.a = 0.98 * alpha

	var outer_w := maxf(1.8, 3.2 / zc)
	var inner_w := maxf(1.2, 1.9 / zc)
	var lift_scale := float(layer._active_geom.get("lift_scale", layer.LIFT_SCALE)) if in_lifted else layer.LIFT_SCALE
	if in_lifted:
		var cell_positions: Dictionary = layer._active_geom.get("cell_positions", {})
		if cell_positions.has(layer._active_cell):
			base_pos = cell_positions[layer._active_cell]

	for ox in offsets:
		var tile_v := Vector2(float(ox), 0.0)
		var center := base_pos + tile_v
		var r := layer._hex_size * scale_settle
		if in_lifted:
			var c_world: Vector2 = layer._active_geom.centroid + tile_v
			center = layer._transform_lifted(center, c_world, layer._district_lift_t, zc, lift_scale)
			r *= lerpf(1.0, lift_scale, layer._district_lift_t)

		var pts := PackedVector2Array()
		pts.resize(6)
		for i in range(6):
			pts[i] = center + layer._unit_hex[i] * r
		layer.draw_colored_polygon(pts, Color(1.0, 0.96, 0.86, 0.08 * alpha))
		var pin_r := maxf(1.2, 1.9 / zc)
		var ink := Color(0.10, 0.07, 0.04, 0.72 * alpha)
		if not clip_internal:
			var ring := pts.duplicate()
			ring.append(pts[0])
			layer.draw_polyline(ring, ink, outer_w, true)
			layer.draw_polyline(ring, accent, inner_w, true)
			for i in range(6):
				layer.draw_circle(pts[i], pin_r, accent)
		else:
			# 与本区其它可见地块共用的边留在区划内部，不描。
			var base_n := layer._active_cell * 6
			for d in range(6):
				var nb := int(neighbors[base_n + d])
				if nb >= 0 and nb < members.size() and members[nb] != 0:
					continue
				var va := (6 - d) % 6
				var p0 := pts[va]
				var p1 := pts[(va + 1) % 6]
				layer.draw_line(p0, p1, ink, outer_w, true)
				layer.draw_line(p0, p1, accent, inner_w, true)
				layer.draw_circle(p0, pin_r, accent)
				layer.draw_circle(p1, pin_r, accent)
