extends SceneTree

## Run with Godot --headless --path Project/project-keynes -s res://tests/rendering/native_vehicle_export_test.gd
const Exporter := preload("res://addons/narrative_art_export/native_vehicle_export.gd")
const STRIDE := 174816
const SMALL_STRIDE := 10976
var _failed := false


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _initialize() -> void:
	var source := PackedByteArray()
	source.resize(2097828)
	source.encode_u32(0, 0x4c545347)
	source.encode_u32(4, 1)
	source.encode_u32(8, 12)
	for index in 12:
		var offset := 36 + STRIDE * index
		source.encode_u16(offset + 4, 512)
		source.encode_u16(offset + 6, 256)
		source.encode_u32(offset + 8, 9)
		source.encode_u32(offset + 12, Image.FORMAT_ASTC_4x4)
		source[offset + 16 + 163840] = index + 1
		source[offset + STRIDE - 1] = 255 - index
	var original := source.duplicate()
	var result := Exporter.compact_astc(source)
	_check(original == source, "Export changed the source array")
	_check(result.size() == 131748, "Unexpected compact size")
	if not _failed:
		for index in 12:
			var offset := 36 + SMALL_STRIDE * index
			var end := 36 + STRIDE * (index + 1)
			_check(result.decode_u16(offset + 4) == 128 and result.decode_u16(offset + 6) == 64
					and result.decode_u32(offset + 8) == 7, "Incorrect mip header")
			_check(result.slice(offset + 16, offset + SMALL_STRIDE) == source.slice(end - 10960, end),
					"Incorrect mip chain in layer %d" % index)
	var last := 36 + STRIDE * 11
	for pos in [0, 4, 8, 12, 32, 36, last + 4, last + 6, last + 8, last + 12]:
		source[pos] ^= 1
		_check(Exporter.compact_astc(source).is_empty(), "Accepted invalid header at %d" % pos)
		source[pos] ^= 1
	_check(Exporter.compact_astc(source.slice(0, -1)).is_empty(), "Accepted truncated array")
	source.append(0)
	_check(Exporter.compact_astc(source).is_empty(), "Accepted unexpected trailing data")
	_check_cover()
	_check_cover_footprint()
	_check_crowns()
	print("Native vehicle and vegetation atlases: ", "FAIL" if _failed else "PASS")
	quit(1 if _failed else 0)


func _check_cover() -> void:
	const FULL := 349568
	const HALF := 87424
	var source := PackedByteArray()
	source.resize(5593124)
	source.encode_u32(0, 0x4c545347)
	source.encode_u32(4, 1)
	source.encode_u32(8, 16)
	for index in 16:
		var pos := 36 + index * FULL
		source.encode_u16(pos + 4, 512)
		source.encode_u16(pos + 6, 512)
		source.encode_u32(pos + 8, 9)
		source.encode_u32(pos + 12, Image.FORMAT_ETC2_RGBA8)
		source[pos + 16 + 262144] = index + 1
		source[pos + FULL - 1] = 255 - index
	var original := source.duplicate()
	var result := Exporter.compact_cover(source)
	_check(source == original, "Cover export changed the imported bytes")
	_check(result.size() == 1398820, "Unexpected cover size")
	if result.size() == 1398820:
		_check(result.slice(0, 36) == source.slice(0, 36), "Cover header changed")
		for index in 16:
			var offset := 36 + index * HALF
			var end := 36 + (index + 1) * FULL
			_check(result.decode_u16(offset + 4) == 256 and result.decode_u16(offset + 6) == 256
				and result.decode_u32(offset + 8) == 8 and result.decode_u32(offset + 12) == Image.FORMAT_ETC2_RGBA8,
				"Wrong cover mip header %d" % index)
			_check(result.slice(offset + 16, offset + HALF) == source.slice(end - HALF + 16, end),
				"Cover mip payload differs in layer %d" % index)
	var last := 36 + FULL * 15
	for pos in [0, 4, 8, 12, 32, 36, last + 4, last + 6, last + 8, last + 12]:
		source[pos] ^= 1
		_check(Exporter.compact_cover(source).is_empty(), "Accepted bad cover header at %d" % pos)
		source[pos] ^= 1
	_check(Exporter.compact_cover(source.slice(0, -1)).is_empty(), "Accepted truncated cover")
	source.append(0)
	_check(Exporter.compact_cover(source).is_empty(), "Accepted trailing cover data")
	_check(not Exporter.supports_cover(PackedStringArray(["web", "etc2"])), "Web cannot use native cover")
	_check(not Exporter.supports_cover(PackedStringArray(["android", "etc2", "s3tc"])), "Mixed remap must fall back")
	_check(not Exporter.supports_cover(PackedStringArray(["ios", "astc"])), "Missing ETC2 must fall back")
	for platform in ["android", "ios"]:
		_check(Exporter.supports_cover(PackedStringArray([platform, "etc2", "astc"])), "Missing native cover")


