extends SceneTree

const CouncilSession = preload("res://scripts/country/council_session.gd")
const CouncilText = preload("res://scripts/ui/council/council_text.gd")
const Reader = preload("res://scripts/game/save_container_reader.gd")

var failures := 0


class MockEconomy:
	extends RefCounted
	func building_display_name(id: int) -> String:
		return "学院" if id == 9 else "伐木场"
	func good_display_name(id: int) -> String:
		return "木材" if id == 4 else "粮食"


class MockCountry:
	extends RefCounted
	func native_catalog() -> Dictionary:
		return {"technology_display_names": ["石器", "农耕", "战团组织"]}


class MockPlayer:
	extends RefCounted
	var _economy_facade := MockEconomy.new()
	var _country_facade := MockCountry.new()


func _init() -> void:
	call_deferred("_run")


func check(value: bool, label: String) -> void:
	print("[PASS] " if value else "[FAIL] ", label)
	if not value:
		failures += 1


func _run() -> void:
	var player := MockPlayer.new()
	var session := CouncilSession.new()
	session._handle = 7

	var frame := {
		"country": 7,
		"day": 10,
		"year_length": 365,
		"politics": false,
		"military": false,
		"diplomacy": false,
		"war_status": "available",
		"hints": [
			{"id": "era:reward", "domain": "era", "priority": 100, "reason": "reward", "action": "era", "cell": -1, "subject": -1, "city": "洛川"},
			{"id": "science:war", "domain": "science", "priority": 90, "reason": "war_available", "action": "technology", "cell": -1, "subject": 2},
			{"id": "money:shortage:4", "domain": "money", "priority": 75, "reason": "shortage", "action": "market", "cell": 12, "subject": 4, "city": "清河", "meta": {"percent": 38}, "speaker": {"person": "林知远", "family": "清河林氏"}},
		],
		"tech_picks": {"war_tech": 2, "war_status": "available", "recommended": PackedInt32Array([2, 1])},
		"industry_picks": {"cell": 12, "employment_type": 7, "finance_type": 7},
	}

	session.accept(frame)
	check(session.active_hints().size() == 3, "session exposes all 3 active hints")
	var first_bubble: Dictionary = session.pop_new_bubble_hint()
	check(String(first_bubble.get("id", "")) == "era:reward", "bubble pops highest priority unannounced hint")
	check(CouncilText.bubble(player, first_bubble).length() <= 16, "bubble text stays concise (<= 16 chars)")
	check(CouncilText.title(player, frame.hints[2]) == "木材紧缺", "shortage title resolves good name")
	check(CouncilText.reason(player, frame.hints[2]).contains("38%") and CouncilText.reason(player, frame.hints[2]).contains("清河"), "shortage reason includes city and unmet percent")
	check(CouncilText.speaker_label(player, frame.hints[2]) == "清河林氏 · 林知远 进言", "speaker_label shows family and person name")
	check(CouncilText.speaker_label(player, frame.hints[0]) == "洛川长老 进言", "speaker_label falls back cleanly with city name")

	session.dismiss("era:reward")
	check(session.active_hints().size() == 2, "dismiss hides hint until condition clears")
	check(String(session.active_hints()[0].get("id", "")) == "science:war", "next hint moves to top after dismiss")

	# Clearing the condition prunes the dismissed id so a future recurrence can notify again.
	var day11 := frame.duplicate(true)
	day11["day"] = 11
	day11["hints"] = [frame.hints[1]]
	session.accept(day11)
	check(not session.dismissed.has("era:reward"), "cleared condition is pruned from dismissed set")

	# Mute suppresses bubble pops while keeping active_hints available for manual inspection.
	session.set_muted(true)
	var day12 := frame.duplicate(true)
	day12["day"] = 12
	day12["hints"] = [frame.hints[0]]
	session.accept(day12)
	check(session.pop_new_bubble_hint().is_empty(), "muted session does not pop bubbles")
	check(session.active_hints().size() == 1, "muted session still exposes hints in popover")

	# In-place notes for Technology & Industry views.
	check(session.technology_note(2).contains("军事"), "technology_note highlights war_bands")
	check(session.technology_note(1).contains("推荐"), "technology_note highlights recommended tech")
	check(session.industry_note(12, 7).contains("增岗多") and session.industry_note(12, 7).contains("花钱少"), "industry_note combines tags")
	check(session.industry_note(99, 7).is_empty(), "industry_note stays scoped to capital cell")

	# Copy & action reachability checks (no meta-unlock phrasing, macro+micro unemployment copy).
	var second_hint := {"reason": "second", "action": "site", "city": "洛川", "meta": {"source": 0, "travel": 12}}
	var second_text := CouncilText.reason(player, second_hint)
	check(not second_text.contains("就能开政务") and second_text.contains("12"), "second settlement copy avoids meta unlock phrasing")
	var ready_text := CouncilText.reason(player, {"reason": "ready", "action": "era"})
	check(not ready_text.contains("攒够条件"), "ready copy avoids meta condition phrasing")
	var expand_hint := {"reason": "expand_industry", "action": "build_pick", "subject": 3, "city": "尼特拉", "meta": {"unemployed": 13, "jobs": 40, "seats": 6, "shortage_good": 4, "shortage_percent": 22}}
	var expand_text := CouncilText.reason(player, expand_hint)
	check(expand_text.contains("13") and expand_text.contains("40") and expand_text.contains("6") and expand_text.contains("22%") and expand_text.contains("木材"), "expand copy combines macro and micro data")
	check(CouncilText.action_label({"action": "build_pick"}) == "去建造", "build_pick button label")
	check(CouncilText.action_label({"action": "buildings"}) == "看建筑", "buildings button label is read-only")
	check(CouncilText.action_label({"action": "industry"}) == "看产业", "industry button label")
	var restricted_no_dip := CouncilText.reason(player, {"reason": "unemployed_restricted", "action": "industry", "city": "尼特拉", "meta": {"unemployed": 15, "jobs": 30}})
	check(restricted_no_dip.contains("减税") and restricted_no_dip.contains("内需") and not restricted_no_dip.contains("外销"), "restricted copy suggests tax/domestic demand without diplomacy")
	var restricted_dip := CouncilText.reason(player, {"reason": "unemployed_restricted", "action": "industry", "city": "尼特拉", "meta": {"unemployed": 15, "jobs": 30, "has_diplomacy": true}})
	check(restricted_dip.contains("减税") and restricted_dip.contains("外销"), "restricted copy adds exports when diplomacy is available")

	# Legacy save headers carrying a deprecated pkad provider/section are accepted cleanly.
	var zero_sha := "0".repeat(64)
	var legacy_header := {
		"magic": Reader.MAGIC,
		"format_version": Reader.FORMAT_VERSION,
		"day": 5,
		"width": 10,
		"height": 10,
		"seed": 1,
		"provider_manifest": [
			{"provider_id": "pkcn", "schema_version": 22, "sections": ["pkcn"]},
			{"provider_id": "pkad", "schema_version": 4, "sections": ["pkad"]},
		],
		"sections": [
			{"id": "pkcn", "offset": 0, "length": 4, "uncompressed_length": 4, "sha256": zero_sha},
			{"id": "pkad", "offset": 4, "length": 4, "uncompressed_length": 4, "sha256": zero_sha},
		],
	}
	check(bool(Reader.validate_header(legacy_header, 8).get("ok", false)), "legacy pkad section header is tolerated")

	quit(0 if failures == 0 else 1)
