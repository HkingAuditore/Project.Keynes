extends SceneTree

const Catalog = preload("res://scripts/rendering/resource_visual_catalog.gd")
const Observations = preload("res://scripts/rendering/resource_visual_observations.gd")
const Geometry = preload("res://scripts/rendering/resource_visual_geometry.gd")
const Layer = preload("res://scripts/rendering/resource_visual_layer.gd")
const Intel = preload("res://scripts/rendering/building_visual_intel_cache.gd")
const Signals = preload("res://scripts/research/research_signal_catalog.gd")
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var styles := Catalog.entries()
	var audit := Catalog.audit(styles)
	_expect("complete compiled catalog and every registered reserve", audit.ok and audit.species == 20 and styles.size() == 20 + Catalog.Registry.count())
	var incomplete := styles.duplicate()
	incomplete.remove_at(_index(styles, String(Catalog.Registry.ordered()[0].id)))
	_expect("audit rejects missing reserve", Catalog.audit(incomplete).get("reason") == "resource_visual_reserve_missing")
	var probe := Layer.new()
	for cell in [2049, 65537, 524289, 16777215]:
		var data := []
		probe._emit(data, Vector2.ZERO, Vector2.ONE, 0, cell, 63, 0.5, 4, 1.0, Layer.KIND_PROP)
		_expect("full precision cell %d" % cell, Geometry.pack_instances(data, false)[12] == cell)
		data = Array(Geometry.pack_instances(data, true))
		var restored := int(data[12]) | ((int(data[15]) >> 3) << 11) | ((int(data[13]) >> 6) << 19)
		_expect("half-safe cell, style and band %d" % cell, restored == cell and (int(data[13]) & 63) == 63 and (int(data[15]) & 7) == 4 and maxf(data[12], maxf(data[13], data[15])) < 2048)
	probe.free()
	var names := PackedStringArray()
	for e in styles:
		if e.family == 1:
			names.append(e.id)
	_expect("seven distinct mammals including cattle sheep and pig", names.size() == 7 and names.has("bio.cattle") and names.has("bio.sheep") and names.has("bio.pig"))
	var missing := styles.duplicate()
	missing.remove_at(12)
	_expect("audit catches a missing extended species", not bool(Catalog.audit(missing).ok))
	var map := make_map(8, 6)
	var intel := Intel.new()
	intel.configure(map.cell_count())
	var observations = intel.resource_observations
	var allowed := Catalog.presence_mask(styles)
	var wheat := _index(styles, "bio.wheat")
	var cattle := _index(styles, "bio.cattle")
	var gold := _index(styles, "gold_ore")
	map.bio_occupancy_bits_arr[0] = (1 << int(styles[wheat].bit)) | (1 << int(styles[cattle].bit))
	map.res_gold_ore_reserve_arr[0] = ResourceProfileRegistry.reference_reserve(styles[gold].profile)
	_expect("visible observation detects actual occupancy and reserve", observations.observe(map, 0, allowed))
	_expect("individual cattle and wheat do not come from pasture alone", observations.rows[0].bands[cattle] > 0 and observations.rows[0].bands[wheat] > 0)
	_expect("gold abundance comes from existing reference reserve", observations.rows[0].bands[gold] == 3)
	map.visible_arr[0] = 0
	map.res_gold_ore_reserve_arr[0] = 0.0
	map.bio_occupancy_bits_arr[0] = 0
	_expect("hidden cell refuses current data and keeps last-seen state", not observations.observe(map, 0, allowed) and observations.rows[0].bands[gold] == 3 and observations.rows[0].bands[cattle] > 0)
	map.visible_arr[0] = 1
	_expect("re-observation removes exhausted deposits and extinct species", observations.observe(map, 0, allowed) and observations.rows[0].bands[gold] == 0 and observations.rows[0].bands[cattle] == 0)
	map.res_gold_ore_reserve_arr[0] = ResourceProfileRegistry.reference_reserve(styles[gold].profile)
	observations.observe(map, 0, allowed)
	_expect("unidentified minerals remain objectively visible", observations.rows[0].bands[gold] > 0)
	_expect("hysteresis holds a boundary bucket", Observations.abundance_band(0.69, 3) == 3 and Observations.abundance_band(0.5, 3) == 2)
	observations.observe(map, 0, allowed)
	var payload := {"version": 4}
	payload.merge(intel.to_pkfg_fields())
	var restored := Intel.new()
	restored.configure(map.cell_count())
	_expect("PKFG v4 resource memory round-trips", bool(restored.restore_pkfg(payload).ok) and restored.resource_observations.rows[0].bands == observations.rows[0].bands)
	var bad := payload.duplicate(true)
	bad.resource_intel_bands = PackedByteArray([5])
	var before := var_to_bytes(restored.to_pkfg_fields())
	_expect("corrupt PKFG resource columns fail atomically", not bool(restored.restore_pkfg(bad).ok) and before == var_to_bytes(restored.to_pkfg_fields()))
	var missing_fields := payload.duplicate(true)
	missing_fields.erase("resource_intel_climates")
	_expect("truncated v4 memory is rejected", not bool(restored.restore_pkfg(missing_fields).ok))
	var old := payload.duplicate(true)
	old.version = 3
	_expect("v3 migration leaves resource memory unknown", bool(restored.restore_pkfg(old).ok) and restored.resource_observations.rows.is_empty())
	var bad_climate := payload.duplicate(true)
	bad_climate.resource_intel_climates = PackedColorArray([Color(NAN, 0, 0, 1)])
	_expect("non-finite climate is rejected", not bool(restored.restore_pkfg(bad_climate).ok))
	var bad_type := payload.duplicate(true)
	bad_type.resource_intel_cells = "corrupt"
	_expect("wrong column types fail without conversion side effects", not bool(restored.restore_pkfg(bad_type).ok))
	_test_save_provider(map, observations.rows)
	_test_world_density(styles)

	var layer := Layer.new()
	root.add_child(layer)
	layer.profile = load("res://data/visual/resource_default.tres").duplicate(true)
	var world := WorldData.new()
	world.world_bounds = Rect2(-30, -30, 400, 250)
	world.lut_dims = Vector2i(map.cell_count(), 1)
	_expect("resource layer configures", bool(layer.configure(map, world, 22.0, intel).ok))
	# [world-z-absolute 2026-11-18] 世界层 z 口径统一为绝对：留在 HexRenderer 的绘制
	# 子树里的判据只是 `not top_level`（z_as_relative 不再参与）。混用会失真——
	# 实测迷雾（相对 12）被植被（绝对 3）压住。
	_expect("resource root shares the terrain draw subtree", layer.z_index == 0 and not layer.top_level and not layer.z_as_relative)
	layer.set_context(false, 7383)
	layer.set_quality(2)
	layer.set_camera_view(world.world_bounds, world.world_bounds.get_center(), 3.0)
	var test_bands := PackedByteArray()
	test_bands.resize(styles.size())
	test_bands.fill(4)
	observations.rows[0] = {"bands": test_bands, "climate": Color(0.6, 0.6, 0.0, 1.0)}
	var selected: PackedInt32Array = layer.selected_styles(0)
	var families := {}
	for index in selected:
		families[styles[index].family] = true
	_expect("default selects at most three balanced families", selected.size() == 3 and families.size() == 3)
	layer.set_filter("gold_ore")
	_expect("selected resource wins its family slot", layer.selected_styles(0).has(gold))
	layer.set_filter("bio.pig")
	_expect("selected species wins its family slot", layer.selected_styles(0).has(_index(styles, "bio.pig")))
	var buffers: Array = [[], [], [], [], []]
	layer._append_cell(0, buffers)
	var again: Array = [[], [], [], [], []]
	layer._append_cell(0, again)
	_expect("deterministic candidate placement and ABI", buffers == again and _count(buffers) <= 6)
	_expect("at most one decal and one prop per selected resource", _count(buffers) <= selected.size() * 2 and _count_kind(buffers, Layer.KIND_PROP) <= selected.size())
	_expect("ground decals live in their own batch drawn under props", _all_kind(buffers[Layer.DECAL_BATCH], Layer.KIND_DECAL))
	var carriers := 0
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			carriers += 1 if fposmod(float(buffer[base + 11]), 1.0) < 0.25 else 0
	_expect("each placed resource owns exactly one lens badge", carriers == _placed_resources(buffers))
	var deposit := {"family": 2, "form": 17}
	var soil := {"family": 2, "form": 22}
	_expect("deposits become scar decal plus small prop", Layer.visual_plan(deposit, false) == (Layer.PLAN_DECAL | Layer.PLAN_PROP))
	_expect("land qualities are pure ground decals", Layer.visual_plan(soil, false) == Layer.PLAN_DECAL)
	_expect("timber only keeps its lens badge", Layer.visual_plan({"family": 0, "form": 26}, false) == Layer.PLAN_BADGE)
	_expect("plant species are ground cover, not instances", Layer.visual_plan(styles[wheat], false) == Layer.PLAN_BADGE and Layer.visual_plan(styles[_index(styles, "bio.maize")], false) == Layer.PLAN_BADGE)
	var plant_props := 0
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			if int(styles[int(buffer[base + 13])].family) == 0 and floorf(float(buffer[base + 11]) + 0.01) != Layer.KIND_BADGE_ONLY:
				plant_props += 1
	_expect("plants emit no visible world instances", plant_props == 0)
	_expect("props are decoration-sized", float(layer.profile.patch_diameter_hex) <= 0.4 and float(layer.profile.outline_strength) <= 0.2 and float(layer.profile.cast_shadow) == 0.0)
	_expect("herd quad is small and real-scale", layer.herd_radius_hex() <= 0.55 and float(layer.profile.animal_length_hex) <= 0.15 and int(layer.profile.herd_size_min) <= int(layer.profile.herd_size_max))
	_expect("ground cover is the first child, drawn under all props", layer.get_child(0) == layer.ground_cover())
	var upright := true
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			upright = upright and is_zero_approx(float(buffer[base + 1])) and is_zero_approx(float(buffer[base + 4])) and float(buffer[base]) > 0.0
	_expect("45-degree subjects keep their feet downward", upright)
	var within := true
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			within = within and Vector2(buffer[base + 3], buffer[base + 7]).distance_to(layer.cell_position(0)) <= 22.0 * 0.73
	_expect("candidate positions use renderer hex scale", within and _count(buffers) > 0)
	layer.set_quality(0, 2)
	_expect("high shader tier does not override runtime low quality", layer.quality() == 0)
	layer.set_quality(2, 0)
	_expect("runtime high quality survives the mobile low shader tier",
		layer.quality() == 2 and layer.profile.instance_cap(layer.quality(), true)
			== layer.profile.mobile_instance_caps[2])
	layer.profile.mobile_instance_caps = PackedInt32Array([2, 2, 2])
	# Finish the initial observation sweep before asking for a resident chunk.
	# Keep the synthetic resource visible after the sweep reads the map.
	layer._observe_until(Time.get_ticks_usec() + 10000)
	observations.rows[0] = {"bands": test_bands, "climate": Color(0.6, 0.6, 0, 1)}
	for frame in 40:
		layer._build_until(Time.get_ticks_usec() + 10000)
		layer.drain_one_upload()
	_expect("hard global instance cap", int(layer.diagnostics().instances) in [1, 2])
	var below_canopy := true
	for families_row in layer._resident.values():
		for node in families_row.values():
			below_canopy = below_canopy and node.z_as_relative and node.z_index == 1
	_expect("resource draw batches share vegetation-relative ground z", below_canopy)
	map.is_water_arr[0] = 1
	observations.rows[0] = {"bands": test_bands, "climate": Color(0.6, 0.6, 0, 1)}
	var water_buffers: Array = [[], [], [], [], []]
	layer._append_cell(0, water_buffers)
	_expect("water cells only create submerged cues", _count(water_buffers) > 0 and _count(water_buffers) == water_buffers[3].size() / 16 and _all_kind(water_buffers[3], Layer.KIND_SUBMERGED))
	var submerged_ids := {}
	for base in range(0, water_buffers[3].size(), 16):
		submerged_ids[String(styles[int(water_buffers[3][base + 13])].id)] = true
	var underwater_only := true
	for id in submerged_ids:
		underwater_only = underwater_only and id in ["oil", "natural_gas", "marine_fish", "freshwater_fish"]
	_expect("oil, gas and fish render as MultiMesh cues, not terrain shader", underwater_only and not layer.has_method("floor_texture"))
	map.is_water_arr[0] = 0
	layer.profile.enabled = false
	layer.prepare_frame(0.0, Vector3.UP, {})
	var hidden := true
	for families_row in layer._resident.values():
		for node in families_row.values():
			hidden = hidden and not node.visible
	_expect("profile enabled switch hides existing draw batches", hidden)
	layer.profile.enabled = true
	# A resource filter turns the lens on, which bypasses the zoom cull by design.
	layer.set_filter("")
	layer._lens_amount = 0.0
	layer.prepare_frame(0.0, Vector3.UP, {})
	var current_chunks := layer._active.duplicate()
	var current_cells := layer._near_cells.duplicate()
	layer.set_camera_zoom(0.1)
	_expect("zoom keeps the last view until the camera publishes the new bounds",
		layer._active == current_chunks and layer._near_cells == current_cells and layer._camera == world.world_bounds)
	var far_hidden := true
	for families_row in layer._resident.values():
		for node in families_row.values():
			far_hidden = far_hidden and not node.visible
	_expect("subpixel overview submits no visible detail batches", far_hidden)
	layer.set_camera_zoom(3.0)
	var near_visible := false
	for families_row in layer._resident.values():
		for node in families_row.values():
			near_visible = near_visible or node.visible
	_expect("zoom alone can restore detail visibility", near_visible)
	layer.set_camera_view(Rect2(100000, 100000, 100, 100), Vector2(100000, 100000), 1.0)
	_expect("offscreen chunks are evicted", int(layer.diagnostics().instances) == 0)
	intel.restore_pkfg(old)
	layer._sync_restored_memory()
	_expect("old-save restore leaves no stale resource geometry", int(layer.diagnostics().instances) == 0)
	_test_water_rejection(layer)
	print("resource visual: %d checks, %d failures" % [checks, failures])
	layer.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _test_water_rejection(layer: Node2D) -> void:
	var world := WorldData.new()
	world.world_bounds = Rect2(0, 0, 100, 100)
	world.derived_size = Vector2i(2, 2)
	world.biome_buffer = PackedByteArray([0, 0, 0, 0])
	world.flow_buffer = PackedFloat32Array([0, 0, 0, 0])
	layer._world = world
	_expect("land resources reject ocean pixels", not layer.candidate_allowed(Vector2(50, 50), 0))
	_expect("fish accepts water pixels", layer.candidate_allowed(Vector2(50, 50), 3))
	world.biome_buffer.fill(TerrainType.TERRAIN.PLAIN)
	world.flow_buffer.fill(1.0)
	_expect("land resources reject actual river body", not layer.candidate_allowed(Vector2(50, 50), 1))
	world.flow_buffer.fill(0.0)
	_expect("fish rejects dry land", not layer.candidate_allowed(Vector2(50, 50), 3))
	world.biome_buffer = PackedByteArray()
	_expect("retired biome atlas still respects source water domain", not layer.candidate_allowed(Vector2(50, 50), 1, 1) and layer.candidate_allowed(Vector2(50, 50), 3, 1))

