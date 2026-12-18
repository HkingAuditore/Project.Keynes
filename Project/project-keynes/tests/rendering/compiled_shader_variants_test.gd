extends SceneTree

# Run with --rendering-method gl_compatibility. The dummy renderer has no uniform reflection.
const Overlays := preload("res://scripts/rendering/military_overlay_variants.gd")
const UI := preload("res://scripts/ui/ui_shader_variants.gd")
const Instances := preload("res://scripts/rendering/instance_shader_variants.gd")
var failures := 0
var checked := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(shader: Shader, required: Array, forbidden: Array) -> void:
	checked += 1
	var names := []
	for entry in shader.get_shader_uniform_list():
		names.append(String(entry.name))
	for key in required:
		if key not in names:
			push_error("Variant %d missing %s" % [checked, key])
			failures += 1
	for key in forbidden:
		if key in names:
			push_error("Variant %d leaked %s" % [checked, key])
			failures += 1
	var rect := ColorRect.new()
	rect.size = Vector2(32, 32)
	rect.position.x = checked * 34
	var material := ShaderMaterial.new()
	material.shader = shader
	rect.material = material
	root.add_child(rect)


func _run() -> void:
	_check(UI.REVEAL, ["x_min"], ["bleed", "page_top"])
	_check(UI.get_shader(UI.Effect.INK), ["bleed"], ["x_min", "page_top"])
	_check(UI.get_shader(UI.Effect.PAGE), ["page_top"], ["bleed", "x_min"])
	_check(UI.PAPER, ["grain"], ["press", "feather", "paper_mask_tex"])
	_check(UI.get_shader(UI.Effect.WASH), ["feather"], ["press", "grain", "paper_mask_tex"])
	_check(UI.get_shader(UI.Effect.SEAL), ["press"], ["feather", "grain", "paper_mask_tex"])
	_check(UI.get_shader(UI.Effect.VEIL), ["paper_mask_tex"], ["press", "grain", "feather"])
	_check(preload("res://shaders/ui/era_progress_fill.gdshader"), ["progress"], ["dissolve", "blur_step"])
	_check(preload("res://shaders/ui/era_emblem_dissolve.gdshader"), ["dissolve"], ["progress", "blur_step"])
	_check(preload("res://shaders/ui/era_badge_shadow.gdshader"), ["blur_step"], ["progress", "dissolve"])
	_check(Overlays.get_shader(Overlays.Layer.AREA), ["dash_length", "area_world_width"],
		["frontier_grain", "battle_decal", "occupation_lut"])
	_check(Overlays.get_shader(Overlays.Layer.FRONT), ["front_world_width", "frontier_grain"],
		["dash_length", "battle_decal", "occupation_lut"])
	_check(Overlays.get_shader(Overlays.Layer.BATTLE), ["battle_decal", "ring_width_ratio"],
		["dash_length", "frontier_grain", "occupation_lut"])
	_check(Overlays.get_shader(Overlays.Layer.OCCUPATION), ["occupation_lut", "map_index_atlas"],
		["dash_length", "front_world_width", "battle_decal"])
	for tiled in [false, true]:
		for kind in [Instances.Kind.TRADE, Instances.Kind.CONVOY, Instances.Kind.ARMY]:
			var body := Instances.get_shader(kind, tiled, false)
			var shadow := Instances.get_shader(kind, tiled, true)
			var sprite := "formation_atlas" if kind == Instances.Kind.ARMY else "vehicle_sprites"
			var route := ["path_texture", "route_info"] if kind == Instances.Kind.TRADE else []
			var exclude := [] if kind == Instances.Kind.TRADE else ["path_texture", "route_info"]
			if kind == Instances.Kind.CONVOY:
				_check(body, [sprite, "risk_tint"], exclude + ["shadow_shapes", "shadow_strength"])
			else:
				_check(body, [sprite] + route, exclude + ["risk_tint", "shadow_strength"])
			_check(shadow, ["shadow_strength"] + route, exclude + [sprite, "risk_tint"])
			if shadow != Instances.get_shader(kind, tiled, true):
				push_error("Shadow variant cache miss")
				failures += 1
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	print("Compiled shader variants: %d checked, %d failures" % [checked, failures])
	quit(1 if failures else 0)
