extends RefCounted

# encode_body (world_ext_building_visual.cpp), building_form.gdshaderinc.
const SAMPLE_LIMIT := 96
const PLAZA := 0
const STREET := 1
const YARD := 4
const GARDEN := 10
const TIMBER := 11
const GROUND_LIMIT := 16
const QUAY := 13 # encode_ground, only emitted by build_fishery
const GROUND_SPRITES := {YARD: 12, TIMBER: 13, GARDEN: 14, QUAY: 15}
const QUAY_LIMIT := 4
const GABLE := 0
const HIPPED := 1
const CONE := 2
const CHIMNEY := 11
const SERVICE := 5 # Includes kSlotHouse; the buffer has no separate house bit.
const ROOF_LIFT := 16.0 * 0.30 # BF_HEIGHT_RANGE * building_compound.oblique


static func sample(body: PackedFloat32Array, count: int, map: MapData) -> PackedVector4Array:
	var anchors := PackedVector4Array()
	if map == null or map.width <= 0 or map.height <= 0 or count <= 0 or body.size() < count * 16:
		return anchors
	var cells := map.cell_count()
	if cells <= 0:
		return anchors
	var xs := map.cell_pos_x_arr
	var ys := map.cell_pos_y_arr
	var houses := {}
	var stacks := {}
	var samples := mini(count, SAMPLE_LIMIT)
	for i in samples:
		# Jitter within equal strata so repeated lot layouts cannot alias a fixed stride.
		var n := floori((i + ((i * 37 + 17) % 97) / 97.0) * count / samples)
		var p := n * 16
		var form := int(body[p + 15] * 32.0)
		var stack := form == CHIMNEY
		if not stack:
			if form != GABLE and form != HIPPED and form != CONE:
				continue
			if roundi(body[p + 12] * 65.0) % 6 != SERVICE:
				continue
		# encode_body stores an internal index, not the row-major cell-table offset.
		var encoded := body[p + 14]
		if not is_finite(encoded) or encoded < 0.0 or encoded > 1.0:
			continue
		var cell := roundi(encoded * maxi(1, cells - 1))
		if cell >= cells or cell >= xs.size() or cell >= ys.size() or not is_finite(xs[cell]) or not is_finite(ys[cell]):
			continue
		# Invert HexUtils.cube_to_world at unit radius, including the odd-row shift.
		var row := roundi(ys[cell] / 1.5)
		var col := roundi(xs[cell] / sqrt(3.0) - 0.5 * (row & 1))
		if not map.has_offset(col, row):
			continue
		# Native chunks group internal indices, so never fold true positions modulo 16.
		var shift := 3 if stack else 0 # A hearth per inhabited cell; industrial plumes are sparser.
		var slot := Vector2i(col >> shift, row >> shift)
		var best := stacks if stack else houses
		# Prefer low LOD rank and tall, broad roofs over attached sheds.
		var score := body[p + 9] * (2.0 - body[p + 11])
		if not stack:
			score *= absf(body[p] * body[p + 5] - body[p + 1] * body[p + 4])
		if score > 0.0 and (not best.has(slot) or score > best[slot].z):
			best[slot] = Vector3(p, row * map.width + col, score)

	_emit(anchors, body, houses.values(), 16, 0)
	_emit(anchors, body, stacks.values(), 4, 8)
	return anchors


static func _emit(anchors: PackedVector4Array, body: PackedFloat32Array,
		winners: Array, limit: int, kind: int) -> void:
	var count := mini(limit, winners.size())
	for i in count:
		var winner: Vector3 = winners[floori((i + 0.5) * winners.size() / count)]
		var p := int(winner.x)
		var center := Vector2(body[p + 3], body[p + 7])
		var roof_y := center.y - body[p + 9] * ROOF_LIFT
		anchors.append(Vector4(center.x, roof_y, winner.y, kind))


## One scan of encode_ground data for the entire chunk. Oriented details use
## the fractional part of w for turns. The walking segment stays inside a road;
## the plaza center is reserved for the existing fire, well or fountain.
static func append_ground(anchors: PackedVector4Array, decals: PackedFloat32Array,
		count: int, map: MapData, radius: float) -> void:
	if count <= 0 or decals.size() < count * 16 or map == null or radius <= 0.0:
		return
	var n := map.cell_count()
	if n == 0 or map.cell_pos_x_arr.size() != n or map.cell_pos_y_arr.size() != n:
		return
	var quays := PackedInt32Array()
	var streets := PackedInt32Array()
	var details := PackedVector4Array()
	var probes := mini(count, 64)
	for i in probes:
		var p := floori((i + 0.5) * count / probes) * 16
		var kind := int(decals[p + 15] * 16.0)
		if kind != QUAY and (details.size() >= GROUND_LIMIT or (kind != PLAZA and kind != STREET \
				and kind != YARD and kind != GARDEN and kind != TIMBER)):
			continue
		var encoded := decals[p + 14]
		if not is_finite(encoded) or encoded < 0 or encoded > 1:
			continue
		var source := roundi(encoded * (n - 1))
		var cell_pos := Vector2(map.cell_pos_x_arr[source], map.cell_pos_y_arr[source])
		if not cell_pos.is_finite():
			continue
		var row := roundi(cell_pos.y / 1.5)
		var col := roundi(cell_pos.x / sqrt(3.0) - 0.5 * (row & 1))
		if not map.has_offset(col, row):
			continue
		var offset := row * map.width + col
		if kind == QUAY and quays.size() < QUAY_LIMIT and not quays.has(source) \
				and map.has_indices() and map.is_water_arr.size() == n:
			for j in 6:
				var water := map.neighbor_index(source, (j + offset) % 6)
				if water < 0 or water >= n or map.is_water_arr[water] == 0:
					continue
				var coast := Vector2(map.cell_pos_x_arr[water], map.cell_pos_y_arr[water]) * radius
				if not coast.is_finite():
					continue
				anchors.append(Vector4(coast.x, coast.y, offset, 9))
				quays.append(source)
				break
		if details.size() >= GROUND_LIMIT:
			continue
		var pos := Vector2(decals[p + 3], decals[p + 7])
		var axis := Vector2(decals[p], decals[p + 4])
		var side := Vector2(decals[p + 1], decals[p + 5])
		if not pos.is_finite() or not axis.is_finite() or not side.is_finite():
			continue
		var unit := radius / 22.0
		var half_length := axis.length() / unit
		var half_width := side.length() / unit
		var sprite := 0
		match kind:
			STREET:
				# Keep up to two different street directions per settlement.
				var street := source * 2 + int(absf(axis.y) > absf(axis.x))
				if half_length < 4.5 or half_width < 0.20 or streets.has(street):
					continue
				streets.append(street)
				sprite = 10
			PLAZA:
				if half_length < 1.85 or half_width < 1.85 or decals[p + 9] > 0.5:
					continue
				pos -= side * 0.55
				sprite = 11
			YARD, GARDEN, TIMBER, QUAY:
				if half_width < 0.38 or half_length < 0.8:
					continue
				if kind == YARD and decals[p + 9] > 0.5:
					continue # Mud and puddles are not storage yards.
				if kind == GARDEN and decals[p + 9] > 0.5:
					continue # Preserve pools.
				sprite = GROUND_SPRITES[kind]
				if kind == QUAY:
					pos += axis * 0.42
		var turns := minf(fposmod(axis.angle() / TAU, 1.0), 0.99999)
		details.append(Vector4(pos.x, pos.y, offset, sprite + turns))
	anchors.append_array(details)