func _test_world_density(styles: Array[Dictionary]) -> void:
	var layer := Layer.new()
	root.add_child(layer)
	layer.profile = load("res://data/visual/resource_default.tres").duplicate(true)
	var map := make_map(1, 1)
	var intel := Intel.new()
	intel.configure(1)
	layer.configure(map, WorldData.new(), 22.0, intel)
	layer.set_context(false, 7383)
	var gold := _index(styles, "gold_ore")
	var cattle := _index(styles, "bio.cattle")
	var wheat := _index(styles, "bio.wheat")
	var soil := _index(styles, "fertile_soil")
	var minerals := 0
	var animals := 0
	var plants := 0
	var fertile := 0
	var stable := true
	for cell in 1024:
		var present: bool = layer.world_presence_allowed(cell, gold, 4)
		minerals += 1 if present else 0
		animals += 1 if layer.world_presence_allowed(cell, cattle, 2) else 0
		plants += 1 if layer.world_presence_allowed(cell, wheat, 2) else 0
		fertile += 1 if layer.world_presence_allowed(cell, soil, 1) else 0
		stable = stable and present == layer.world_presence_allowed(cell, gold, 4)
	# Presence follows the profile probabilities (hash-sampled, +-8%).
	var pm := float(layer.profile.mineral_presence) * 1024.0
	var pa := float(layer.profile.animal_presence) * 1024.0
	_expect("object scenery follows profile presence while plants and fertility remain available", absf(minerals - pm) <= 82.0 and absf(animals - pa) <= 82.0 and plants == 1024 and fertile == 1024)
	_expect("scenery sampling is stable across repeated queries", stable)
	_expect("low-abundance mineral does not create scenery", not layer.world_presence_allowed(0, gold, 2))
	var bands := PackedByteArray()
	bands.resize(styles.size())
	bands[gold] = 1
	intel.resource_observations.rows[0] = {"bands": bands, "climate": Color(0.6, 0.6, 0, 1)}
	_expect("world omits a small deposit", layer.selected_styles(0).is_empty())
	layer.set_lens(true)
	_expect("manual resource lens finds a deposit below scenery threshold", layer.selected_styles(0).has(gold))
	_expect("manual lens flag tracks explicit toggle", layer.manual_lens_enabled() and layer.lens_enabled())
	layer.set_lens(false)
	layer.set_filter("gold_ore")
	_expect("resource filter bypasses scenery threshold", layer.selected_styles(0).has(gold))
	_expect("filter activates effective lens without setting manual lens", layer.lens_enabled() and not layer.manual_lens_enabled())
	_expect("display threshold never changes observed reserves", intel.resource_observations.rows[0].bands[gold] == 1)
	layer.set_lens(true)
	_expect("reconfiguring layer for a new world resets manual lens and filter",
		bool(layer.configure(map, WorldData.new(), 22.0, intel).ok) and not layer.manual_lens_enabled() and not layer.lens_enabled())
	layer.queue_free()
	_test_lens_dispatch_and_esc_regression()

