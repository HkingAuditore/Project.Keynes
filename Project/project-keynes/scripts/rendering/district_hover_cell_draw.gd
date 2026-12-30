extends RefCounted

static func draw(layer: DistrictHoverLayer, zc: float) -> void:
	var cell := layer._map.cell_at(layer._active_cell)
	if cell == null:
		return
	var base_pos := HexUtils.cube_to_world(cell.q, cell.r, layer._hex_size)
	var members: PackedByteArray = layer._active_geom.get("members", PackedByteArray())
	var in_lifted := layer._active_did > 0 and layer._district_lift_t > 0.005 \
		and layer._active_cell >= 0 and layer._active_cell < members.size() and members[layer._active_cell] != 0
	var neighbors := layer._map.neighbor_indices_packed() if in_lifted else PackedInt32Array()
	var clip_internal := in_lifted and neighbors.size() >= (layer._active_cell + 1) * 6
	var alpha := clampf(layer._cell_anim_t, 0.0, 1.0)

	var accent := Color(0.96, 0.84, 0.48, 0.96)
	if in_lifted:
		var sw: Color = layer._active_geom.get("color", Color(0.92, 0.78, 0.44))
		accent = sw.lerp(Color(1.0, 0.95, 0.80), 0.62)
		accent.a = 0.98

	var hidden := 0
	var shift := Vector2.ZERO
	var scale := 1.0
	if in_lifted:
		var lift_scale := float(layer._active_geom.get("lift_scale", layer.LIFT_SCALE))
		var positions: Dictionary = layer._active_geom.get("cell_positions", {})
		base_pos = positions.get(layer._active_cell, base_pos)
		shift = layer._transform_lifted(base_pos, layer._active_geom.centroid,
			layer._district_lift_t, zc, lift_scale) - base_pos
		scale = lerpf(1.0, lift_scale, layer._district_lift_t)
	if clip_internal:
		for d in 6:
			var nb := neighbors[layer._active_cell * 6 + d]
			if nb >= 0 and nb < members.size() and members[nb] != 0:
				hidden |= 1 << d

	var outline := layer._hover_outline
	outline.line_color = accent
	outline.fill_color = Color(1.0, 0.96, 0.86, 0.08)
	outline.line_width = maxf(0.85, 1.55 / zc)
	outline.set_hover_display(layer._map, base_pos, layer._hex_size,
		layer._wrap_period_x, shift, scale, hidden, alpha)
