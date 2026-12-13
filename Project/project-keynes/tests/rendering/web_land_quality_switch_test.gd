extends SceneTree

const State := preload("res://scripts/rendering/renderer_shader_state.gd")
const Programs := preload("res://scripts/rendering/web_warmed_shaders.gd")
const SOURCE := "shader_type canvas_item;\nuniform float level;\nvoid fragment() { COLOR = vec4(level); }\n"
var failures := 0


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)


func _initialize() -> void:
	var state := State.new()
	var source := Shader.new()
	source.code = SOURCE
	var low := "#define PK_WEB_LAND_LOW_MID\n" + SOURCE
	var high := SOURCE
	var menu := Programs.variant(low)
	Programs.remember("world_map", menu)
	check(state.has_method("web_land_variant"), "No per-renderer land program reuse")
	if failures:
		quit(1)
		return
	var left: Shader = state.call("web_land_variant", low, source, false)
	var right: Shader = state.call("web_land_variant", high, source, true)
	check(left == menu and right != left, "Tier collision or missed menu cache")
	check(state.call("web_land_variant", low, source, false) == left, "Low program lost")
	check(state.call("web_land_variant", high, source, true) == right, "High program lost")
	var weak: WeakRef = weakref(right)
	right = null
	var other := "#define MAP_VISUAL_TILED\n" + high
	var tiled: Shader = state.call("web_land_variant", other, source, true)
	check(tiled.code == other and weak.get_ref() == null, "High slot retained stale code")
	check(source.code == SOURCE and menu.code == low, "Mutated source")
	var second := State.new()
	check(second.call("web_land_variant", other, source, true) != tiled, "Shared a private variant")
	weak = weakref(tiled)
	tiled = null
	state = null
	check(weak.get_ref() == null, "Land program outlived the renderer")
	Programs.clear()
	print("land cache failures=", failures)
	quit(1 if failures else 0)
