extends SceneTree

# Headless:
#   godot --headless --path Project/project-keynes --script res://tests/world/vegetation_form_scatter_test.gd
#
# Top-down impostor scatter contract: native encode_detail_scatter and the
# GDScript fallback agree on candidate position, sub_form / element count and
# crown-scaled size; output is deterministic; denser cells promote canopy
# candidates from singles to clusters and groves; same-cell patches respect
# the exclusion radius.

const ShrubLayerScript := preload("res://scripts/rendering/shrub_layer.gd")
const TreeProfile := preload("res://data/visual/tree_default.tres")
const ShrubProfile := preload("res://data/visual/shrub_default.tres")
const RockProfile := preload("res://data/visual/rock_default.tres")
const GrassProfile := preload("res://data/visual/grass_default.tres")
const Suitability := preload("res://scripts/rendering/shrub/cell_suitability.gd")

const HEX := 10.0
const GRID_W := 8
const GRID_H := 6
const ATTEMPTS := 96

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	_test_pack_round_trip()
	_test_surface_scatter()
	_test_grass_lod()
	if not ClassDB.class_exists("DCWorldExt"):
		print("  [SKIP] DCWorldExt unavailable; native form scatter not exercised")
	else:
		_test_canopy_native()
		_test_element_count_native()
		_test_road_clearance()
	print("=== vegetation form scatter: %d checks, %d failures ===" % [_checks, _failures])


func _test_grass_lod() -> void:
	if DCFeatureFlags.is_limited_render_platform():
		return
	var layer = _make_layer(GrassProfile)
	layer._visual_quality = 2
	layer.set_density_detail(2)
	var near_count: int = layer.ShrubScatter._max_per_cell(layer)
	_expect("dense grass increases near coverage within the existing area budget",
		near_count >= 28 and near_count * pow(layer._quality_size_scale(), 2.0) < 20.0)
	layer.set_camera_zoom(1.0, HEX / 14.0)
	_expect("distant grass yields to continuous ground shading", layer._camera_lod_hidden
		and layer.Chunk_budget._lod_visible_count(layer, 30, 13) == 0)
	layer.set_camera_zoom(1.0, HEX / 30.0)
	var middle: int = layer.Chunk_budget._lod_visible_count(layer, 30, 13)
	_expect("pixel scale fades in the stable grass prefix even at unchanged zoom",
		not layer._camera_lod_hidden and layer._lod_alpha > 0.0 and layer._lod_alpha < 1.0
		and middle >= 13 and middle < 30)
	layer.set_camera_zoom(1.0, HEX / 80.0)
	_expect("close grass draws the entire prefix without resampling",
		layer._lod_alpha == 1.0 and layer.Chunk_budget._lod_visible_count(layer, 30, 13) == 30)
	layer.set_density_detail(1)
	_expect("medium density retains the original per-cell limit and scale",
		layer.ShrubScatter._max_per_cell(layer) == 11 and is_equal_approx(layer._quality_size_scale(), 1.06))
	layer.free()


