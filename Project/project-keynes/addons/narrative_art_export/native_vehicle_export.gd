@tool
extends EditorExportPlugin

## Trade and convoy sprites are capped at 36 and 34 screen pixels. Keep the
## imported 128x64 mip and every smaller mip, without recompressing ASTC.
const ATLAS := "res://assets/vfx/trade/vehicles_topdown_v2.png"
const COVER := "res://assets/textures/resource_art/cover_albedo.png"
const CROWN := "res://assets/textures/resource_art/crown_atlas.png"
const NORMAL := "res://assets/textures/resource_art/crown_normal.png"
const HEADER := 36
const LAYER_HEADER := 16
const SKIP_BYTES := 512 * 256 + 256 * 128 # ASTC 4x4, 16 bytes per block
const KEEP_BYTES := 128 * 64 + 64 * 32 + 32 * 16 + 16 * 8 + 8 * 4 + 3 * 16


func _get_name() -> String:
	return "NativeVehicleAtlas"


func _export_file(path: String, _type: String, features: PackedStringArray) -> void:
	if path in [COVER, CROWN, NORMAL] and supports_cover(features):
		_export_array(path, "" if path == NORMAL else "etc2", 1, 16 if path == COVER else 7)
	elif path == ATLAS and not features.has("web") and (features.has("android") or features.has("ios")) \
			and features.has("astc") and not features.has("bptc"):
		_export_array(path, "astc", 2, 6)


static func supports_cover(features: PackedStringArray) -> bool:
	return (features.has("android") or features.has("ios")) and not features.has("web") \
		and features.has("etc2") and not features.has("s3tc")


func _export_array(path: String, codec: String, columns: int, rows: int) -> void:
	var config := ConfigFile.new()
	if config.load(path + ".import") != OK:
		return
	if config.get_value("remap", "importer", "") != "2d_array_texture" \
			or config.get_value("params", "slices/horizontal", 0) != columns \
			or config.get_value("params", "slices/vertical", 0) != rows:
		return
	var suffix := "" if codec.is_empty() else "." + codec
	var target := String(config.get_value("remap", "path" + suffix, ""))
	if not target.begins_with("res://.godot/imported/" + path.get_file() + "-") \
			or not target.ends_with(suffix + ".ctexarray") or not FileAccess.file_exists(target):
		return
	var source := FileAccess.get_file_as_bytes(target)
	var data := PackedByteArray()
	match path:
		ATLAS: data = compact_astc(source)
		COVER: data = compact_cover(source)
		CROWN, NORMAL: data = compact_crown(source, path == NORMAL)
	if data.is_empty():
		push_warning("Unknown atlas layout, keeping all mip levels: " + path)
		return
	# Mirror the native preset's runtime remap, including the original UID.
	for section in config.get_sections():
		if section != "remap":
			config.erase_section(section)
	for key in config.get_section_keys("remap"):
		if key.begins_with("path.") and key != "path" + suffix:
			config.erase_section_key("remap", key)
	var remap := config.encode_to_text().to_utf8_buffer()
	remap.append(0)
	add_file(target, data, false)
	add_file(path + ".import", remap, false)
	skip()


static func compact_astc(source: PackedByteArray) -> PackedByteArray:
	return _compact(source, 12, Image.FORMAT_ASTC_4x4, 512, 256, 2, SKIP_BYTES, KEEP_BYTES)


static func compact_cover(source: PackedByteArray) -> PackedByteArray:
	# All three mobile tiers sample at 1.0, 0.93 or 1.27 times the UV gradient.
	# 22 world units * 1.6 * 6x zoom / 0.93 = 227 px before wrap rounding.
	# Keep the original 256px mip and smaller ETC2 RGBA8 blocks, including alpha.
	const KEEP := 256 * 256 + 128 * 128 + 64 * 64 + 32 * 32 + 16 * 16 + 8 * 8 + 3 * 16
	return _compact(source, 16, Image.FORMAT_ETC2_RGBA8, 512, 512, 1, 512 * 512, KEEP)


static func compact_crown(source: PackedByteArray, normal: bool) -> PackedByteArray:
	# Each of the seven 4x2 sheets keeps 128px per sprite, for both samplers.
	if normal:
		return _compact_normals(source)
	const KEEP := 512 * 256 + 256 * 128 + KEEP_BYTES
	return _compact(source, 7, Image.FORMAT_ETC2_RGBA8, 1024, 512, 1, 1024 * 512, KEEP)


static func _array_header(layers: int) -> PackedByteArray:
	var header := PackedByteArray()
	header.resize(HEADER)
	header.encode_u32(0, 0x4c545347) # GSTL
	header.encode_u32(4, 1)
	header.encode_u32(8, layers)
	return header


static func _layer_header(width: int, height: int, codec: int, encoding := 0) -> PackedByteArray:
	var layer := PackedByteArray()
	layer.resize(LAYER_HEADER)
	layer.encode_u32(0, encoding)
	layer.encode_u16(4, width)
	layer.encode_u16(6, height)
	var levels := 0
	while width > 1:
		width >>= 1
		levels += 1
	layer.encode_u32(8, levels)
	layer.encode_u32(12, codec)
	return layer


static func _compact(source: PackedByteArray, layers: int, codec: int, width: int, height: int,
		drop: int, skip_bytes: int, keep_bytes: int) -> PackedByteArray:
	var stride := LAYER_HEADER + skip_bytes + keep_bytes
	var output := _array_header(layers)
	if source.size() != HEADER + layers * stride or source.slice(0, HEADER) != output:
		return PackedByteArray()
	var layer := _layer_header(width, height, codec)
	var small := _layer_header(width >> drop, height >> drop, codec)
	for index in layers:
		var offset := HEADER + index * stride
		if source.slice(offset, offset + LAYER_HEADER) != layer:
			return PackedByteArray()
		output.append_array(small)
		output.append_array(source.slice(offset + LAYER_HEADER + skip_bytes, offset + stride))
	return output


static func _compact_normals(source: PackedByteArray) -> PackedByteArray:
	# Godot stores each normal mip as a length-prefixed WebP. Copy retained
	# records verbatim so the normal and alpha channels are never re-encoded.
	var output := _array_header(7)
	if source.size() < HEADER or source.slice(0, HEADER) != output:
		return PackedByteArray()
	var layer := _layer_header(1024, 512, Image.FORMAT_RGBA8, 2)
	var small := _layer_header(512, 256, Image.FORMAT_RGBA8, 2)
	var pos := HEADER
	for index in 7:
		if pos + LAYER_HEADER > source.size() or source.slice(pos, pos + LAYER_HEADER) != layer:
			return PackedByteArray()
		pos += LAYER_HEADER
		output.append_array(small)
		for level in 11:
			if pos + 4 > source.size():
				return PackedByteArray()
			var length := source.decode_u32(pos)
			var start := pos + 4
			if length < 30 or start + length > source.size() \
					or source.slice(start, start + 4).get_string_from_ascii() != "RIFF" \
					or source.decode_u32(start + 4) != length - 8 \
					or source.slice(start + 8, start + 16).get_string_from_ascii() != "WEBPVP8X" \
					or source.decode_u32(start + 16) != 10:
				return PackedByteArray()
			var width := (source.decode_u32(start + 24) & 0xffffff) + 1
			var height := (source.decode_u32(start + 26) >> 8) + 1
			if width != 1024 >> level or height != maxi(1, 512 >> level):
				return PackedByteArray()
			if level > 0:
				output.append_array(source.slice(pos, start + length))
			pos = start + length
	return output if pos == source.size() else PackedByteArray()
