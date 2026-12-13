extends SceneTree

const Surface = preload("res://scripts/rendering/bakers/surface_baker.gd")
const Horizon = preload("res://scripts/rendering/bakers/surface_horizon_layers.gd")
# Run with a graphics driver. The comparison path deliberately reads GPU textures.
class HorizonFixture:
	var rgba: PackedByteArray
	var ids: PackedByteArray

	func encode_bake_horizon_tex_data(_request: Dictionary) -> Dictionary:
		return {"fallback": false, "data": rgba, "occluder_ready": true, "occluder_data": ids}


var failures := 0
var checks := 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var baker := MapBaker.new()
	var world := WorldData.new()
	var raw := PackedByteArray()
	for i in 256:
		raw.append(i)
	var source := DCAtlasEncoders.SurfaceInputs.new()
	world.terrain_detail_tex = DCAtlasEncoders.encode_r8_tex(raw, Vector2i(16, 16), null, null, source)
	var fixture := HorizonFixture.new()
	fixture.rgba = raw.duplicate()
	fixture.rgba.reverse()
	fixture.ids = raw
	var baked := DCAtlasEncoders.encode_horizon_bundle(PackedFloat32Array(), Vector2i(8, 8),
		Vector2(80, 80), 10, null, fixture, 8, 1, 1.309, 0, 80, 80, 0.5, 1, 0, 100, raw, source)
	world.terrain_horizon_tex = baked.horizon_tex
	world.gi_occluder_tex = baked.occluder_tex
	_check(source.horizon.get_data() == fixture.rgba, "retained horizon bytes")
	_check(source.occluder.get_data() == raw, "retained occluder bytes")
	_check(source.detail.get_data() == world.terrain_detail_tex.get_image().get_data(), "detail upload format")
	var before := {}
	var after := {}
	var dims := Horizon.attach_source(world, before, 1.309)
	_check(Horizon.attach_source(world, after, 1.309, source.horizon) == dims and before == after and dims == Vector2i(8, 8), "horizon bytes")
	for size in [Vector2i(8, 8), Vector2i(16, 16), Vector2i(17, 9)]:
		var detail := Surface._make_surface_detail_layer(baker, world, size)
		var ids := Surface._make_surface_occluder_layer(baker, world, size)
		_check(detail.get_data() == Surface._make_surface_detail_layer(baker, null, size, source.detail).get_data(), "detail bytes")
		_check(ids.get_data() == Surface._make_surface_occluder_layer(baker, null, size, source.occluder).get_data(), "occluder bytes")
		_check(source.occluder.get_data() == raw and source.detail.get_size() == Vector2i(16, 16), "source immutable")
	var empty := WorldData.new()
	var missing := DCAtlasEncoders.SurfaceInputs.new()
	fixture.ids = PackedByteArray()
	var partial := DCAtlasEncoders.encode_horizon_bundle(PackedFloat32Array(), Vector2i(8, 8),
		Vector2(80, 80), 10, world.terrain_horizon_tex, fixture, 8, 1, 1.309, 0, 80, 80, 0.5, 1, 0, 100, raw, missing)
	_check(partial.horizon_tex == world.terrain_horizon_tex, "reuse matching texture")
	_check(missing.occluder == null and partial.occluder_tex == null, "reject truncated occluder")
	_check(Horizon.attach_source(empty, {}, 1.309) == Vector2i.ZERO, "missing horizon")
	_check(Surface._make_surface_detail_layer(baker, empty, Vector2i(1, 1)).get_data() == PackedByteArray([128, 128, 128, 128]), "neutral detail")
	_check(Surface._make_surface_occluder_layer(baker, empty, Vector2i(1, 1)).get_data() == PackedByteArray([255, 255, 255, 255]), "neutral occluder")
	print("surface inputs: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