func _test_surface_scatter() -> void:
	var layer = _make_layer(RockProfile)
	var world := WorldData.new()
	world.wrap_period_x = HexUtils.wrap_period_x(GRID_W, HEX)
	world.world_bounds = Rect2(0.0, 0.0, world.wrap_period_x, 90.0)
	# 让凸脊落在圆柱接缝，河道从第二行格心穿过。两个采样场采用不同分辨率。
	world.hm_size = Vector2i(129, 2)
	for y in world.hm_size.y:
		for x in world.hm_size.x:
			world.height_buffer.append(0.65 + 0.08 * cos(TAU * x / 16.0))
	world.derived_size = Vector2i(2, 31)
	for y in world.derived_size.y:
		var flow := maxf(0.0, 1.0 - absf(y - 10.0) * 0.4)
		world.flow_buffer.append(flow)
		world.flow_buffer.append(flow)
	layer._world = world
	layer._bounds = world.world_bounds
	var ridge := Vector2(0.0, 15.0)
	var valley := Vector2(world.wrap_period_x / 16.0, 15.0)
	var slope := ridge.lerp(valley, 0.5)
	_expect("convex crests favour outcrops, hollows favour scree",
		Suitability.surface_weight(layer, ShrubVisualProfile.FORM_ROCK, ridge, 0.0) >
			Suitability.surface_weight(layer, ShrubVisualProfile.FORM_ROCK, valley, 0.0)
		and Suitability.surface_weight(layer, ShrubVisualProfile.FORM_SCREE, ridge, 0.0) <
			Suitability.surface_weight(layer, ShrubVisualProfile.FORM_SCREE, valley, 0.0))
	_expect("grass retreats from steep slopes and brush favours hollows",
		Suitability.surface_weight(layer, ShrubVisualProfile.FORM_GRASS, slope, 0.0) <
			Suitability.surface_weight(layer, ShrubVisualProfile.FORM_GRASS, valley, 0.0)
		and Suitability.surface_weight(layer, ShrubVisualProfile.FORM_SHRUB, ridge, 0.0) <
			Suitability.surface_weight(layer, ShrubVisualProfile.FORM_SHRUB, valley, 0.0))
	_expect("reeds prefer banks over dry ground",
		Suitability.surface_weight(layer, ShrubVisualProfile.FORM_REED, valley, 0.4) >
			Suitability.surface_weight(layer, ShrubVisualProfile.FORM_REED, valley, 0.0))
	if ClassDB.class_exists("DCWorldExt"):
		_test_bare_rock_delta(layer)
	world.height_buffer = PackedFloat32Array([0.5])
	_expect("incomplete height data keeps legacy scatter", not layer._form_knobs().has("surface_response"))
	layer.free()


func _test_bare_rock_delta(layer) -> void:
	var map := MapData.new(GRID_W, GRID_H)
	for row in GRID_H:
		# 逆序插入，防止把 offset 网格下标当成 cell.index。
		for col in range(GRID_W - 1, -1, -1):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.terrain = TerrainType.TERRAIN.MOUNTAIN
			cell.landform = LandformType.LF.MOUNTAIN
			cell.elevation = 0.65
			map.set_cell(cell)
	map.init_soa_from_bake()
	layer._map = map
	var ids := PackedInt32Array()
	for col in GRID_W:
		ids.append(2 * GRID_W + col)
	var buckets := PackedByteArray()
	buckets.resize(map.cell_count())
	buckets[ids[-1]] = 15
	layer.set_settlement_core_buckets(buckets)
	var knobs: Dictionary = layer.Chunk_refresh._build_native_delta_common_knobs(layer)
	var offsets: PackedInt32Array = knobs.get("offset_cell_indices", PackedInt32Array())
	_expect("full and chunk scatter use the same settlement mask and offset lookup",
		layer._form_knobs().get("settlement_core_buckets") == buckets and knobs.settlement_core_buckets == buckets
		and offsets.size() == GRID_W * GRID_H and offsets[2 * GRID_W] == ids[-1])
	knobs["sample_cell_indices"] = ids
	knobs["lod_order_enabled"] = false
	var ext := DCWorldExt.new()
	var result: Dictionary = ext.call("encode_detail_scatter_delta", knobs)
	var buf: PackedFloat32Array = result.get("buffer", PackedFloat32Array())
	_expect("zero vegetation vitality permits rock on bare mountains", not buf.is_empty())
	var cursor := 0
	var parity := true
	for idx in ids:
		var gd: Dictionary = layer.Chunk_refresh._generate_cell_instance_payload(layer, map.cell_at(idx), idx)
		for i in gd.transforms.size():
			if cursor + 16 > buf.size():
				parity = false
				break
			var xf: Transform2D = gd.transforms[i]
			var pos := Vector2(buf[cursor + 3], buf[cursor + 7])
			var size := Vector2(buf[cursor], buf[cursor + 4]).length()
			parity = parity and xf.origin.distance_to(pos) < 1e-3 and absf(xf.x.length() - size) < 1e-3 \
				and gd.customs[i].a == buf[cursor + 15] and layer._world.sample_flow(pos) < layer.profile.river_clear_threshold
			cursor += 16
	_expect("native deltas and script scatter agree on position, size, form and river clearance",
		parity and cursor == buf.size())


