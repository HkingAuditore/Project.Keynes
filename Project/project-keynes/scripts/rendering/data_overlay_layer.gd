# data_overlay_layer.gd
# 独立挂载在 WorldRoot 下的数据热力图节点，与 HexRenderer 的 WorldQuad 解耦：
#   - 自己维护一个 MeshInstance2D（四顶点 quad，尺寸与 world_bounds 一致）
#   - 自己维护一个 ShaderMaterial（shaders/data_overlay.gdshader）
#   - legacy 调试路径使用 set_data_texture；玩家路径使用 configure_cell_lut /
#     set_cell_lut_texture，以静态索引 atlas 间接读取动态 per-cell LUT
#   - overlay_mode == NONE 时整个节点 visible=false，0 shader 开销
#
# z_index（都在地图 SubViewport 内，整张纹理贴在 CanvasLayer -1）:
#   WorldQuad / 建筑 / 植被 = 0–3
#   Weather / bloom         = 4
#   DataOverlayLayer        = 5  ← 本节点。行政区划也留在这里，不抬到 HUD
#   CountryBorderLayer      = 6
#   DistrictHover           = 8
#   CellHighlight           = 10
#   FogOfWarLayer           = 12
# 军事标注在根视口默认画布，地名和地块告警在 HUD（layer 20），都在这张洗色之上。
class_name DataOverlayLayer
extends Node2D

const SHADER_PATH: String = "res://shaders/data_overlay.gdshader"
const VectorFieldScript = preload("res://scripts/rendering/data_overlay_vector_field.gd")
const DistrictBordersScript = preload("res://scripts/rendering/data_overlay_district_borders.gd")

var cell_lut_layout_revision: int = 0
var _mesh_inst: MeshInstance2D
var _vector_field: VectorFieldScript
var _district_borders: DistrictBordersScript
var _shader_mat: ShaderMaterial
var _bounds: Rect2 = Rect2()
var _wrap_period_x: float = 0.0
var _mode: int = 0
var _alpha: float = 0.7
var _has_valid_shader: bool = false
var _has_valid_texture: bool = false
var _use_cell_lut: bool = false
var _use_cell_field: bool = false
var _offset_to_index_tex: ImageTexture
var _cell_field_params: Dictionary = {}
var _vector_mode_uses_arrows: bool = false
var _transition: Tween
var _visual_tiles = null
static var _empty_array_tex: Texture2DArray = null

static func _get_empty_array_texture() -> Texture2DArray:
	if _empty_array_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RG8)
		img.fill(Color(0.5, 0.5, 0.0, 1.0))
		var arr := Texture2DArray.new()
		arr.create_from_images([img])
		_empty_array_tex = arr
	return _empty_array_tex

func _ready() -> void:
	# z_index=5：盖住地形、建筑和天气，留在国界(6)、悬停(8)、选中(10)、迷雾(12)之下。
	# top_level=true：与 HexRenderer / CellHighlight 一致——它们都使用
	# **绝对世界坐标**几何，由 Camera2D 全局变换。本节点的 quad 顶点也是
	# 世界坐标（来自 HexRenderer.get_world_bounds()），必须 top_level=true
	# 才能与地形重合，否则会被 WorldRoot 的二次变换错位。
	z_index = 5
	top_level = true
	visible = false
	_ensure_nodes()

