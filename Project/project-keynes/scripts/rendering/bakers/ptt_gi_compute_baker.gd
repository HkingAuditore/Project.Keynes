class_name PttGiComputeBaker
extends RefCounted

## Optional RenderingDevice implementation of the static PTT-GI transfer bake.
## The default production path remains the native CPU pass because this path needs
## a GPU readback before GDScript can create the portable ImageTexture objects.

const SHADER_PATH := "res://shaders/compute/ptt_gi_bake.glsl"
const WORKGROUP_SIZE := 8


static func bake_from_height_buffer(height_buf: PackedFloat32Array, hm_size: Vector2i,
		world_size: Vector2, height_world_scale: float, sea_level: float, wrap_x: bool,
		gi_size: Vector2i, ray_count: int) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return _failure("compatibility_renderer", t0)
	if hm_size.x <= 0 or hm_size.y <= 0 or height_buf.size() < hm_size.x * hm_size.y:
		return _failure("invalid_height_buffer", t0)
	var gw := clampi(gi_size.x, 16, 255)
	var gh := clampi(gi_size.y, 16, 255)
	var rd := RenderingServer.create_local_rendering_device()
	if rd == null:
		return _failure("local_rendering_device_create_failed", t0)

	var shader_result := _load_shader(rd)
	if not bool(shader_result.get("ok", false)):
		rd.free()
		return _failure(String(shader_result.get("reason", "shader_compile_failed")), t0)
	var shader: RID = shader_result["shader"]
	var pipeline: RID = rd.compute_pipeline_create(shader)
	if not pipeline.is_valid():
		rd.free_rid(shader)
		rd.free()
		return _failure("pipeline_create_failed", t0)

	var height_format := RDTextureFormat.new()
	height_format.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
	height_format.width = hm_size.x
	height_format.height = hm_size.y
	height_format.depth = 1
	height_format.array_layers = 1
	height_format.mipmaps = 1
	height_format.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	height_format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	var height_texture: RID = rd.texture_create(
		height_format, RDTextureView.new(), [height_buf.to_byte_array()])
	var z_buffer: RID = rd.storage_buffer_create(gw * gh * 4)
	var coupling_buffer: RID = rd.storage_buffer_create(gw * gh * 4)
	var transfer_buffer: RID = rd.storage_buffer_create(gw * gh * 4 * 4)
	if not height_texture.is_valid() or not z_buffer.is_valid() \
			or not coupling_buffer.is_valid() or not transfer_buffer.is_valid():
		for rid in [transfer_buffer, coupling_buffer, z_buffer, height_texture, pipeline, shader]:
			if rid.is_valid(): rd.free_rid(rid)
		rd.free()
		return _failure("resource_create_failed", t0)

	var uniforms: Array[RDUniform] = []
	var height_uniform := RDUniform.new()
	height_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	height_uniform.binding = 0
	height_uniform.add_id(height_texture)
	uniforms.append(height_uniform)
	var z_uniform := RDUniform.new()
	z_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	z_uniform.binding = 1
	z_uniform.add_id(z_buffer)
	uniforms.append(z_uniform)
	var coupling_uniform := RDUniform.new()
	coupling_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	coupling_uniform.binding = 2
	coupling_uniform.add_id(coupling_buffer)
	uniforms.append(coupling_uniform)
	var transfer_uniform := RDUniform.new()
	transfer_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	transfer_uniform.binding = 3
	transfer_uniform.add_id(transfer_buffer)
	uniforms.append(transfer_uniform)
	var uniform_set: RID = rd.uniform_set_create(uniforms, shader, 0)
	if not uniform_set.is_valid():
		for rid in [transfer_buffer, coupling_buffer, z_buffer, height_texture, pipeline, shader]:
			if rid.is_valid(): rd.free_rid(rid)
		rd.free()
		return _failure("uniform_set_create_failed", t0)

	var push := PackedByteArray()
	push.resize(48)
	_encode_vec2i(push, 0, hm_size)
	_encode_vec2i(push, 8, Vector2i(gw, gh))
	push.encode_float(16, maxf(world_size.x, 0.001))
	push.encode_float(20, maxf(world_size.y, 0.001))
	push.encode_float(24, maxf(height_world_scale, 1e-4))
	push.encode_float(28, sea_level)
	push.encode_s32(32, 1 if wrap_x else 0)
	push.encode_s32(36, clampi(ray_count, 8, 64))

	var list := rd.compute_list_begin()
	push.encode_s32(40, 0)
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_set_push_constant(list, push, push.size())
	rd.compute_list_dispatch(list, _groups(gw), _groups(gh), 1)
	rd.compute_list_add_barrier(list)
	push.encode_s32(40, 1)
	rd.compute_list_set_push_constant(list, push, push.size())
	rd.compute_list_dispatch(list, _groups(gw), _groups(gh), 1)
	rd.compute_list_end()
	rd.submit()
	rd.sync()

	var coupling_raw := rd.buffer_get_data(coupling_buffer)
	var transfer_raw := rd.buffer_get_data(transfer_buffer)
	var expected_coupling := gw * gh * 4
	var expected_transfer := expected_coupling * 4
	if coupling_raw.size() != expected_coupling or transfer_raw.size() != expected_transfer:
		for rid in [uniform_set, transfer_buffer, coupling_buffer, z_buffer, height_texture, pipeline, shader]:
			if rid.is_valid(): rd.free_rid(rid)
		rd.free()
		return _failure("readback_size_mismatch", t0)

	var coupling_bytes := _unpack_words(coupling_raw, gw * gh)
	var layer_bytes: Array = []
	for layer in range(4):
		var layer_out := PackedByteArray()
		layer_out.resize(expected_coupling)
		for i in range(gw * gh):
			var word := transfer_raw.decode_u32((layer * gw * gh + i) * 4)
			layer_out[i * 4] = word & 0xff
			layer_out[i * 4 + 1] = (word >> 8) & 0xff
			layer_out[i * 4 + 2] = (word >> 16) & 0xff
			layer_out[i * 4 + 3] = (word >> 24) & 0xff
		layer_bytes.append(layer_out)

	for rid in [uniform_set, transfer_buffer, coupling_buffer, z_buffer, height_texture, pipeline, shader]:
		if rid.is_valid(): rd.free_rid(rid)
	rd.free()
	return {
		"ok": true,
		"fallback": false,
		"path": "gpu_compute_readback",
		"gi_width": gw,
		"gi_height": gh,
		"coupling_bytes": coupling_bytes,
		"transfer_layers_bytes": layer_bytes,
		"elapsed_ms": float(Time.get_ticks_usec() - t0) / 1000.0,
	}


