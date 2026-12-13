extends SceneTree

const Coverage = preload("res://scripts/rendering/terrain_coverage_mesh.gd")
const FogMesh = preload("res://scripts/rendering/terrain_fog_mesh.gd")
const MapAssets = preload("res://scripts/rendering/renderer_map_assets.gd")
var command := FogMesh.DrawCommand.new(true)
var node := MeshInstance2D.new()
var viewport := SubViewport.new()
var checks := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	viewport.size = Vector2i(384, 144)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	viewport.add_child(node)
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
render_mode unshaded;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() { COLOR = vec4(fract(floor(wp) / vec2(101.0, 67.0)), step(0.0, sin(wp.x * 0.03 + wp.y * 0.1)), 0.7); }"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	node.material = mat
	node.position = Vector2(122.5, 5.5)
	viewport.canvas_transform = Transform2D(0.0, Vector2(1.125, 1.125), 0.0, Vector2(1.25, 3.25))
	var full := MapAssets._build_world_quad_mesh(Rect2(0, 0, 110, 106), 110.0)
	var merged := Coverage._emit_mesh(PackedByteArray([1,0,1,1,1,0,0,1,1]), 3, 3, 0, 0, 110, 106,
		40, PackedFloat32Array([-110.0, 0.0, 110.0]))
	var regions: Array[Rect2] = [Rect2(-70, 0, 88, 80), Rect2(52, 14, 100, 82)]
	var cut := FogMesh.clip(merged.vertices, regions)
	var blank := FogMesh.clip(merged.vertices, [])
	# On desktop emulate the Web export marker using the exact source geometry.
	for mesh: ArrayMesh in [full, merged.mesh, cut]:
		if not OS.has_feature("web"):
			mesh.set_meta(&"web_terrain_quads", mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	for mesh: ArrayMesh in [full, merged.mesh, cut, blank, merged.mesh]:
		command.detach()
		node.mesh = mesh
		await _draw()
		var reference := viewport.get_texture().get_image()
		_expect(reference.is_invisible() == (mesh == blank), "reference coverage")
		node.mesh = merged.mesh if mesh == cut or mesh == blank else mesh
		var override_mesh: Mesh = mesh if mesh != node.mesh else null
		var update := command.submit.bind(node, override_mesh)
		RenderingServer.frame_pre_draw.connect(update)
		for step in 2:
			if step == 1:
				node.queue_redraw()
			await _draw()
			_expect(command._rect_source == (mesh if mesh != blank else null), "rectangle override active")
			var actual := viewport.get_texture().get_image()
			var identical := reference.get_data() == actual.get_data()
			_expect(identical, "world coordinates and coverage agree")
		RenderingServer.frame_pre_draw.disconnect(update)
	command.detach()
	viewport.queue_free()
	print("terrain rectangles: %d checks, %d failures" % [checks, failed])
	quit(int(failed > 0))

func _draw() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(message)
