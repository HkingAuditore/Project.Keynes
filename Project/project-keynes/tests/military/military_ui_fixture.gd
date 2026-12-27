extends RefCounted

## One country at war on two fronts, in the exact shape the executor publishes.
## `day(n)` moves the date and the numbers, never the identities.
const Base := preload("res://tests/military/military_fixture_base.gd")
const Q16 := 65536
const ENEMY := 0x300000003


class Session extends RefCounted:
	var orders: Array = []
	var refuse := ""
	var day := 412

	func get_player_country_handle() -> int:
		return 0x100000000

	func get_country_facade() -> Object:
		return null

	func request_command(id: StringName, args: Dictionary = {}) -> Dictionary:
		orders.append([id, args])
		if not refuse.is_empty():
			return {"ok": false, "message": refuse}
		return {"ok": true, "code": "queued", "message": "", "effective_day": day + 1}


class Places extends RefCounted:
	const NAMES := {1460: "青阳", 1466: "青阳", 1452: "河口", 1204: "云津", 1388: "石门", 977: "白塘", 1502: "赤原东部", 1503: "赤原东部", 1600: "铁湾"}

	func current_map() -> Object:
		return Base.FakeMap.new()

	func region_name_for_cell(cell: int) -> String:
		return NAMES.get(cell, "")

	func get_data_core_world_ext() -> Object:
		return Base.FakeExt.new()

	func get_military_facade() -> Object:
		return null


static func assessment(own: int, enemy: int, known: String, verdict: String, days: Array, factors: Array, attacking := true) -> Dictionary:
	return {"own_heads": own, "own_engaged": own / 2, "enemy_heads_min": enemy, "enemy_known": known, "verdict": verdict,
		"attacking": attacking, "target_cell": 1466 if known != "none" else -1, "days_min": days[0], "days_max": days[1],
		"factors": factors, "own_power": own * 5 / 4, "enemy_power_min": enemy * 13 / 12}


static func corps(id: int, name: String, front: int, heads: int, quota: Array, extra := {}) -> Dictionary:
	var target := 0
	for i in range(1, quota.size(), 2): target += quota[i]
	var row := {"id": id, "country": 0x100000000, "name": name, "front_id": front, "closing": false, "recalling": false,
		"opening": false, "priority": 1, "activity": 3 if front else 0, "order_blockers": [], "actual_heads": heads,
		"target_heads": target, "incoming_heads": 0, "unassigned_heads": target - heads, "returning_heads": 0,
		"fill_status": "short" if target > heads else "full", "fill_days": -1, "organization_q16": int(0.84 * Q16),
		"morale_q16": int(0.71 * Q16), "supply_q16": int(0.8 * Q16), "ration_q16": int(0.82 * Q16),
		"pay_ratio_q16": Q16, "arrived_30": 180, "losses_30": 310, "paid_payroll_30": 3700000, "quota_daily_cost": target * 4200,
		"army_handles": [0x100000000 + id], "int_pairs": PackedInt32Array(quota), "actual_pairs": PackedInt64Array(quota),
		"anchor_cell": 1460, "scout_cell": -1, "scouting_heads": 0, "marching_heads": 0, "field_error": "front_command_required",
		"split_error": "front_command_required", "explore_error": "front_command_required", "history": [], "deployments": {},
		"power": heads, "power_full": target * 3 / 2, "power_short_heads": (target - heads) * 3 / 2,
		"power_short_gear": heads / 5, "power_short_condition": heads * 3 / 10}
	row.merge(extra, true)
	return row


