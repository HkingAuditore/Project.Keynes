extends SceneTree

## Run alone so earlier gameplay tests cannot populate the resource cache.
const Prefetch = preload("res://tools/web_scene_prefetch.gd")
const Request = preload("res://scripts/game/loading_resource_request.gd")
const PLAYER_SCENE := "res://scenes/player_game.tscn"
const ANNUAL_SCENE := "res://scenes/ui/annual_report_workspace.tscn"
var failed := false


func _initialize() -> void:
	call_deferred("_check")


func _check() -> void:
	if not root.has_node("GameSave") or not root.has_node("GameFlow"):
		push_error("Missing startup services")
		failed = true
	var menu := load("res://scenes/main_menu.tscn") as PackedScene
	if menu == null:
		push_error("Main menu failed to load")
		failed = true
	# Menu startup must still produce the real shader catalogue without loading
	# the world nodes that will eventually consume it, even for a Web autotest.
	var catalogue := WebShaderWarmup._collect_codes()
	if WebShaderWarmup._startup_plan(catalogue, "auto", true).is_empty():
		push_error("Missing shader programs on the main menu")
		failed = true
	for path in ["res://scripts/game/world_runtime_host.gd", "res://scripts/geography/map_generator.gd",
			"res://scripts/rendering/hex_renderer.gd", "res://scripts/rendering/map_baker.gd",
			"res://scripts/rendering/world_lighting_field.gd", "res://scripts/rendering/weather_layer.gd",
			"res://scripts/rendering/shrub_layer.gd", "res://scripts/rendering/building_visual_layer.gd",
			"res://scripts/rendering/resource_visual_layer.gd"]:
		if ResourceLoader.has_cached(path):
			push_error("World dependency loaded before a session: " + path)
			failed = true
	var player := await _check_sliced_load()
	if player != null:
		var canceled := _check_optional_modals(player)
		await process_frame
		if canceled.get_ref() != null:
			push_error("A manual report opening followed by scene exit leaked the prefetch request")
			failed = true
		await _check_annual_preparation(player)
	if not failed:
		print("[PASS] menu shader planning loads no world host, generator or renderer layers")
		print("[PASS] sliced player load, cancellation and on-demand modals")
	quit(1 if failed else 0)


func _check_sliced_load() -> PackedScene:
	var planner := Prefetch.new()
	var paths := planner.build(PLAYER_SCENE)
	var annual_paths := planner.build(ANNUAL_SCENE)
	if paths.has("res://scripts/ui/debug_console.gd"):
		push_error("A release player must not prefetch the debug console or its recorders")
		failed = true
	var annual_reader := "res://scripts/ui/components/annual_report/annual_reader_view.gd"
	if paths.has(annual_reader) or not annual_paths.has(annual_reader):
		push_error("The annual reader belongs only to the annual prefetch plan")
		failed = true
	for path in ["res://scripts/ui/game_ui/hud_presentation.gd", "res://scripts/game/player_game.gd",
			"res://scripts/geography/map_generator.gd", "res://scripts/rendering/hex_renderer.gd"]:
		if paths.count(path) != 1:
			push_error("Missing or duplicate Web warmup dependency: " + path)
			failed = true
	if paths.find("res://scripts/ui/game_ui/hud_presentation.gd") >= paths.find("res://scripts/ui/game_ui_manager.gd"):
		push_error("Web warmup must load the HUD base script before its subclass")
		failed = true
	var shrubs := paths.find("res://scripts/rendering/shrub_layer.gd")
	if shrubs < 0 or shrubs >= paths.find("res://scripts/rendering/hex_renderer.gd"):
		push_error("Vegetation shader inputs must be loadable before the renderer")
		failed = true
	var plan := planner.prefetch_plan(PLAYER_SCENE)
	var last_position := -1
	for path in plan:
		var position := paths.find(path)
		if position <= last_position:
			push_error("Grouped prefetch roots must preserve the dependency order: " + path)
			failed = true
		last_position = position
	if plan.size() < 2 or plan.size() * 2 >= paths.size() or planner.prefetch_plan(ANNUAL_SCENE) != annual_paths:
		push_error("Batch the large player scene and keep the small in-game annual prefetch granular")
		failed = true
	print("[prefetch] player scripts=%d groups=%d annual scripts=%d" % [paths.size(), plan.size(), annual_paths.size()])
	var canceled := Request.new(PLAYER_SCENE, "PackedScene", ResourceLoader.CACHE_MODE_REUSE, 1)
	canceled._queue_scene_scripts(plan)
	var player := Request.new(PLAYER_SCENE, "PackedScene", ResourceLoader.CACHE_MODE_REUSE, 4000)
	player._queue_scene_scripts(plan)
	canceled.cancel_web()
	canceled.cancel_web()
	var saw_scripts := false
	while not player.finished:
		await process_frame
		if not player.finished and not player._loaded.is_empty() and not ResourceLoader.has_cached(PLAYER_SCENE):
			saw_scripts = true
	if not canceled.finished or canceled.result != null or not saw_scripts \
			or not player.result is PackedScene or Request.pending_count != 0:
		push_error("Canceling a queued scene must preserve the next sliced load and release both requests")
		failed = true
	return player.result as PackedScene


