extends RefCounted

## Landmass deposit quotas and global at-least-one-cell floor helpers.

const MIN_DEPOSIT_QUOTA_LANDMASS_CELLS := 8


static func label_landmasses(water: PackedByteArray, neighbors: PackedInt32Array,
		cell_count: int, labels: PackedInt32Array, sizes: PackedInt32Array) -> void:
	labels.resize(cell_count)
	labels.fill(0)
	var pending: Array[int] = []
	for cell in range(cell_count):
		if water[cell] != 0 or labels[cell] != 0:
			continue
		var landmass := sizes.size()
		var size := 0
		labels[cell] = landmass
		pending.append(cell)
		while not pending.is_empty():
			var current: int = pending.pop_back()
			size += 1
			for direction in range(6):
				var neighbor := neighbors[current * 6 + direction]
				if neighbor < 0 or neighbor >= cell_count or water[neighbor] != 0 \
						or labels[neighbor] != 0:
					continue
				labels[neighbor] = landmass
				pending.append(neighbor)
		sizes.append(size)


static func apply_landmass_quota(reserves: PackedFloat32Array, ranked_cells: Array,
		minimum: float, quota: int, labels: PackedInt32Array,
		sizes: PackedInt32Array) -> Vector2i:
	var max_landmass := 0
	for landmass in range(1, sizes.size()):
		max_landmass = maxi(max_landmass, int(sizes[landmass]))
	var quota_min_cells := maxi(
		MIN_DEPOSIT_QUOTA_LANDMASS_CELLS, int(round(0.18 * float(max_landmass))))
	var remaining := PackedInt32Array()
	remaining.resize(sizes.size())
	remaining.fill(0)
	for landmass in range(1, sizes.size()):
		if sizes[landmass] >= quota_min_cells:
			remaining[landmass] = mini(quota, ceili(0.01 * sizes[landmass]))
	for cell in range(labels.size()):
		var landmass := labels[cell]
		if remaining[landmass] > 0 and reserves[cell] >= minimum:
			remaining[landmass] -= 1
	var unmet := 0
	for count in remaining:
		unmet += count
	if unmet == 0:
		return Vector2i.ZERO
	# Native quota ranking uses exact suitability and breaks ties by cell ID.
	ranked_cells.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.suit) > float(b.suit) if a.suit != b.suit else int(a.cell) < int(b.cell))
	var added := 0
	for ranked in ranked_cells:
		var cell := int(ranked.cell)
		var landmass := labels[cell]
		if remaining[landmass] <= 0 or reserves[cell] >= minimum:
			continue
		reserves[cell] = minimum
		remaining[landmass] -= 1
		added += 1
		if added == unmet:
			break
	return Vector2i(added, unmet - added)


static func ensure_world_deposit_floor(reserves: PackedFloat32Array, minimum: float,
		reserve_scale: float, fallback_cell: int) -> bool:
	var n := reserves.size()
	for i in range(n):
		if minimum > 0.0 and reserves[i] >= minimum:
			return false
		if minimum <= 0.0 and reserves[i] > 0.0:
			return false
	if fallback_cell < 0 or fallback_cell >= n:
		return false
	var guarantee_floor := minimum if minimum > 0.0 else maxf(reserve_scale * 0.1, 1.0)
	reserves[fallback_cell] = maxf(reserves[fallback_cell], guarantee_floor)
	return true
