extends RefCounted
class_name DCOceanFlowTextureBaker

## Builds the smooth low-resolution RG8 ocean current flowmap (`world.ocean_current_flow_tex`)
## from visual copies of hex ocean currents (6-neighbor smoothing + coastal extrapolation +
## dual-triangle barycentric interpolation + cylindrical separable Gaussian blur).
## Never mutates authoritative simulation columns or `world.ocean_current_buffer`.

const PhysicalSolveBakerScript = preload("res://scripts/rendering/bakers/physical_solve_baker.gd")

const _SQRT3 := 1.7320508075688772
const _SQRT3_OVER_3 := 0.5773502691896258
const _SMOOTH_PASSES := 2
const _COAST_EXTRAPOLATE_RINGS := 2
const _BLUR_PASSES := 2
const _MAX_FLOW_DIM := 384
const _GAUSS_W := [0.0625, 0.25, 0.375, 0.25, 0.0625]


static func resolve_flow_size(derived_size: Vector2i) -> Vector2i:
	var w: int = derived_size.x
	var h: int = derived_size.y
	if w <= 0 or h <= 0:
		return Vector2i.ZERO
	var scale_div: float = maxf(4.0, float(maxi(w, h)) / float(_MAX_FLOW_DIM))
	var flow_w: int = clampi(int(round(float(w) / scale_div)), mini(w, 64), w)
	var flow_h: int = clampi(int(round(float(h) / scale_div)), mini(h, 48), h)
	return Vector2i(flow_w, flow_h)


static func update_ocean_current_flow_texture(baker: MapBaker, world: WorldData) -> void:
	if world == null:
		return
	var derived_w: int = world.derived_size.x
	var derived_h: int = world.derived_size.y
	if derived_w <= 0 or derived_h <= 0:
		world.ocean_current_flow_tex = null
		return

	var flow_size: Vector2i = resolve_flow_size(world.derived_size)
	if flow_size.x <= 0 or flow_size.y <= 0:
		world.ocean_current_flow_tex = null
		return

	var map: MapData = baker._last_bake_map if baker != null else null
	var hex_size: float = _resolve_hex_size(baker, map, world)
	var flow_bytes := PackedByteArray()
	var flow_w: int = flow_size.x
	var flow_h: int = flow_size.y

	var has_hex_geom: bool = (
		map != null
		and map.width > 0
		and map.height > 0
		and map.soa_size() > 0
		and hex_size > 0.001
		and world.world_bounds.size.x > 0.001
		and world.world_bounds.size.y > 0.001
	)
	if has_hex_geom and _has_hex_ocean_currents(baker, map):
		var o2i: PackedInt32Array = build_offset_to_index(map)
		var native_res: Dictionary = PhysicalSolveBakerScript.run_ocean_flow_tex_smooth_native(
			baker, map, world, hex_size, flow_size, o2i,
			_SMOOTH_PASSES, _COAST_EXTRAPOLATE_RINGS, _BLUR_PASSES)
		if not bool(native_res.get("fallback", true)):
			var bytes_v: Variant = native_res.get("flow_bytes", PackedByteArray())
			var nw: int = int(native_res.get("flow_w", flow_w))
			var nh: int = int(native_res.get("flow_h", flow_h))
			if bytes_v is PackedByteArray and (bytes_v as PackedByteArray).size() == nw * nh * 2:
				flow_bytes = bytes_v
				flow_w = nw
				flow_h = nh
		if flow_bytes.is_empty():
			flow_bytes = build_smooth_flow_from_hex_gdscript(
				baker, map, world, hex_size, flow_size,
				_SMOOTH_PASSES, _COAST_EXTRAPOLATE_RINGS, _BLUR_PASSES, o2i)

	if flow_bytes.is_empty():
		var pixel_data: PackedByteArray = world.ocean_current_buffer
		if pixel_data.size() < derived_w * derived_h * 2:
			world.ocean_current_flow_tex = null
			return
		flow_bytes = build_smooth_flow_from_buffer_gdscript(
			pixel_data, world.derived_size, flow_size, world.world_bounds,
			world.wrap_period_x, _BLUR_PASSES)

	if flow_bytes.size() != flow_w * flow_h * 2:
		world.ocean_current_flow_tex = null
		return

	var image := Image.create_from_data(flow_w, flow_h, false, Image.FORMAT_RG8, flow_bytes)
	image.generate_mipmaps()
	var texture_size_matches := false
	if world.ocean_current_flow_tex != null:
		var texture_size: Vector2 = world.ocean_current_flow_tex.get_size()
		texture_size_matches = int(texture_size.x) == flow_w and int(texture_size.y) == flow_h
	if texture_size_matches:
		world.ocean_current_flow_tex.update(image)
	else:
		world.ocean_current_flow_tex = ImageTexture.create_from_image(image)


