extends SceneTree

const CouncilRoutes = preload("res://scripts/ui/council/council_routes.gd")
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
	func profession_display_name(pid: StringName) -> String:
		return "佃农" if String(pid) == "peasant" else String(pid)


class MockCountry:
	extends RefCounted
	func native_catalog() -> Dictionary:
		return {"technology_display_names": ["石器", "农耕", "战团组织"]}


class MockPlayer:
	extends RefCounted
	var _economy_facade := MockEconomy.new()
	var _country_facade := MockCountry.new()


class MockMap:
	extends MapData
	var total := 20
	func _init() -> void:
		super(4, 5)
	func cell_count() -> int:
		return total
	func cell_at(_index: int) -> HexCell:
		return null


class MockDiplomacyWorkspace:
	extends DiplomacyWorkspace
	var focused_handle := 0
	var selected_tab := ""
	func focus_country(country_handle: int, _country_slot: int = -1) -> void:
		focused_handle = country_handle
	func select_tab(tab_id: String) -> void:
		selected_tab = tab_id


class MockCountryPanel:
	extends CountryPanel
	var panel_open := false
	func is_panel_open() -> bool:
		return panel_open


class MockRightPanel:
	extends InspectorPanel
	var closed_detail := false
	var selected_segment := ""
	func close_detail(_notify: bool = true) -> void:
		closed_detail = true
	func select_economy_segment(segment_id: String) -> void:
		selected_segment = segment_id


class MockRouteUI:
	extends GameUIManager
	var opened_section := ""
	var opened_chapter := ""
	var closed_country := false
	func open_country_section(section_id: String, economy_chapter: String = "") -> void:
		opened_section = section_id
		opened_chapter = economy_chapter
	func close_country_panel() -> void:
		closed_country = true
		if _country_panel != null:
			(_country_panel as MockCountryPanel).panel_open = false


