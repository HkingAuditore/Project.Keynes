extends "res://tests/support/runtime_narrative_scenario.gd"

## 五年外交观察：来使频率、签撕间隔、战争与好感的关系、日耗时、逐日一致性。
##   PK_SEED=20260727 PK_DAYS=1825 PK_NATIONS=8 godot --headless --path … -s res://tests/probes/diplomacy_five_year_probe.gd

var _offers := {}
var _signed := {}
var _wars := {}
var _peak := 0
var _all_wars := {}
var _by_opinion := {}
var _treaties := {}
var _acted := {}


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var days := int(OS.get_environment("PK_DAYS")) if OS.has_environment("PK_DAYS") else 1825
	# 默认新局的地图与国家数，不用测试专用的大图。
	var config := NewGameConfig.create_default()
	config.base.initial_seed = int(OS.get_environment("PK_SEED")) if OS.has_environment("PK_SEED") else SEED
	if OS.has_environment("PK_NATIONS"):
		config.country.foreign_count = int(OS.get_environment("PK_NATIONS"))
	if not await _start_story({}, ["evt.envoy.tribute"], config):
		return _finish()
	var military = story_host.get_generator().get_military_facade()
	var player_slot := story_player & 0xffffffff
	var last_note := {}
	var turn := 0
	var costs := PackedInt64Array()
	var hashes := HashingContext.new()
	hashes.start(HashingContext.HASH_SHA256)
	while story_day < days:
		var started := Time.get_ticks_usec()
		if not await _advance_story(story_day + 1):
			break
		costs.append(Time.get_ticks_usec() - started)
		var offer := story_service.active_offer()
		if not offer.is_empty():
			var kind := String(offer.get("event_id", ""))
			var option := 0
			if String(offer.get("meta", {}).get("kind", "")) == "diplomacy":
				_offers[kind] = int(_offers.get(kind, 0)) + 1
				turn += 1
				option = turn % 2
			_choose_quietly(offer, mini(option, (offer.options as Array).size() - 1))
		var frame: Dictionary = military.country_snapshot(story_player)
		for war in frame.get("wars", []):
			if not _wars.has(int(war.war_id)):
				_wars[int(war.war_id)] = story_day
				print("  war d%d %s->%s join=%s" % [story_day, war.attacker_slot, war.defender_slot, war.join_reason])
		var relations: Dictionary = frame.get("diplomacy", {})
		for slot in relations:
			for row in relations[slot].get("history", []):
				var key := "%d:%d:%d:%d" % [slot, row.day, row.kind, row.detail]
				if last_note.has(key):
					continue
				last_note[key] = true
				var pair := "%d:%d" % [slot, row.detail]
				if int(row.kind) == 1:
					_signed[pair] = int(row.day)
				elif int(row.kind) == 3:
					_expect("no treaty broken within a year of signing", int(row.day) - int(_signed.get(pair, -9999)) >= 365)
				if int(row.kind) in [1, 3, 6, 9, 10, 11]:
					print("  note d%d slot=%d kind=%d detail=%d ours=%s" % [row.day, slot, row.kind, row.detail, row.ours])
		if story_day == 30:
			_meet_neighbour()
		if story_day % 30 == 0:
			_census(military, relations)
		if story_day % 30 == 0:
			hashes.update(story_ext.encode_military_state())
	costs.sort()
	var total := 0
	for kind in _offers:
		if not kind in ["evt.diplomacy.peace", "evt.diplomacy.call_to_arms", "evt.diplomacy.call_to_attack", "evt.diplomacy.expiring"]:
			total += int(_offers[kind])
	print("DIPLOMACY5Y ", JSON.stringify({"seed": config.base.initial_seed, "days": story_day, "offers": _offers,
		"ordinary_per_year": total * 365.0 / maxi(1, story_day), "player_wars": _wars.size(),
		"world_wars": _all_wars.size(), "wars_by_opinion": _by_opinion, "treaties": _treaties, "most_treaties": _peak,
		"ai_acted": _acted.size(),
		"p50_us": costs[costs.size() / 2], "p95_us": costs[costs.size() * 95 / 100],
		"military_hash": hashes.finish().hex_encode().left(16)}))
	_expect("ordinary envoys stay at or below four a year", total <= 4 * maxi(1, ceili(story_day / 365.0)))
	await _close_story()
	_finish()


## 每月一次：全部国家的战争、条约，以及相应的好感。
func _census(military, relations: Dictionary) -> void:
	_treaties = {"open_borders": 0, "non_aggression": 0, "alliance": 0, "embargo": 0, "restricted": 0}
	for slot in relations:
		var frame: Dictionary = military.country_snapshot(int(relations[slot].handle))
		for war in frame.get("wars", []):
			_all_wars[int(war.war_id)] = true
		var peers: Dictionary = frame.get("diplomacy", {})
		var held := 0
		for peer in peers:
			var row: Dictionary = peers[peer]
			var bucket := "warm" if int(row.opinion) >= 60 else ("cold" if int(row.opinion) <= -60 else "between")
			var tally: Array = _by_opinion.get(bucket, [0, 0])
			tally[1] += 1
			if row.get("war_reason", "") == "war_already_active":
				tally[0] += 1
			_by_opinion[bucket] = tally
			for key in ["open_borders", "non_aggression", "alliance"]:
				if bool(row.get(key, false)):
					_treaties[key] += 1
					held += 1
					_acted[slot] = true
			if bool(row.get("embargo_by_us", false)):
				_treaties.embargo += 1
				_acted[slot] = true
			elif int(row.get("tariff_default_bp", 10000)) > 10000:
				_treaties.restricted += 1
				_acted[slot] = true
		_peak = maxi(_peak, held)


## 开局地图上看不到别国。把最近几国边上的荒地划给玩家，等于已经探到那里。
func _meet_neighbour() -> void:
	var map: MapData = story_host.current_map()
	var nearest := {}
	for cell in map.cell_count():
		var owner := int(map.country_slot_arr[cell])
		if owner >= 0 and owner != (story_player & 0xffffffff) \
				and (not nearest.has(owner) or _span(map, cell) < _span(map, nearest[owner])):
			nearest[owner] = cell
	var slots := nearest.keys()
	slots.sort_custom(func(a, b): return _span(map, nearest[a]) < _span(map, nearest[b]))
	var facade = story_host.get_generator().get_country_facade()
	for index in mini(6, slots.size()):
		for direction in 6:
			var near := int(map.neighbor_indices_packed()[nearest[slots[index]] * 6 + direction])
			if near >= 0 and map.is_water_arr[near] == 0 and map.country_slot_arr[near] < 0:
				facade.transfer_territory(near, story_player, story_day + 2, 930001 + index, true)
				print("  meet: slot=%d span=%d" % [slots[index], _span(map, nearest[slots[index]])])
				break


func _span(map: MapData, cell: int) -> int:
	var width := int(map.width)
	var dx := absi(cell % width - story_cell % width)
	return mini(dx, width - dx) + absi(cell / width - story_cell / width)


func _choose_quietly(offer: Dictionary, option: int) -> void:
	story_controller.request_command(&"narrative.choose", {"offer_id": int(offer.offer_id),
		"offer_generation": int(offer.offer_generation), "option_index": maxi(0, option)})