func _test_pack_round_trip() -> void:
	var ok := true
	for sub_form in range(3):
		for count in range(1, ShrubLayerScript.FORM_COUNT_MAX + 1):
			var packed: float = ShrubLayerScript.pack_form(sub_form, count)
			ok = ok and ShrubLayerScript.unpack_sub_form(packed) == sub_form \
				and ShrubLayerScript.unpack_form_count(packed) == count
	_expect("pack_form round-trips every sub_form and element count", ok)


func _test_road_clearance() -> void:
	var map := MapData.new(GRID_W, GRID_H)
	for row in GRID_H:
		for col in GRID_W:
			var cube := HexUtils.offset_to_cube(col, row)
			map.set_cell(HexCell.new(cube.x, cube.y))
	map._build_indices()
	var layer = _make_layer(TreeProfile)
	layer._map = map
	var period := HexUtils.wrap_period_x(GRID_W, HEX)
	var west := 2 * GRID_W
	var east := west + GRID_W - 1
	var rows := PackedInt32Array([0])
	var edges := PackedInt32Array()
	for i in map.cell_count():
		if i == west or i == east:
			edges.append(0)
		rows.append(edges.size())
	var a := Vector2(period - sqrt(3.0) * HEX, HEX * 3.0)
	var b := Vector2(period, HEX * 3.0)
	var bend := b + Vector2(-6.0, 3.5)
	var geometry := {
		"road_cell_offsets": rows, "road_cell_edges": edges,
		"edge_cells": PackedInt32Array([east, west]),
		"edge_offsets": PackedInt32Array([0, 3]),
		"edge_points": PackedVector2Array([a, bend, b]),
		"edge_half_widths": PackedFloat32Array([0.52]),
	}
	var knobs := _knobs(layer, [0.80, 0.80])
	knobs["wrap_period_x"] = period
	knobs["center_x"] = PackedFloat32Array([a.x, 0.0])
	knobs["center_y"] = PackedFloat32Array([a.y, b.y])
	knobs["cell_indices"] = PackedInt32Array([east, west])
	var ext := DCWorldExt.new()
	var open: Dictionary = ext.call("encode_detail_scatter", knobs)
	layer.set_road_geometry(geometry)
	var shoulder := Vector2(0.0, b.y - 1.5)
	var grass = _make_layer(GrassProfile)
	grass._map = map
	grass.set_road_geometry(geometry)
	_expect("low grass hugs the shoulder while crowns leave the road clear",
		Suitability.overlaps_road(layer, shoulder, 3.0) and not Suitability.overlaps_road(grass, shoulder, 3.0))
	_expect("the curved segment is respected across the horizontal seam",
		Suitability.overlaps_road(grass, bend - Vector2(period, 0), 0.1)
		and not Suitability.overlaps_road(grass, Vector2(-6.0, b.y), 0.1))
	var request := knobs.duplicate()
	request.merge(layer._form_knobs(), true)
	var result: Dictionary = ext.call("encode_detail_scatter", request)
	var buf: PackedFloat32Array = result.buffer
	_expect("native placement clears roads while keeping off-road crowns",
		_road_hits(layer, open.buffer) > 0 and not buf.is_empty() and _road_hits(layer, buf) == 0)
	_expect("road avoidance agrees with script placement", _gd_parity(layer, request, buf))
	layer._native_delta_common_knobs = request
	layer.set_road_geometry({})
	_expect("clearing roads drops cached exclusions",
		layer._native_delta_common_knobs.is_empty() and not layer._form_knobs().has("road_geometry"))
	layer.set_road_geometry({"edge_points": geometry.edge_points})
	_expect("older geometry without row offsets is ignored", not Suitability.overlaps_road(layer, b, 3.0))
	grass.free()
	layer.free()


