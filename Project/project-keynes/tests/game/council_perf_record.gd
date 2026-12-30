extends "res://tests/game/headless_perf_record.gd"

var _realm_test_ok := false
var _extra_land := 0
var _realm := 0
var _setup_ok := true
var _economy
var _founder_index := -1
var _observed_adviser := false

func _opening_population(map: MapData, economy, start_report: Dictionary) -> int:
	_economy = economy
	return super._opening_population(map, economy, start_report)

func _run() -> int:
	var config := _arguments()
	var value := str(config.get("council_land", "0"))
	if not value.is_valid_int() or int(value) < 0 or int(value) > 128: return 2
	_extra_land = int(value)
	var candidate := str(config.get("council_founder", "-1"))
	if not candidate.is_valid_int() or int(candidate) < -1 or int(candidate) > 2: return 2
	_founder_index = int(candidate)
	# The production recorder samples the final day via this hook too.
	if OS.get_environment("PK_HEADLESS_TECH_EVERY").is_empty(): OS.set_environment("PK_HEADLESS_TECH_EVERY", "365")
	var status := await super._run()
	if status != 0: return status
	return 0 if _setup_ok and _realm_test_ok and (_founder_index < 0 or _observed_adviser) else 10

# Optional day-one input for the benchmark only. A resident must actually
# take office. The default run with no player decision remains comparable.
func _choose_founder(capital: int) -> bool:
	# Subscribe at the paused start. Do not let the visibility of an offer on
	# a particular render frame decide which simulated day gets the input.
	var deadline := Time.get_ticks_usec() + 60000000
	var choices: Dictionary = _economy.family_founding_offers()
	while choices.get("read_view_pending", false) and Time.get_ticks_usec() < deadline:
		await process_frame
		choices = _economy.family_founding_offers()
	for offer in choices.get("offers", []):
		if offer.get("cell", -1) != capital or not offer.get("player_choice", false): continue
		if offer.get("status") != "OPEN" or offer.get("candidates", []).size() <= _founder_index: continue
		var reply: Dictionary = _economy.submit_family_founding_choice(offer.offer_id, offer.generation, _founder_index, 1, 1001)
		print("[council/founder] offer=", offer.offer_id, " choice=", _founder_index, " reply=", reply)
		return reply.get("ok", false) and reply.get("effective_day", -1) == 1
	push_error("[council/founder] no player offer at %d (%s)" % [capital, choices.get("reason", "no candidate")])
	return false

func _country_cells_for_handles(map: MapData, country, handles: PackedInt64Array) -> PackedInt32Array:
	var starting := super._country_cells_for_handles(map, country, handles)
	if _founder_index >= 0 and not await _choose_founder(starting[0]):
		_setup_ok = false
		return starting
	if _extra_land == 0: return starting
	# Optional deterministic scale fixture. Only neutral land is transferred,
	# through ordinary country packets, before the warm-up days.
	var requests: Array[Dictionary] = []
	_realm = handles[0]
	for cell in map.cell_count():
		if MapData.terrain_is_water(map.cell_at(cell).terrain) or int(country.cell_summary(cell).get("country_handle", 0)) != 0: continue
		# Empty territories revert to neutral. Supply residents via the fixture API.
		var placed: Dictionary = _economy.gm_set_cell_population(cell, 40, "set", 1, 20000 + requests.size())
		if not placed.get("ok", false):
			push_error("Population setup rejected " + str(placed))
			_setup_ok = false
			return starting
		requests.append({"opcode":CountryFacade.Opcode.TRANSFER_TERRITORY, "target_handle":_realm,
			"cell":cell, "effective_day":1, "sequence":10000 + requests.size()})
		if requests.size() == _extra_land: break
	_setup_ok = requests.size() == _extra_land and country.submit(requests).get("ok", false)
	if not _setup_ok: push_error("Scale fixture could not submit the requested neutral land")
	return starting

# Use the production benchmark and its existing diagnostic sampling points.
# PK_HEADLESS_TECH_EVERY=365 prints a yearly size, plus the actual final day.
func _print_country_technology(day: int, country, handles: PackedInt64Array, generator) -> void:
	super._print_country_technology(day, country, handles, generator)
	if country == null: return
	var data := preload("res://scripts/country/council_session.gd").capture(country)
	var owner := int(data.get("country", 0))
	if owner <= 0:
		push_error("Benchmark has no player-owned council")
		return
	var realm: Dictionary = country.snapshot(owner)
	if _founder_index >= 0:
		# Results and office holder must come from one publication, even if
		# the executor has already advanced since the archive size sample.
		var frame: Dictionary = country.world_ext().get_council_snapshot()
		var chosen: bool = frame.get("records", []).any(func(row): return row.kind == "family" and row.status == "founded" and row.get("choice", -1) == _founder_index)
		var officer: Dictionary = frame.get("state", {})
		_observed_adviser = _observed_adviser or (frame.get("country", 0) == owner and chosen and not officer.is_empty())
		print("[council/office] day=", frame.get("day", -1), " founder=", chosen, " state=", officer.get("stable_id", 0))
		if day == -1 and not _observed_adviser: push_error("[council/office] no serving adviser observed after the choice")
	_realm_test_ok = (_extra_land == 0 or owner == _realm) and int(realm.get("territory_count", -1)) >= 1 + _extra_land
	if not _realm_test_ok: push_error("Scale fixture did not reach the requested territory count")
	print("[council/scale] day=%d countries=%d territories=%d people=%d decisions=%d years=%d bytes=%d" % [
		data.day, handles.size(), int(realm.get("territory_count", -1)), data.people.size(),
		data.records.size(), data.summaries.size(), var_to_bytes(data).size()])
