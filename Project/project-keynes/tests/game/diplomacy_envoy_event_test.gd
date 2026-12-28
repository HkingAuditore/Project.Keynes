extends "res://tests/support/runtime_narrative_scenario.gd"

## 真实会话：他国提议 → 来使事件 → 玩家经正式入口答复 → 后台签约。
## 覆盖去重、默认项不作承诺、送礼付款、战争求和、存读档继续。
##   godot --headless --path Project/project-keynes -s res://tests/game/diplomacy_envoy_event_test.gd

const Q := 65536
var _military
var _other := 0


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var directory := ProjectSettings.globalize_path("user://test_diplomacy_envoys_%d" % OS.get_process_id())
	OS.set_environment("PK_SAVE_DIR", directory)
	# 只留一个不会自然触发的故事，画面里只剩外交。
	if not await _start_story({}, ["evt.envoy.tribute"]):
		return _finish()
	await _treaty_accepted()
	await _treaty_refused_and_deduplicated()
	await _gift_received()
	await _automatic_never_commits()
	await _peace_offer()
	await _paid_treaty_by_player()
	await _close_story()
	_finish()


func _treaty_accepted() -> void:
	_military = story_host.get_generator().get_military_facade()
	await _advance_story(2)
	for cell in story_host.current_map().cell_count():
		var handle := int(story_ext.get_country_cell_summary(cell).get("country_handle", 0))
		if handle != 0 and handle != story_player:
			_other = handle
			break
	_expect("a foreign country exists", _other != 0)
	_order(_other, "diplomacy.open_borders", {"enabled": true})
	await _advance_story(4)
	var offer := _envoy()
	_expect("a proposal becomes one envoy event: %s" % offer.get("event_id"),
		offer.get("event_id") == "evt.diplomacy.open_borders")
	_expect("the text names the country and fills every blank", _complete(offer))
	_expect("the default choice is refusal", int(offer.get("default_option_index", -1)) == 1)
	_expect("roster counts the envoy", int(_relation().envoys) == 1 and not bool(_relation().open_borders))
	_expect("pending offer is not an active treaty", not _relation().get("treaty_partners", {}).has(story_player & 0xffffffff))
	_choose_story(0)
	await _advance_story(6)
	_expect("accepting signs the treaty", bool(_relation().open_borders) and int(_relation().envoys) == 0)
	_expect("partner list includes open borders without alliance",
		_relation().get("treaty_partners", {}).get(story_player & 0xffffffff, []) == [1])
	var record: Dictionary = _story_records()[0]
	_expect("the answer enters the chronicle", record.event_id == "evt.diplomacy.open_borders"
		and int(record.chosen_option_index) == 0 and not record.has("effect_failures"))
	_expect("both sides see the dealing", (_relation().history as Array).size() >= 1 and int(_relation().history[0].kind) == 1)


func _treaty_refused_and_deduplicated() -> void:
	_order(_other, "diplomacy.non_aggression", {"enabled": true})
	await _advance_story(8)
	var first := int(_envoy().get("offer_id", 0))
	_order(_other, "diplomacy.non_aggression", {"enabled": true})
	await _advance_story(11)
	_expect("a waiting envoy is not announced twice", first > 0 and int(_envoy().get("offer_id", 0)) == first
		and not _queued())
	_choose_story(1)
	await _advance_story(13)
	_expect("refusing signs nothing", not bool(_relation().non_aggression) and int(_relation().envoys) == 0 and _envoy().is_empty())
	_expect("refusal leaves only open borders", _relation().get("treaty_partners", {}).get(story_player & 0xffffffff, []) == [1])


func _gift_received() -> void:
	# 开局没有税收，礼金只能来自已有收入；没有收入时后台应明确拒绝。
	var reason := String(_relation().gift_reason)
	var before := int(_relation().our_opinion)
	_order(_other, "diplomacy.send_gift", {"count": 2})
	await _advance_story(15)
	var offer := _envoy()
	print("  gift: our reason=%s costs=%s offer=%s" % [reason, _relation().gift_costs, offer.get("event_id")])
	if offer.is_empty():
		return
	_choose_story(0)
	await _advance_story(20)
	_expect("a received gift raises our opinion once paid", int(_relation().our_opinion) > before)