func _ensure_nodes() -> void:
	if _mesh_inst != null:
		return
	_mesh_inst = MeshInstance2D.new()
	_mesh_inst.name = "OverlayQuad"
	# 给 MeshInstance2D.texture 也绑一张占位贴图：MeshInstance2D 在没
	# texture 时 canvas_item 默认采样会回退为不透明白色（与 ShaderMaterial
	# 同时使用时，部分驱动会在 shader 输出与 albedo 之间相乘，导致整屏白）。
	_mesh_inst.texture = DataOverlayBaker.get_empty_texture()
	add_child(_mesh_inst)

	var sh: Shader = load(SHADER_PATH) as Shader
	if sh == null:
		push_warning("DataOverlayLayer: failed to load shader '%s'; overlay disabled" % SHADER_PATH)
		_has_valid_shader = false
		return
	_shader_mat = MaterialSyncHub.create_runtime_material(&"data_overlay", sh, SHADER_PATH)
	_shader_mat.set_shader_parameter("overlay_mode", _mode)
	_shader_mat.set_shader_parameter("base_alpha", _alpha)
	_shader_mat.set_shader_parameter("wrap_origin_x", 0.0)
	_shader_mat.set_shader_parameter("wrap_period_x", _wrap_period_x)
	# 即使还没有纹理，提供一张 1×1 占位避免 null uniform 警告
	_shader_mat.set_shader_parameter("overlay_tex", DataOverlayBaker.get_empty_texture())
	_shader_mat.set_shader_parameter("map_index_atlas", DataOverlayBaker.get_empty_texture())
	_shader_mat.set_shader_parameter("overlay_lut", DataOverlayBaker.get_empty_texture())
	_shader_mat.set_shader_parameter("lut_dims", Vector2(1.0, 1.0))
	_shader_mat.set_shader_parameter("use_cell_lut", false)
	_shader_mat.set_shader_parameter("use_cell_field", false)
	_shader_mat.set_shader_parameter("offset_to_index_tex", DataOverlayBaker.get_empty_texture())
	_shader_mat.set_shader_parameter("border_field_tex", _get_empty_array_texture())
	_shader_mat.set_shader_parameter("border_warp_scale", 0.0)
	_shader_mat.set_shader_parameter("terrain_warp_layer_bound", false)
	_shader_mat.set_shader_parameter("terrain_surface_tex", _get_empty_array_texture())
	_mesh_inst.material = _shader_mat
	_has_valid_shader = true

	_vector_field = VectorFieldScript.new()
	_vector_field.name = "VectorArrowField"
	_vector_field.set_horizontal_wrap(_wrap_period_x)
	add_child(_vector_field)

	_district_borders = DistrictBordersScript.new()
	_district_borders.name = "DistrictBorderOverlay"
	_district_borders.set_horizontal_wrap(_wrap_period_x)
	add_child(_district_borders)

# 设置世界坐标下的可见矩形（= HexRenderer.get_world_bounds()）。
# 调用方通常在首次生成地图与 regenerate 后调用一次。
func set_bounds(bounds: Rect2) -> void:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	_bounds = bounds
	_ensure_nodes()
	if _mesh_inst == null:
		return
	_mesh_inst.mesh = _build_quad_mesh(bounds, _wrap_period_x)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("world_origin", bounds.position)
		_shader_mat.set_shader_parameter("world_size", bounds.size)
		_shader_mat.set_shader_parameter("wrap_origin_x", 0.0)
		_shader_mat.set_shader_parameter("wrap_period_x", _wrap_period_x)
	_update_visibility()

func set_horizontal_wrap(period_x: float) -> void:
	_wrap_period_x = maxf(0.0, period_x)
	if _bounds.size.x > 0.0 and _mesh_inst != null:
		_mesh_inst.mesh = _build_quad_mesh(_bounds, _wrap_period_x)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("wrap_origin_x", 0.0)
		_shader_mat.set_shader_parameter("wrap_period_x", _wrap_period_x)
	if _vector_field != null:
		_vector_field.set_horizontal_wrap(_wrap_period_x)
	if _district_borders != null:
		_district_borders.set_horizontal_wrap(_wrap_period_x)

func set_mode(mode: int) -> void:
	_mode = mode
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("overlay_mode", mode)
	if not OverlayMode.is_vector(mode):
		_vector_mode_uses_arrows = false
		if _vector_field != null:
			_vector_field.clear()
	if mode != OverlayMode.MODE.ADMIN_DISTRICTS and _district_borders != null:
		_district_borders.clear()
	_update_visibility()

func set_vector_field(map: MapData, mode: int, hex_size: float = 22.0) -> void:
	_ensure_nodes()
	if _vector_field == null:
		_vector_mode_uses_arrows = false
		return
	if OverlayMode.is_vector(mode) and map != null:
		_vector_mode_uses_arrows = true
		_vector_field.update_from_map(map, mode, hex_size)
	else:
		_vector_mode_uses_arrows = false
		_vector_field.clear()
	_update_visibility()

