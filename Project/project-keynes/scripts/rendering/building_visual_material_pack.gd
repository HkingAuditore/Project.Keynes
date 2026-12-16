class_name BuildingVisualMaterialPack
extends RefCounted

## Loads the B1 16-layer seamless Texture2DArray building material pack
## (`building_mat_albedo.png` + optional `building_mat_aux.png`) and binds it
## to building ShaderMaterials, with a zero-failure procedural fallback for
## headless test environments lacking imported .ctexarray caches.

const ALBEDO_PATH := "res://assets/textures/building_materials/building_mat_albedo.png"
const AUX_PATH := "res://assets/textures/building_materials/building_mat_aux.png"
const LAYER_COUNT := 16

static var _cached_albedo: TextureLayered = null
static var _cached_aux: TextureLayered = null
static var _loaded := false
static var _real_pack_loaded := false


static func ensure_loaded() -> bool:
	if _loaded:
		return _real_pack_loaded
	_loaded = true
	var alb = load(ALBEDO_PATH) if ResourceLoader.exists(ALBEDO_PATH) else null
	var aux = load(AUX_PATH) if ResourceLoader.exists(AUX_PATH) else null
	# In Godot 4, imported 2d_array_texture resources are CompressedTexture2DArray,
	# which inherits TextureLayered (not Texture2DArray).
	if alb is TextureLayered and (alb as TextureLayered).get_layers() >= LAYER_COUNT:
		_cached_albedo = alb
		_real_pack_loaded = true
	else:
		_cached_albedo = _build_fallback_albedo()
		_real_pack_loaded = false
	if aux is TextureLayered and (aux as TextureLayered).get_layers() >= LAYER_COUNT:
		_cached_aux = aux
	else:
		_cached_aux = _build_fallback_aux()
	return _real_pack_loaded


static func albedo_array() -> TextureLayered:
	ensure_loaded()
	return _cached_albedo


static func aux_array() -> TextureLayered:
	ensure_loaded()
	return _cached_aux


static func real_pack_loaded() -> bool:
	ensure_loaded()
	return _real_pack_loaded


static func bind_to_material(material: ShaderMaterial, bind_aux: bool = true) -> bool:
	if material == null:
		return false
	var ok := ensure_loaded()
	material.set_shader_parameter("building_mat_albedo", _cached_albedo)
	material.set_shader_parameter("building_mat_bound", ok)
	if bind_aux:
		material.set_shader_parameter("building_mat_aux", _cached_aux)
		material.set_shader_parameter("building_mat_aux_bound", ok)
	return ok


static func _build_fallback_albedo() -> Texture2DArray:
	# Neutral sRGB fallback palette matching BM_THATCH (0) .. BM_STONE (15)
	# so headless unit tests without imported GPU textures stay valid.
	var palette := [
		Color(0.58, 0.48, 0.29), Color(0.45, 0.37, 0.30), Color(0.65, 0.37, 0.23),
		Color(0.34, 0.36, 0.41), Color(0.53, 0.54, 0.55), Color(0.29, 0.29, 0.30),
		Color(0.60, 0.59, 0.56), Color(0.37, 0.48, 0.55), Color(0.36, 0.48, 0.26),
		Color(0.40, 0.58, 0.50), Color(0.56, 0.48, 0.35), Color(0.70, 0.58, 0.33),
		Color(0.25, 0.23, 0.21), Color(0.56, 0.33, 0.23), Color(0.15, 0.21, 0.34),
		Color(0.56, 0.53, 0.48),
	]
	var images: Array[Image] = []
	for i in LAYER_COUNT:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(palette[i])
		images.append(img)
	var arr := Texture2DArray.new()
	arr.create_from_images(images)
	return arr


static func _build_fallback_aux() -> Texture2DArray:
	var images: Array[Image] = []
	for _i in LAYER_COUNT:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.5, 0.5, 0.80, 1.0))
		images.append(img)
	var arr := Texture2DArray.new()
	arr.create_from_images(images)
	return arr
