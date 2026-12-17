extends SceneTree

# Compare actual packed layouts across observations. The planner must recover the
# same core from a cold cache, even if the last observed population was smaller.
var _checks := 0
var _failures := 0


func _init() -> void:
	_run.call_deferred()


func _expect(label: String, passed: bool) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		push_error(label)


func _cache(seed_value: int, wet: bool = false) -> Object:
	var cache: Object = ClassDB.instantiate("NativeBuildingVisualCache")
	var config := {
		"cell_count": 2, "map_width": 2, "chunk_size": 16, "hex_size": 22.0,
		"cell_pos_x": PackedFloat32Array([0, sqrt(3.0)]), "cell_pos_y": PackedFloat32Array([0, 0]),
		"type_to_archetype": PackedByteArray([0, 0, 0, 0, 2, 0]),
		"type_to_family": PackedByteArray([0, 1, 2, 3, 11, 0]),
		"type_produces_grain": PackedByteArray([1, 0, 0, 0, 0, 0]),
		"layout_seed": seed_value, "quality": 2,
	}
	if wet:
		var river := PackedFloat32Array()
		for y in 49:
			for x in 49:
				river.append(1.0 if y >= 32 and y <= 36 else 0.0)
		config.merge({"flow_w": 49, "flow_h": 49, "flow_origin_x": -24.0,
			"flow_origin_y": -24.0, "flow_size_x": 48.0, "flow_size_y": 48.0, "flow_buffer": river})
	_expect("configure", cache.configure(config).ok)
	return cache


func _road(width: float) -> Dictionary:
	return {"edge_cells": PackedInt32Array([0, 1]), "edge_offsets": PackedInt32Array([0, 2]),
		"edge_points": PackedVector2Array([Vector2.ZERO, Vector2(sqrt(3.0) * 22.0, 0)]),
		"edge_half_widths": PackedFloat32Array([width])}


func _observe(cache: Object, tier: int, era: int, mix: Array = [], living: int = 3) -> Dictionary:
	var ids := PackedInt32Array()
	var counts := PackedInt64Array()
	for i in mix.size():
		if mix[i] > 0:
			ids.append(i)
			counts.append(mix[i])
	var changed: Dictionary = cache.submit_cells({
		"cell_indices": PackedInt32Array([0]), "era_indices": PackedInt32Array([era]),
		"is_water": PackedByteArray([0]), "type_offsets": PackedInt32Array([0, ids.size()]),
		"type_indices": ids, "type_counts": counts, "settlement_tiers": PackedByteArray([tier]),
		"living_levels": PackedByteArray([living]), "rich_buckets": PackedByteArray([0]),
		"poor_buckets": PackedByteArray([0]), "neighbor_settlement_masks": PackedByteArray([1]),
	})
	_expect("observation commits", changed.ok and cache.wait_idle(5000))
	return cache.build_chunk(0, 4096)


func _lots(frame: Dictionary) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	var buffer: PackedFloat32Array = frame.buffer
	for i in range(0, buffer.size(), 16):
		if int(buffer[i + 15] * 32.0) < 18:
			positions.append(Vector2(buffer[i + 3], buffer[i + 7]))
	return positions


func _plaza(frame: Dictionary) -> PackedFloat32Array:
	var ground: PackedFloat32Array = frame.decal_buffer
	for i in range(0, ground.size(), 16):
		if int(ground[i + 15] * 16.0) == 0:
			return ground.slice(i, i + 8)
	return PackedFloat32Array()


func _same(a: Dictionary, b: Dictionary) -> bool:
	return a.buffer == b.buffer and a.decal_buffer == b.decal_buffer


func _spokes(frame: Dictionary) -> Array[Vector2]:
	var road_vectors: Array[Vector2] = []
	var buffer: PackedFloat32Array = frame.decal_buffer
	var plaza := _plaza(frame)
	var center := Vector2(plaza[3], plaza[7])
	for i in range(0, buffer.size(), 16):
		if int(buffer[i + 15] * 16.0) != 1:
			continue
		var mid := Vector2(buffer[i + 3], buffer[i + 7])
		var extent := Vector2(buffer[i], buffer[i + 4])
		if (mid - extent).distance_to(center) < 0.5:
			road_vectors.append(extent)
	return road_vectors