func _check_optional_modals(player: PackedScene) -> WeakRef:
	for path in [ANNUAL_SCENE, "res://scripts/ui/debug_console.gd",
			"res://scripts/ui/components/narrative_chronicle_panel.gd",
			"res://scripts/ui/components/narrative_event_dialog.gd",
			"res://scenes/ui/good_production_chain_dialog.tscn"]:
		if ResourceLoader.has_cached(path):
			push_error("Optional HUD dependency loaded with player scene: " + path)
			failed = true
	var game := player.instantiate()
	var ui = game.get_node("UI")
	game.remove_child(ui)
	game.free()
	root.add_child(ui)
	if OS.is_debug_build() and not ui.has_node("UIRoot/DebugLayer/GMConsole"):
		push_error("Debug builds must still initialize the GM console during HUD binding")
		failed = true
	if ui._annual_report_workspace != null or ui._narrative_chronicle_panel != null \
			or ui._narrative_event_dialog != null or ui._good_chain_dialog != null:
		push_error("Opening HUD eagerly constructed an optional modal")
		failed = true
	ui.show_narrative_chronicle([])
	if not ui.is_narrative_chronicle_open() or ui._narrative_event_dialog != null:
		push_error("The chronicle must open independently on first use")
		failed = true
	ui.close_narrative_chronicle()
	ui.show_narrative_event_offer({"offer_id": 1, "title": "First event"})
	if not ui.is_narrative_event_modal_open():
		push_error("The first event did not open")
		failed = true
	ui.show_narrative_chronicle([])
	if ui._narrative_chronicle_panel.get_index() <= ui._narrative_event_dialog.get_index() \
			or ui._narrative_chronicle_panel.get_index() >= ui._pause_menu.get_index():
		push_error("The chronicle must appear above an event and below the pause menu")
		failed = true
	ui.close_narrative_chronicle()
	ui.close_narrative_event_offer()
	ui._prepare_annual_report()
	var annual = ui._annual_prefetch
	annual._queue_scene_scripts(Prefetch.new().build(ANNUAL_SCENE))
	var desks: Array[Control] = []
	ui.annual_backdrop_ready.connect(func(desk: Control) -> void: desks.append(desk))
	ui.show_annual_report({"id": 1}, false)
	ui.show_annual_report({"id": 2}, false)
	if not ui.is_annual_report_open() or desks.size() != 1 or not annual.finished or Request.pending_count != 0:
		push_error("Manual opening during prefetch must mount one annual workspace and release the request")
		failed = true
	ui.free()
	return weakref(annual)


func _check_annual_preparation(player: PackedScene) -> void:
	var game := player.instantiate()
	var ui = game.get_node("UI")
	game.remove_child(ui)
	game.free()
	root.add_child(ui)
	var desks: Array[Control] = []
	ui.annual_backdrop_ready.connect(func(desk: Control) -> void: desks.append(desk))
	ui._prepare_annual_report()
	var pending = ui._annual_prefetch
	ui._prepare_annual_report()
	if pending == null or pending != ui._annual_prefetch or ui._annual_report_workspace != null:
		push_error("Web loading must enqueue the annual workspace once and yield before mounting")
		failed = true
	root.remove_child(ui)
	if not pending.finished or ui._annual_prefetch != null or Request.pending_count != 0:
		push_error("Leaving the scene must cancel the outstanding annual request")
		failed = true
	root.add_child(ui)
	ui._prepare_annual_report()
	await Request.wait_for_pending(self)
	await process_frame
	await process_frame
	if desks.size() != 1 or desks[0].is_visible_in_tree() or ui.is_annual_report_open() \
			or ui._annual_prefetch != null or ui._annual_report_workspace.is_processing():
		push_error("The prepared annual workspace must be idle, hidden and registered once")
		failed = true
	ui.show_annual_report({"id": 3}, false)
	if desks.size() != 1 or not ui.is_annual_report_open():
		push_error("The first report must reuse the prepared workspace")
		failed = true
	ui.free()
