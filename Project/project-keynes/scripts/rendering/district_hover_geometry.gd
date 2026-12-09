extends RefCounted

## 行政区划悬停轮廓与圆柱地图跨接缝展开纯几何工具。
## 供 DistrictHoverLayer 构建单区抬升几何，同时支持无头单元测试。

static func wrap_delta_x(dx: float, period: float) -> float:
	if period <= 0.0001:
		return dx
	var half := period * 0.5
	return fposmod(dx + half, period) - half


static func circular_mean_x(xs: PackedFloat32Array, period: float) -> float:
	if xs.is_empty():
		return 0.0
	if period <= 0.0001:
		var s := 0.0
		for x in xs:
			s += x
		return s / float(xs.size())
	var sum_cos := 0.0
	var sum_sin := 0.0
	for x in xs:
		var ang := (x / period) * TAU
		sum_cos += cos(ang)
		sum_sin += sin(ang)
	if absf(sum_cos) < 1e-6 and absf(sum_sin) < 1e-6:
		return fposmod(xs[0], period)
	return fposmod(atan2(sum_sin, sum_cos) / TAU, 1.0) * period


static func unwrap_member_positions(
	member_indices: PackedInt32Array,
	members: PackedByteArray,
	raw_positions: Dictionary,
	neighbors: PackedInt32Array,
	wrap_period_x: float
) -> Dictionary:
	var result := {
		"positions": {},
		"centroid": Vector2.ZERO,
		"max_radius": 0.0,
	}
	if member_indices.is_empty():
		return result

	var n := members.size()
	var unwrapped: Dictionary = {}
	if wrap_period_x <= 0.0001:
		for idx in member_indices:
			unwrapped[idx] = raw_positions[idx]
	else:
		var xs := PackedFloat32Array()
		xs.resize(member_indices.size())
		for i in member_indices.size():
			xs[i] = (raw_positions[member_indices[i]] as Vector2).x
		var anchor_x := circular_mean_x(xs, wrap_period_x)

		var placed := PackedByteArray()
		placed.resize(n)
		var queue := PackedInt32Array()
		for start_idx in member_indices:
			if placed[start_idx] != 0:
				continue
			var raw_start: Vector2 = raw_positions[start_idx]
			var sx := anchor_x + wrap_delta_x(raw_start.x - anchor_x, wrap_period_x)
			unwrapped[start_idx] = Vector2(sx, raw_start.y)
			placed[start_idx] = 1
			queue.clear()
			queue.append(start_idx)
			var head := 0
			while head < queue.size():
				var u := int(queue[head])
				head += 1
				var ux := (unwrapped[u] as Vector2).x
				var base_n := u * 6
				if base_n + 6 > neighbors.size():
					continue
				for d in range(6):
					var nb := int(neighbors[base_n + d])
					if nb < 0 or nb >= n or members[nb] == 0 or placed[nb] != 0:
						continue
					var raw_nb: Vector2 = raw_positions[nb]
					var nx := ux + wrap_delta_x(raw_nb.x - ux, wrap_period_x)
					unwrapped[nb] = Vector2(nx, raw_nb.y)
					placed[nb] = 1
					queue.append(nb)

	var sum_pos := Vector2.ZERO
	for idx in member_indices:
		sum_pos += unwrapped[idx] as Vector2
	var centroid := sum_pos / float(member_indices.size())

	if wrap_period_x > 0.0001:
		var norm_shift := -floorf(centroid.x / wrap_period_x) * wrap_period_x
		if not is_zero_approx(norm_shift):
			centroid.x += norm_shift
			for idx in member_indices:
				var p: Vector2 = unwrapped[idx]
				p.x += norm_shift
				unwrapped[idx] = p

	var max_r_sq := 0.0
	for idx in member_indices:
		var d_sq := (unwrapped[idx] as Vector2).distance_squared_to(centroid)
		if d_sq > max_r_sq:
			max_r_sq = d_sq

	result["positions"] = unwrapped
	result["centroid"] = centroid
	result["max_radius"] = sqrt(max_r_sq)
	return result


static func collect_boundary_contours(
	member_indices: PackedInt32Array,
	members: PackedByteArray,
	unwrapped_positions: Dictionary,
	neighbors: PackedInt32Array,
	unit_hex: PackedVector2Array,
	hex_size: float
) -> Dictionary:
	var n := members.size()
	var boundary_a := PackedVector2Array()
	var boundary_b := PackedVector2Array()
	for idx in member_indices:
		if not unwrapped_positions.has(idx):
			continue
		var center: Vector2 = unwrapped_positions[idx]
		var base_n := idx * 6
		if base_n + 6 > neighbors.size():
			continue
		for d in range(6):
			var nb := int(neighbors[base_n + d])
			if nb >= 0 and nb < n and members[nb] != 0:
				continue
			var va := (6 - d) % 6
			var p0 := center + unit_hex[va] * hex_size
			var p1 := center + unit_hex[(va + 1) % 6] * hex_size
			boundary_a.append(p0)
			boundary_b.append(p1)
	var contours := chain_boundary_edges(boundary_a, boundary_b)
	return {
		"contours": contours,
		"contour_fill": contours_can_fill(contours),
	}


static func chain_boundary_edges(edge_a: PackedVector2Array, edge_b: PackedVector2Array) -> Array:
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


static func contours_can_fill(contours: Array) -> bool:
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
