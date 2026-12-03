class_name VisualTileSet
extends RefCounted

const VisualTileLayoutScript = preload("res://scripts/rendering/visual_tile_layout.gd")

# [terrain-gi 2026-07-31 / height-flow-pack 2026-08-06]
# height 为 RGBA8（RG=16-bit visual elev，B=天然河流 SDF，A=运河 SDF）。
# 运行期不变的逐像素地表量全部在 bake 时写进下列贴图的空闲通道（见 world_ext_bake.cpp
# run_bake_visual_tile_layer_pass 的布局注释）：
#   terrain_normal RGBA8: RG=粗法线，BA=近景高度细节坡度
#   terrain_relief RGBA8: RG/BA=粗段/细段分地形细节坡度
#   water_depth    RGBA8: R=水深，GBA=湖/礁/海带 3×3 软权重
#   terrain_detail R8:    细节噪声
#   edge_distance  RGBA8: R=次生格距离，G=沟谷深度，BA=8 邻域水/湖占比
#   boundary_warp  RG8:   R/G=边界扭曲场 xy 的 8-bit 编码（cell-field 契约 §2/§4.2，
#                  v=clamp((warp+hi)/1.6,-1,1)、byte=round((v*0.5+0.5)*255)；与
#                  terrain_index pass 的 boundary_warp_buffer 逐字节同源，含 gutter/halo）
#   horizon        32 bit：8 个 4-bit 方位角；Vulkan 后端按 RG16 建图，shader 用两次
#                  textureGather 取 2×2（GLES3 没有 gather，仍是 RGBA8 + 4 次采样）。
# 合计 37 bytes/texel——visual_tile_layout.BYTES_PER_PHYSICAL_TEXEL 必须同步。
const FIELD_FORMATS := {
	"height": Image.FORMAT_RGBA8,
	"terrain_normal": Image.FORMAT_RGBA8,
	"terrain_relief": Image.FORMAT_RGBA8,
	"map_index": Image.FORMAT_RGBA8,
	# 这里是 **载荷** 格式（C++ bake 产出的 stride），不一定等于最终纹理格式：
	# Compatibility 下单通道纹理要加宽，见 _texture_format()。
	"water_depth": Image.FORMAT_RGBA8,
	"terrain_detail": Image.FORMAT_R8,
	"edge_neighbor": Image.FORMAT_RG8,
	"edge_distance": Image.FORMAT_RGBA8,
	"boundary_warp": Image.FORMAT_RG8,
	"horizon": Image.FORMAT_RGBA8,
	"gi_occluder": Image.FORMAT_RGBA8,
	"gi_sky": Image.FORMAT_RGBA8,
	"horizon_dir0": Image.FORMAT_RGBA8,
	"horizon_dir1": Image.FORMAT_RGBA8,
}

# 由异步 compute 而非静态 bundle 填充的字段。upload_layer_bundle 必须跳过它们，
# 否则未就绪的中性层会被静态 bundle 覆盖成垃圾。
const COMPUTE_FIELDS := ["horizon", "gi_occluder", "gi_sky", "horizon_dir0", "horizon_dir1"]

var layout
var ready: bool = false
var static_ready: bool = false
var horizon_ready: bool = false
var gi_occluder_ready: bool = false
var gi_sky_ready: bool = false
var horizon_dir_ready: bool = false
var fallback_reason: String = ""
var bake_report: Dictionary = {}

var height: Texture2DArray
var terrain_normal: Texture2DArray
var terrain_relief: Texture2DArray
var map_index: Texture2DArray
var water_depth: Texture2DArray
var terrain_detail: Texture2DArray
var edge_neighbor: Texture2DArray
var edge_distance: Texture2DArray
# [cell-field 2026-11-18] 边界扭曲场（RG8，tiled）。C++ bundle 键名与本类字段名**同名**
# （boundary_warp），所以 upload_layer_bundle 的 `bundle.has(field_name)` / `set()` 直接对齐，
# 不需要任何映射；渲染器按 visual_warp_tiles 推给 shader（uniform 名在
# visual_tile_sampling.gdshaderinc，另一个 agent 负责推送）。
var boundary_warp: Texture2DArray
var horizon: Texture2DArray
var gi_occluder: Texture2DArray
var gi_sky: Texture2DArray
var horizon_dir0: Texture2DArray
var horizon_dir1: Texture2DArray