func _road_hits(layer, buffer: PackedFloat32Array) -> int:
	var hits := 0
	for i in range(0, buffer.size(), 16):
		var pos := Vector2(buffer[i + 3], buffer[i + 7])
		var size := Vector2(buffer[i], buffer[i + 4]).length()
		if Suitability.overlaps_road(layer, pos, size):
			hits += 1
	return hits


func _test_canopy_native() -> void:
	var layer = _make_layer(TreeProfile)
	var suits := [0.10, 0.35, 0.65, 1.0]
	var knobs := _knobs(layer, suits)
	var ext := DCWorldExt.new()
	var a: Dictionary = ext.call("encode_detail_scatter", knobs)
	var b: Dictionary = ext.call("encode_detail_scatter", knobs)
	_expect("native canopy encode succeeds", not bool(a.get("fallback", true)))
	if bool(a.get("fallback", true)):
		layer.free()
		return
	var buf: PackedFloat32Array = a.get("buffer", PackedFloat32Array())
	_expect("native canopy encode is deterministic", buf == b.get("buffer", PackedFloat32Array()))
	_expect("native canopy encode produces instances", buf.size() >= 16)

	var cells: PackedInt32Array = a.get("cell_indices", PackedInt32Array())
	var mean_count := {}
	var n_by_cell := {}
	var groves := 0
	var sizes_ok := true
	var crown := float(TreeProfile.crown_diameter_hex)
	var size_scale: float = layer._quality_size_scale()
	for i in range(int(buf.size() / 16)):
		var packed := buf[i * 16 + 15]
		var sub_form: int = ShrubLayerScript.unpack_sub_form(packed)
		var count: int = ShrubLayerScript.unpack_form_count(packed)
		var size := Vector2(buf[i * 16 + 0], buf[i * 16 + 4]).length()
		var crown_hex := size * 2.0 * ShrubLayerScript.IMPOSTOR_QUAD_HALF \
			* ShrubLayerScript.crown_local_radius(count) / (HEX * size_scale)
		sizes_ok = sizes_ok and crown_hex >= crown * 0.88 * 0.92 - 1e-3 \
			and crown_hex <= crown * 1.12 * 1.06 + 1e-3
		if sub_form == ShrubLayerScript.SUB_FORM_GROVE:
			groves += 1
			sizes_ok = sizes_ok and count >= 5
		var cell := cells[i]
		mean_count[cell] = float(mean_count.get(cell, 0.0)) + float(count)
		n_by_cell[cell] = int(n_by_cell.get(cell, 0)) + 1
	_expect("every canopy crown keeps crown_diameter_hex across sub_forms", sizes_ok)
	_expect("dense canopy cells form groves", groves > 0)
	var sparse_mean := float(mean_count.get(0, 0.0)) / maxf(float(n_by_cell.get(0, 0)), 1.0)
	var dense_mean := float(mean_count.get(3, 0.0)) / maxf(float(n_by_cell.get(3, 0)), 1.0)
	_expect("crowns per instance grow with cell suitability (%.2f -> %.2f)" % [sparse_mean, dense_mean],
		dense_mean > sparse_mean)
	_expect("same-cell canopy patches respect the exclusion radius", _exclusion_ok(buf, cells))
	_expect("GDScript fallback reproduces native canopy scatter", _gd_parity(layer, knobs, buf))
	layer.free()


func _test_element_count_native() -> void:
	var layer = _make_layer(ShrubProfile)
	var knobs := _knobs(layer, [0.5, 1.0])
	var ext := DCWorldExt.new()
	var res: Dictionary = ext.call("encode_detail_scatter", knobs)
	_expect("native shrub encode succeeds", not bool(res.get("fallback", true)))
	if bool(res.get("fallback", true)):
		layer.free()
		return
	var buf: PackedFloat32Array = res.get("buffer", PackedFloat32Array())
	var lo := int(ShrubProfile.element_count_min)
	var hi := int(ShrubProfile.element_count_max)
	var ok := buf.size() >= 16
	for i in range(int(buf.size() / 16)):
		var packed := buf[i * 16 + 15]
		var count: int = ShrubLayerScript.unpack_form_count(packed)
		ok = ok and ShrubLayerScript.unpack_sub_form(packed) == ShrubLayerScript.SUB_FORM_SINGLE \
			and count >= lo and count <= hi
	_expect("non-canopy profiles draw element_count_min..max elements per instance", ok)
	_expect("GDScript fallback reproduces native shrub scatter", _gd_parity(layer, knobs, buf))
	layer.free()