func _test_save_provider(map: MapData, observed_rows: Dictionary) -> void:
	var save := root.get_node_or_null("GameSave")
	_expect("production save provider is available", save != null)
	if save == null:
		return
	var host := WorldRuntimeHost.new()
	host.set("_current_map", map)
	var intel := host.building_visual_intel_cache()
	intel.configure(map.cell_count())
	intel.resource_observations.rows = observed_rows.duplicate(true)
	var provider = null
	for candidate in save.get("_providers"):
		if String(candidate.provider_id()) == "pkfg":
			provider = candidate
	var captured: Dictionary = provider.write_sections({"host": host})
	_expect("production provider captures PKFG v4 resource memory", bool(captured.get("ok", false)) and int(captured.sections.pkfg.version) == 4 and not captured.sections.pkfg.resource_intel_cells.is_empty())
	var restored: Dictionary = provider.restore_sections( captured.sections, {"host": host})
	_expect("production provider restores v4", bool(restored.get("ok", false)))
	var bad: Dictionary = captured.sections.duplicate(true)
	bad.pkfg.explored = PackedByteArray()
	bad.pkfg.explored.resize(map.cell_count())
	bad.pkfg.resource_intel_bands = PackedByteArray([255])
	var before := map.explored_arr.duplicate()
	var rejected: Dictionary = provider.restore_sections( bad, {"host": host})
	_expect("production provider rejects bad memory before committing exploration", not bool(rejected.get("ok", false)) and map.explored_arr == before)
	host.free()