static func _resolve_hex_size(baker: MapBaker, map: MapData, world: WorldData) -> float:
	if map != null and map.width > 0 and world != null and world.wrap_period_x > 0.001:
		return world.wrap_period_x / (_SQRT3 * float(map.width))
	if baker != null and baker._phys_knob_cache_hex > 0.001:
		return baker._phys_knob_cache_hex
	return 0.0


static func _has_hex_ocean_currents(baker: MapBaker, map: MapData) -> bool:
	if map == null or map.soa_size() <= 0:
		return false
	if baker != null and not baker._runtime_physics_visual_view.is_empty():
		var vx: Variant = baker._runtime_physics_visual_view.get("ocean_current_x", null)
		var vy: Variant = baker._runtime_physics_visual_view.get("ocean_current_y", null)
		if vx is PackedFloat32Array and vy is PackedFloat32Array \
				and (vx as PackedFloat32Array).size() == map.soa_size() \
				and (vy as PackedFloat32Array).size() == map.soa_size():
			return true
	if baker != null and baker._phys_knob_cache_map == map:
		return true
	if map.has_soa() and map.ocean_current_x_arr.size() == map.soa_size() \
			and map.ocean_current_y_arr.size() == map.soa_size():
		for i in range(map.soa_size()):
			if absf(map.ocean_current_x_arr[i]) > 1e-5 or absf(map.ocean_current_y_arr[i]) > 1e-5:
				return true
	return false


static func _is_ocean_flow_terrain(t: int) -> bool:
	return t == int(TerrainType.TERRAIN.OCEAN) \
		or t == int(TerrainType.TERRAIN.COAST) \
		or t == int(TerrainType.TERRAIN.REEF) \
		or t == int(TerrainType.TERRAIN.SEA_ICE) \
		or t == int(TerrainType.TERRAIN.KELP)


static func _is_any_water_terrain(t: int) -> bool:
	return _is_ocean_flow_terrain(t) or t == int(TerrainType.TERRAIN.LAKE)


static func _encode_flow_byte(v: float) -> int:
	if not is_finite(v):
		return 128
	var clamped: float = clampf(v, -1.0, 1.0)
	return clampi(int(floor(clamped * 127.0 + 128.5)), 1, 255)


static func _wrap_x(x: float, wrap_origin_x: float, wrap_period_x: float) -> float:
	if wrap_period_x <= 0.0001:
		return x
	var rel: float = x - wrap_origin_x
	return wrap_origin_x + (rel - wrap_period_x * floor(rel / wrap_period_x))


static func build_offset_to_index(map: MapData) -> PackedInt32Array:
	var map_w: int = map.width
	var map_h: int = map.height
	var o2i := PackedInt32Array()
	o2i.resize(map_w * map_h)
	o2i.fill(-1)
	var cells: Array = map.iter_cells()
	for ci in range(cells.size()):
		var c: HexCell = cells[ci]
		if c == null:
			continue
		var off := HexUtils.cube_to_offset(c.q, c.r)
		if off.y < 0 or off.y >= map_h:
			continue
		o2i[off.y * map_w + posmod(off.x, map_w)] = ci
	return o2i


