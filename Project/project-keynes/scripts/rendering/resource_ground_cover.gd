class_name ResourceGroundCover
extends Node2D

const WarmedShaders = preload("res://scripts/rendering/web_warmed_shaders.gd")
const ShaderVariants = preload("res://scripts/rendering/renderer_shader_variants.gd")

# Wild plant communities and grazing traces as a continuous ground cover.
#
# Draw the union of occupied hexes and their neighbors in one MultiMesh per
# world copy. Without cell offsets, use a world quad and the same LUTs.
# The LUT is written only from ResourceVisualObservations (fog memory), so unexplored
# cells stay empty and explored-but-hidden cells keep what was last seen.
#
# cover_lut texel (RGBA8):
#   R = primary layer * 16 + secondary layer
#   G = primary abundance (0 = no plant community), B = secondary abundance
#   A = trace kind * 64 + trace strength (kind 1..3, strength 0..63)
# edge_lut texel (R8): fraction of the six neighbours whose primary community differs.

const SHADER = preload("res://shaders/resource_ground_cover.gdshader")
const TRACE_IDS := ["trace.pasture", "trace.mud", "trace.sand"]
const NO_LAYER := -1
const HEX_SQRT3 := 1.7320508075688772

var profile: Resource
var _material: ShaderMaterial
var _mesh_inst: MeshInstance2D
var _multi_mesh_inst: MultiMeshInstance2D
var _multi_mesh: MultiMesh
var _wrap_copies: Array[MultiMeshInstance2D] = []
var _use_multimesh := false
var _active_cells := PackedByteArray()
var _instances_dirty := false
var _coverage_refs := PackedInt32Array()
var _slot_by_cell := PackedInt32Array()
var _slot_cells: Array[int] = []
var _transforms := PackedFloat32Array()
var _wrap_period_x := 0.0
var _shader_key := ""
var _tiled := false
var _mobile_tier := -1
var _cloud_shadow_direct := false
var _cloud_shadow_texture: Texture2D
var _cloud_shadow_wrap_origin_uv := 0.0
var _cloud_shadow_wrap_period_uv := 0.0
var _image: Image
var _texture: ImageTexture
var _grid_image: Image
var _grid_texture: ImageTexture
var _grid_dims := Vector2i.ZERO
var _cell_offsets := PackedInt32Array()
var _edge_image: Image
var _edge_texture: ImageTexture
var _neighbor_indices := PackedInt32Array()
var _dirty := false
var _last_upload_msec := -100000
var _cover_of_style := PackedInt32Array()  # style -> cover layer, -1 = not a plant community
var _trace_of_style := PackedInt32Array()  # style -> trace kind 1..3, 0 = none
var _style_priority := PackedFloat32Array()
var _art: ResourceArtLibrary
var _trace_base := 13
var _enabled := true
var _hex := 22.0
var _zoom := 1.0
var _stats := {"cells_written": 0, "uploads": 0}
## QA/debug: shade only from remembered climate (ignore live dyn_lut).
var memory_climate_only := false

func _ready() -> void:
	z_index = 0
	_ensure_nodes()

func _ensure_nodes() -> void:
	if _mesh_inst != null:
		return
	_material = MaterialSyncHub.create_runtime_material(&"resource_ground_cover", SHADER)
	_mesh_inst = MeshInstance2D.new()
	_mesh_inst.name = "GroundCoverQuad"
	_mesh_inst.material = _material
	add_child(_mesh_inst)
	_multi_mesh = MultiMesh.new()
	_multi_mesh.transform_format = MultiMesh.TRANSFORM_2D
	_multi_mesh.instance_count = 0
	_multi_mesh_inst = MultiMeshInstance2D.new()
	_multi_mesh_inst.name = "GroundCoverMultiMesh"
	_multi_mesh_inst.material = _material
	_multi_mesh_inst.multimesh = _multi_mesh
	_multi_mesh_inst.visible = false
	add_child(_multi_mesh_inst)