class _LensRendererStub extends RefCounted:
	var manual := false
	var filter := ""
	func set_resource_visual_lens(enabled: bool) -> void: manual = enabled
	func resource_visual_lens_enabled() -> bool: return manual or not filter.is_empty()
	func resource_visual_manual_lens_enabled() -> bool: return manual


class _LensDiagnosticsStub extends RefCounted:
	var renderer: _LensRendererStub
	func _init(r: _LensRendererStub) -> void: renderer = r
	func get_renderer(): return renderer


class _LensToolbarStub extends RefCounted:
	var visible := true
	var renderer: _LensRendererStub
	var overlay := {}
	func _init(r: _LensRendererStub) -> void: renderer = r
	func capture_overlay() -> Dictionary: return overlay.duplicate()
	func restore_overlay(req: Dictionary) -> void:
		overlay = req.duplicate()
		renderer.filter = String(req.get("resource_id", ""))
	func is_submenu_open() -> bool: return false
	func dismiss_submenu() -> bool: return false


class _LensPanelStub extends RefCounted:
	var visible := false
	var pressed := false
	func sync_resource_lens_state(enabled: bool) -> void: pressed = enabled
	func is_source_picking() -> bool: return false
	func is_target_picking() -> bool: return false


class _LensHostStub extends RefCounted:
	var _dispatch_ui_suppressed := false
	var _dispatch_return := {}
	var _dispatch_previous_inspector_visible := false
	var _dispatch_previous_toolbar_visible := true
	var _map_overlay_toolbar: _LensToolbarStub
	var _diagnostics_source: _LensDiagnosticsStub
	var _colonization_panel: _LensPanelStub
	var _colonization_targeting := {}
	var _right_panel = null
	var _hud_layout_component = null
	var _cell_hover_card = null
	var _object_detail_context := {}
	var _player_controller = null
	var _family_pins = null
	var _status_card = null
	var _pause_menu = null
	var _era_reward_dialog = null
	var _era_panel = null
	var _country_panel = null
	var _gm_console = null
	var _family_founding_dialog = null
	func is_inside_tree() -> bool: return false
	func get_node_or_null(_path: String): return null
	func notify_workspace_closed() -> void: pass
	func _layout_map_overlay_toolbar() -> void: pass
	func is_era_ceremony_playing() -> bool: return false
	func is_narrative_chronicle_open() -> bool: return false
	func is_annual_report_open() -> bool: return false
	func is_peace_window_open() -> bool: return false
	func is_family_founding_modal_open() -> bool: return false


