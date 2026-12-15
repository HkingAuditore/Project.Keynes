extends RefCounted

const BUILDING_BASE_OVERRIDES := {
	&"public_health_center": &"economy.building.service",
	&"logistics_hub": &"economy.building.transport",
	&"fish_farm": &"economy.building.fishing",
}

# 一次列表刷新可用到同一张图集的多枚纸贴。只在本批绘制期间保留源图。
const READBACK_BUDGET := 8 * 1024 * 1024
static var _readbacks: Dictionary[Texture2D, Image] = {}
static var _readback_bytes := 0
static var _base_layers: Dictionary[Texture2D, Image] = {}


static func compose(base_texture: Texture2D, product_texture: Texture2D) -> Texture2D:
	var base: Image = _base_layers.get(base_texture)
	if base == null:
		base = _read_layer(base_texture, 108)
		if base != null and base_texture is AtlasTexture and base_texture.atlas is CompressedTexture2D:
			_cache_for_batch(_base_layers, base_texture, base)
	var product := _read_layer(product_texture, 66)
	if base == null or product == null:
		return null
	var canvas := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	canvas.blend_rect(base, Rect2i(0, 0, 108, 108), Vector2i.ZERO)
	canvas.blend_rect(product, Rect2i(0, 0, 66, 66), Vector2i(62, 62))
	return ImageTexture.create_from_image(canvas)


static func _read_layer(texture: Texture2D, size: int) -> Image:
	if texture == null:
		return null
	var pixels := _read_pixels(texture)
	if pixels == null or pixels.is_empty():
		return null
	# Imported paper textures may use VRAM compression, which cannot be blended directly.
	if pixels.is_compressed() and pixels.decompress() != OK:
		return null
	pixels.convert(Image.FORMAT_RGBA8)
	pixels.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return pixels


static func _read_pixels(texture: Texture2D) -> Image:
	var slice := texture as AtlasTexture
	if slice == null or not (slice.atlas is CompressedTexture2D):
		return texture.get_image()
	var pixels: Image = _readbacks.get(slice.atlas)
	if pixels == null:
		pixels = slice.atlas.get_image()
		if pixels == null or pixels.is_empty():
			return null
		_cache_for_batch(_readbacks, slice.atlas, pixels)
	return _atlas_region(pixels, slice.atlas.get_size(), slice.region)


static func _cache_for_batch(cache: Dictionary[Texture2D, Image], texture: Texture2D, pixels: Image) -> void:
	var bytes := pixels.get_data_size()
	if _readback_bytes + bytes > READBACK_BUDGET:
		return
	if _readback_bytes == 0:
		_release_readbacks.call_deferred()
	cache[texture] = pixels
	_readback_bytes += bytes


static func _release_readbacks() -> void:
	_readbacks.clear()
	_base_layers.clear()
	_readback_bytes = 0


static func _atlas_region(pixels: Image, logical_size: Vector2, region: Rect2) -> Image:
	# Web 缩图保留逻辑尺寸，CPU 裁切要换算到实际图集像素。
	var ratio := Vector2(pixels.get_size()) / logical_size
	if region.size.x == 0.0:
		region.size.x = logical_size.x
	if region.size.y == 0.0:
		region.size.y = logical_size.y
	var start := Vector2i((region.position * ratio).round())
	var end := Vector2i(((region.position + region.size.floor()) * ratio).round())
	var crop := Rect2i(start, end - start)
	if not crop.has_area():
		return null
	if not pixels.is_compressed():
		return pixels.get_region(crop)
	var mipmaps := pixels.has_mipmaps()
	if pixels.get_format() in [Image.FORMAT_BPTC_RGBA, Image.FORMAT_ASTC_4x4] \
			and Rect2i(Vector2i.ZERO, pixels.get_size()).encloses(crop):
		# BC7 和 ASTC 4x4 每个块独立占 16 字节。取第一级中相交的块，
		# 解压后再裁掉边缘，避免为一枚纸贴展开整张图集和它的 mip 链。
		var first := start / 4
		var past := (end + Vector2i(3, 3)) / 4
		var blocks := past - first
		var stride := ceili(pixels.get_width() / 4.0) * 16
		var source := pixels.get_data()
		var packed := PackedByteArray()
		for row in range(first.y, past.y):
			var offset := row * stride + first.x * 16
			packed.append_array(source.slice(offset, offset + blocks.x * 16))
		pixels = Image.create_from_data(blocks.x * 4, blocks.y * 4, false,
			pixels.get_format(), packed)
		crop.position -= first * 4
	else:
		pixels = pixels.duplicate() as Image
	if pixels.decompress() != OK:
		return null
	# 与完整解压后 Image.get_region 的格式和 mip 布局一致。
	var result := Image.create(crop.size.x, crop.size.y, mipmaps, pixels.get_format())
	result.blit_rect(pixels, crop, Vector2i.ZERO)
	return result


static func _paper_building_base(kind: String, product_id: StringName,
		stable_id: StringName = &"") -> StringName:
	var override_key: StringName = BUILDING_BASE_OVERRIDES.get(stable_id, &"")
	if not override_key.is_empty():
		return override_key
	var product := String(product_id)
	if product.ends_with("_ore") or product in ["coal", "crude_oil",
			"raw_stone", "clay", "salt", "sulfur", "bauxite"]:
		return &"economy.building.mine"
	if product in ["logs", "lumber", "natural_rubber"]:
		return &"economy.building.forestry" if kind == "collector" else &"economy.building.workshop"
	if product in ["fish"]:
		return &"economy.building.fishing" if kind == "collector" else &"economy.building.food"
	if product in ["fur", "raw_hide"]:
		return &"economy.building.hunting"
	if product in ["gathered_plants", "medicinal_herbs"]:
		return &"economy.building.gathering"
	if product.ends_with("_grain") or product in ["grain", "potatoes", "vegetables",
			"horses", "livestock_products", "cotton_fiber", "flax_fiber", "wool"]:
		return &"economy.building.farm"
	if product in ["prepared_staples", "processed_food", "beverages", "edible_oil", "meat"]:
		return &"economy.building.food"
	if product == "technology_points":
		return &"economy.building.science"
	if product == "electricity":
		return &"economy.building.power"
	if product == "oceanic_vessels":
		return &"economy.building.shipyard"
	if kind == "collector":
		return &"economy.building.gathering"
	if kind == "service":
		return &"economy.building.service"
	return &"economy.building.factory"
