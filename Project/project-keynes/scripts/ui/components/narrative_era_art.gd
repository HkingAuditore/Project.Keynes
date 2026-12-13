extends RefCounted

const ERA_IDS = preload("res://scripts/ui/annual_report_view_model.gd").ERA_IDS
const DIR := "res://assets/ui/annual_chronicle/"


static func texture(index: int) -> Texture2D:
	var stem := DIR + String(ERA_IDS[index])
	var path := stem + ".cutout.webp"
	if FileAccess.file_exists(path):
		var image := Image.new()
		if image.load_webp_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
			image.generate_mipmaps()
			return ImageTexture.create_from_image(image)
		push_error("Invalid exported narrative illustration: " + path)
	return load(stem + "_cutout.tres") as Texture2D