func initialize_empty(resolved_layout, allocate_compute_fields: bool = true) -> bool:
	layout = resolved_layout
	if layout == null or layout.mode == VisualTileLayoutScript.MODE_LEGACY or layout.layer_count <= 0:
		fallback_reason = "invalid_layout"
		return false
	for field_name in FIELD_FORMATS:
		if not allocate_compute_fields and field_name in COMPUTE_FIELDS:
			set(field_name, null)
			continue
		var texture := _create_empty_array(_field_texture_format(field_name),
			field_layer_size(field_name))
		if texture == null:
			fallback_reason = "array_create_failed:%s" % field_name
			clear()
			return false
		set(field_name, texture)
	return true


func ensure_compute_fields_allocated() -> bool:
	if layout == null or layout.mode == VisualTileLayoutScript.MODE_LEGACY or layout.layer_count <= 0:
		return false
	for field_name in COMPUTE_FIELDS:
		if get(field_name) != null:
			continue
		var texture := _create_empty_array(_field_texture_format(field_name),
			field_layer_size(field_name))
		if texture == null:
			fallback_reason = "compute_array_create_failed:%s" % field_name
			return false
		set(field_name, texture)
	return true


# [height-flow-pack] 兼容旧 DLL：若仍返回 height=N*2 + flow=N，在此拼成 RGBA8。
# 新 DLL 直接产出 height=N*4，无 flow key。
static func normalize_height_flow_bundle(bundle: Dictionary, layer_size: Vector2i) -> Dictionary:
	if bundle == null or bundle.is_empty():
		return bundle
	var n: int = layer_size.x * layer_size.y
	if n <= 0:
		return bundle
	var height: PackedByteArray = bundle.get("height", PackedByteArray())
	var flow: PackedByteArray = bundle.get("flow", PackedByteArray())
	if height.size() == n * 4:
		bundle.erase("flow")
		return bundle
	if height.size() == n * 2 and flow.size() == n:
		var rgba := PackedByteArray()
		rgba.resize(n * 4)
		for i in range(n):
			var o: int = i * 4
			rgba[o] = height[i * 2]
			rgba[o + 1] = height[i * 2 + 1]
			rgba[o + 2] = flow[i]
			rgba[o + 3] = 0
		bundle["height"] = rgba
		bundle.erase("flow")
	return bundle


func upload_layer_bundle(layer_id: int, bundle: Dictionary) -> bool:
	if layout == null or layer_id < 0 or layer_id >= layout.layer_count:
		fallback_reason = "invalid_layer"
		return false
	bundle = normalize_height_flow_bundle(bundle, layout.layer_size)
	for field_name in FIELD_FORMATS:
		if field_name in COMPUTE_FIELDS or not bundle.has(field_name):
			continue
		var data: PackedByteArray = bundle[field_name]
		var format: int = int(FIELD_FORMATS[field_name])
		var size: Vector2i = field_layer_size(field_name)
		var expected: int = size.x * size.y * _format_stride(format)
		if data.size() != expected:
			fallback_reason = "invalid_payload:%s:%d/%d" % [field_name, data.size(), expected]
			return false
		var tex_format: int = _texture_format(format)
		var image: Image
		# Compatibility 单通道加宽禁止 Image.convert（与 atlas_encoders._upload_r8 同因：
		# wasm 下 convert 产物可能 CPU 侧报对、GPU 仍落 4×4 白纹理）。改字节展开到 RG8。
		if tex_format != format and (format == Image.FORMAT_R8 or format == Image.FORMAT_L8) \
				and tex_format == Image.FORMAT_RG8:
			var n: int = size.x * size.y
			var expanded := PackedByteArray()
			expanded.resize(n * 2)
			for i in range(n):
				var v: int = data[i] if data.size() > i else 0
				expanded[i * 2] = v
				expanded[i * 2 + 1] = v
			image = Image.create_from_data(size.x, size.y, false, tex_format, expanded)
		else:
			image = Image.create_from_data(size.x, size.y, false, format, data)
			if tex_format != format:
				image.convert(tex_format)
		var texture: Texture2DArray = get(field_name)
		texture.update_layer(image, layer_id)
	# [cell-field 2026-11-18] boundary_warp 是**可能缺席**的字段，缺席时必须区分两种情况，
	# 否则渲染器的门控（按 `visual_tiles.boundary_warp != null` 推
	# terrain_warp_layer_bound）会把"已分配但从未上传"的空数组当成可用：空数组 RG=0，
	# 解码后 v = -1 ⇒ 最大负扭曲，整图格界会被拉偏。
	#   - canal 刷新分片（bundle 无 terrain_relief）：必须**保留**上一次整图烘焙上传的层，
	#     上面的 skip 分支已经做到，这里什么都不做；
	#   - 整图烘焙却缺键（旧 DLL / 内部 terrain-index 没产出 warp）：置 null 让门控为 false，
	#     shader 退化成直边六边形（与中性层等价的观感，但少一次采样）。
	if bundle.has("terrain_relief") and not bundle.has("boundary_warp"):
		set("boundary_warp", null)
	return true