func _test_lens_dispatch_and_esc_regression() -> void:
	var Routes = preload("res://scripts/ui/game_ui/colonization_routes.gd")
	var Overlays = preload("res://scripts/ui/game_ui/overlays.gd").new()
	var renderer := _LensRendererStub.new()
	renderer.filter = "gold_ore"
	var host := _LensHostStub.new()
	host._diagnostics_source = _LensDiagnosticsStub.new(renderer)
	host._map_overlay_toolbar = _LensToolbarStub.new(renderer)
	host._map_overlay_toolbar.overlay = {"mode": 1, "resource_id": "gold_ore"}
	host._colonization_panel = _LensPanelStub.new()

	Routes._suppress_ui_for_dispatch(host)
	Routes._sync_dispatch_overlay_layout(host)
	_expect("filtered overlay does not mark dispatch lens button pressed", not host._colonization_panel.pressed)
	Routes._on_dispatch_closed(host)
	renderer.filter = ""
	_expect("closing dispatch after filtered overlay does not stick manual lens on",
		not renderer.manual and not renderer.resource_visual_lens_enabled())

	renderer.set_resource_visual_lens(true)
	host._colonization_panel.sync_resource_lens_state(true)
	_expect("Esc dismisses manual resource lens and syncs button",
		Overlays.dismiss_overlay_menu(host) and not renderer.manual and not host._colonization_panel.pressed)
	_expect("Esc does not consume again once manual resource lens is off",
		not Overlays.dismiss_overlay_menu(host))
	Overlays.release_screen_stack()

