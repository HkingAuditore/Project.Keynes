extends SceneTree

const Adapter = preload("res://scripts/game/world_runtime_presentation.gd")
const Reference = preload("res://tests/game/world_runtime_presentation_reference.gd")
const Overlay = preload("res://scripts/game/world_runtime_overlay.gd")
const OverlayReference = preload("res://tests/game/world_runtime_overlay_reference.gd")
const VisualAdapter = preload("res://scripts/game/world_runtime_visual_adapter.gd")
var failures := 0
var checks := 0

class Feed extends RefCounted:
	var requested := PackedInt32Array()
	func get_building_visual_snapshot(_cells: PackedInt32Array) -> Dictionary:
		return {"ok": true}
	func consume_building_visual_dirty_cells() -> Dictionary:
		return {"dirty_cells": PackedInt32Array([1, 2, 2])}
	func consume_country_visual_era_dirty_slots() -> Dictionary:
		return {"country_slots": PackedInt32Array([3])}

class Catalog extends RefCounted:
	var ids := PackedStringArray(["probe"])
	func building_visual_catalog() -> Dictionary:
		return {"building_type_ids": ids}

class Generator extends RefCounted:
	var feed := Feed.new()
	var catalog := Catalog.new()
	func get_data_core_world_ext() -> Object: return feed
	func get_economy_facade() -> Object: return catalog

class Intel extends BuildingVisualIntelCache:
	var requests: Array = []
	var succeed := true
	var known := PackedInt32Array([0, 1])
	func known_cells() -> PackedInt32Array: return known
	func refresh_visible_cells(_ext: Object, cells: PackedInt32Array, visible: PackedByteArray) -> Dictionary:
		requests.append([cells, visible])
		return {"ok": succeed, "changed_cells": PackedInt32Array([1])}

class Renderer extends Node:
	var updates: Array = []
	func configure_building_visuals(_catalog: Dictionary, _intel: Object) -> Dictionary:
		return {"ok": true}
	func update_building_visual_intel(_intel: Object, cells: PackedInt32Array) -> void:
		updates.append(cells)
	func building_visual_diagnostics() -> Dictionary: return {}

class OverlayRenderer extends RefCounted:
	var filters: Array = []
	func set_resource_visual_filter(value: String) -> void: filters.append(value)

class OverlayLayer extends DataOverlayLayer:
	var hide_calls := 0
	func hide_animated(_duration: float = 0.12) -> void: hide_calls += 1

class ProcessRequests extends RefCounted:
	var calls: Array = []
	func record(enabled: bool) -> void: calls.append(enabled)

class CountryCommitHost extends RefCounted:
	var _player_country_slot := 0
	var _country_visual_refresh_pending := false
	var _country_visual_refresh_reason := ""
	var overlay_mode := OverlayMode.MODE.NONE
	var overlay_dirty_reasons: Array = []
	func map_overlay_diagnostics() -> Dictionary:
		return {"request": {"mode": overlay_mode}}
	func mark_map_overlay_dirty(reason: StringName = &"runtime") -> void:
		overlay_dirty_reasons.append(reason)

func _check_country_commit_admin_overlay_refresh() -> void:
	var adapter := VisualAdapter.new()
	var host := CountryCommitHost.new()
	host.overlay_mode = OverlayMode.MODE.ADMIN_DISTRICTS
	adapter._on_country_committed(host, {"changed_cells": 0, "changed_countries": 1})
	_check("admin overlay refreshes on country commit without territory delta",
		host.overlay_dirty_reasons == [&"country_committed"])
	_check("country state commit keeps territory visual path idle",
		not host._country_visual_refresh_pending)

	host.overlay_dirty_reasons.clear()
	adapter._on_country_committed(host, {
		"generation": 7,
		"changed_cells": 0,
		"changed_countries": 0,
		"dirty_families": 1 << 1,
	})
	_check("worker state-only commit refreshes admin overlay",
		host.overlay_dirty_reasons == [&"country_committed"])
	_check("worker state-only commit keeps territory visual path idle",
		not host._country_visual_refresh_pending)

	host.overlay_dirty_reasons.clear()
	adapter._on_country_committed(host, {
		"generation": 8,
		"changed_cells": 0,
		"changed_countries": 0,
		"dirty_families": 1 << 3,
	})
	_check("unrelated dirty-family bits do not refresh admin overlay",
		host.overlay_dirty_reasons.is_empty())

	host.overlay_dirty_reasons.clear()
	host.overlay_mode = OverlayMode.MODE.RESOURCE_RESERVE
	adapter._on_country_committed(host, {"changed_cells": 0, "changed_countries": 1})
	_check("non-admin overlay ignores country state commit",
		host.overlay_dirty_reasons.is_empty())

	host.overlay_mode = OverlayMode.MODE.ADMIN_DISTRICTS
	adapter._on_country_committed(host, {"changed_cells": 0, "changed_countries": 0})
	_check("empty country commit does not dirty admin overlay",
		host.overlay_dirty_reasons.is_empty())

	adapter._on_country_committed(host, {"changed_cells": 1, "changed_countries": 1})
	_check("territory commit preserves budgeted visual refresh path",
		host._country_visual_refresh_pending
		and host._country_visual_refresh_reason == "country_territory_committed")

