@tool
class_name MaterialSyncHub
extends RefCounted

## Central runtime + editor synchronization hub for ShaderMaterial assets.
##
## Pattern (Unity .mat / UE Material Instance -> Dynamic Material Instance):
## - Authoring `.tres` ShaderMaterials in `res://materials/` hold artist-tunable params.
## - Rendering layers duplicate/create runtime ShaderMaterials (to support #define
##   shader variants and dynamic LUT/texture bindings) and register them here.
## - Material Studio edits update the `.tres` asset AND immediately push changes to all
##   bound live runtime ShaderMaterials (both in-editor and in a running game).

static var _runtime_bindings: Dictionary = {} # StringName -> Array[WeakRef]
static var _source_cache: Dictionary = {} # StringName -> ShaderMaterial
static var _live_callbacks: Dictionary = {} # StringName -> Array[Callable]
static var _debugger_capture_registered: bool = false
static var _debugger_receiver: _DebuggerReceiver


class _DebuggerReceiver extends RefCounted:
	func _on_message(message: String, data: Array) -> bool:
		if message == "set_param" and data.size() == 3 and data[0] is String and data[1] is String:
			var mat_id := StringName(String(data[0]))
			var param_name := StringName(String(data[1]))
			return MaterialSyncHub.push_param(mat_id, param_name, data[2])
		return false


static func ensure_debugger_capture() -> void:
	# Standalone runs have no editor receiver. Registering there leaves an
	# orphan capture when the engine shuts down its inactive debugger.
	if _debugger_capture_registered or Engine.is_editor_hint() or not EngineDebugger.is_active():
		return
	if EngineDebugger.has_method("register_message_capture"):
		_debugger_capture_registered = true
		_debugger_receiver = _DebuggerReceiver.new()
		EngineDebugger.register_message_capture("keynes_material", Callable(_debugger_receiver, &"_on_message"))
		print("[material-sync] debugger capture registered")