func set_district_overlay(map: MapData, district_data: Dictionary, hex_size: float = 22.0) -> void:
	_ensure_nodes()
	if _district_borders == null:
		return
	if map != null and not district_data.is_empty() and bool(district_data.get("ok", false)):
		_district_borders.rebuild(map, district_data, hex_size)
	else:
		_district_borders.clear()
	_update_visibility()


func has_vector_arrows() -> bool:
	return _vector_field != null and _vector_field.has_arrows()

func active_vector_arrow_count() -> int:
	return _vector_field.active_arrow_count() if _vector_field != null else 0

func set_alpha(v: float) -> void:
	_alpha = clampf(v, 0.0, 1.0)
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("base_alpha", _alpha)

func set_data_texture(tex: Texture2D) -> void:
	if _shader_mat == null:
		return
	if tex == null:
		_shader_mat.set_shader_parameter("overlay_tex", DataOverlayBaker.get_empty_texture())
		_has_valid_texture = false
	else:
		_shader_mat.set_shader_parameter("overlay_tex", tex)
		_has_valid_texture = true
	_update_visibility()

## Configures the player-facing indirect backend. The atlas is static for the
## world lifetime; only overlay_lut is subsequently updated.
func configure_cell_lut(map_index_atlas: Texture2D, lut_dims: Vector2i) -> void:
	cell_lut_layout_revision += 1
	_ensure_nodes()
	if _shader_mat == null:
		return
	if not _visual_tiles_active():
		_shader_mat.set_shader_parameter(
			"map_index_atlas",
			map_index_atlas if map_index_atlas != null else DataOverlayBaker.get_empty_texture()
		)
	_shader_mat.set_shader_parameter(
		"lut_dims",
		Vector2(maxi(1, lut_dims.x), maxi(1, lut_dims.y))
	)
	_use_cell_lut = (_visual_tiles_active() or map_index_atlas != null) \
		and lut_dims.x > 0 and lut_dims.y > 0
	_shader_mat.set_shader_parameter("use_cell_lut", _use_cell_lut)
	_update_visibility()


static func build_offset_to_index_image(map: MapData) -> Image:
	if map == null or map.width <= 0 or map.height <= 0:
		return null
	var mw := map.width
	var mh := map.height
	var buf := PackedByteArray()
	buf.resize(mw * mh * 2)
	buf.fill(0xFF)
	for cell in map.all_cells():
		if cell == null:
			continue
		var ci := int(cell.index)
		if ci < 0 or ci >= 65535:
			continue
		var off := HexUtils.cube_to_offset(cell.q, cell.r)
		if off.y < 0 or off.y >= mh:
			continue
		var col := posmod(off.x, mw)
		var base := (off.y * mw + col) * 2
		buf[base] = ci & 0xFF
		buf[base + 1] = (ci >> 8) & 0xFF
	return Image.create_from_data(mw, mh, false, Image.FORMAT_RG8, buf)


## Enables analytic hex cell evaluation so overlay edges stay smooth at every zoom.
func configure_cell_field(map: MapData, world: WorldData, hex_size: float) -> void:
	_ensure_nodes()
	if _shader_mat == null:
		return
	var img := build_offset_to_index_image(map)
	if img == null or world == null or hex_size <= 0.0:
		_use_cell_field = false
		_offset_to_index_tex = null
		_cell_field_params.clear()
		_shader_mat.set_shader_parameter("use_cell_field", false)
		_shader_mat.set_shader_parameter("terrain_warp_layer_bound", false)
		_shader_mat.set_shader_parameter("border_warp_scale", 0.0)
		return
	var dims := img.get_size()
	if _offset_to_index_tex == null or _offset_to_index_tex.get_size() != Vector2(dims):
		_offset_to_index_tex = ImageTexture.create_from_image(img)
	else:
		_offset_to_index_tex.update(img)
	var tiled := _visual_tiles_active()
	var warp_tiles: Texture2DArray = world.visual_tiles.boundary_warp \
		if tiled and world.visual_tiles != null else null
	var surface: Texture2DArray = world.terrain_surface_tex if not tiled else null
	var terrain_warp_bound := (warp_tiles != null) if tiled \
		else (bool(world.terrain_warp_layer_bound) and surface != null and int(surface.get_layers()) >= 7)
	var border_tex: Texture2DArray = null
	var border_scale := 0.0
	if world.border_field != null and world.border_field.texture != null:
		border_tex = world.border_field.texture
		border_scale = float(world.border_field.amplitude)
	_use_cell_field = true
	_cell_field_params = {
		"hex_size": hex_size,
		"map_dims": Vector2(dims.x, dims.y),
		"terrain_warp_bound": terrain_warp_bound,
		"terrain_warp_range": float(world.boundary_warp_range),
		"terrain_warp_amp": MapBaker.WARP_AMP,
		"warp_tiles": warp_tiles,
		"surface": surface,
		"border_tex": border_tex,
		"border_scale": border_scale,
	}
	_push_cell_field_uniforms()


