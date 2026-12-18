extends SceneTree

# Headless:
#   godot --headless --path Project/project-keynes --script res://tests/world/grass_tuft_instanced_layer_test.gd
#
# Validates GrassTuftInstancedLayer contracts:
# - Default profile resource & shader load cleanly.
# - 9-vert / 7-vert radial fan meshes anchor center v0 with COLOR.r == 0.0 and outer ring == 1.0.
# - 2x discrete Clipmap step divides wrap_period_x with even cell counts for seamless meridian wrap.
# - Clipmap escalates step automatically for wide viewports (zero rectangular edge clipping).
# - Procedural 4x2 RGBA8 tuft atlas obeys R/G/B/A channel contract (primary vs wildflower accent slots).

const GrassLayerScript := preload("res://scripts/rendering/grass_tuft_instanced_layer.gd")
const GrassProfileScript := preload("res://scripts/data/grass_visual_profile.gd")
const DEFAULT_PROFILE_PATH := "res://data/visual/grass_tuft_default.tres"
const SHADER_PATH := "res://shaders/grass_tuft_instanced.gdshader"

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("[grass_tuft_test] checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		push_error("[grass_tuft_test] FAIL: %s" % msg)


func _run() -> void:
	_test_settlement_mask_refresh()
	_test_resources_and_shader()
	_test_mesh_topologies()
	_test_wrap_aligned_clipmap()
	_test_procedural_atlas_channels()
	_test_settlement_and_biome_helpers()


func _test_settlement_mask_refresh() -> void:
	var map := MapData.new(1, 1)
	map.set_cell(HexCell.new(0, 0))
	map._build_indices()
	map.terrain_arr = PackedByteArray([2])
	map.is_water_arr = PackedByteArray([0])
	var world := WorldData.new()
	world.world_bounds = Rect2(-20, -20, 40, 40)
	var layer := GrassLayerScript.new()
	layer.configure_world(map, world, 22.0)
	var baseline := layer._static_mask_img.get_data()
	var buckets := PackedByteArray([10])
	layer.set_settlement_core_buckets(buckets)
	var stamped := layer._static_mask_img
	_expect(stamped.get_data() != baseline, "settlement clears grass")
	layer.set_settlement_core_buckets(buckets.duplicate(), PackedInt32Array([0]))
	_expect(layer._static_mask_img == stamped, "unchanged footprints reuse the mask")
	layer.configure_world(map, world, 22.0)
	_expect(layer._static_mask_img.get_data() == stamped.get_data(), "rebake restores the footprint")
	buckets[0] = 0
	layer.set_settlement_core_buckets(buckets)
	_expect(layer._static_mask_img.get_data() == baseline, "removal restores all original channels")
	layer.free()


func _test_resources_and_shader() -> void:
	var prof := load(DEFAULT_PROFILE_PATH)
	_expect(prof != null and prof is GrassProfileScript, "grass_tuft_default.tres loads as GrassVisualProfile")
	var sh := load(SHADER_PATH) as Shader
	_expect(sh != null, "grass_tuft_instanced.gdshader loads as Shader")
	if sh != null:
		_expect(not sh.code.is_empty(), "shader source code is non-empty")
		var mat := ShaderMaterial.new()
		mat.shader = sh
		_expect(mat.shader == sh, "ShaderMaterial accepts grass_tuft_instanced.gdshader")


func _test_mesh_topologies() -> void:
	var fan9: ArrayMesh = GrassLayerScript.build_radial_fan_mesh(8)
	_expect(fan9.get_surface_count() == 1, "9-vert fan has 1 surface")
	var arr9 := fan9.surface_get_arrays(0)
	var v9: PackedVector2Array = arr9[Mesh.ARRAY_VERTEX]
	var c9: PackedColorArray = arr9[Mesh.ARRAY_COLOR]
	var i9: PackedInt32Array = arr9[Mesh.ARRAY_INDEX]
	_expect(v9.size() == 9, "9-vert fan has 9 vertices")
	_expect(i9.size() == 24, "9-vert fan has 8 triangles (24 indices)")
	_expect(v9[0].is_equal_approx(Vector2.ZERO) and is_zero_approx(c9[0].r), "9-vert fan center anchor v0 has COLOR.r == 0")
	for k in range(1, 9):
		_expect(is_equal_approx(c9[k].r, 1.0), "9-vert fan outer vertex %d has COLOR.r == 1" % k)

	var fan7: ArrayMesh = GrassLayerScript.build_radial_fan_mesh(6)
	var arr7 := fan7.surface_get_arrays(0)
	_expect((arr7[Mesh.ARRAY_VERTEX] as PackedVector2Array).size() == 7, "7-vert fan has 7 vertices")
	_expect((arr7[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 18, "7-vert fan has 6 triangles (18 indices)")

	var quad: ArrayMesh = GrassLayerScript.build_quad_mesh()
	var arr4 := quad.surface_get_arrays(0)
	_expect((arr4[Mesh.ARRAY_VERTEX] as PackedVector2Array).size() == 4, "Quad4 has 4 vertices")
	_expect((arr4[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 6, "Quad4 has 2 triangles (6 indices)")


func _test_wrap_aligned_clipmap() -> void:
	var wrap_p := 3810.5117
	var cfg: Dictionary = GrassLayerScript.resolve_wrap_aligned_step(2.85, wrap_p)
	var near_step: float = cfg["near_step"]
	var mid_step: float = cfg["mid_step"]
	var near_cells: int = cfg["near_period_cells"]
	var mid_cells: int = cfg["mid_period_cells"]

	_expect(near_cells > 0 and (near_cells % 2) == 0, "near_period_cells is positive even integer")
	_expect(mid_cells == near_cells / 2, "mid_period_cells is half of near_period_cells")
	_expect(absf(near_step * float(near_cells) - wrap_p) < 0.001, "near_step divides wrap_period_x exactly")
	_expect(absf(mid_step * float(mid_cells) - wrap_p) < 0.001, "mid_step divides wrap_period_x exactly")

	# Near zoom (1080p at zoom 4.0 -> 480x270 world units): should stay on near_step with odd_fade == 1.0
	var grid := Vector2i(200, 136)
	var clip_near: Dictionary = GrassLayerScript.resolve_clipmap_state(
		4.0, Vector2(480.0, 270.0), grid, near_step, mid_step, near_cells, mid_cells, 3.1, 3.75)
	_expect(int(clip_near["tier"]) == 0, "zoom 4.0 stays in near Clipmap tier 0")
	_expect(is_equal_approx(float(clip_near["odd_fade"]), 1.0), "zoom 4.0 has full odd_fade == 1.0")

	# Mid zoom (1080p at zoom 1.6 -> 1200x675 world units): must escalate so coverage >= 1.12 * viewport
	var clip_mid: Dictionary = GrassLayerScript.resolve_clipmap_state(
		1.6, Vector2(1200.0, 675.0), grid, near_step, mid_step, near_cells, mid_cells, 3.1, 3.75)
	var mid_cov_w: float = float(grid.x) * float(clip_mid["step_world"])
	var mid_cov_h: float = float(grid.y) * float(clip_mid["step_world"])
	_expect(int(clip_mid["tier"]) >= 1, "zoom 1.6 escalates out of near tier")
	_expect(mid_cov_w >= 1200.0 * 1.12 and mid_cov_h >= 675.0 * 1.12, "mid Clipmap covers full viewport + 12% margin")


func _test_procedural_atlas_channels() -> void:
	var tex: ImageTexture = GrassLayerScript.generate_default_tuft_atlas(256, 128)
	_expect(tex != null, "procedural atlas texture created")
	var img := tex.get_image()
	_expect(img.get_width() == 256 and img.get_height() == 128, "atlas size is 256x128")
	_expect(img.get_format() == Image.FORMAT_RGBA8, "atlas format is RGBA8")

	# Primary slot 0 (0..63, 0..63): should have non-zero alpha, no wildflower pixels (B > 0.85),
	# and lower root height R at center than outer blade region.
	var primary_opaque := 0
	var primary_flowers := 0
	for y in range(64):
		for x in range(64):
			var c := img.get_pixel(x, y)
			if c.a > 0.5:
				primary_opaque += 1
				if c.b > 0.85:
					primary_flowers += 1
	_expect(primary_opaque > 400, "primary slot 0 has substantial opaque tuft silhouette")
	_expect(primary_flowers == 0, "primary slot 0 has zero wildflower pixels")
	var center_r := img.get_pixel(32, 32).r
	_expect(center_r < 0.25, "primary slot 0 center has low root height R (%.3f)" % center_r)

	# Accent slot 6 (128..191, 64..127): must contain wildflower marker pixels (B > 0.85)
	var accent_flowers := 0
	for y in range(64, 128):
		for x in range(128, 192):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.b > 0.85:
				accent_flowers += 1
	_expect(accent_flowers > 20, "accent slot 6 contains wildflower pixels (count=%d)" % accent_flowers)


func _test_settlement_and_biome_helpers() -> void:
	_expect(is_zero_approx(GrassLayerScript.settlement_core_radius(0, 22.0)), "bucket 0 has zero settlement radius")
	_expect(GrassLayerScript.settlement_core_radius(8, 22.0) > 5.0, "populated settlement has positive avoidance radius")
	_expect(GrassLayerScript._biome_grass_suitability(3).x > 0.9, "grassland biome is grass-bearing")
	_expect(is_zero_approx(GrassLayerScript._biome_grass_suitability(7).x), "desert biome has zero grass suitability")
