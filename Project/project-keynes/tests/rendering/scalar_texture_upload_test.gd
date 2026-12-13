extends SceneTree

# Requires a GPU backend for texture and array readback.
class EncoderProbe:
	var copies := 0

	func encode_bake_r8_tex_data(_knobs: Dictionary) -> Dictionary:
		copies += 1
		return {"fallback": true}


class NativeFlowProbe:
	var encoded: PackedByteArray

	func encode_bake_flow_tex_data(_knobs: Dictionary) -> Dictionary:
		return {"fallback": false, "path": "fixture", "data": encoded}


var failed := 0
var checks := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(label)


func _run() -> void:
	var probe := EncoderProbe.new()
	var src := PackedByteArray()
	var expected := PackedByteArray()
	var flow := PackedFloat32Array()
	var wide := DCFeatureFlags.is_compatibility_renderer()
	for i in 256:
		src.append(i)
		flow.append(float(i) / 255.0)
		expected.append(i)
		if wide:
			expected.append(i)
	var size := Vector2i(16, 16)
	var surface := DCAtlasEncoders.SurfaceInputs.new()
	var tex := DCAtlasEncoders.encode_r8_tex(src, size, null, probe, surface)
	_check(probe.copies == 0, "exact scalar data must not be copied by the native normalizer")
	_check(surface.detail.get_data() == expected, "surface input bytes")
	_check(tex.get_image().get_data() == expected, "all 256 scalar values on GPU")
	var original := src.duplicate()
	var changed := src.duplicate()
	changed.reverse()
	var reversed := expected.duplicate()
	reversed.reverse()
	_check(DCAtlasEncoders.encode_r8_tex(changed, size, tex, probe) == tex, "reuse matching texture")
	_check(tex.get_image().get_data() == reversed, "replacement bytes")
	_check(surface.detail.get_data() == expected, "previous surface unchanged")
	var tile := VisualTileSet.new()
	tile.layout = VisualTileLayout.new()
	tile.layout.layer_size = size
	tile.terrain_detail = tile._create_empty_array(DCAtlasEncoders.single_channel_format(), size)
	_check(tile.upload_layer_bundle(0, {"terrain_detail": src}), "upload tiled detail")
	_check(tile.terrain_detail.get_layer_data(0).get_data() == expected, "tile matches single texture")
	_check(not tile.upload_layer_bundle(0, {"terrain_detail": src.slice(1)}), "reject truncated tile")
	var empty := PackedByteArray()
	empty.resize(expected.size())
	var short := DCAtlasEncoders.encode_r8_tex(src.slice(1), size, null, probe)
	_check(short.get_image().get_data() == empty, "short buffer uses default byte")
	var extra := DCAtlasEncoders.encode_r8_tex(src + src, size, null, probe)
	_check(extra.get_image().get_data() == expected, "trim extra bytes")
	var calls := probe.copies
	var upwelling := DCAtlasEncoders.encode_upwelling_tex(src, size, null, probe)
	_check(probe.copies == calls and upwelling.get_image().get_data() == expected, "exact upwelling input")
	var neutral := DCAtlasEncoders.encode_upwelling_tex(src.slice(1), size, null, probe)
	empty.fill(128)
	_check(neutral.get_image().get_data() == empty, "missing upwelling uses midpoint")
	var wrong := ImageTexture.create_from_image(Image.create_empty(16, 16, false, Image.FORMAT_RGBA8))
	_check(DCAtlasEncoders.encode_r8_tex(src, size, wrong, probe) != wrong, "rebuild mismatched format")
	var river := DCAtlasEncoders.encode_flow_tex(flow, size, null, probe)
	_check(river.get_image().get_data() == expected, "flow fallback preserves bytes")
	var report: Dictionary = DCAtlasEncoders.last_flow_encode_info.upload
	_check(bool(report.widened) == wide, "flow width diagnostic")
	if wide:
		_check(report.min == 0 and report.max == 255 and report.mean == 127.5, "flow full-range statistics")
		_check(report.hi_frac == 77.0 / 256.0 and report.expanded_size == 512, "flow threshold and size")
	var native := NativeFlowProbe.new()
	native.encoded = src
	var encoded := DCAtlasEncoders.encode_flow_tex(flow, size, null, native)
	_check(encoded.get_image().get_data() == expected, "native flow bytes")
	_check(DCAtlasEncoders.last_flow_encode_info.upload == report, "same flow diagnostics for both paths")
	_check(src == original, "input remains unchanged")
	print("scalar uploads: %d checks, %d failures" % [checks, failed])
	quit(int(failed > 0))
