extends SceneTree

## Legacy daily order commits Modifier before Country. A radius bonus that
## commits on day D must still take effect on day D+1, matching the native
## runtime graph where Country runs before Modifier.

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")

const CELL_COUNT := 6

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("country district modifier freeze: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	compiled.erase("ok")

	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(CELL_COUNT)
	var modifiers = ModifierFacadeScript.new()
	var modifier_ready: Dictionary = modifiers.configure(ext, CELL_COUNT)
	_expect("modifier runtime configures", bool(modifier_ready.get("ok", false)))
	var country = CountryFacadeScript.new()
	var configured: Dictionary = country.configure(
		ext, CELL_COUNT, 9513, load("res://data/country/default_country.tres"),
		compiled, null, modifiers.compiled_catalog())
	_expect("country runtime configures with modifier", bool(configured.get("ok", false)))
	if not bool(configured.get("ok", false)):
		return

	var water := PackedByteArray()
	water.resize(CELL_COUNT)
	var boot: Dictionary = country.bootstrap(water, {
		"country_ids": PackedStringArray(["country.radius_freeze"]),
		"country_names": PackedStringArray(["RadiusFreeze"]),
		"country_cash": PackedInt64Array([0]),
		"territory_offsets": PackedInt32Array([0, CELL_COUNT]),
		"territory_cells": PackedInt32Array([0, 1, 2, 3, 4, 5]),
		"capital_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 0]),
		"technology_indices": PackedInt32Array(),
	})
	_expect("country bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var handle := int(country.cell_summary(0).get("country_handle", 0))
	_expect("country handle resolves", handle != 0)

	var landforms := PackedByteArray()
	landforms.resize(CELL_COUNT)
	landforms.fill(4)
	var vegetation := PackedByteArray()
	vegetation.resize(CELL_COUNT)
	vegetation.fill(6)
	var zeros := PackedByteArray()
	zeros.resize(CELL_COUNT)
	var topology: Dictionary = country.capture_district_topology(
		_line_neighbors(), landforms, vegetation, zeros, zeros)
	_expect("district topology captures", bool(topology.get("ok", false)))

	var day0: Dictionary = ext.run_country_slice({"day_index": 0})
	_expect("day 0 baseline commits", bool(day0.get("ok", false)))
	var capital_did := int(ext.get_country_cell_district_info(0).get("district_id", -1))
	_expect("capital district exists", capital_did > 0)
	_expect("pre-growth cell 2 stays independent",
		int(ext.get_country_cell_district_info(2).get("district_id", -1)) == -1)

	var request_id := modifiers.queue_apply(
		&"technology.record_keeping",
		{
			"domain": modifiers.Domain.COUNTRY,
			"scope": modifiers.Scope.ENTITY,
			"entity_handle": handle,
		},
		{"type": 7, "id": 11}, -1, 1, 1)
	_expect("radius modifier queues", request_id > 0)
	var day1_modifier: Dictionary = ext.run_modifier_daily(1)
	_expect("day 1 modifier commits", bool(day1_modifier.get("ok", false)) \
		and int(day1_modifier.get("commands_applied", 0)) == 1)

	var day1: Dictionary = ext.run_country_slice({"day_index": 1})
	_expect("day 1 country slice commits", bool(day1.get("ok", false)))
	var day1_snapshot: Dictionary = ext.get_country_districts_snapshot(handle)
	_expect("same-day modifier does not raise day 1 radius",
		int(day1_snapshot.get("district_radius_cost", 0)) == 25)
	_expect("same-day modifier does not auto-claim",
		int(ext.get_country_cell_district_info(2).get("district_id", -1)) == -1)

	var day2: Dictionary = ext.run_country_slice({"day_index": 2})
	_expect("day 2 country slice commits", bool(day2.get("ok", false)))
	var day2_snapshot: Dictionary = ext.get_country_districts_snapshot(handle)
	_expect("next day frozen modifier raises radius",
		int(day2_snapshot.get("district_radius_cost", 0)) == 45)
	_expect("next day growth claims cell 2",
		int(ext.get_country_cell_district_info(2).get("district_id", -1)) == capital_did)
	_expect("growth stays within the expanded radius",
		int(ext.get_country_cell_district_info(3).get("district_id", -1)) == -1)


func _line_neighbors() -> PackedInt32Array:
	var neighbors := PackedInt32Array()
	neighbors.resize(CELL_COUNT * 6)
	neighbors.fill(-1)
	for cell in range(CELL_COUNT):
		if cell + 1 < CELL_COUNT:
			neighbors[cell * 6] = cell + 1
		if cell > 0:
			neighbors[cell * 6 + 3] = cell - 1
	return neighbors


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	printerr("[FAIL] %s" % label)