static func build_smooth_flow_from_hex_gdscript(baker: MapBaker, map: MapData, world: WorldData,
		hex_size: float, flow_size: Vector2i,
		smooth_passes: int = _SMOOTH_PASSES,
		coast_extrapolate_rings: int = _COAST_EXTRAPOLATE_RINGS,
		blur_passes: int = _BLUR_PASSES,
		cached_o2i: PackedInt32Array = PackedInt32Array()) -> PackedByteArray:
	var n_cells: int = map.soa_size()
	var map_w: int = map.width
	var map_h: int = map.height
	var flow_w: int = flow_size.x
	var flow_h: int = flow_size.y
	if n_cells <= 0 or map_w <= 0 or map_h <= 0 or flow_w <= 0 or flow_h <= 0 or hex_size <= 0.0001:
		return PackedByteArray()
	var nb: PackedInt32Array = map.neighbor_indices_packed()
	if nb.size() < n_cells * 6:
		return PackedByteArray()
	var o2i: PackedInt32Array = cached_o2i if cached_o2i.size() == map_w * map_h else build_offset_to_index(map)

	var src_x := PackedFloat32Array()
	var src_y := PackedFloat32Array()
	if baker != null and not baker._runtime_physics_visual_view.is_empty():
		var vx_v: Variant = baker._runtime_physics_visual_view.get("ocean_current_x", null)
		var vy_v: Variant = baker._runtime_physics_visual_view.get("ocean_current_y", null)
		if vx_v is PackedFloat32Array and vy_v is PackedFloat32Array \
				and (vx_v as PackedFloat32Array).size() == n_cells \
				and (vy_v as PackedFloat32Array).size() == n_cells:
			src_x = vx_v
			src_y = vy_v
	if src_x.is_empty():
		if map.has_soa() and map.ocean_current_x_arr.size() == n_cells and map.ocean_current_y_arr.size() == n_cells:
			src_x = map.ocean_current_x_arr
			src_y = map.ocean_current_y_arr
		else:
			src_x.resize(n_cells)
			src_y.resize(n_cells)
			var cells_fb: Array = map.iter_cells()
			for i in range(mini(n_cells, cells_fb.size())):
				var cell: HexCell = cells_fb[i]
				if cell != null:
					src_x[i] = cell.ocean_current.x
					src_y[i] = cell.ocean_current.y

	var terr := PackedByteArray()
	if map.has_soa() and map.terrain_arr.size() == n_cells:
		terr = map.terrain_arr
	else:
		terr.resize(n_cells)
		var cells_t: Array = map.iter_cells()
		for i in range(mini(n_cells, cells_t.size())):
			var cell: HexCell = cells_t[i]
			terr[i] = int(cell.terrain) if cell != null else 0

	var vx := PackedFloat32Array()
	var vy := PackedFloat32Array()
	var valid := PackedByteArray()
	vx.resize(n_cells)
	vy.resize(n_cells)
	valid.resize(n_cells)
	for i in range(n_cells):
		if _is_ocean_flow_terrain(int(terr[i])):
			var cx: float = src_x[i] if is_finite(src_x[i]) else 0.0
			var cy: float = src_y[i] if is_finite(src_y[i]) else 0.0
			vx[i] = clampf(cx, -1.0, 1.0)
			vy[i] = clampf(cy, -1.0, 1.0)
			valid[i] = 1

	var nx := PackedFloat32Array()
	var ny := PackedFloat32Array()
	nx.resize(n_cells)
	ny.resize(n_cells)
	for _pass in range(clampi(smooth_passes, 0, 6)):
		for i in range(n_cells):
			if valid[i] == 0:
				nx[i] = 0.0
				ny[i] = 0.0
				continue
			var sx: float = 0.0
			var sy: float = 0.0
			var cnt: int = 0
			var b: int = i * 6
			for d in range(6):
				var ni: int = nb[b + d]
				if ni >= 0 and ni < n_cells and valid[ni] != 0:
					sx += vx[ni]
					sy += vy[ni]
					cnt += 1
			if cnt > 0:
				var inv_c: float = 1.0 / float(cnt)
				nx[i] = 0.5 * vx[i] + 0.5 * (sx * inv_c)
				ny[i] = 0.5 * vy[i] + 0.5 * (sy * inv_c)
			else:
				nx[i] = vx[i]
				ny[i] = vy[i]
		var tx_arr := vx
		vx = nx
		nx = tx_arr
		var ty_arr := vy
		vy = ny
		ny = ty_arr

	var nvalid := PackedByteArray()
	nvalid.resize(n_cells)
	for _ring in range(clampi(coast_extrapolate_rings, 0, 4)):
		nx = vx.duplicate()
		ny = vy.duplicate()
		nvalid = valid.duplicate()
		for i in range(n_cells):
			if valid[i] != 0 or _is_any_water_terrain(int(terr[i])):
				continue
			var sx: float = 0.0
			var sy: float = 0.0
			var cnt: int = 0
			var b: int = i * 6
			for d in range(6):
				var ni: int = nb[b + d]
				if ni >= 0 and ni < n_cells and valid[ni] != 0:
					sx += vx[ni]
					sy += vy[ni]
					cnt += 1
			if cnt > 0:
				var inv_c: float = 1.0 / float(cnt)
				nx[i] = sx * inv_c
				ny[i] = sy * inv_c
				nvalid[i] = 1
		vx = nx
		vy = ny
		valid = nvalid

	var n_flow: int = flow_w * flow_h
	var fx := PackedFloat32Array()
	var fy := PackedFloat32Array()
	fx.resize(n_flow)
	fy.resize(n_flow)
	var origin: Vector2 = world.world_bounds.position
	var bsize: Vector2 = world.world_bounds.size
	var wrap_period_x: float = world.wrap_period_x
	var dx: float = bsize.x / float(flow_w)
	var dy: float = bsize.y / float(flow_h)
	var inv_s: float = 1.0 / hex_size

	for y in range(flow_h):
		var wy: float = origin.y + (float(y) + 0.5) * dy
		var row_base: int = y * flow_w
		for x in range(flow_w):
			var wx: float = _wrap_x(origin.x + (float(x) + 0.5) * dx, 0.0, wrap_period_x)
			var aq: float = (_SQRT3_OVER_3 * wx - wy / 3.0) * inv_s
			var ar: float = (2.0 / 3.0 * wy) * inv_s
			var oq: int = int(floor(aq))
			var or_: int = int(floor(ar))
			var tx: float = aq - float(oq)
			var ty: float = ar - float(or_)
			var u: int = 1 if (tx + ty >= 1.0) else 0
			var w0: float = (tx + ty - 1.0) if u == 1 else (1.0 - tx - ty)
			var w1: float = (1.0 - tx) if u == 1 else tx
			var w2: float = (1.0 - ty) if u == 1 else ty
			var v0: Vector2 = _sample_hex_vertex(oq + u, or_ + u, map_w, map_h, wrap_period_x, o2i, vx, vy, valid)
			var v1: Vector2 = _sample_hex_vertex(oq + (1 - u), or_ + u, map_w, map_h, wrap_period_x, o2i, vx, vy, valid)
			var v2: Vector2 = _sample_hex_vertex(oq + u, or_ + (1 - u), map_w, map_h, wrap_period_x, o2i, vx, vy, valid)
			fx[row_base + x] = w0 * v0.x + w1 * v1.x + w2 * v2.x
			fy[row_base + x] = w0 * v0.y + w1 * v1.y + w2 * v2.y

	var blurred: Array = _separable_blur(fx, fy, flow_w, flow_h, origin.x, bsize.x, wrap_period_x, clampi(blur_passes, 0, 4))
	return _encode_flow_buffer(blurred[0], blurred[1], n_flow)


