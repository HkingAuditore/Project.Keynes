extends SceneTree

## Run alone so earlier gameplay tests cannot populate the resource cache.


func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	var failed := false
	if not root.has_node("GameSave") or not root.has_node("GameFlow"):
		push_error("Missing startup services")
		failed = true
	var menu := load("res://scenes/main_menu.tscn") as PackedScene
	if menu == null:
		push_error("Main menu failed to load")
		failed = true
	for path in ["res://scripts/game/world_runtime_host.gd", "res://scripts/geography/map_generator.gd"]:
		if ResourceLoader.has_cached(path):
			push_error("World dependency loaded before a session: " + path)
			failed = true
	if not failed:
		print("[PASS] no world host or generator on startup")
	quit(1 if failed else 0)
