extends RefCounted

# 独立的疆界/行政区/指针 RG8 扭曲场（与地形地表 boundary_warp 解耦）。
# GPU 上传为独立 Texture2DArray，CPU 保留同一批字节供指针查询，不在输入事件中回读 GPU。
var layers: Array[PackedByteArray] = []
var texture: Texture2DArray
var domain: Rect2
var period: float
var amplitude: float
var layout
var dims: Vector2i
var valid := true


func _init(bounds: Rect2, size: float, wrap: float, tile_layout = null, warp_range := 1.6,
		warp_amp: float = MapBaker.WARP_AMP) -> void:
	layout = tile_layout
	domain = bounds if layout == null else layout.visual_domain
	period = wrap
	amplitude = size * warp_range * warp_amp
	layers.resize(1 if layout == null else layout.layer_count)


func add_tile(data: PackedByteArray, size: Vector2i, index: int) -> void:
	if data.size() != size.x * size.y * 2 or data.is_empty():
		valid = false
		return
	dims = size
	layers[index] = data


func build_texture() -> Texture2DArray:
	if not valid or dims.x <= 0 or dims.y <= 0 or layers.is_empty():
		valid = false
		texture = null
		return null
	var expected := dims.x * dims.y * 2
	var images: Array[Image] = []
	images.resize(layers.size())
	for i in range(layers.size()):
		var raw: PackedByteArray = layers[i]
		if raw.size() != expected:
			valid = false
			texture = null
			return null
		images[i] = Image.create_from_data(dims.x, dims.y, false, Image.FORMAT_RG8, raw)
	var arr := Texture2DArray.new()
	if arr.create_from_images(images) != OK:
		valid = false
		texture = null
		return null
	texture = arr
	return texture


func bind(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("border_field", texture)
	mat.set_shader_parameter("world_origin", domain.position)
	mat.set_shader_parameter("world_size", domain.size)
	mat.set_shader_parameter("wrap_period_x", period)
	mat.set_shader_parameter("warp_scale", amplitude)
	mat.set_shader_parameter("warp_tiled", layout != null)
	if layout != null:
		preload("res://scripts/rendering/renderer_terrain_horizon.gd")._push_visual_tile_layout_uniforms(null, mat, layout)


# 与 visual_tile_address 和线性纹理采样一致，接缝两侧使用对应块的 gutter。
func offset_at(pos: Vector2) -> Vector2:
	if period > 0.0001:
		pos.x = fposmod(pos.x, period)
	var uv := ((pos - domain.position) / domain.size).clamp(Vector2.ZERO, Vector2.ONE)
	var index := 0
	var pixel := uv * Vector2(dims)
	if layout != null:
		var scaled := uv * Vector2(layout.grid_size)
		var tile := Vector2i(scaled.floor()).min(layout.grid_size - Vector2i.ONE)
		index = tile.y * layout.grid_size.x + tile.x
		pixel = (scaled - Vector2(tile)) * Vector2(layout.interior_size) + Vector2.ONE * layout.gutter_px
	var p := (pixel - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2(dims - Vector2i.ONE))
	var base := Vector2i(p)
	var next := (base + Vector2i.ONE).min(dims - Vector2i.ONE)
	var f := p - Vector2(base)
	var data := layers[index]
	var a := _rg(data, base.x, base.y).lerp(_rg(data, next.x, base.y), f.x)
	var b := _rg(data, base.x, next.y).lerp(_rg(data, next.x, next.y), f.x)
	return (a.lerp(b, f.y) * (2.0 / 255.0) - Vector2.ONE) * amplitude


func _rg(data: PackedByteArray, x: int, y: int) -> Vector2:
	var i := (y * dims.x + x) * 2
	return Vector2(data[i], data[i + 1])