func _check_cover_footprint() -> void:
	var camera := MapCamera.new()
	var renderer := HexRenderer.new()
	var tile := ResourceVisualProfile.new().ground_cover_tile_hex * renderer.hex_size
	var largest := tile
	# Match gc_snap, including narrow maps where rounding matters most.
	for width in range(1, 513):
		var wrap := HexUtils.wrap_period_x(width, renderer.hex_size)
		largest = maxf(largest, wrap / maxf(1.0, floorf(wrap / tile + 0.5)))
	for scale in [1.0, 1.5, 2.0, 3.0]:
		camera.set_view_scale_compensation(scale)
		var pixels := largest * camera._maximum_zoom() * float(scale) / 0.93
		_check(pixels <= 256.0, "Mobile ground cover needs the 512 mip at %.2f pixels" % pixels)
	camera.free()
	renderer.free()


func _check_crowns() -> void:
	# A 4x2 sprite grid occupies each 1024x512 layer. Each crown retains
	# 128x128 texels. Keep this check tied to the shipped visual profiles.
	var camera := MapCamera.new()
	var renderer := HexRenderer.new()
	var count := 0
	var peak := 0.0
	for file in DirAccess.get_files_at("res://data/visual"):
		if not file.ends_with(".tres"):
			continue
		var profile := load("res://data/visual/" + file) as ShrubVisualProfile
		if profile == null:
			continue
		count += 1
		var size := maxf(profile.max_size_factor, profile.min_size_factor)
		var scale := maxf(profile.mobile_size_scale_quality0,
			maxf(profile.mobile_size_scale_quality1, profile.mobile_size_scale_quality2))
		var growth := maxf(1.0, maxf(profile.vitality_size_min, profile.vitality_size_max))
		var single := size * 2.0 * ShrubLayer.IMPOSTOR_QUAD_HALF * 1.12 * 0.80
		var cluster := profile.crown_diameter_hex * 1.12 * 1.06 * 1.18
		# vf_bitmap uses ctx.px / (1.5 * radius), with ctx.px = 0.75 * length(fwidth(p)).
		var pixels := maxf(single, cluster) * scale * growth * renderer.hex_size * camera.zoom_max / sqrt(2.0)
		peak = maxf(peak, pixels)
		_check(pixels <= 128.0, "Revisit crown mip budget for " + file)
	_check(count > 0, "Missing vegetation profiles")
	print("Crown profiles=", count, " largest footprint=", peak)
	camera.free()
	renderer.free()
	for normal in [false, true]:
		var name := "crown_normal" if normal else "crown_atlas"
		var config := ConfigFile.new()
		var err := config.load("res://assets/textures/resource_art/" + name + ".png.import")
		_check(err == OK, "Missing import for " + name)
		var path := String(config.get_value("remap", "path" if normal else "path.etc2", ""))
		var data := FileAccess.get_file_as_bytes(path)
		var result := Exporter.compact_crown(data, normal)
		_check(result.size() > 52 and result.size() < data.size(), "Failed to compact " + name)
		if result.size() > 52:
			_check(result.decode_u16(40) == 512 and result.decode_u16(42) == 256
				and result.decode_u32(44) == 9, "Incorrect crown mip dimensions")
		_check(Exporter.compact_crown(data, not normal).is_empty(), "Accepted wrong crown encoding")
		_check(Exporter.compact_crown(data.slice(0, -1), normal).is_empty(), "Accepted truncated crown")
		var bad := data.duplicate()
		bad.append(0)
		_check(Exporter.compact_crown(bad, normal).is_empty(), "Accepted trailing crown data")
		for index in ([0, 8, 36, 40, 48, 52, 56, 60, 64, 68, 80] if normal else [0, 8, 36, 40, 48]):
			bad = data.duplicate()
			bad[index] ^= 1
			_check(Exporter.compact_crown(bad, normal).is_empty(), "Accepted invalid crown header %d" % index)
