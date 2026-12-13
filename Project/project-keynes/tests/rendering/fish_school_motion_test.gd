extends SceneTree

const Materials = preload("res://scripts/rendering/resource_visual_materials.gd")
const Variants = preload("res://scripts/rendering/resource_shader_variants.gd")

func _initialize() -> void:
	var failures := 0
	for q in [0, 1, 2, 3]:
		for limited in [false, true]:
			for web in [false, true]:
				for high in [false, true]:
					var expected: bool = [q, limited, web, high] in [[2, false, false, false], [2, false, false, true], [2, false, true, true]]
					if Materials._fish_school_motion(q, limited, web, high) != expected:
						push_error("Unexpected fish gate: %s" % str([q, limited, web, high]))
						failures += 1
	var source := String(Variants.RESOURCE_SHADER.code)
	var vertex := source.get_slice("void vertex()", 1).get_slice("\n}", 0)
	var condition := vertex.get_slice("if (fish_school_motion", 1).get_slice("{", 0)
	for guard in ["live > 0.5", "lens < 0.001", "kind == 3.0",
			"int(meta.g + 0.5) == 3", "art_fauna_bound", "v_art.y > 0.5"]:
		if not condition.contains(guard):
			push_error("Missing fish guard: " + guard)
			failures += 1
	if source.count("fish_school_motion") != 2 or not vertex.contains("if (fish_school_motion"):
		push_error("Fish motion must stay vertex-only")
		failures += 1
	if DisplayServer.get_name() != "headless":
		var web_prefix := Variants.WEB_MIN_QUALITY_DEFINE + Variants.WEB_MIN_DEFINE
		for prefix in ["", web_prefix + Variants.WEB_PASS_SURFACE_DEFINE,
				web_prefix + Variants.WEB_PASS_GEOLOGY_DEFINE]:
			var shader := Shader.new()
			shader.code = prefix + source
			if not shader.get_shader_uniform_list().any(func(u): return u.name == "fish_school_motion"):
				push_error("Missing fish uniform in variant: " + prefix)
				failures += 1
	print("[fish-school] failures=", failures)
	quit(int(failures > 0))
