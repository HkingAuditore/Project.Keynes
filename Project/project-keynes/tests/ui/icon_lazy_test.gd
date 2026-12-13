extends SceneTree

func _init() -> void:
	var paths := ["res://assets/icons/paper/good_grain.tres", "res://assets/military/codex/military_army_attack.tres"]
	var keys := IconCatalog.registered_keys()
	var cold := true
	for path in paths:
		cold = cold and not ResourceLoader.has_cached(path)
	var crest := IconCatalog.texture_for_key(&"family.workspace.crest")
	for path in paths:
		cold = cold and not ResourceLoader.has_cached(path)
	var rows := []
	var valid := crest != null
	for key in keys:
		var texture := IconCatalog.texture_for_key(key)
		if texture == null or texture != IconCatalog.texture_for_key(key):
			valid = false
			continue
		rows.append([key, texture.resource_path, texture.get_size(), IconCatalog.implementation_signature(key)])
	var report := JSON.stringify(rows)
	print("COLD ", cold, " VALID ", valid, " COUNT ", rows.size(), " SHA ", report.sha256_text())
	quit(0 if cold and valid and rows.size() == keys.size() else 1)