func _automatic_never_commits() -> void:
	story_service.update_event_pause_mask(255 & ~2)
	await _advance_story(story_day + 2)
	_order(_other, "diplomacy.alliance", {"enabled": true})
	await _advance_story(story_day + 5)
	_expect("with the pause off, no alliance is made for the player",
		not bool(_relation().alliance) and int(_relation().envoys) == 0)
	story_service.update_event_pause_mask(255)
	await _advance_story(story_day + 2)


func _peace_offer() -> void:
	_military.declare_war_forced(_other, story_player)
	await _advance_story(story_day + 2)
	if _is_war_notice(story_service.active_offer()):
		_expect("the declaration names the attacker", _complete(story_service.active_offer()))
		_choose_story(0)
		await _advance_story(story_day + 2)
	var wars: Array = _military.country_snapshot(story_player).wars
	_expect("war clears former treaty partner", not _relation().get("treaty_partners", {}).has(story_player & 0xffffffff))
	_expect("war is on", wars.size() == 1)
	if wars.size() != 1:
		return
	_expect("a peaceable treaty ended with the war", not bool(_relation().open_borders))
	var war := int(wars[0].war_id)
	_military.submit([{"op": "peace.propose", "country": _other, "other": war, "terms": [{"kind": "white"}]}])
	# 求和必须等玩家答复：事件一出现，后台就停在那一天。
	while _envoy().is_empty() and await _advance_story(story_day + 1):
		pass
	var offer := _envoy()
	_expect("an enemy offer waits for the player: %s" % offer.get("event_id"), offer.get("event_id") == "evt.diplomacy.peace"
		and bool(offer.meta.mandatory) and _complete(offer))
	if offer.is_empty():
		return
	_choose_story(0)
	await _advance_story(story_day + 2)
	_expect("accepting ends the war", _military.country_snapshot(story_player).wars.is_empty()
		and int(_military.country_snapshot(story_player).truces.size()) == 1)


func _paid_treaty_by_player() -> void:
	var price := int(_relation().accept_non_aggression.get("cash_to_balance", -1))
	var items := [{"kind": "treaty", "side": 0, "treaty": 2}]
	var quote: Dictionary = _military.evaluate_diplomacy_trade(story_player, _other, items)
	_expect("treaty row and trade table quote the same cash", price > 0 and quote.get("cash_to_balance") == price)
	items.append({"kind": "cash", "side": 0, "amount_q16": price})
	var preview: Dictionary = _military.evaluate_diplomacy_trade(story_player, _other, items)
	_expect("exact quote is accepted before the next tax observation", bool(preview.accepted))
	var receipt: Dictionary = _military.submit([{"op": "diplomacy.propose_trade", "country": story_player,
		"other": _other, "items": items, "caller_sequence": 7001}])
	_expect("the priced treaty is admitted: %s" % [receipt], bool(receipt.get("ok", false)))
	await _advance_story(story_day + 3)
	_expect("a quoted price is enough", price > 0 and bool(_relation().non_aggression))


# ── 工具 ──

func _order(country: int, op: String, extra: Dictionary) -> void:
	var row := {"op": op, "country": country, "other": story_player}
	row.merge(extra)
	var receipt: Dictionary = _military.submit([row])
	_expect("%s leaves the foreign capital" % op, bool(receipt.get("ok", false)))


func _relation() -> Dictionary:
	return _military.country_snapshot(story_player).diplomacy[_other & 0xffffffff]


func _envoy() -> Dictionary:
	var offer := story_service.active_offer()
	return offer if String(offer.get("meta", {}).get("kind", "")) == "diplomacy" else {}


func _queued() -> bool:
	return story_service.ready_queue().any(func(row): return String(row.get("meta", {}).get("kind", "")) == "diplomacy")


static func _is_war_notice(offer: Dictionary) -> bool:
	return String(offer.get("meta", {}).get("kind", "")) == "war_declared"


static func _complete(offer: Dictionary) -> bool:
	var text := str(offer.get("title", "")) + str(offer.get("body_text", ""))
	for option in offer.get("options", []):
		text += str(option.get("text", "")) + str(option.get("outcomes", []))
	return not String(offer.get("body_text", "")).is_empty() and RegEx.create_from_string("\\{[a-z_]+\\}").search(text) == null