static func make_map(width: int, height: int) -> MapData:
	var map := MapData.new(width, height)
	for row in height:
		for col in width:
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.terrain = TerrainType.TERRAIN.PLAIN
			cell.landform = LandformType.LF.PLAIN
			map.set_cell(cell)
	map._build_indices()
	map.init_soa_from_bake()
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.resource_habitat_mask_arr.fill(255)
	map.temp_arr.fill(0.6)
	map.moisture_arr.fill(0.6)
	map.vegetation_vitality_arr.fill(1.0)
	return map

func _index(styles: Array[Dictionary], id: String) -> int:
	for i in styles.size():
		if styles[i].id == id:
			return i
	return -1

func _count(buffers: Array) -> int:
	var total := 0
	for buffer in buffers:
		total += buffer.size() / 16
	return total

func _count_kind(buffers: Array, kind: float) -> int:
	var total := 0
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			total += 1 if floorf(float(buffer[base + 11]) + 0.01) == kind else 0
	return total

func _all_kind(buffer: Array, kind: float) -> bool:
	for base in range(0, buffer.size(), 16):
		if floorf(float(buffer[base + 11]) + 0.01) != kind:
			return false
	return true

func _placed_resources(buffers: Array) -> int:
	var styles_seen := {}
	for buffer in buffers:
		for base in range(0, buffer.size(), 16):
			styles_seen[int(buffer[base + 13])] = true
	return styles_seen.size()

func _expect(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("[%s] %s" % ["PASS" if ok else "FAIL", label])