class MockRoutePlayer:
	extends PlayerController
	var focused_cell := -1
	var select_calls := 0
	var target_cell_on_select := -1
	var ui_panel: MockRightPanel
	func family_founding_locked() -> bool:
		return false
	func player_confirmation_reason() -> String:
		return ""
	func focus_cell(cell: int) -> void:
		focused_cell = cell
	func select_cell(_cell) -> void:
		select_calls += 1
		if ui_panel != null and target_cell_on_select >= 0:
			ui_panel._cell_index = target_cell_on_select
			ui_panel.visible = true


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

	# Disabling advisor hides hints, bubbles and inline notes without clearing frame data.
	session.set_muted(false)
	session.set_enabled(false)
	check(session.active_hints().is_empty(), "disabled advisor hides active hints")
	check(session.pop_new_bubble_hint().is_empty(), "disabled advisor suppresses bubble pops")
	check(session.technology_note(2).is_empty(), "disabled advisor hides technology_note")
	check(session.industry_note(12, 7).is_empty(), "disabled advisor hides industry_note")
	check(String(session.frame.get("war_status", "")) == "available", "disabled advisor keeps unlock frame intact")
	session.set_enabled(true)
	check(session.active_hints().size() == 1, "re-enabled advisor restores active hints")
	check(session.technology_note(2).contains("军事"), "re-enabled advisor restores technology_note")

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

	# Market route opens local cell detail market segment when cell is valid.
	var route_map := MockMap.new()
	var route_country := MockCountryPanel.new()
	route_country.panel_open = true
	var route_panel := MockRightPanel.new()
	route_panel._cell_index = -1
	route_panel.visible = false
	var route_ui := MockRouteUI.new()
	route_ui._map = route_map
	route_ui._country_panel = route_country
	route_ui._right_panel = route_panel
	var route_player := MockRoutePlayer.new()
	route_player.ui_panel = route_panel
	route_player.target_cell_on_select = 12

	var err_local := CouncilRoutes.locate(route_ui, route_player, "market", 12, 4)
	check(err_local.is_empty(), "market route with valid cell succeeds")
	check(route_ui.opened_section.is_empty(), "market route does not open country economy section")
	check(route_ui.closed_country and not route_country.panel_open, "market route closes country panel first")
	check(route_player.focused_cell == 12 and route_player.select_calls == 1, "market route focuses and selects target cell")
	check(route_panel.closed_detail and route_panel.selected_segment == "market", "market route opens local market segment")

	# Invalid out-of-range cell fails safely without opening country market.
	var err_bad := CouncilRoutes.locate(route_ui, route_player, "market", 99, 4)
	check(not err_bad.is_empty() and route_ui.opened_section.is_empty(), "market route rejects invalid cell")

	# Fallback to country economy-market when no specific cell is supplied.
	var err_national := CouncilRoutes.locate(route_ui, route_player, "market", -1, 4)
	check(err_national.is_empty() and route_ui.opened_section == "economy" and route_ui.opened_chapter == "market", "market route falls back to national market when cell < 0")

	# Resource discovery copy & labels.
	var res_col_hint := {"reason": "resource_colonize", "action": "site", "cell": 42, "city": "洛川", "meta": {"resource_id": "iron_ore", "source": 10, "owned": false, "travel": 6}}
	check(CouncilText.title(player, res_col_hint).contains("铁矿"), "resource_colonize title resolves resource name")
	check(CouncilText.reason(player, res_col_hint).contains("铁矿") and CouncilText.reason(player, res_col_hint).contains("6 天") and CouncilText.reason(player, res_col_hint).contains("开拓"), "resource_colonize reason mentions resource, days and colonization")
	check(CouncilText.bubble(player, res_col_hint).contains("开拓"), "resource_colonize bubble mentions colonization")
	var res_trade_hint := {"reason": "resource_trade", "action": "trade_country", "cell": 88, "subject": 123, "city": "洛川", "meta": {"resource_id": "salt", "source": 10, "owned": true, "owner": 123}}
	check(CouncilText.title(player, res_trade_hint).contains("盐"), "resource_trade title resolves resource name")
	check(CouncilText.reason(player, res_trade_hint).contains("盐") and CouncilText.reason(player, res_trade_hint).contains("贸易"), "resource_trade reason mentions resource and trade")
	check(CouncilText.bubble(player, res_trade_hint).contains("贸易"), "resource_trade bubble mentions trade")
	check(CouncilText.action_label(res_trade_hint) == "去贸易", "trade_country button label")
	check(CouncilText.action_label({"action": "geography"}) == "去查看", "geography button label")

	# trade_country route opens diplomacy, focuses owner country, and selects market tab.
	var route_diplomacy := MockDiplomacyWorkspace.new()
	route_country._diplomacy_workspace = route_diplomacy
	route_ui.opened_section = ""
	route_ui.opened_chapter = ""
	var err_trade_locked := CouncilRoutes.locate(route_ui, route_player, "trade_country", 88, 123)
	check(not err_trade_locked.is_empty() and route_ui.opened_section.is_empty(), "trade_country refuses when diplomacy is locked")
	route_player.panel_access._opened["diplomacy"] = true
	var err_trade := CouncilRoutes.locate(route_ui, route_player, "trade_country", 88, 123)
	check(err_trade.is_empty() and route_ui.opened_section == "diplomacy" and route_diplomacy.focused_handle == 123 and route_diplomacy.selected_tab == "market", "trade_country focuses partner country and market tab")

	# Stratum unrest, investment stalled, price high/low, and export advantage copy.
	var unrest_hint := {"domain": "people", "reason": "stratum_unrest", "action": "population", "cell": 12, "subject": 2, "city": "清河", "meta": {"stage": 3, "org_percent": 72, "profession_id": "peasant"}}
	check(CouncilText.title(player, unrest_hint) == "清河阶层示威", "unrest title shows city and stage")
	check(CouncilText.reason(player, unrest_hint).contains("佃农") and CouncilText.reason(player, unrest_hint).contains("72%"), "unrest reason includes profession and org percent")
	check(CouncilText.bubble(player, unrest_hint).contains("示威"), "unrest bubble mentions stage")
	check(CouncilText.action_label(unrest_hint) == "去安抚", "population button label")
	var inv_hint := {"domain": "money", "reason": "investment_stalled", "action": "industry", "cell": 12, "subject": 9, "meta": {"percent": 75, "blocked_units": 6, "total_units": 8}}
	check(CouncilText.title(player, inv_hint) == "民间投资停滞", "investment_stalled title")
	check(CouncilText.reason(player, inv_hint).contains("75%") and CouncilText.reason(player, inv_hint).contains("利润率不达标"), "investment_stalled reason shows percent and bottleneck")
	check(CouncilText.bubble(player, inv_hint).contains("利润率不达标"), "investment_stalled bubble shows bottleneck")
	var ph_hint := {"domain": "money", "reason": "price_high", "action": "market", "cell": 12, "subject": 4, "city": "清河", "meta": {"percent": 68}}
	check(CouncilText.title(player, ph_hint) == "木材物价过高" and CouncilText.bubble(player, ph_hint).contains("+68%"), "price_high copy")
	var pl_hint := {"domain": "money", "reason": "price_low", "action": "market", "cell": 12, "subject": 4, "city": "清河", "meta": {"percent": 40}}
	check(CouncilText.title(player, pl_hint) == "木材物价过低" and CouncilText.bubble(player, pl_hint).contains("-40%"), "price_low copy")
	var exp_hint := {"domain": "money", "reason": "export_advantage", "action": "trade_country", "cell": 12, "subject": 123, "city": "清河", "meta": {"good": 4, "owner": 123, "spread_percent": 42}}
	check(CouncilText.title(player, exp_hint) == "木材有出口优势" and CouncilText.reason(player, exp_hint).contains("42%") and CouncilText.bubble(player, exp_hint).contains("+42%"), "export_advantage copy")

	# population route closes country panel/detail and selects local population segment.
	route_country.panel_open = true
	route_ui.closed_country = false
	route_panel.closed_detail = false
	route_panel.selected_segment = ""
	var err_pop := CouncilRoutes.locate(route_ui, route_player, "population", 12, 2)
	check(err_pop.is_empty() and route_ui.closed_country and route_panel.closed_detail and route_panel.selected_segment == "population", "population route opens local population segment")

	route_diplomacy.free()
	route_ui.free()
	route_country.free()
	route_panel.free()
	route_player.free()

	quit(0 if failures == 0 else 1)
