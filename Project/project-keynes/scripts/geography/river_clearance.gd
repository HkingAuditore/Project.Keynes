class_name RiverClearance
extends RefCounted

## Exact world-space visual-river clearance matching C++ DetailRiverClearance::sample_flow.
## Queries river segments binned by odd-r hex grid cell, avoiding fixed-pixel
## quantization of the coarse erosion flow_buffer on large prefabricated maps.


static func is_valid(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var seg_r = data.get("seg_r", PackedFloat32Array())
	var offsets = data.get("cell_offsets", PackedInt32Array())
	return seg_r is PackedFloat32Array and not seg_r.is_empty() \
		and offsets is PackedInt32Array and offsets.size() >= 2 \
		and float(data.get("band_world", 0.0)) > 0.000001


## Returns [0, 1]: 1 = inside/on the visual river edge, 0 = >= band_world away.
static func sample(data: Dictionary, world_pos: Vector2, wrap_period_x: float) -> float:
	if not is_valid(data):
		return 0.0
	var grid_w: int = int(data.get("grid_w", 0))
	var grid_h: int = int(data.get("grid_h", 0))
	var hs: float = float(data.get("hex_size", 0.0))
	var band: float = float(data.get("band_world", 0.0))
	if grid_w <= 0 or grid_h <= 0 or hs <= 0.0001 or band <= 0.000001:
		return 0.0
	var q_f: float = (0.5773502691896257 * world_pos.x - 0.3333333333333333 * world_pos.y) / hs
	var r_f: float = (0.6666666666666666 * world_pos.y) / hs
	var s_f: float = -q_f - r_f
	var rq: int = int(round(q_f))
	var rr: int = int(round(r_f))
	var rs: int = int(round(s_f))
	var dq: float = absf(float(rq) - q_f)
	var dr: float = absf(float(rr) - r_f)
	var ds: float = absf(float(rs) - s_f)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	if rr < 0 or rr >= grid_h:
		return 0.0
	var col: int = posmod(rq + ((rr - (rr & 1)) / 2), grid_w)
	var gi: int = rr * grid_w + col
	var offsets: PackedInt32Array = data["cell_offsets"]
	var segs: PackedInt32Array = data["cell_segs"]
	var seg_a: PackedVector2Array = data["seg_a"]
	var seg_b: PackedVector2Array = data["seg_b"]
	var seg_r: PackedFloat32Array = data["seg_r"]
	if gi < 0 or gi + 1 >= offsets.size():
		return 0.0
	var first: int = offsets[gi]
	var end: int = offsets[gi + 1]
	if first < 0 or end > segs.size() or first >= end:
		return 0.0
	var min_edge_dist: float = band
	for i in range(first, end):
		var s: int = segs[i]
		if s < 0 or s >= seg_r.size():
			continue
		var a: Vector2 = seg_a[s]
		var b: Vector2 = seg_b[s]
		var radius: float = seg_r[s]
		var px: float = world_pos.x
		if wrap_period_x > 0.0001:
			px += roundf((a.x - world_pos.x) / wrap_period_x) * wrap_period_x
		var ab: Vector2 = b - a
		var len2: float = ab.length_squared()
		var rel: Vector2 = Vector2(px - a.x, world_pos.y - a.y)
		if len2 > 1e-12:
			var t: float = clampf(rel.dot(ab) / len2, 0.0, 1.0)
			rel -= ab * t
		var edge_dist: float = rel.length() - radius
		if edge_dist <= 0.0:
			return 1.0
		if edge_dist < min_edge_dist:
			min_edge_dist = edge_dist
	return clampf(1.0 - min_edge_dist / band, 0.0, 1.0)