func upload_horizon_layer(layer_id: int, data: PackedByteArray) -> bool:
	return _upload_compute_layer("horizon", layer_id, data)


# [terrain-gi 2026-07-31] 遮挡源 cell id 层。与 horizon 同一次 compute 产出、同一 generation
# 校验；调用方只有在全部层上传成功后才置 gi_occluder_ready。
func upload_gi_occluder_layer(layer_id: int, data: PackedByteArray) -> bool:
	return _upload_compute_layer("gi_occluder", layer_id, data)


func upload_gi_sky_layer(layer_id: int, data: PackedByteArray) -> bool:
	return _upload_compute_layer("gi_sky", layer_id, data)


func upload_horizon_dir0_layer(layer_id: int, data: PackedByteArray) -> bool:
	return _upload_compute_layer("horizon_dir0", layer_id, data)


func upload_horizon_dir1_layer(layer_id: int, data: PackedByteArray) -> bool:
	return _upload_compute_layer("horizon_dir1", layer_id, data)


func _upload_compute_layer(field_name: String, layer_id: int, data: PackedByteArray) -> bool:
	var texture: Texture2DArray = get(field_name)
	if layout == null or texture == null or layer_id < 0 or layer_id >= layout.layer_count:
		return false
	var expected: int = layout.layer_size.x * layout.layer_size.y * 4
	if data.size() != expected:
		return false
	var image := Image.create_from_data(
		layout.layer_size.x, layout.layer_size.y, false, _field_texture_format(field_name), data
	)
	texture.update_layer(image, layer_id)
	return true


func clear() -> void:
	ready = false
	static_ready = false
	horizon_ready = false
	gi_occluder_ready = false
	gi_sky_ready = false
	horizon_dir_ready = false
	for field_name in FIELD_FORMATS:
		set(field_name, null)


func field_layer_size(field_name: String) -> Vector2i:
	if field_name == "terrain_relief":
		return layout.layer_size * maxi(1, int(layout.relief_scale))
	return layout.layer_size


func _create_empty_array(format: int, size: Vector2i) -> Texture2DArray:
	var images: Array[Image] = []
	images.resize(layout.layer_count)
	for layer_id in range(layout.layer_count):
		# [tile-mipmaps 2026-11-03 最终回滚] 给 tiled 图集加 mip 链后，真机反馈拉远时
		# "问题比之前更严重"：mip 把高度/细节层一起模糊，着色在远处反而更脏更闪。
		# 结论：在这套按格取样的地形上，mip 不是解（会牺牲数据层的语义）。已回滚，
		# 拉远闪烁改由提高纹素密度处理（visual_tile_layout.gd 16/20/24）。
		var image := Image.create_empty(size.x, size.y, false, format)
		image.fill(Color(0.0, 0.0, 0.0, 0.0))
		images[layer_id] = image
	var texture := Texture2DArray.new()
	if texture.create_from_images(images) != OK:
		return null
	return texture


# horizon 的 4 字节载荷原样按 RG16 解释（小端：R=字节 0/1，G=字节 2/3），比特不变。
# 必须与 visual_tile_sampling.gdshaderinc 的 PK_HORIZON_GATHER 判定（CURRENT_RENDERER）一致。
static func _field_texture_format(field_name: String) -> int:
	if field_name == "horizon" and not DCFeatureFlags.is_compatibility_renderer():
		return Image.FORMAT_RG16
	return _texture_format(int(FIELD_FORMATS[field_name]))


# 载荷格式 → 实际纹理格式。Compatibility(GLES3) 下单通道纹理建不起来，引擎会把
# sampler 换成 4×4 默认白纹理，所以要加宽；见 DCAtlasEncoders.single_channel_format()。
static func _texture_format(payload_format: int) -> int:
	if payload_format == Image.FORMAT_R8 or payload_format == Image.FORMAT_L8:
		return DCAtlasEncoders.single_channel_format()
	return payload_format


static func _format_stride(format: int) -> int:
	match format:
		Image.FORMAT_R8, Image.FORMAT_L8:
			return 1
		Image.FORMAT_RG8:
			return 2
		Image.FORMAT_RGBA8:
			return 4
		_:
			return 0