func _compare_overlay() -> void:
	var previous := OverlayReference.new()
	var current := Overlay.new()
	var renderers: Array = []
	var layers: Array = []
	var processes: Array = []
	for object in [previous, current]:
		var renderer := OverlayRenderer.new()
		var layer := OverlayLayer.new()
		var process := ProcessRequests.new()
		renderers.append(renderer)
		layers.append(layer)
		processes.append(process)
		object._renderer = renderer
		object._map_overlay_layer = layer
		object._process_request = process.record
	for request in [{}, {"mode": OverlayMode.MODE.RESOURCE_RESERVE, "resource_id": "iron"},
			{"mode": OverlayMode.MODE.BIO_OCCUPANCY, "signal_id": "missing"},
			{"mode": OverlayMode.MODE.RESOURCE_RESERVE, "resource_id": "grain"}]:
		previous.set_map_overlay(request)
		current.set_map_overlay(request)
		previous.mark_map_overlay_dirty()
		current.mark_map_overlay_dirty()
		_check("overlay ordered diagnostics", previous.map_overlay_diagnostics() == current.map_overlay_diagnostics())
		_check("overlay renderer filter order", renderers[0].filters == renderers[1].filters)
		_check("overlay process request order", processes[0].calls == processes[1].calls)
		_check("overlay hide count", layers[0].hide_calls == layers[1].hide_calls)
	for duration in [0.0, 1.0, 10.0, 100.0]:
		previous._map_overlay_last_bake_ms = duration
		current._map_overlay_last_bake_ms = duration
		_check("overlay adaptive interval", previous._map_overlay_refresh_interval_msec() == current._map_overlay_refresh_interval_msec())
	previous.clear_map_overlay()
	current.clear_map_overlay()
	_check("overlay clear", previous.map_overlay_diagnostics() == current.map_overlay_diagnostics())
	current.set_map_overlay({"mode": OverlayMode.MODE.TAX_RATE})
	_check("default tax category", current.map_overlay_diagnostics().request.get("tax_kind") == "consumption")
	current.set_map_overlay({"mode": OverlayMode.MODE.TAX_OVERRIDE, "tax_kind": "income"})
	_check("explicit tax category", current.map_overlay_diagnostics().request.get("tax_kind") == "income")
	current.release_resources()
	_check("overlay releases references", current._renderer == null and current._map_overlay_layer == null and not current._process_request.is_valid() and current._map_overlay_tex == null)
	for layer in layers:
		layer.free()