static func _sample_hex_vertex(q: int, r: int, map_w: int, map_h: int, wrap_period_x: float,
		o2i: PackedInt32Array, vx: PackedFloat32Array, vy: PackedFloat32Array,
		valid: PackedByteArray) -> Vector2:
	var col: int = q + ((r - (r & 1)) / 2)
	var row: int = clampi(r, 0, map_h - 1)
	if wrap_period_x > 0.0001:
		col = posmod(col, map_w)
	elif col < 0 or col >= map_w:
		return Vector2.ZERO
	var ci: int = o2i[row * map_w + col]
	if ci >= 0 and ci < valid.size() and valid[ci] != 0:
		return Vector2(vx[ci], vy[ci])
	return Vector2.ZERO


static func build_smooth_flow_from_buffer_gdscript(pixel_data: PackedByteArray,
		src_size: Vector2i, flow_size: Vector2i, world_bounds: Rect2,
		wrap_period_x: float, blur_passes: int = _BLUR_PASSES) -> PackedByteArray:
	var sw: int = src_size.x
	var sh: int = src_size.y
	var fw: int = flow_size.x
	var fh: int = flow_size.y
	if sw <= 0 or sh <= 0 or fw <= 0 or fh <= 0 or pixel_data.size() < sw * sh * 2:
		return PackedByteArray()
	var n_flow: int = fw * fh
	var fx := PackedFloat32Array()
	var fy := PackedFloat32Array()
	fx.resize(n_flow)
	fy.resize(n_flow)
	var scale_x: float = float(sw) / float(fw)
	var scale_y: float = float(sh) / float(fh)
	for y in range(fh):
		var y0: int = clampi(int(floor(float(y) * scale_y)), 0, sh - 1)
		var y1: int = clampi(maxi(y0 + 1, int(ceil(float(y + 1) * scale_y))), y0 + 1, sh)
		var row_base: int = y * fw
		for x in range(fw):
			var x0: int = clampi(int(floor(float(x) * scale_x)), 0, sw - 1)
			var x1: int = clampi(maxi(x0 + 1, int(ceil(float(x + 1) * scale_x))), x0 + 1, sw)
			var sx: float = 0.0
			var sy: float = 0.0
			var nz_cnt: int = 0
			for py in range(y0, y1):
				var src_row: int = py * sw
				for px in range(x0, x1):
					var bi: int = (src_row + px) * 2
					var bx: int = int(pixel_data[bi])
					var by: int = int(pixel_data[bi + 1])
					if bx != 128 or by != 128:
						sx += float(bx - 128) / 127.0
						sy += float(by - 128) / 127.0
						nz_cnt += 1
			if nz_cnt > 0:
				var inv_n: float = 1.0 / float(nz_cnt)
				fx[row_base + x] = clampf(sx * inv_n, -1.0, 1.0)
				fy[row_base + x] = clampf(sy * inv_n, -1.0, 1.0)
	var use_wrap: float = wrap_period_x if (world_bounds.size.x > 0.001 and wrap_period_x > 0.001) else 0.0
	var b_passes: int = clampi(blur_passes, 0, 4) if (fw >= 4 and fh >= 4) else 0
	var blurred: Array = _separable_blur(fx, fy, fw, fh, world_bounds.position.x, world_bounds.size.x, use_wrap, b_passes)
	return _encode_flow_buffer(blurred[0], blurred[1], n_flow)


