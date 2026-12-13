extends SceneTree

const Export = preload("res://addons/loading_prebake/plugin.gd").CatalogExport
const TECH := "res://data/technology/technology_network.json"
const FAMILY := "res://data/economy/family_official_buffs.json"
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	var source := " { \n\t\"中文  字段\" : [ \" a  b \\\" \\\\ \\t \\u0020 \" , -1.50e+02 , true, null ] }\r\n"
	var expected := "{\"中文  字段\":[\" a  b \\\" \\\\ \\t \\u0020 \",-1.50e+02,true,null]}"
	check(Export.compact_catalog(source) == expected, "preserve string bytes and number spelling")
	check(Export.compact_catalog("{\"a\":1 2}") == "{\"a\":1 2}", "invalid input must remain invalid")
	check(Export.compact_catalog("{\"a\":\"open") == "{\"a\":\"open", "truncated string")
	check(not Export.should_compact(TECH, PackedStringArray(["windows"])), "keep desktop source")
	check(not Export.should_compact("res://data/loading_catalog_v1/sources.json", PackedStringArray(["web"])), "keep fingerprints")
	for path: String in [TECH, FAMILY]:
		for platform: String in ["web", "android", "ios"]:
			check(Export.should_compact(path, PackedStringArray([platform])), platform + path)
		var raw := FileAccess.get_file_as_string(path)
		var packed := Export.compact_catalog(raw)
		check(packed.length() < raw.length(), path + " size")
		check(JSON.stringify(JSON.parse_string(raw), "", false, true) == JSON.stringify(JSON.parse_string(packed), "", false, true), path + " ordered data")
		check(Export.compact_catalog(packed) == packed, path + " idempotence")
		print(path, " ", raw.to_utf8_buffer().size(), " -> ", packed.to_utf8_buffer().size())
	print("catalog export failures=", failures)
	quit(1 if failures else 0)