func _init() -> void:
	_check_building_rotation()
	_check_catalog_reuse()
	_check_country_commit_admin_overlay_refresh()
	_compare_overlay()
	for fog in [false, true]:
		for force in [false, true]:
			for success in [false, true]:
				_compare(fog, force, success)
	var adapter := Adapter.new()
	_check("unbound reports unavailable", adapter._refresh_building_visual_intel({}) == {"ok": false, "reason": "building_visual_world_unavailable"})
	adapter._bind_settlement_labels()
	_check("unbound labels are absent", adapter._settlement_label_layer == null)
	var host := WorldRuntimeHost.new()
	_check("host preserves unavailable result", host._refresh_building_visual_intel({}) == adapter._refresh_building_visual_intel({}))
	_check("host exposes same cache", host.building_visual_intel_cache() == host._presentation._building_visual_intel)
	host._building_visual_force_full_refresh = true
	_check("host flag forwards", host._presentation._building_visual_force_full_refresh)
	host._presentation._building_visual_type_count = 7
	_check("host type count forwards", host.building_visual_type_count() == 7)
	host.free()
	print("host presentation: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _check_building_rotation() -> void:
	var adapter := Adapter.new()
	var map := MapData.new(81, 1)
	for i in 81:
		map.set_cell(HexCell.new(i, 0))
	map.country_slot_arr.resize(81)
	var intel := Intel.new()
	adapter._building_visual_intel = intel
	adapter.bind_resources(map, Generator.new(), null, null, false, 22.0, 0.0)
	adapter._building_visual_force_full_refresh = true
	var seen := {}
	var limited := true
	var spaced := true
	for day in range(1, 83):
		intel.requests.clear()
		adapter._refresh_building_visual_intel({"newly_visible_cells": PackedInt32Array([2, 2])}, day)
		adapter._refresh_building_visual_intel({}, day)
		limited = limited and intel.requests.size() <= 1
		for request in intel.requests:
			limited = limited and request[0].size() <= 3
			for cell in request[0]:
				spaced = spaced and day - int(seen.get(cell, -40)) >= 40
				seen[cell] = day
	_check("building rotation bounds every tick including forced refresh", limited)
	_check("building rotation visits every cell and coalesces repeated changes",
		spaced and seen.size() == 81 and seen[1] == 82 and seen[2] == 43)
	intel.requests.clear()
	intel.succeed = false
	adapter._refresh_building_visual_intel({"newly_visible_cells": PackedInt32Array([42])}, 87)
	adapter._refresh_building_visual_intel({}, 87)
	intel.succeed = true
	adapter._refresh_building_visual_intel({}, 88)
	_check("a failed batch waits for a new tick and retains all its cells",
		intel.requests.size() == 2 and intel.requests[0][0] == intel.requests[1][0]
		and 42 in intel.requests[1][0])
	intel.requests.clear()
	adapter._refresh_building_visual_intel({"newly_visible_cells": PackedInt32Array([43])}, 88)
	adapter._refresh_building_visual_intel({}, 89)
	_check("late visibility changes survive a second call on the same tick",
		intel.requests.size() == 1 and intel.requests[0][0] == PackedInt32Array([43]))
	adapter.reset_worker_views()
	intel.requests.clear()
	adapter._refresh_building_visual_intel({"newly_visible_cells": PackedInt32Array([40])}, 1)
	_check("reset starts a new rotation without old requests",
		intel.requests.size() == 1 and intel.requests[0][0] == PackedInt32Array([40]))
	adapter.release_resources()


func _check_catalog_reuse() -> void:
	var adapter := Adapter.new()
	var generator := Generator.new()
	var renderer := Renderer.new()
	var map := MapData.new(3, 1)
	adapter.bind_resources(map, generator, renderer, null, false, 22.0, 50.0)
	_check("cold catalog", adapter.refresh_building_visual_catalog().get("ok", false))
	adapter.bind_resources(map, generator, renderer, null, false, 22.0, 50.0)
	_check("preparation reuses vision catalog", adapter.refresh_building_visual_catalog(true).get("reused", false))
	generator.catalog.ids[0] = "different"
	_check("same-sized new catalog", not adapter.refresh_building_visual_catalog(true).get("reused", false))
	adapter._building_visual_intel = Intel.new()
	_check("replaced intel invalidates", not adapter.refresh_building_visual_catalog(true).get("reused", false))
	adapter.reset_worker_views()
	_check("session reset invalidates", not adapter.refresh_building_visual_catalog(true).get("reused", false))
	_check("restore forces configuration", not adapter.refresh_building_visual_catalog().get("reused", false))
	generator.catalog.ids = PackedStringArray()
	_check("unavailable invalidates", not adapter.refresh_building_visual_catalog(true).ok and adapter._building_visual_type_count == -1)
	generator.catalog.ids = PackedStringArray(["different"])
	_check("recovered catalog is configured", not adapter.refresh_building_visual_catalog(true).get("reused", false))
	adapter.bind_resources(MapData.new(3, 1), generator, renderer, null, false, 22.0, 50.0)
	_check("new map invalidates", adapter._building_visual_type_count == -1)
	adapter.refresh_building_visual_catalog()
	adapter.release_resources()
	_check("release invalidates", adapter._building_visual_type_count == -1)
	renderer.free()

func _compare(fog: bool, force: bool, success: bool) -> void:
	var old := Reference.new()
	var current := Adapter.new()
	var map := MapData.new(3, 1)
	map.visible_arr = PackedByteArray([1, 0, 1])
	map.country_slot_arr = PackedInt32Array([3, 3, 4])
	var renderers: Array = []
	for object in [old, current]:
		var generator := Generator.new()
		var renderer := Renderer.new()
		renderers.append(renderer)
		if object == current:
			object.bind_resources(map, generator, renderer, null, fog, 22.0, 50.0)
		else:
			object._current_map = map
			object._generator = generator
			object._renderer = renderer
			object._fog_of_war_enabled = fog
		object._building_visual_intel = Intel.new()
		object._building_visual_intel.succeed = success
		object._building_visual_force_full_refresh = force
	var input := {"newly_visible_cells": PackedInt32Array([2, 0])}
	_check("old/new result", old._refresh_building_visual_intel(input) == current._refresh_building_visual_intel(input))
	_check("old/new ordered requests and visibility", old._building_visual_intel.requests == current._building_visual_intel.requests)
	_check("old/new renderer updates", renderers[0].updates == renderers[1].updates)
	_check("old/new force flag", old._building_visual_force_full_refresh == current._building_visual_force_full_refresh)
	_check("old/new diagnostic flag", old._building_visual_diag_logged == current._building_visual_diag_logged)
	_check("old/new catalog count", old._building_visual_type_count == current._building_visual_type_count)
	var generator_ref: WeakRef = weakref(current._generator)
	current.release_resources()
	_check("explicitly releases borrowed resources", current._current_map == null and current._renderer == null and current._camera == null and generator_ref.get_ref() == null)
	for renderer in renderers: renderer.free()

func _check(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
