extends "res://tests/runtime/military_campaign_opening_test.gd"

const Neighbors := preload("res://scripts/ui/components/military/military_neighbors_panel.gd")
const ISSUER := 4294967296
const TARGET := 4294967297
var _vm := MilitaryViewModel.new()
var _selected_war := 0
var _truce_queries := 0


func military_truce_until(_slot: int) -> int:
	_truce_queries += 1
	return 999


func _declare_row(id: int) -> Dictionary:
	for row in _vm.war_model(0).declare:
		if row.id == id:
			return row
	return {}


func _bind_declarations(snap: Dictionary) -> void:
	_vm.configure({"country_names": {1: "东邻", 2: "南邻"}, "military": {
		"available": true, "country_handle": ISSUER, "snapshot": snap, "player_controller": self}})


func _check_projection() -> void:
	var row := {"slot": 1, "handle": TARGET, "cells": 3, "capital_cell": 9, "war": false,
		"truce_until": -1, "can_declare": true, "reason": ""}
	var publication := {"country": ISSUER, "published_day": 8, "published_revision": 6, "rows": [row]}
	var snap := {"country": ISSUER, "country_slot": 0, "published_day": 8, "published_revision": 6,
		"soldiers": 0, "soldiers_total": 0, "wars": [], "truces": {1: 999}, "declarations": publication}
	_bind_declarations(snap)
	var allowed := _declare_row(TARGET)
	_expect("published approval overrides display counts and stale truce, without a map",
		allowed.get("can_declare") == true and allowed.handle == TARGET and allowed.cells == 3)
	var panel := Neighbors.new()
	root.add_child(panel)
	panel.submit = func(_id, _args): return {"ok": true}
	panel.refresh(_vm)
	if not allowed.is_empty():
		panel._picked = TARGET
		panel.refresh(_vm)
		_expect("the declaration card opens from the published row", panel._card.visible)
		allowed.can_declare = false
		_expect("projection never aliases publication", row.can_declare)
	snap.soldiers = 500
	snap.truces = {}
	row.can_declare = false
	row.reason = "后台拒绝：目标已变化"
	_bind_declarations(snap)
	panel.refresh(_vm)
	var denied := _declare_row(TARGET)
	_expect("refusal retained and stale selection closed", denied.get("can_declare") == false
		and denied.reason == row.reason and not panel._card.visible)
	panel.free()
	row.reason = "war_truce_active"
	row.truce_until = 23
	_expect("only format the published truce date", _declare_row(TARGET).get("reason") == "停战至%s" % WorldClock.date_text_for_day(23))
	row.reason = "war_already_active"
	row.war = true
	row.truce_until = -1
	_expect("published war refusal without local war rows", _declare_row(TARGET).get("reason") == "正在交战")
	row.war = false
	row.reason = "war_bad_opponent"
	row.handle = 0
	var unavailable := _declare_row(-2)
	_expect("unaddressable target retains admission error", unavailable.get("reason_code") == "war_bad_opponent"
		and unavailable.reason == "暂时无法对这个国家宣战" and not unavailable.can_declare)
	row.handle = TARGET
	for field in ["country", "published_day", "published_revision"]:
		var stale := snap.duplicate(true)
		stale.declarations[field] += 1
		_bind_declarations(stale)
		_expect("reject foreign or stale " + field, _vm.declare_candidates().is_empty())
	for bad in [null, {}, row.merged({"can_declare": "true"}, true), row.merged({"can_declare": true}, true),
			row.merged({"slot": 2}, true), row.merged({"handle": ISSUER}, true),
			row.merged({"handle": 0, "can_declare": true, "reason": ""}, true)]:
		publication.rows = [bad]
		_bind_declarations(snap)
		_expect("malformed row never enables an action", _vm.declare_candidates().is_empty())
	publication.rows = [row, row]
	_expect("duplicate identity invalidates list", _vm.declare_candidates().is_empty())
	snap.erase("declarations")
	_bind_declarations(snap)
	_expect("no local eligibility fallback", _vm.declare_candidates().is_empty() and _truce_queries == 0)


func _run() -> void:
	if not _world_fingerprint_precheck():
		_finish()
		return
	_check_projection()
	var result := await _run_world(false, true)
	_expect("declaration publication reached D2", result.get("day") == 2)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var layout := (host as CampaignWorld).opening()
	if not layout.ok:
		return {}
	var military: MilitaryFacade = host.get_generator().get_military_facade()
	var economy: EconomyFacade = host.get_generator().get_economy_facade()
	clock.set_speed(SPEED)
	for day in [1, 2]:
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			return {}
		var snap := military.country_snapshot(layout.player)
		var pub: Dictionary = snap.get("declarations", {})
		_expect("D%d same committed frame" % day, snap.get("published_day") == day and pub.get("published_day") == day
			and pub.get("published_revision") == snap.get("published_revision") and pub.get("country") == layout.player)
		var seen := []
		for entry in pub.get("rows", []):
			seen.append(entry.handle)
			_expect("no standing troops", entry.can_declare == false and entry.reason == "war_no_soldiers")
		_expect("two distinct sovereign targets", seen.size() == 2 and seen.has(layout.enemies[0]) and seen.has(layout.enemies[1]))
		pub.clear()
		var again := military.country_snapshot(layout.player)
		_expect("no mutable alias or observer leakage", again.get("declarations", {}).get("country") == layout.player
			and not military.country_snapshot(layout.enemies[0]).has("declarations")
			and not military.last_daily_report().has("_declarations"))
		clock.current_day = float(day + 1)
	return {"day": 2}
