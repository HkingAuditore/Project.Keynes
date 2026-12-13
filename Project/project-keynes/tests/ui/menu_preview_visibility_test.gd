extends SceneTree

## Test in a fresh process so nothing else can keep atlas textures in cache.
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var start := Time.get_ticks_usec()
	if change_scene_to_file("res://scenes/main_menu.tscn") != OK:
		quit(1)
		return
	await scene_changed
	await process_frame
	var menu := current_scene
	var stages := menu.find_children("*", "PaperAtlasStage", true, false)
	var preview := menu.get_node("%MapPreview").get("_stage") as PaperAtlasStage
	print("menu_us=", Time.get_ticks_usec() - start, " stages=", stages.size())
	_expect(stages.size() == 6 and preview != null, "expected five layout cards and the main map")
	if preview == null:
		quit(1)
		return
	for stage in stages:
		_expect(not stage.is_visible_in_tree() and stage._piece_entries.is_empty(), "hidden preview built pieces")
	for name in ["cloud_noise_v1", "hero_atlas_v1", "hero_atlas_v1_nhao", "land_paper_v1", "land_paper_v1_nhao"]:
		_expect(not ResourceLoader.has_cached("res://assets/ui/menu_atlas_v1/" + name + ".png"), "early load " + name)
	menu.get_node("%SeedBox").value = 739
	menu.get_node("%SeedBox").value = 1051
	menu.call("_show_settings")
	await process_frame
	_expect(preview._piece_entries.is_empty(), "settings created a map")
	start = Time.get_ticks_usec()
	menu.call("_show_new_game")
	await process_frame
	print("first_show_us=", Time.get_ticks_usec() - start)
	var ids := []
	for stage in stages:
		_expect(stage._ready_layers and not stage._piece_entries.is_empty(), "visible preview has no art")
		if not stage._piece_entries.is_empty():
			ids.append(stage._piece_entries[0].node.get_instance_id())
	_expect(int(preview._state.seed) == 1051, "latest hidden seed lost")
	menu.call("_show_home", false)
	await process_frame
	menu.call("_show_new_game")
	await process_frame
	var shown := []
	for stage in stages:
		if not stage._piece_entries.is_empty():
			shown.append(stage._piece_entries[0].node.get_instance_id())
	_expect(ids == shown and ids.size() == 6, "reopening recreated previews")
	print("menu preview failures=", failures)
	quit(int(failures > 0))