func material() -> ShaderMaterial:
	_ensure_nodes()
	return _material


func set_cloud_shadow_field(texture: Texture2D, direct_enabled: bool,
		wrap_origin_uv: float, wrap_period_uv: float) -> void:
	var shader_changed := _cloud_shadow_direct != direct_enabled
	_cloud_shadow_direct = direct_enabled
	if texture != null:
		_cloud_shadow_texture = texture
	_cloud_shadow_wrap_origin_uv = wrap_origin_uv
	_cloud_shadow_wrap_period_uv = maxf(wrap_period_uv, 0.0)
	if shader_changed:
		_select_shader()
	_push_cloud_shadow_uniforms()


func _push_cloud_shadow_uniforms() -> void:
	if _material == null or _material.shader == null \
			or not _material.shader.code.contains("#define PK_CLOUD_SHADOW_DIRECT"):
		return
	if _cloud_shadow_texture != null:
		_material.set_shader_parameter("cloud_shadow_tex", _cloud_shadow_texture)
	_material.set_shader_parameter("cloud_shadow_field_bound",
		_cloud_shadow_direct and _cloud_shadow_texture != null)
	_material.set_shader_parameter("cloud_shadow_strength", CloudShadowField.get_strength())
	_material.set_shader_parameter("cloud_shadow_ambient_weight",
		float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_ambient_weight", 0.97)))
	_material.set_shader_parameter("cloud_shadow_wrap_origin_uv", _cloud_shadow_wrap_origin_uv)
	_material.set_shader_parameter("cloud_shadow_wrap_period_uv", _cloud_shadow_wrap_period_uv)

## styles: ResourceVisualCatalog entries (layer order). lut_dims must match dyn/enum LUTs.
func configure(styles: Array[Dictionary], hex_size: float, lut_dims: Vector2i,
		bounds: Rect2, wrap_period_x: float, map_index_atlas: Texture2D, visual_tiles,
		neighbor_indices: PackedInt32Array = PackedInt32Array(),
		map_dims: Vector2i = Vector2i.ZERO,
		cell_offsets: PackedInt32Array = PackedInt32Array()) -> void:
	_ensure_nodes()
	_hex = hex_size
	_art = ResourceArtLibrary.shared()
	_cover_of_style.resize(styles.size())
	_trace_of_style.resize(styles.size())
	_style_priority.resize(styles.size())
	for i in styles.size():
		var e: Dictionary = styles[i]
		var plant := int(e.family) == 0 and int(e.form) != 26
		_cover_of_style[i] = _art.cover_layer(String(e.id)) if plant else NO_LAYER
		var trace := _art.trace_layer_for(String(e.id)) if int(e.family) == 1 else NO_LAYER
		_trace_base = _art.cover_layer(TRACE_IDS[0]) if _art.cover_layer(TRACE_IDS[0]) >= 0 else 13
		_trace_of_style[i] = trace - _trace_base + 1 if trace >= 0 else 0
		_style_priority[i] = float(e.get("priority", 1.0))
	var dims := Vector2i(maxi(1, lut_dims.x), maxi(1, lut_dims.y))
	_image = Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	_texture = ImageTexture.create_from_image(_image)
	_grid_dims = map_dims
	_cell_offsets = cell_offsets
	if map_dims.x > 0 and map_dims.y > 0 and not cell_offsets.is_empty():
		_grid_image = Image.create(map_dims.x, map_dims.y, false, Image.FORMAT_RGBA8)
		_grid_texture = ImageTexture.create_from_image(_grid_image)
	else:
		_grid_image = null
		_grid_texture = null
	_neighbor_indices = neighbor_indices
	_edge_image = Image.create(dims.x, dims.y, false, Image.FORMAT_R8)
	_edge_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	_edge_texture = ImageTexture.create_from_image(_edge_image)
	_dirty = false
	var tiled := visual_tiles != null and bool(visual_tiles.ready) and String(visual_tiles.layout.mode) == "tiled"
	_tiled = tiled
	_select_shader()
	_material.set_shader_parameter("cover_lut", _texture)
	_material.set_shader_parameter("cover_edge_lut", _edge_texture)
	_push_grid_uniforms()
	_material.set_shader_parameter("lut_dims", Vector2(dims))
	_material.set_shader_parameter("hex_size", _hex)
	_material.set_shader_parameter("world_origin", bounds.position)
	_material.set_shader_parameter("world_size", bounds.size)
	# Same wrap convention as the terrain quad and FogOfWarLayer.
	_material.set_shader_parameter("wrap_origin_x", 0.0)
	_material.set_shader_parameter("wrap_period_x", wrap_period_x)
	_material.set_shader_parameter("trace_layer_base", float(_trace_base))
	_material.set_shader_parameter("art_bound", _art.cover_albedo != null)
	if _art.cover_albedo != null:
		_material.set_shader_parameter("cover_albedo", _art.cover_albedo)
		if _art.cover_normal != null:
			_material.set_shader_parameter("cover_normal", _art.cover_normal)
	if tiled:
		_material.set_shader_parameter("visual_map_index_tiles", visual_tiles.map_index)
	elif map_index_atlas != null:
		_material.set_shader_parameter("map_index_atlas", map_index_atlas)
	_mesh_inst.mesh = build_quad_mesh(bounds, wrap_period_x) if bounds.size.x > 0.0 else null
	_wrap_period_x = wrap_period_x
	_configure_multimesh(bounds, wrap_period_x)
	_update_visibility()

## Compile-time variants: tiled map addressing and the mobile quality tier.
func _select_shader() -> void:
	var key := "%s|%d|%s" % [_tiled, _mobile_tier, _cloud_shadow_direct]
	if key == _shader_key:
		return
	_shader_key = key
	var prefix := "#define MAP_VISUAL_TILED\n" if _tiled else ""
	if _mobile_tier >= 0:
		prefix += ["#define MOBILE_QUALITY_LOW\n", "#define MOBILE_QUALITY_MID\n", "#define MOBILE_QUALITY_HIGH\n"][clampi(_mobile_tier, 0, 2)]
	if OS.has_feature("web") or DCFeatureFlags.is_compatibility_renderer():
		prefix += ShaderVariants.PK_SURFACE_WIND_OFF_DEFINE
	if _cloud_shadow_direct:
		prefix += "#define PK_CLOUD_SHADOW_DIRECT\n"
	if prefix.is_empty():
		_material.shader = SHADER
	else:
		_material.shader = WarmedShaders.variant(prefix + SHADER.code)
	_push_cloud_shadow_uniforms()
	_push_grid_uniforms()


func _push_grid_uniforms() -> void:
	if _material == null or _mobile_tier >= 0:
		return
	var bound := _grid_texture != null and _grid_dims.x > 0 and _grid_dims.y > 0
	if bound:
		_material.set_shader_parameter("cover_grid_tex", _grid_texture)
	_material.set_shader_parameter("cover_grid_dims", Vector2(_grid_dims) if bound else Vector2.ZERO)
	_material.set_shader_parameter("cover_grid_bound", bound)

func set_quality(quality: int, mobile_tier: int) -> void:
	_ensure_nodes()
	_mobile_tier = mobile_tier
	_select_shader()
	_material.set_shader_parameter("visual_quality", quality)
	if profile != null:
		var taps: PackedInt32Array = profile.ground_cover_taps
		_material.set_shader_parameter("cover_taps", taps[clampi(quality, 0, taps.size() - 1)] if not taps.is_empty() else 1)

func apply_profile(p: Resource) -> void:
	profile = p
	_ensure_nodes()
	for pair in [["cover_opacity", "ground_cover_opacity"], ["tile_hex", "ground_cover_tile_hex"],
			["edge_warp_hex", "ground_cover_edge_warp_hex"], ["clump_scale_hex", "ground_cover_clump_scale_hex"],
			["normal_strength", "ground_cover_normal_strength"],
			["shadow_strength", "ground_cover_shadow"], ["lens_dim", "ground_cover_lens_dim"],
			["far_opacity", "ground_cover_far_opacity"], ["trace_opacity", "animal_trace_opacity"],
			["climate_response", "climate_response"], ["snow_response", "snow_response"],
			["vitality_dead_threshold", "vitality_dead_threshold"], ["vitality_power", "vitality_power"],
			["wind_strength", "wind_strength"], ["river_clear_threshold", "river_clear_threshold"],
			["cover_ground_tint", "ground_cover_ground_tint"],
			["cover_noise_strength", "ground_cover_noise_strength"],
			["cover_noise_scale_hex", "ground_cover_noise_scale_hex"],
			["cover_noise_threshold", "ground_cover_noise_threshold"],
			["cover_noise_feather", "ground_cover_noise_feather"],
			["cover_noise_power", "ground_cover_noise_power"],
			["cover_height_blend", "ground_cover_height_blend"],
			["cover_height_probe_hex", "ground_cover_height_probe_hex"],
			["cover_height_relief_low", "ground_cover_height_relief_low"],
			["cover_height_relief_high", "ground_cover_height_relief_high"],
			["plant_alpha_low", "ground_cover_plant_alpha_low"],
			["plant_alpha_high", "ground_cover_plant_alpha_high"],
			["plant_clump_low", "ground_cover_plant_clump_low"],
			["plant_clump_high", "ground_cover_plant_clump_high"],
			["trace_noise_strength", "ground_cover_trace_noise_strength"],
			["trace_noise_scale_hex", "ground_cover_trace_noise_scale_hex"],
			["trace_noise_threshold", "ground_cover_trace_noise_threshold"],
			["trace_noise_feather", "ground_cover_trace_noise_feather"],
			["trace_noise_power", "ground_cover_trace_noise_power"],
			["trace_height_blend", "ground_cover_trace_height_blend"],
			["trace_alpha_low", "ground_cover_trace_alpha_low"],
			["trace_alpha_high", "ground_cover_trace_alpha_high"],
			["trace_clump_low", "ground_cover_trace_clump_low"],
			["trace_clump_high", "ground_cover_trace_clump_high"],
			["trace_light_gain", "ground_cover_trace_light_gain"],
			["cover_saturation", "ground_cover_saturation"],
			["cover_gain", "ground_cover_gain"],
			["cover_grade", "ground_cover_grade"],
			["light_gain", "ground_cover_light_gain"],
			["light_neutralize", "ground_cover_light_neutralize"],
			["cover_sky_gain", "ground_cover_sky_gain"],
			["cover_sun_gain", "ground_cover_sun_gain"],
			["edge_blend_strength", "ground_cover_edge_blend_strength"]]:
		# Profile keeps enablement and generation budgets. Artist-facing shader
		# values come from the Material Studio source and must survive profile
		# refreshes and runtime quality changes.
		var fallback: Variant = p.get(pair[1])
		var authored: Variant = MaterialSyncHub.get_param(&"resource_ground_cover",
			StringName(pair[0]), fallback)
		_material.set_shader_parameter(pair[0], authored)
	_enabled = bool(p.enabled) and bool(p.ground_cover_enabled)
	_update_visibility()

func set_zoom(zoom_value: float) -> void:
	_zoom = zoom_value
	if _material != null:
		_material.set_shader_parameter("camera_zoom", _zoom)

func set_lens_amount(amount: float) -> void:
	if _material != null:
		_material.set_shader_parameter("lens_amount", amount)

## Encodes one observed cell. presence(style, band) -> bool decides whether an animal is
## shown in the world (traces follow visible herds only). Returns the packed texel.
func encode_cell(bands: PackedByteArray, water: bool, core: int, presence: Callable) -> Color:
	if water or bands.is_empty():
		return Color(0, 0, 0, 0)
	var best := [-1, -1]
	var best_score := [-1.0, -1.0]
	var trace_kind := 0
	var trace_band := 0
	for i in mini(bands.size(), _cover_of_style.size()):
		var band := int(bands[i])
		if band <= 0:
			continue
		if _cover_of_style[i] >= 0:
			var score := float(band) + _style_priority[i] * 0.01 + float(i) * 0.0001
			if score > best_score[0]:
				best[1] = best[0]
				best_score[1] = best_score[0]
				best[0] = i
				best_score[0] = score
			elif score > best_score[1]:
				best[1] = i
				best_score[1] = score
		elif _trace_of_style[i] > 0 and band > trace_band and presence.call(i, band):
			trace_kind = _trace_of_style[i]
			trace_band = band
	# Settlement cores clear the wild cover around the town.
	var clearing := 1.0 - clampf(float(core) / 15.0, 0.0, 1.0) * float(profile.ground_cover_settlement_clear if profile != null else 0.7)
	var r := 0
	var g := 0
	var b := 0
	if best[0] >= 0:
		var secondary: int = best[1] if best[1] >= 0 else best[0]
		r = _cover_of_style[best[0]] * 16 + _cover_of_style[secondary]
		g = clampi(roundi(abundance(int(bands[best[0]])) * clearing * 255.0), 1, 255)
		b = clampi(roundi(abundance(int(bands[secondary])) * clearing * 255.0), 0, 255) if best[1] >= 0 else 0
	var a := 0
	if trace_kind > 0:
		a = trace_kind * 64 + clampi(roundi((0.55 + 0.15 * float(trace_band)) * clearing * 63.0), 1, 63)
	return Color8(r, g, b, a)

## Species occupancy reports band 2; reserves report 1..4.
static func abundance(band: int) -> float:
	return clampf(0.62 + 0.14 * float(band), 0.0, 1.0)

func write_cell(cell: int, value: Color) -> bool:
	if _image == null or cell < 0:
		return false
	var w := _image.get_width()
	if cell >= w * _image.get_height():
		return false
	var x := cell % w
	var y := cell / w
	if _image.get_pixel(x, y) == value:
		return false
	_image.set_pixel(x, y, value)
	if cell < _active_cells.size():
		var active: int = 1 if (value.g8 > 0 or (value.a8 & 63) > 0) else 0
		if _active_cells[cell] != active:
			_active_cells[cell] = active
			var delta := 1 if active == 1 else -1
			_adjust_coverage(cell, delta)
			if _neighbor_indices.size() >= _active_cells.size() * 6:
				for d in 6:
					var neighbor := _neighbor_indices[cell * 6 + d]
					if neighbor >= 0 and neighbor < _active_cells.size():
						_adjust_coverage(neighbor, delta)
	if _grid_image != null and cell * 2 + 1 < _cell_offsets.size():
		var gx := _cell_offsets[cell * 2]
		var gy := _cell_offsets[cell * 2 + 1]
		if gx >= 0 and gx < _grid_dims.x and gy >= 0 and gy < _grid_dims.y:
			_grid_image.set_pixel(gx, gy, value)
	_refresh_edge_cells(cell)
	_dirty = true
	_stats.cells_written = int(_stats.cells_written) + 1
	return true

func read_cell(cell: int) -> Color:
	var w := _image.get_width()
	return _image.get_pixel(cell % w, cell / w)

func clear_cells() -> void:
	if _image != null:
		_image.fill(Color(0, 0, 0, 0))
		if not _active_cells.is_empty():
			_reset_coverage(_active_cells.size())
		if _grid_image != null:
			_grid_image.fill(Color(0, 0, 0, 0))
			_grid_texture.update(_grid_image)
		if _edge_image != null:
			_edge_image.fill(Color(0.0, 0.0, 0.0, 1.0))
			_edge_texture.update(_edge_image)
		_dirty = true

func _refresh_edge_cells(cell: int) -> void:
	if _edge_image == null:
		return
	for slot in 7:
		var target := cell
		if slot > 0:
			if cell < 0 or cell * 6 + slot - 1 >= _neighbor_indices.size():
				continue
			target = int(_neighbor_indices[cell * 6 + slot - 1])
		if target < 0 or target >= _image.get_width() * _image.get_height():
			continue
		var x := target % _image.get_width()
		var y := target / _image.get_width()
		var px := _image.get_pixel(x, y)
		if px.g8 <= 0:
			_edge_image.set_pixel(x, y, Color(0.0, 0.0, 0.0, 1.0))
			continue
		var current := px.r8 / 16
		var mismatch := 0
		var neighbours := 0
		if target * 6 + 5 < _neighbor_indices.size():
			for direction in 6:
				var neighbor := int(_neighbor_indices[target * 6 + direction])
				if neighbor < 0:
					continue
				neighbours += 1
				var nx := neighbor % _image.get_width()
				var ny := neighbor / _image.get_width()
				var npx := _image.get_pixel(nx, ny)
				if npx.g8 <= 0 or npx.r8 / 16 != current:
					mismatch += 1
		var weight := float(mismatch) / maxf(float(neighbours), 1.0)
		_edge_image.set_pixel(x, y, Color(weight, 0.0, 0.0, 1.0))
	_dirty = true

func dirty() -> bool:
	return _dirty

## Same readiness predicate is used by the layer's CPU reservation and upload.
func can_flush(now_msec: int, force: bool = false) -> bool:
	if not _dirty or _texture == null:
		return false
	var hz := maxf(0.1, float(profile.ground_cover_upload_hz) if profile != null else 4.0)
	return force or now_msec - _last_upload_msec >= int(1000.0 / hz)

## Throttled GPU upload (ground_cover_upload_hz). Returns true when the texture changed.
func flush(force: bool = false) -> bool:
	var now := Time.get_ticks_msec()
	if not can_flush(now, force):
		return false
	_texture.update(_image)
	if _grid_texture != null and _grid_image != null:
		_grid_texture.update(_grid_image)
	_edge_texture.update(_edge_image)
	if _use_multimesh and _instances_dirty:
		_rebuild_multimesh_instances()
	_dirty = false
	_last_upload_msec = now
	_stats.uploads = int(_stats.uploads) + 1
	return true

func set_enabled(value: bool) -> void:
	_enabled = value
	_update_visibility()

func _update_visibility() -> void:
	var has_geo := (_use_multimesh and _multi_mesh_inst != null and _multi_mesh != null and _multi_mesh.mesh != null) \
		or (not _use_multimesh and _mesh_inst != null and _mesh_inst.mesh != null)
	visible = _enabled and has_geo and _art != null and _art.cover_albedo != null
	if _mesh_inst != null:
		_mesh_inst.visible = not _use_multimesh
	if _multi_mesh_inst != null:
		_multi_mesh_inst.visible = _use_multimesh
	for copy in _wrap_copies:
		if is_instance_valid(copy):
			copy.visible = _use_multimesh


func _configure_multimesh(bounds: Rect2, wrap_period_x: float) -> void:
	for copy in _wrap_copies:
		if is_instance_valid(copy):
			copy.queue_free()
	_wrap_copies.clear()
	var cell_count := _cell_offsets.size() / 2
	_use_multimesh = bounds.size.x > 0.0 and cell_count > 0 and _hex > 0.0
	_reset_coverage(cell_count if _use_multimesh else 0)
	if not _use_multimesh:
		if _multi_mesh != null:
			_multi_mesh.instance_count = 0
		return
	_multi_mesh.mesh = build_hex_mesh(_hex)
	_multi_mesh.instance_count = 0
	if wrap_period_x > 0.0001:
		for offset_x in [-wrap_period_x, wrap_period_x]:
			var copy := MultiMeshInstance2D.new()
			copy.name = "GroundCoverMultiMeshWrap"
			copy.material = _material
			copy.multimesh = _multi_mesh
			copy.position = Vector2(float(offset_x), 0.0)
			add_child(copy)
			_wrap_copies.append(copy)


func _reset_coverage(count: int) -> void:
	_active_cells.resize(count)
	_active_cells.fill(0)
	_coverage_refs.resize(count)
	_coverage_refs.fill(0)
	_slot_by_cell.resize(count)
	_slot_by_cell.fill(-1)
	_slot_cells.clear()
	_transforms.clear()
	_instances_dirty = _use_multimesh


# A tile is needed by itself and by each active neighbor. Only changes to the
# union affect geometry. Keep the submitted mesh unchanged until the LUT flush.
func _adjust_coverage(cell: int, delta: int) -> void:
	_coverage_refs[cell] += delta
	if _coverage_refs[cell] == 1 and delta > 0:
		var slot := _slot_cells.size()
		_slot_by_cell[cell] = slot
		_slot_cells.append(cell)
		if _transforms.size() < (slot + 1) * 8:
			_transforms.resize(maxi(128, _transforms.size() * 2))
		var gx := _cell_offsets[cell * 2]
		var gy := _cell_offsets[cell * 2 + 1]
		var base := slot * 8
		_transforms[base] = 1.0
		_transforms[base + 1] = 0.0
		_transforms[base + 2] = 0.0
		_transforms[base + 3] = _hex * HEX_SQRT3 * (float(gx) + 0.5 * float(gy & 1))
		_transforms[base + 4] = 0.0
		_transforms[base + 5] = 1.0
		_transforms[base + 6] = 0.0
		_transforms[base + 7] = _hex * 1.5 * float(gy)
	elif _coverage_refs[cell] == 0:
		var slot := _slot_by_cell[cell]
		var last := _slot_cells.size() - 1
		if slot != last:
			var moved := _slot_cells[last]
			_slot_cells[slot] = moved
			_slot_by_cell[moved] = slot
			for i in 8:
				_transforms[slot * 8 + i] = _transforms[last * 8 + i]
		_slot_cells.pop_back()
		_slot_by_cell[cell] = -1
	else:
		return
	_instances_dirty = true


func _rebuild_multimesh_instances() -> void:
	_instances_dirty = false
	var count := _slot_cells.size()
	if _multi_mesh.instance_count != count:
		_multi_mesh.instance_count = count
	if count > 0:
		_upload_instances(_transforms.slice(0, count * 8))


func _upload_instances(transforms: PackedFloat32Array) -> void:
	_multi_mesh.buffer = transforms


static func build_hex_mesh(hex_size: float) -> Mesh:
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	verts.resize(6)
	uvs.resize(6)
	for k in 6:
		var angle := deg_to_rad(60.0 * float(k) - 30.0)
		var v := Vector2(cos(angle), sin(angle)) * hex_size
		verts[k] = v
		uvs[k] = Vector2(0.5 + 0.5 * cos(angle), 0.5 + 0.5 * sin(angle))
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3, 0, 3, 4, 0, 4, 5])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func diagnostics() -> Dictionary:
	var result := _stats.duplicate()
	result.merge({
		"visible": visible,
		"dirty": _dirty,
		"multimesh": _use_multimesh,
		"instances": _multi_mesh.instance_count if _multi_mesh != null else 0,
	})
	return result

static func build_quad_mesh(bounds: Rect2, wrap_period_x: float) -> Mesh:
	var p := bounds.position
	var s := bounds.size
	var offsets := [0.0]
	if wrap_period_x > 0.0001:
		p.x = 0.0
		s.x = wrap_period_x
		offsets = [-wrap_period_x, 0.0, wrap_period_x]
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for ox in offsets:
		var base := verts.size()
		var tp := p + Vector2(float(ox), 0.0)
		verts.append_array(PackedVector2Array([tp, tp + Vector2(s.x, 0.0), tp + s, tp + Vector2(0.0, s.y)]))
		uvs.append_array(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
