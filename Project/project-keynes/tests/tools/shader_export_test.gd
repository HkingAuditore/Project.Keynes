extends SceneTree

const Export = preload("res://addons/loading_prebake/plugin.gd").CatalogExport
const PATH := "res://shaders/world_map.gdshader"
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	var source := "// 中文\r\n\t// test\n#include \"res://shaders/foo.gdshaderinc\"\nfloat a; // tail\n// end"
	var expected := "\r\n\n#include \"res://shaders/foo.gdshaderinc\"\nfloat a; // tail\n"
	check(Export.compact_shader(source) == expected, "Preserve lines, URLs and inline comments")
	check(Export.compact_shader(expected) == expected, "Idempotent")
	for special in ["/*\n// */\n", "#define F \\\n// tail\n", "// Copyright\n", "// SPDX-License-Identifier: MIT\n", "// license\n", "// 版权\n"]:
		check(Export.compact_shader(special) == special, "Keep special cases " + special)
	for platform in ["web", "android", "ios"]:
		var features := PackedStringArray([platform])
		check(Export.should_compact_shader(PATH, features), platform)
		check(Export.should_compact_shader("res://shaders/include/test.gdshaderinc", features), platform + " include")
		for path in ["res://addons/third_party/test.gdshader", "res://shaders/test.glsl", "res://data/file.json"]:
			check(not Export.should_compact_shader(path, features), "Outside scope " + path)
	check(not Export.should_compact_shader(PATH, PackedStringArray(["windows"])), "Desktop untouched")
	print("shader export failures=", failures)
	quit(1 if failures else 0)