static func model(session: Session, war := true) -> Dictionary:
	var out: Dictionary = Base.session_model(Base.FixtureSession.new())
	var places := Places.new()
	out.generator = places
	out.player_controller = session
	out.country_name = "青川"
	out.country_names = {0: "青川", 3: "赤原", 4: "白河", 5: "铁湾国"}
	out.cell_names = {}
	out.military.player_controller = session
	out.military.region_names = {}
	out.military.country_handles = {3: ENEMY, 4: 0x100000004, 5: 0x100000005}
	var snap: Dictionary = out.military.snapshot
	snap.published_day = session.day
	snap.rally_cells = PackedInt32Array([1460, 1466, 1452])
	snap.fronts[0].last_battle = {"cell": 1460, "days_ago": 1, "won": true, "our_losses": 120,
		"enemy_losses": 370, "delta_q16": 8192}
	snap.war_summaries = [{"war_id": 3, "days": 89, "enemy_slot": 4, "end_day": 309, "losses": 740,
		"joined": 180, "spending": 32800000, "consumed": 530000, "gained": 1, "lost": 0,
		"cash_in": 3000000, "cash_out": 0, "due_in": 5000000, "due_out": 0, "goods_in": 0,
		"goods_out": 0, "aim": 1, "aim_value": 1460, "pending": 0, "unconfirmed": false, "achieved": true}]
	snap.fronts[0].merge({"objective_candidates": PackedInt32Array([1460, 1466]), "objective": -1, "order": 1,
		"assessment": assessment(4200, 3600, "partial", "ahead", [18, 26], [
			{"code": "fort", "effect_bp": 2500, "ours": false}, {"code": "condition", "effect_bp": -1200, "ours": true}])}, true)
	snap.fronts[0].supply_flow = [{"class_id": 0, "daily_need": 900, "fulfilled": 740, "requested": 900, "local_orders": 620,
		"remaining": 280, "reasons": {"market": 200, "transport": 80}},
		{"class_id": 2, "daily_need": 100, "fulfilled": 60, "requested": 100, "local_orders": 40, "remaining": 60, "reasons": {"funds": 60}}]
	snap.fronts[1].merge({"objective_candidates": PackedInt32Array([1452]), "objective": -1, "order": 0, "supply_flow": [],
		"assessment": assessment(0, 0, "none", "unknown", [-1, -1], [], false)}, true)
	var ready := {"status": "ready", "days": 6, "daily_cost": 756, "daily_rations": 1900, "ration_delta": 18}
	snap.corps = [
		corps(101, "第一军团", 31, 4200, [2, 4000, 4, 800, 6, 200], {"deployments": {32: ready.merged({"days": 4}, true)}}),
		corps(102, "第二军团", 0, 1800, [1, 1500, 4, 500], {"deployments": {31: ready, 32: ready.merged({"days": 9}, true)}}),
		corps(103, "青川河谷联合远征军预备第三军团", 0, 900, [0, 1500], {"deployments": {31: {"status": "route"}, 32: ready}})]
	snap.corps[0].actual_pairs = PackedInt64Array([2, 3600, 4, 600])
	snap.corps[0].merge({"fill_status": "marching", "fill_days": 6, "incoming_heads": 800, "unassigned_heads": 0}, true)
	snap.target_value = 0  # This fixture exercises automatic corps staffing.
	snap.mobilization_preview = []
	for row in [[18000, 0], [22500, 3860], [27000, 8360], [36000, 17360]]:
		snap.mobilization_preview.append({"target": row[0], "recruits": row[1], "employed": row[1] / 3, "release": 0, "field_limit": row[0],
			"daily_cost_delta": row[1] * 4200, "ration_delta": row[1], "training_days": 16, "cash_short": row[1] > 9000,
			"ration_short": row[1] > 5000, "posts_short": row[1] > 5000})
	snap.reserve_coverage = [{"class_id": 0, "daily_need": 900, "fulfilled": 740, "weakest_cell": 1460, "least_days": 2, "remaining": 1800},
		{"class_id": 2, "daily_need": 100, "fulfilled": 60, "weakest_cell": 1460, "least_days": 6, "remaining": 600},
		{"class_id": 1, "daily_need": 80, "fulfilled": 80, "weakest_cell": 1204, "least_days": 21, "remaining": 1680}]
	snap.reserve_target_days = 10
	snap.open_front_options = [
		{"segment_id": (7 << 32) | 1502, "war_id": 7, "coastal": true, "cells": PackedInt32Array([1502, 1503]), "enemy_heads_min": 400,
			"enemy_known": "partial", "corps": [
				{"corps_id": 102, "status": "ready", "days": 14, "landing": 1502, "loss_bp": 60, "supply_bp": 7100},
				{"corps_id": 103, "status": "planning", "days": -1, "landing": -1, "loss_bp": 0, "supply_bp": -1}]},
		{"segment_id": (7 << 32) | 1600, "war_id": 7, "coastal": false, "cells": PackedInt32Array([1600]), "enemy_heads_min": 0,
			"enemy_known": "none", "corps": [
				{"corps_id": 102, "status": "route", "days": -1, "landing": -1, "loss_bp": 0, "supply_bp": -1},
				{"corps_id": 103, "status": "ready", "days": 9, "landing": 1600, "loss_bp": 0, "supply_bp": 8800}]}]
	snap.neighbor_outlooks = {3: {"enemy_heads_min": 1200, "enemy_known": "partial", "verdict": "ahead"},
		5: {"enemy_heads_min": 9000, "enemy_known": "partial", "verdict": "weak"}}
	snap.diplomacy = {3: {"opinion": -30}, 4: {"opinion": 5}, 5: {"opinion": -70}}
	if not war:
		snap.wars = []
		snap.fronts = []
		snap.front_alerts = []
		snap.front_edge_keys = PackedInt32Array()
		snap.front_edge_progress = PackedByteArray()
		snap.front_edge_wars = PackedInt32Array()
		snap.front_edge_ids = PackedInt64Array()
		snap.open_front_options = []
		snap.corps[0].front_id = 0
		snap.corps[0].activity = 0
		var rows := []
		for row in [[3, ENEMY, true, "", -1], [4, 0x100000004, false, "war_truce_active", 900], [5, 0x100000005, true, "", -1]]:
			rows.append({"slot": row[0], "handle": row[1], "capital_cell": -1, "cells": 20 - row[0], "adjoining": true,
				"war": false, "truce_until": row[4], "can_declare": row[2], "reason": row[3]})
		snap.declarations.rows = rows
	snap.declarations.published_day = session.day
	return out


## The next publication: same objects, moved numbers.
static func advance(session: Session, war := true) -> Dictionary:
	session.day += 1
	var out := model(session, war)
	var snap: Dictionary = out.military.snapshot
	snap.soldiers_total += session.day % 97
	for row in snap.corps:
		row.actual_heads -= session.day % 7
	for line in snap.fronts:
		line.assessment.enemy_heads_min += session.day % 11
	return out
