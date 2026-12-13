extends SceneTree

## Optional --art-pack=<absolute PCK> mounts only missing files so the test
## uses the actual exported images without replacing the running scripts.
const Art = preload("res://scripts/ui/components/narrative_era_art.gd")
const Dialog = preload("res://scripts/ui/components/narrative_event_dialog.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var pack := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--art-pack="):
			pack = arg.trim_prefix("--art-pack=")
	if not pack.is_empty() and not ProjectSettings.load_resource_pack(pack, false):
		push_error("Cannot mount " + pack)
		quit(1)
		return
	var dialog := Dialog.new()
	root.add_child(dialog)
	var ok: bool = Art.ERA_IDS.size() == 11
	var hashes := {}
	for i in Art.ERA_IDS.size():
		dialog._update_illustration({"era_index": i})
		var tex: Texture2D = dialog._art_rect.texture
		if tex == null:
			ok = false
			continue
		var stem := Art.DIR + String(Art.ERA_IDS[i])
		var original := load(stem + "_cutout.tres") as AtlasTexture
		if pack.is_empty():
			ok = ok and tex == original
		else:
			var image := tex.get_image()
			ok = ok and tex is ImageTexture and image.has_mipmaps() and tex.get_width() == 768
			var expected := roundi(768.0 * original.region.size.y / original.region.size.x)
			ok = ok and tex.get_height() == expected
			hashes[hash(image.get_data())] = true
		print("ERA ", i, " ", tex.get_size())
	if not pack.is_empty():
		ok = ok and hashes.size() == Art.ERA_IDS.size()
	dialog.free()
	print("NARRATIVE_ART_PASS=", ok)
	quit(0 if ok else 1)