static func load_source_material(material_id: StringName, fallback_path: String = "") -> ShaderMaterial:
	if _source_cache.has(material_id):
		var cached := _source_cache[material_id] as ShaderMaterial
		if cached != null:
			return cached
	var path := fallback_path
	if path.is_empty():
		var entry := MaterialCatalog.find_entry(material_id)
		path = String(entry.get("material_path", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var mat := ResourceLoader.load(path, "ShaderMaterial") as ShaderMaterial
	if mat != null:
		_source_cache[material_id] = mat
	return mat


static func register_runtime_material(
		material_id: StringName,
		runtime_mat: ShaderMaterial,
		source_mat: ShaderMaterial = null) -> void:
	ensure_debugger_capture()
	if runtime_mat == null:
		return
	var list: Array = _runtime_bindings.get(material_id, [])
	var cleaned: Array = []
	var already_registered := false
	for ref in list:
		if ref is WeakRef:
			var obj = ref.get_ref()
			if obj != null and is_instance_valid(obj):
				cleaned.append(ref)
				if obj == runtime_mat:
					already_registered = true
	if not already_registered:
		cleaned.append(weakref(runtime_mat))
	_runtime_bindings[material_id] = cleaned

	var src := source_mat if source_mat != null else load_source_material(material_id)
	if src != null:
		_source_cache[material_id] = src
		apply_source_to_runtime(src, runtime_mat, material_id)


static func register_sync_callback(material_id: StringName, cb: Callable) -> void:
	if not cb.is_valid():
		return
	var list: Array = _live_callbacks.get(material_id, [])
	for i in range(list.size() - 1, -1, -1):
		if not list[i].is_valid(): list.remove_at(i)
	if not list.has(cb):
		list.append(cb)
	_live_callbacks[material_id] = list


static func create_runtime_material(
		material_id: StringName,
		shader_override: Shader = null,
		fallback_shader_path: String = "") -> ShaderMaterial:
	var src := load_source_material(material_id)
	var mat := ShaderMaterial.new()
	if shader_override != null:
		mat.shader = shader_override
	elif src != null and src.shader != null:
		mat.shader = src.shader
	elif not fallback_shader_path.is_empty() and ResourceLoader.exists(fallback_shader_path):
		mat.shader = ResourceLoader.load(fallback_shader_path, "Shader") as Shader
	register_runtime_material(material_id, mat, src)
	return mat


static func save_authoring_material(material_id: StringName, source: ShaderMaterial, path: String) -> Error:
	if not MaterialCatalog.is_surface_material(material_id):
		return ResourceSaver.save(source, path)
	if source == null or source.shader == null:
		return ERR_INVALID_PARAMETER
	# Save a clean material so generated non-authoring properties can only be null.
	var clean := ShaderMaterial.new()
	clean.shader = source.shader
	clean.resource_name = source.resource_name
	clean.resource_local_to_scene = source.resource_local_to_scene
	clean.render_priority = source.render_priority
	clean.next_pass = source.next_pass
	for info in source.shader.get_shader_uniform_list():
		var parameter := StringName(info.name)
		if MaterialCatalog.is_authoring_uniform(material_id, parameter, int(info.type)):
			clean.set_shader_parameter(parameter, source.get_shader_parameter(parameter))
	var temporary := "%s/.%s.%s.tres" % [path.get_base_dir(), path.get_file(), Time.get_ticks_usec()]
	var error := ResourceSaver.save(clean, temporary)
	if error == OK:
		error = _write_surface_properties(material_id, temporary, path)
	if error != OK:
		DirAccess.remove_absolute(temporary)
	return error


static func _write_surface_properties(material_id: StringName, temporary: String, path: String) -> Error:
	var contents := FileAccess.get_file_as_string(temporary)
	if contents.is_empty():
		return ERR_FILE_CANT_READ
	var lines := contents.split("\n")
	var uid := ResourceLoader.get_resource_uid(path) if FileAccess.file_exists(path) else ResourceUID.INVALID_ID
	if uid != ResourceUID.INVALID_ID and not lines[0].contains(" uid="):
		lines[0] = lines[0].trim_suffix("]") + ' uid="%s"]' % ResourceUID.id_to_text(uid)
	var filtered := PackedStringArray()
	for line in lines:
		if line.begins_with("shader_parameter/") and line.ends_with(" = null"):
			var parameter := StringName(line.get_slice(" =", 0).trim_prefix("shader_parameter/"))
			if not MaterialCatalog.is_authoring_uniform(material_id, parameter, TYPE_NIL):
				continue
		filtered.append(line)
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_string("\n".join(filtered))
	file.close()
	return DirAccess.rename_absolute(temporary, path) if written else ERR_FILE_CANT_WRITE


static func apply_source_to_runtime(source_mat: ShaderMaterial, runtime_mat: ShaderMaterial, material_id: StringName = &"") -> void:
	if source_mat == null or runtime_mat == null or source_mat == runtime_mat:
		return
	var source_shader := source_mat.shader
	var runtime_shader := runtime_mat.shader if runtime_mat.shader != null else source_shader
	if source_shader == null or runtime_shader == null:
		return
	var runtime_uniforms: Dictionary = {}
	for info in runtime_shader.get_shader_uniform_list():
		runtime_uniforms[StringName(info.name)] = int(info.type)
	for info in source_shader.get_shader_uniform_list():
		var parameter := StringName(info.name)
		var type := int(info.type)
		if not MaterialCatalog.copies_authoring_uniform(material_id, parameter, type):
			continue
		if runtime_uniforms.get(parameter, TYPE_NIL) != type:
			continue
		var value = source_mat.get_shader_parameter(parameter)
		if value == null and MaterialCatalog.is_surface_material(material_id):
			value = RenderingServer.shader_get_parameter_default(source_shader.get_rid(), parameter)
		if value != null or MaterialCatalog.is_cloud_shadow_material(material_id):
			runtime_mat.set_shader_parameter(parameter, value)


static func push_param(material_id: StringName, param_name: StringName, value: Variant) -> bool:
	var src := load_source_material(material_id)
	var surface := MaterialCatalog.is_surface_material(material_id)
	var surface_type: int = TYPE_NIL
	var applied: Variant = value
	if surface:
		surface_type = _surface_uniform_type(material_id, src, param_name)
		if surface_type == TYPE_NIL or not _matches_surface_type(surface_type, value):
			return false
		if value == null:
			applied = RenderingServer.shader_get_parameter_default(src.shader.get_rid(), param_name)
	if String(param_name).begins_with("cloud_shadow_") or MaterialCatalog.is_cloud_shadow_material(material_id):
		if not _accepts_cloud_shadow_edit(material_id, src, param_name, value):
			return false
	if src != null:
		src.set_shader_parameter(param_name, value)
	var list: Array = _runtime_bindings.get(material_id, [])
	var cleaned: Array = []
	for ref in list:
		if ref is WeakRef:
			var obj = ref.get_ref()
			if obj is ShaderMaterial and is_instance_valid(obj):
				cleaned.append(ref)
				var runtime := obj as ShaderMaterial
				if surface:
					if not MaterialCatalog.copies_authoring_uniform(material_id, param_name, surface_type):
						continue
					for info in runtime.shader.get_shader_uniform_list() if runtime.shader != null else []:
						if StringName(info.name) == param_name and int(info.type) == surface_type:
							runtime.set_shader_parameter(param_name, applied)
							break
				else:
					runtime.set_shader_parameter(param_name, value)
	_runtime_bindings[material_id] = cleaned
	_notify_callbacks(material_id, param_name, value)
	return true


static func _surface_uniform_type(material_id: StringName, source: ShaderMaterial, parameter: StringName) -> int:
	if source == null or source.shader == null:
		return TYPE_NIL
	for info in source.shader.get_shader_uniform_list():
		var type := int(info.type)
		if StringName(info.name) == parameter and MaterialCatalog.is_authoring_uniform(material_id, parameter, type):
			return type
	return TYPE_NIL


static func _matches_surface_type(type: int, value: Variant) -> bool:
	if value == null:
		return true
	match typeof(value):
		TYPE_FLOAT:
			return type == TYPE_FLOAT and is_finite(value)
		TYPE_INT:
			return type == TYPE_INT or type == TYPE_FLOAT
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4:
			return typeof(value) == type and value.is_finite()
		TYPE_COLOR:
			return type == TYPE_COLOR and Vector4(value.r, value.g, value.b, value.a).is_finite()
	return typeof(value) == type


static func _accepts_cloud_shadow_edit(
		material_id: StringName, source: ShaderMaterial, parameter: StringName, value: Variant) -> bool:
	if not MaterialCatalog.is_cloud_shadow_material(material_id) or source == null or source.shader == null:
		return false
	if value != null and (not (value is float or value is int) or not is_finite(float(value))):
		return false
	for info in source.shader.get_shader_uniform_list():
		if StringName(info.name) != parameter:
			continue
		if not MaterialCatalog.is_authoring_uniform(material_id, parameter, int(info.type)):
			return false
		if value == null:
			return true
		var limits := String(info.hint_string).split(",")
		var number := float(value)
		if parameter == &"cloud_shadow_strength" and limits.size() < 2:
			return number >= 0.0
		if limits.size() < 2:
			return false
		return number >= float(limits[0]) and number <= float(limits[1]) \
			and (parameter != &"cloud_shadow_tile_repeat" or number == roundf(number))
	return false

static func sync_material_to_runtime(material_id: StringName, source_mat: ShaderMaterial = null) -> void:
	var src := source_mat if source_mat != null else load_source_material(material_id)
	if src == null:
		return
	_source_cache[material_id] = src
	var list: Array = _runtime_bindings.get(material_id, [])
	var cleaned: Array = []
	for ref in list:
		if ref is WeakRef:
			var obj = ref.get_ref()
			if obj is ShaderMaterial and is_instance_valid(obj):
				cleaned.append(ref)
				apply_source_to_runtime(src, obj as ShaderMaterial, material_id)
	_runtime_bindings[material_id] = cleaned
	_notify_callbacks(material_id, &"", null)


static func get_param(material_id: StringName, param_name: StringName, fallback: Variant = null) -> Variant:
	var src := load_source_material(material_id)
	if src == null:
		return fallback
	var val = src.get_shader_parameter(param_name)
	if val == null and MaterialCatalog.is_surface_material(material_id) and src.shader != null:
		val = RenderingServer.shader_get_parameter_default(src.shader.get_rid(), param_name)
	return fallback if val == null else val


static func _notify_callbacks(material_id: StringName, param_name: StringName, value: Variant) -> void:
	var callbacks: Array = _live_callbacks.get(material_id, [])
	var valid: Array = []
	for cb in callbacks:
		if cb is Callable and (cb as Callable).is_valid():
			valid.append(cb)
			(cb as Callable).call(param_name, value)
	_live_callbacks[material_id] = valid