static func _separable_blur(fx_a: PackedFloat32Array, fy_a: PackedFloat32Array,
		flow_w: int, flow_h: int, world_origin_x: float, world_size_x: float,
		wrap_period_x: float, blur_passes: int) -> Array:
	if blur_passes <= 0 or flow_w <= 0 or flow_h <= 0:
		return [fx_a, fy_a]
	var n_flow: int = flow_w * flow_h
	var fx_cur := fx_a.duplicate()
	var fy_cur := fy_a.duplicate()
	var fx_b := PackedFloat32Array()
	var fy_b := PackedFloat32Array()
	fx_b.resize(n_flow)
	fy_b.resize(n_flow)
	var use_wrap: bool = wrap_period_x > 0.0001 and world_size_x > 0.0001
	var dx: float = world_size_x / float(flow_w) if use_wrap else 1.0
	var inv_dx: float = 1.0 / dx if use_wrap else 1.0
	var max_x_f: float = float(flow_w - 1)
	for _pass in range(blur_passes):
		for y in range(flow_h):
			var row_base: int = y * flow_w
			if use_wrap:
				for x in range(flow_w):
					var wx: float = world_origin_x + (float(x) + 0.5) * dx
					var sx: float = 0.0
					var sy: float = 0.0
					for k in range(-2, 3):
						var tap_wx: float = _wrap_x(wx + float(k) * dx, 0.0, wrap_period_x)
						var pos: float = clampf((tap_wx - world_origin_x) * inv_dx - 0.5, 0.0, max_x_f)
						var i0: int = int(floor(pos))
						var i1: int = mini(i0 + 1, flow_w - 1)
						var frac: float = pos - float(i0)
						var w: float = float(_GAUSS_W[k + 2])
						var vx0: float = fx_cur[row_base + i0]
						var vy0: float = fy_cur[row_base + i0]
						sx += (vx0 + (fx_cur[row_base + i1] - vx0) * frac) * w
						sy += (vy0 + (fy_cur[row_base + i1] - vy0) * frac) * w
					fx_b[row_base + x] = sx
					fy_b[row_base + x] = sy
			else:
				for x in range(flow_w):
					var sx: float = 0.0
					var sy: float = 0.0
					for k in range(-2, 3):
						var xi: int = clampi(x + k, 0, flow_w - 1)
						var w: float = float(_GAUSS_W[k + 2])
						sx += fx_cur[row_base + xi] * w
						sy += fy_cur[row_base + xi] * w
					fx_b[row_base + x] = sx
					fy_b[row_base + x] = sy
		for y in range(flow_h):
			var r0: int = clampi(y - 2, 0, flow_h - 1) * flow_w
			var r1: int = clampi(y - 1, 0, flow_h - 1) * flow_w
			var r2: int = y * flow_w
			var r3: int = clampi(y + 1, 0, flow_h - 1) * flow_w
			var r4: int = clampi(y + 2, 0, flow_h - 1) * flow_w
			for x in range(flow_w):
				fx_cur[r2 + x] = (
					fx_b[r0 + x] * 0.0625 + fx_b[r1 + x] * 0.25 +
					fx_b[r2 + x] * 0.375  + fx_b[r3 + x] * 0.25 +
					fx_b[r4 + x] * 0.0625
				)
				fy_cur[r2 + x] = (
					fy_b[r0 + x] * 0.0625 + fy_b[r1 + x] * 0.25 +
					fy_b[r2 + x] * 0.375  + fy_b[r3 + x] * 0.25 +
					fy_b[r4 + x] * 0.0625
				)
	return [fx_cur, fy_cur]


static func _encode_flow_buffer(fx: PackedFloat32Array, fy: PackedFloat32Array, n_flow: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(n_flow * 2)
	for i in range(n_flow):
		out[i * 2] = _encode_flow_byte(fx[i])
		out[i * 2 + 1] = _encode_flow_byte(fy[i])
	return out
