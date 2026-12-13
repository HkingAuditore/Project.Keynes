extends SceneTree

# The low pass clamps input to sea level itself. For unfiltered rays, clamping
# before tracing must yield the same horizon and the same two occluder IDs.
func _init() -> void:
	var ext := DCWorldExt.new()
	var count := 0
	var failures := 0
	for wrap in [false, true]:
		for bias in [0.0, 0.04]:
			for size in [Vector2i(1, 1), Vector2i(31, 17), Vector2i(128, 71)]:
				var heights := PackedFloat32Array()
				var clamped := PackedFloat32Array()
				var indices := PackedByteArray()
				for i in range(size.x * size.y):
					var h := float((i * 97 + 7) % 257) / 256.0
					heights.append(h)
					clamped.append(maxf(h, 0.625))
					indices.append_array(PackedByteArray([0, i & 255, i >> 8, 0]))
				var knobs := {"width": size.x, "height": size.y, "height_buffer": heights,
					"wrap_x": wrap, "wrap_period_x": size.x - 0.375, "steps": 128,
					"bias": bias, "sea_level": 0.625, "lowpass_radius": 0,
					"map_index_data": indices, "emit_occluder_cells": true}
				var raw: Dictionary = ext.encode_bake_horizon_tex_data(knobs)
				knobs.height_buffer = clamped
				var surface: Dictionary = ext.encode_bake_horizon_tex_data(knobs)
				count += 1
				if raw.fallback or surface.fallback or not raw.occluder_ready \
						or raw.data != surface.data or raw.occluder_data != surface.occluder_data:
					failures += 1
					push_error("horizon mismatch %s wrap=%s bias=%s" % [size, wrap, bias])
				if size == Vector2i.ONE and (raw.data != PackedByteArray([0, 0, 0, 0]) \
						or raw.occluder_data != PackedByteArray([255, 255, 255, 255])):
					failures += 1
					push_error("submerged singleton must see open sky")
	print("[horizon-sea] cases=%d failures=%d" % [count, failures])
	quit(int(failures > 0))