static func _load_shader(rd: RenderingDevice) -> Dictionary:
	var spirv: RDShaderSPIRV
	if ResourceLoader.exists(SHADER_PATH, "RDShaderFile"):
		var shader_file := load(SHADER_PATH) as RDShaderFile
		if shader_file != null:
			spirv = shader_file.get_spirv()
	if spirv == null:
		var source_text := FileAccess.get_file_as_string(SHADER_PATH)
		if source_text.is_empty():
			return {"ok": false, "reason": "shader_source_missing"}
		source_text = source_text.trim_prefix("#[compute]\r\n").trim_prefix("#[compute]\n")
		var source := RDShaderSource.new()
		source.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, source_text)
		spirv = rd.shader_compile_spirv_from_source(source)
	if spirv == null:
		return {"ok": false, "reason": "shader_compile_failed"}
	var compile_error := spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
	if not compile_error.is_empty():
		return {"ok": false, "reason": "shader_compile:%s" % compile_error}
	var shader := rd.shader_create_from_spirv(spirv, "ptt_gi_bake")
	if not shader.is_valid():
		return {"ok": false, "reason": "shader_create_failed"}
	return {"ok": true, "shader": shader}


static func _unpack_words(raw: PackedByteArray, word_count: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(word_count * 4)
	for i in range(word_count):
		var word := raw.decode_u32(i * 4)
		out[i * 4] = word & 0xff
		out[i * 4 + 1] = (word >> 8) & 0xff
		out[i * 4 + 2] = (word >> 16) & 0xff
		out[i * 4 + 3] = (word >> 24) & 0xff
	return out


static func _encode_vec2i(bytes: PackedByteArray, offset: int, value: Vector2i) -> void:
	bytes.encode_s32(offset, value.x)
	bytes.encode_s32(offset + 4, value.y)


static func _groups(value: int) -> int:
	return maxi(1, (value + WORKGROUP_SIZE - 1) / WORKGROUP_SIZE)


static func _failure(reason: String, started_usec: int) -> Dictionary:
	return {
		"ok": false,
		"fallback": true,
		"path": "gpu_compute_failed",
		"reason": reason,
		"elapsed_ms": float(Time.get_ticks_usec() - started_usec) / 1000.0,
	}