func _make_layer(source_profile: Resource):
	var layer = ShrubLayerScript.new()
	var cfg: Resource = source_profile.duplicate()
	cfg.set("world_noise_warp_strength", 0.0)
	cfg.set("patch_cutoff", -1.0)
	cfg.set("micro_gap_threshold", -1.0)
	cfg.set("world_noise_acceptance", 10.0)
	cfg.set("vitality_dieback_noise_strength", 0.0)
	layer.profile = cfg
	layer._hex_size = HEX
	return layer


func _knobs(layer, suits: Array) -> Dictionary:
	var cfg: Resource = layer.profile
	var offw := PackedByteArray()
	offw.resize(GRID_W * GRID_H)
	var offi := PackedInt32Array()
	offi.resize(GRID_W * GRID_H)
	for i in range(GRID_W * GRID_H):
		offi[i] = i
	var keys := PackedInt32Array()
	var cells := PackedInt32Array()
	var cx := PackedFloat32Array()
	var cy := PackedFloat32Array()
	var suit := PackedFloat32Array()
	var att := PackedInt32Array()
	var accp := PackedFloat32Array()
	var vit := PackedFloat32Array()
	var sized := PackedFloat32Array()
	var col := PackedFloat32Array()
	for c in range(suits.size()):
		var row := 2 + int(c / 3)
		var colx := 1 + 2 * (c % 3)
		var q := colx - (row - (row & 1)) / 2
		var center := Vector2(HEX * sqrt(3.0) * (float(q) + float(row) * 0.5), HEX * 1.5 * float(row))
		keys.append(5100 + c * 37)
		cells.append(c)
		cx.append(center.x)
		cy.append(center.y)
		suit.append(float(suits[c]))
		att.append(ATTEMPTS)
		accp.append(1.0)
		vit.append(1.0)
		sized.append(1.0)
		col.append(0.5)
	var knobs := {
		"hex_size": HEX,
		"origin_x": 0.0,
		"origin_y": 0.0,
		"size_x": float(GRID_W) * HEX * sqrt(3.0),
		"size_y": float(GRID_H) * HEX * 1.5 + HEX,
		"wrap_period_x": 0.0,
		"wrap_edge_margin": 0.0,
		"grid_w": GRID_W,
		"grid_h": GRID_H,
		"offset_is_water": offw,
		"offset_cell_indices": offi,
		"settlement_core_buckets": PackedByteArray(),
		"flow_buffer": PackedFloat32Array(),
		"flow_w": 0,
		"flow_h": 0,
		"keys": keys,
		"cell_indices": cells,
		"center_x": cx,
		"center_y": cy,
		"suitability": suit,
		"attempts": att,
		"accept_p": accp,
		"vitality": vit,
		"size_density": sized,
		"color_r": col,
		"color_g": col,
		"color_b": col,
		"color_a": col,
		"spawn_domain": 0,
		"rotation_mode": 1,
		"spawn_radius_factor": layer._effective_spawn_radius_factor(),
		"world_noise_warp_strength": float(cfg.world_noise_warp_strength),
		"patch_frequency": float(cfg.patch_frequency),
		"patch_cutoff": float(cfg.patch_cutoff),
		"patch_contrast": float(cfg.patch_contrast),
		"world_noise_mid_mix": float(cfg.world_noise_mid_mix),
		"world_noise_fine_mix": float(cfg.world_noise_fine_mix),
		"micro_gap_threshold": float(cfg.micro_gap_threshold),
		"world_noise_acceptance": float(cfg.world_noise_acceptance),
		"vitality_dieback_noise_strength": 0.0,
		"min_size_factor": minf(cfg.min_size_factor, cfg.max_size_factor),
		"max_size_factor": maxf(cfg.min_size_factor, cfg.max_size_factor),
		"size_scale": layer._quality_size_scale(),
		"instance_cap": 100000,
	}
	knobs.merge(layer._form_knobs())
	return knobs