func _push_cell_field_uniforms() -> void:
	if _shader_mat == null:
		return
	_shader_mat.set_shader_parameter("use_cell_field", _use_cell_field)
	if not _use_cell_field or _cell_field_params.is_empty():
		return
	var tiled := _visual_tiles_active()
	var empty_arr := _get_empty_array_texture()
	_shader_mat.set_shader_parameter("hex_size", float(_cell_field_params["hex_size"]))
	_shader_mat.set_shader_parameter("map_dims", _cell_field_params["map_dims"])
	_shader_mat.set_shader_parameter("offset_to_index_tex",
		_offset_to_index_tex if _offset_to_index_tex != null else DataOverlayBaker.get_empty_texture())
	_shader_mat.set_shader_parameter("terrain_warp_layer_bound", bool(_cell_field_params["terrain_warp_bound"]))
	_shader_mat.set_shader_parameter("terrain_warp_range", float(_cell_field_params["terrain_warp_range"]))
	_shader_mat.set_shader_parameter("terrain_warp_amp", float(_cell_field_params["terrain_warp_amp"]))
	if tiled:
		var wt: Texture2DArray = _cell_field_params["warp_tiles"]
		_shader_mat.set_shader_parameter("visual_warp_tiles", wt if wt != null else empty_arr)
	else:
		var st: Texture2DArray = _cell_field_params["surface"]
		_shader_mat.set_shader_parameter("terrain_surface_tex", st if st != null else empty_arr)
	var bt: Texture2DArray = _cell_field_params["border_tex"]
	_shader_mat.set_shader_parameter("border_field_tex", bt if bt != null else empty_arr)
	_shader_mat.set_shader_parameter("border_warp_scale", float(_cell_field_params["border_scale"]))


func configure_visual_tiles(tiles) -> void:
	var was_tiled := _visual_tiles_active()
	_visual_tiles = tiles
	var is_tiled := _visual_tiles_active()
	_ensure_nodes()
	if _shader_mat == null:
		return
	if was_tiled != is_tiled:
		var shader := ResourceLoader.load(SHADER_PATH, "Shader",
			ResourceLoader.CACHE_MODE_IGNORE) as Shader
		if shader != null:
			if is_tiled:
				shader = shader.duplicate() as Shader
				shader.code = "#define MAP_VISUAL_TILED\n" + shader.code
			_shader_mat.shader = shader
	_push_visual_tile_uniforms()
	_push_cell_field_uniforms()


func _visual_tiles_active() -> bool:
	return _visual_tiles != null and bool(_visual_tiles.ready) \
		and String(_visual_tiles.layout.mode) == "tiled"


func _push_visual_tile_uniforms() -> void:
	if _shader_mat == null or not _visual_tiles_active():
		return
	var layout = _visual_tiles.layout
	_shader_mat.set_shader_parameter("visual_map_index_tiles", _visual_tiles.map_index)
	_shader_mat.set_shader_parameter("visual_domain_origin", layout.visual_domain.position)
	_shader_mat.set_shader_parameter("visual_domain_size", layout.visual_domain.size)
	_shader_mat.set_shader_parameter("visual_grid_size", Vector2(layout.grid_size))
	_shader_mat.set_shader_parameter("visual_interior_size", Vector2(layout.interior_size))
	_shader_mat.set_shader_parameter("visual_layer_size", Vector2(layout.layer_size))
	_shader_mat.set_shader_parameter("visual_logical_resolution", Vector2(layout.logical_size))
	_shader_mat.set_shader_parameter("visual_gutter_px", float(layout.gutter_px))