func _growth(with_road: bool) -> void:
	var cache := _cache(731)
	if with_road:
		_expect("known road accepted", cache.update_road_geometry(_road(0.53)).ok)
	var hamlet := _observe(cache, 2, 2)
	var old_lots := _lots(hamlet)
	var town := _observe(cache, 4, 4, [40, 0, 0, 0, 30])
	var mix := [120, 40, 60, 35, 200]
	var city := _observe(cache, 7, 9, mix, 5)
	var new_lots := _lots(city)
	var town_lots := _lots(town)
	var kept := 0
	var town_kept := 0
	for p in old_lots:
		if town_lots.has(p) and new_lots.has(p):
			kept += 1
	for p in town_lots:
		if new_lots.has(p):
			town_kept += 1
	print("[growth] road=", with_road, " retained=", kept, "/", old_lots.size(),
		" town=", _lots(town).size(), " city=", new_lots.size(),
		" town_retained=", town_kept, "/", town_lots.size())
	_expect("founding plots survive new industries, higher tiers and era changes",
		old_lots.size() >= 3 and kept == old_lots.size())
	_expect("established town buildings survive later growth and new industries",
		town_kept == town_lots.size())
	_expect("the plaza keeps its footprint and bearing", not _plaza(hamlet).is_empty()
		and _plaza(hamlet) == _plaza(town) and _plaza(hamlet) == _plaza(city))
	var old_streets := _spokes(hamlet)
	var new_streets := _spokes(city)
	var continued := 0
	for old in old_streets:
		for street in new_streets:
			if street.normalized().is_equal_approx(old.normalized()) and street.length() >= old.length():
				continued += 1
				break
	_expect("the original street survives and new streets extend the town",
		not old_streets.is_empty() and continued == old_streets.size() and new_streets.size() > continued)
	_expect("the town extends into a second belt", new_lots.size() > old_lots.size()
		and new_lots.any(func(p: Vector2): return p.length() > 8.0))
	var planned: int = cache.diagnostics().planned_cells
	_expect("repeated observations reuse the existing plan", _same(city, _observe(cache, 7, 9, mix, 5))
		and cache.diagnostics().planned_cells == planned)
	var cold := _cache(731)
	if with_road:
		cold.update_road_geometry(_road(0.53))
	_expect("same-day cold load reproduces incremental development", _same(city, _observe(cold, 7, 9, mix, 5)))
	var another := _cache(733)
	_expect("world seed changes the street layout", _plaza(_observe(another, 2, 2)) != _plaza(hamlet))
	another.shutdown()
	_expect("decline returns to the same village", _same(hamlet, _observe(cache, 2, 2)))
	if with_road:
		cache.update_road_geometry(_road(1.14))
		var widened := _observe(cache, 2, 2)
		_expect("a road grade change respects the original frontage", _lots(widened) == old_lots)
	var forgotten := _observe(cache, 0, 0)
	_expect("forgotten buildings disappear", forgotten.buffer.is_empty() and forgotten.decal_buffer.is_empty())
	cache.shutdown()
	cold.shutdown()


func _land_use() -> void:
	var cache := _cache(119, true)
	cache.update_road_geometry(_road(1.14))
	var frame := _observe(cache, 2, 5, [100, 100, 100, 100])
	var ground: PackedFloat32Array = frame.decal_buffer
	var classes := {}
	var strip_axes: Array[Vector2] = []
	var parallel := false
	var dry := true
	var clear_road := true
	var all_cereals := true
	for i in range(0, ground.size(), 16):
		var kind := int(ground[i + 15] * 16.0)
		if kind not in [2, 7, 8, 9]:
			continue
		if kind == 2 and ground[i + 8] >= 0.45:
			all_cereals = false
		var center := Vector2(ground[i + 3], ground[i + 7])
		var u := Vector2(ground[i], ground[i + 4])
		var v := Vector2(ground[i + 1], ground[i + 5])
		var reach_y := absf(u.y) + absf(v.y)
		dry = dry and (center.y + reach_y < 7.42 or center.y - reach_y > 12.58)
		clear_road = clear_road and (center.x + absf(u.x) + absf(v.x) < 0.0 or absf(center.y) - reach_y >= 1.14)
		if center.length() > 9.0:
			classes[kind] = true
			for a in strip_axes:
				if a.is_equal_approx(u.normalized()):
					parallel = true
			strip_axes.append(u.normalized())
	print("[land use] parcel types=", classes, " outer=", strip_axes.size(), " grouped=", parallel)
	_expect("mixed farms use neighboring parallel strips of each observed kind", classes.size() == 4 and parallel)
	_expect("planting and paddies avoid actual river water", dry)
	_expect("cultivated parcels leave the entire road clear", clear_road)
	_expect("grain producers give every inner and outer field the cereal style", all_cereals)
	var tubers := _observe(cache, 2, 5, [0, 0, 0, 0, 0, 120])
	var rows := 0
	for i in range(0, tubers.decal_buffer.size(), 16):
		if int(tubers.decal_buffer[i + 15] * 16.0) == 2:
			var crop: float = tubers.decal_buffer[i + 8]
			_expect("row crops have their own style", crop >= 0.45 and crop < 0.8)
			rows += 1
	_expect("tuber producers still get usable farmland", rows > 0)
	var industrial := _observe(cache, 2, 5, [0, 0, 0, 0, 400])
	var fields := 0
	for i in range(15, industrial.decal_buffer.size(), 16):
		if int(industrial.decal_buffer[i] * 16.0) in [2, 7, 8, 9]:
			fields += 1
	_expect("an industrial town cannot inherit old crops", fields == 0)
	cache.shutdown()


func _curved_frontage() -> void:
	# This seed previously lost two of its six houses to the new wall.
	var cache := _cache(31)
	var road := _road(0.53)
	road.edge_offsets = PackedInt32Array([0, 5])
	road.edge_points = PackedVector2Array([Vector2(1.25, -0.5), Vector2(4.25, -0.5),
		Vector2(6.25, 3.5), Vector2(11.25, 6), Vector2(sqrt(3.0) * 22.0, 0)])
	_expect("the curved trade route connects", cache.update_road_geometry(road).ok)
	var old_lots := _lots(_observe(cache, 2, 1))
	var town := _observe(cache, 4, 4, [40, 0, 0, 0, 30])
	var new_lots := _lots(town)
	_expect("fortifications respect the original lots on a bend", old_lots.size() == 6
		and old_lots.all(func(p: Vector2): return new_lots.has(p)))
	cache.shutdown()


func _run() -> void:
	_growth(false)
	_growth(true)
	_curved_frontage()
	_land_use()
	print("building visual growth: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