func _exclusion_ok(buf: PackedFloat32Array, cells: PackedInt32Array) -> bool:
	var n := int(buf.size() / 16)
	for i in range(n):
		for j in range(i + 1, n):
			if cells[i] != cells[j]:
				continue
			var ri := Vector2(buf[i * 16], buf[i * 16 + 4]).length() * ShrubLayerScript.IMPOSTOR_QUAD_HALF \
				* ShrubLayerScript.SUB_FORM_PATCH_RADIUS
			var rj := Vector2(buf[j * 16], buf[j * 16 + 4]).length() * ShrubLayerScript.IMPOSTOR_QUAD_HALF \
				* ShrubLayerScript.SUB_FORM_PATCH_RADIUS
			var limit := (ri + rj) * ShrubLayerScript.SUB_FORM_OVERLAP
			var d := Vector2(buf[i * 16 + 3], buf[i * 16 + 7]).distance_to(Vector2(buf[j * 16 + 3], buf[j * 16 + 7]))
			if d < limit - 1e-3:
				return false
	return true


# Replays the candidate gates of ShrubLayer._try_append_instance for an
# all-land, settlement-free grid and compares against the native buffer.
func _gd_parity(layer, knobs: Dictionary, buf: PackedFloat32Array) -> bool:
	var keys: PackedInt32Array = knobs.keys
	var cx: PackedFloat32Array = knobs.center_x
	var cy: PackedFloat32Array = knobs.center_y
	var suit: PackedFloat32Array = knobs.suitability
	var cfg: Resource = layer.profile
	var expected_pos := PackedVector2Array()
	var expected_size := PackedFloat32Array()
	var expected_pack := PackedFloat32Array()
	for c in range(keys.size()):
		var key := int(keys[c])
		for attempt in range(ATTEMPTS):
			var pos: Vector2 = layer._candidate_position(Vector2(cx[c], cy[c]), key, attempt)
			var wn: float = layer._world_noise_suitability(pos)
			if wn <= 0.001:
				continue
			var form: Vector3 = layer._candidate_form(key, attempt, wn, suit[c], 1.0)
			var gate := clampf(pow(clampf(wn, 0.0, 1.0), 1.35) * float(cfg.world_noise_acceptance), 0.0, 1.0)
			if layer._hash01(key, 9300 + attempt) > gate:
				continue
			if Suitability.overlaps_road(layer, pos, form.z):
				continue
			if layer._sub_form_enabled() and layer._overlaps_cell_instance(c, pos, form.z):
				continue
			layer._instance_cell_indices.append(c)
			layer._instance_positions.append(pos)
			layer._instance_sizes.append(form.z)
			expected_pos.append(pos)
			expected_size.append(form.z)
			expected_pack.append(ShrubLayerScript.pack_form(int(form.x), int(form.y)))
	layer._instance_cell_indices = PackedInt32Array()
	layer._instance_positions = PackedVector2Array()
	layer._instance_sizes = PackedFloat32Array()
	var n := int(buf.size() / 16)
	if n != expected_pos.size():
		printerr("    parity count gd=%d native=%d" % [expected_pos.size(), n])
		return false
	for i in range(n):
		var pos := Vector2(buf[i * 16 + 3], buf[i * 16 + 7])
		var size := Vector2(buf[i * 16], buf[i * 16 + 4]).length()
		if pos.distance_to(expected_pos[i]) > 1e-3 or absf(size - expected_size[i]) > 1e-3 \
				or absf(buf[i * 16 + 15] - expected_pack[i]) > 1e-5:
			printerr("    parity mismatch at %d" % i)
			return false
	return true


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		printerr("  [FAIL] %s" % label)