func set_cell_lut_texture(tex: Texture2D) -> void:
	if _shader_mat == null:
		return
	_shader_mat.set_shader_parameter(
		"overlay_lut",
		tex if tex != null else DataOverlayBaker.get_empty_texture()
	)
	_has_valid_texture = tex != null
	_update_visibility()

func has_cell_lut_texture(tex: Texture2D) -> bool:
	return tex != null and _has_valid_texture and _shader_mat != null \
		and is_same(_shader_mat.get_shader_parameter("overlay_lut"), tex)

func show_mode_animated(mode: int, duration: float = 0.15) -> void:
	if _transition != null and _transition.is_valid():
		_transition.kill()
	if _mode == mode and visible:
		modulate.a = 1.0
		return
	set_mode(mode)
	if UIAnimation.reduced_motion():
		modulate.a = 1.0
		return
	modulate.a = 0.0
	_transition = create_tween()
	_transition.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_transition.tween_property(self, "modulate:a", 1.0, maxf(0.01, duration))

func hide_animated(duration: float = 0.12) -> void:
	if _transition != null and _transition.is_valid():
		_transition.kill()
	if UIAnimation.reduced_motion() or not visible:
		force_disable()
		return
	_transition = create_tween()
	_transition.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_transition.tween_property(self, "modulate:a", 0.0, maxf(0.01, duration))
	_transition.tween_callback(force_disable)

func get_mode() -> int:
	return _mode

func get_alpha() -> float:
	return _alpha

# 让 main.gd 统计 overlay 帧开销时可以一键关掉。shader 错误回退也走这里。
func force_disable() -> void:
	_mode = 0
	_vector_mode_uses_arrows = false
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("overlay_mode", 0)
	if _vector_field != null:
		_vector_field.clear()
	if _district_borders != null:
		_district_borders.clear()
	modulate.a = 1.0
	_update_visibility()

# --- 内部 -----------------------------------------------------

func _update_visibility() -> void:
	# NONE 或纹理无效 / shader 无效时，直接隐藏以省掉 fragment 计算。
	var use_vector_arrows: bool = OverlayMode.is_vector(_mode) and _vector_mode_uses_arrows
	var quad_ready: bool = _has_valid_shader \
		and _mode != 0 \
		and _has_valid_texture \
		and _bounds.size.x > 0.0 \
		and _bounds.size.y > 0.0
	if _mesh_inst != null:
		_mesh_inst.visible = quad_ready and not use_vector_arrows
	if _vector_field != null:
		_vector_field.visible = use_vector_arrows and has_vector_arrows()
	if _district_borders != null:
		_district_borders.visible = quad_ready and _mode == OverlayMode.MODE.ADMIN_DISTRICTS \
			and _district_borders.has_geometry()
	visible = (use_vector_arrows and has_vector_arrows()) or (quad_ready and not use_vector_arrows)

func _build_quad_mesh(bounds: Rect2, wrap_period_x: float = 0.0) -> Mesh:
	# 与 HexRenderer._build_world_quad_mesh 尺寸一致，但额外带 UV，
	# 方便 data_overlay.gdshader 直接通过 UV 采样数据纹理，避免每像素
	# 再算一次 (world_pos - origin) / size。
	var p := bounds.position
	var s := bounds.size
	if wrap_period_x > 0.0001:
		p.x = 0.0
		s.x = wrap_period_x
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var tile_offsets := PackedFloat32Array([0.0])
	if wrap_period_x > 0.0001:
		tile_offsets = PackedFloat32Array([-wrap_period_x, 0.0, wrap_period_x])
	for ox in tile_offsets:
		var base := verts.size()
		var tp := p + Vector2(float(ox), 0.0)
		verts.append(tp)
		verts.append(tp + Vector2(s.x, 0.0))
		verts.append(tp + s)
		verts.append(tp + Vector2(0.0, s.y))
		uvs.append_array(PackedVector2Array([
			Vector2(0.0, 0.0),
			Vector2(1.0, 0.0),
			Vector2(1.0, 1.0),
			Vector2(0.0, 1.0),
		]))
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
