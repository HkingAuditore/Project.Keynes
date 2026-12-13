@tool
extends EditorPlugin

class EraArtExport extends EditorExportPlugin:
	const Art = preload("res://scripts/ui/components/narrative_era_art.gd")
	const MAX_WIDTH := 768
	var _replaced := {}

	func _get_name() -> String:
		return "NarrativeEraArt"

	func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
		_replaced.clear()
		if not (features.has("web") or features.has("android") or features.has("ios")):
			return
		for era in Art.ERA_IDS:
			var stem := Art.DIR + String(era)
			var bytes := _encode(stem)
			if bytes.is_empty():
				push_warning("Keeping original narrative illustration: " + stem)
				continue
			add_file(stem + ".cutout.webp", bytes, false)
			_replaced[stem + ".png"] = true
			_replaced[stem + "_cutout.tres"] = true

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		if _replaced.has(path):
			skip()

	func _encode(stem: String) -> PackedByteArray:
		var crop := load(stem + "_cutout.tres") as AtlasTexture
		var source := Image.new()
		if crop == null or crop.atlas == null or source.load_png_from_buffer(
				FileAccess.get_file_as_bytes(stem + ".png")) != OK:
			return PackedByteArray()
		# Crop from the original pixels, before GPU compression.
		var scale := Vector2(source.get_size()) / crop.atlas.get_size()
		var rect := Rect2i((crop.region.position * scale).round(), (crop.region.size * scale).round())
		rect = rect.intersection(Rect2i(Vector2i.ZERO, source.get_size()))
		if not rect.has_area():
			return PackedByteArray()
		var image := source.get_region(rect)
		if image.get_width() > MAX_WIDTH:
			var height := roundi(float(MAX_WIDTH) * image.get_height() / image.get_width())
			image.resize(MAX_WIDTH, height, Image.INTERPOLATE_LANCZOS)
		return image.save_webp_to_buffer(true, 0.90)

var _vehicles := preload("native_vehicle_export.gd").new()
var _exporter := EraArtExport.new()

func _enter_tree() -> void:
	add_export_plugin(_exporter)
	add_export_plugin(_vehicles)

func _exit_tree() -> void:
	remove_export_plugin(_vehicles)
	remove_export_plugin(_exporter)
