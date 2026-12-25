extends RefCounted

## Synthetic country publication and session stand-ins shared by the UI tests.
const MONEY := 10000
const Q16 := 65536


static func fixture_model() -> Dictionary:
	var day := 412
	var units := [
		_unit(0, "militia", 0, true, 0, 0.6, 0.7, 1.0, 0, [], ""),
		_unit(1, "bronze_spearmen", 0, false, 0, 1.0, 1.3, 1.0, 20, [[0, 1, 100], [3, 1, 60]],
			"tech.bronze_casting"),
		_unit(2, "legionaries", 0, false, 1, 1.2, 0.8, 1.0, 25, [[1, 1, 100]],
			"tech.military.standing_army"),
		_unit(3, "riflemen", 0, false, 3, 1.5, 1.2, 1.0, 30, [[0, 2, 100], [3, 2, 100]],
			"tech.military.rifled_weapons"),
		_unit(4, "cavalry", 1, false, 1, 1.4, 0.9, 1.8, 40, [[0, 1, 100], [4, 1, 100]],
			"tech.military.mounted_warfare"),
		_unit(5, "heavy_cavalry", 1, false, 2, 2.2, 1.6, 1.5, 60,
			[[0, 3, 100], [3, 3, 100], [4, 2, 100]], "tech.military.heavy_cavalry"),
		_unit(6, "field_artillery", 2, false, 2, 2.0, 0.5, 0.6, 45, [[2, 1, 40]],
			"tech.military.field_artillery"),
		_unit(7, "musketeers", 0, false, 4, 2.4, 1.5, 1.0, 35, [[5, 2, 100], [6, 1, 80]],
			"tech.gunpowder_weapons"),
	]
	# Chinese display copy is what the roster must show; a resolver that falls back
	# to the unit id would print `bronze_spearmen` and fail _check_roster().
	var names := {
		"militia": "民兵", "bronze_spearmen": "青铜矛兵", "legionaries": "军团步兵",
		"riflemen": "步枪兵", "cavalry": "骑兵", "heavy_cavalry": "重装骑兵",
		"field_artillery": "野战炮兵", "musketeers": "火枪兵",
	}
	var unit_tech := {
		"militia": "", "bronze_spearmen": "tech.bronze_casting",
		"legionaries": "tech.military.standing_army",
		"riflemen": "tech.military.rifled_weapons",
		"cavalry": "tech.military.mounted_warfare",
		"heavy_cavalry": "tech.military.heavy_cavalry",
		"field_artillery": "tech.military.field_artillery",
		"musketeers": "tech.gunpowder_weapons",
	}
	var categories := [
		_category(0, "melee", [0, 1, 2, 3], [1, 2, 3, 4]),
		_category(1, "bows", [4, 5], [1, 3]),
		_category(2, "siege", [6], [2]),
		_category(3, "armor", [7, 8, 9], [1, 2, 4]),
		_category(4, "mounts", [10, 11], [1, 3]),
		_category(5, "firearms", [12, 13], [2, 4]),
		_category(6, "ammunition", [14], [1]),
	]
	var category_names := {"melee": "兵器", "bows": "弓箭",
		"siege": "火炮", "armor": "护具", "mounts": "坐骑", "firearms": "火器",
		"ammunition": "弹药"}
	var good_ids := PackedStringArray(["stone_spears", "bronze_weapons", "iron_weapons",
		"steel_blades", "bows", "bows", "siege_engines", "hide_armor", "iron_armor",
		"plate_armor", "horses", "war_chariots", "matchlocks", "flintlocks", "powder_shot"])
	var shares := PackedInt32Array([0, 2500, 1500, 1200, 800, 0, 500, 0])
	var snapshot := {
		"ok": true, "country_slot": 0,
		"soldiers_total": 18640, "soldiers_militia": 6120, "soldiers_trained": 12520,
		"soldiers_garrisoned": 9340, "soldiers_in_armies": 9300, "soldiers_training": 1450,
		"has_policy": true, "target_mode": 0, "target_value": 22000, "effective_target": 22000,
		"levy_enabled": true, "auto_retrain": true, "auto_discharge": false,
		"quality_policy": 0, "wage_mode": 0, "wage_absolute": 0,
		"daily_wage": int(0.42 * MONEY), "soldier_living_cost": int(0.35 * MONEY),
		"procurement_share_bp": 2000, "pay_ratio_30_q16": int(0.82 * Q16),
		"spend_payroll_30": 30 * 4200 * MONEY, "spend_procurement_30": 30 * 2650 * MONEY,
		"spend_upkeep_30": 30 * 880 * MONEY, "per_soldier_cost": int(0.42 * MONEY),
		"post_count": 12000,
		"barracks": [
			_barracks(1204, 5000, 4310, 0, 380, 120, false, false),
			_barracks(1388, 4000, 3120, 600, 260, 80, false, false),
			_barracks(977, 2000, 1910, 0, 0, 0, true, false),
			_barracks(1502, 1000, 0, 0, 0, 0, false, true),
		],
		"training": [
			_training(91, 1204, 0, 3, 600, 30, 22, true, 512),
			_training(92, 1388, 0, 4, 400, 40, 9, true, 256),
			_training(93, 1204, 1, 6, 250, 45, 0, false, 256),
			_training(94, 977, 0, 2, 200, 25, 3, false, 256),
		],
		"wars": [{"war_id": 7, "attacker_slot": 0, "defender_slot": 3, "start_day": 351,
			"score_q16": 27 * Q16, "attacker_losses": 2140, "defender_losses": 3980,
			"fully_occupied": false,
			"score_parts": {"battle": 14 * Q16, "occupation": 9 * Q16, "casualties": 4 * Q16}}],
		"wars_active": 1,
		"convoys": [
			{"id": 501, "good": 14, "qty": 4000, "current_cell": 1210, "dest_cell": 1460,
				"eta_day": day + 3, "risk_q16": int(0.31 * Q16)},
			{"id": 502, "good": 7, "qty": 1200, "current_cell": 1388, "dest_cell": 1452,
				"eta_day": day + 5, "risk_q16": int(0.12 * Q16)},
			{"id": 503, "good": 0, "qty": 900, "current_cell": 1204, "dest_cell": 1388,
				"eta_day": day + 2, "risk_q16": int(0.02 * Q16)},
		],
		"negotiation": {"war_id": 7, "available_points": 27.0},
		"control": {"cells": PackedInt32Array([1466, 1467, 1453]),
			"controller_slots": PackedInt32Array([0, 0, 0])},
		"engagements": [
			{"cell_a": 1460, "cell_b": 1466, "attacker_slot": 0, "defender_slot": 3,
				"progress_q16": int(0.62 * Q16), "start_day": 388, "battle": true,
				"zone_a": "QINGYANG", "zone_b": "QINGYANG"},
			{"cell_a": 1452, "cell_b": 1453, "attacker_slot": 3, "defender_slot": 0,
				"progress_q16": int(0.34 * Q16), "start_day": 403, "battle": false},
		],
		"front_edge_keys": PackedInt32Array([1460 * 6, 1460 * 6 + 1, 1452 * 6 + 3]),
		"front_edge_progress": PackedByteArray([255, 200, 255]),
	}
	var armies := [
		_army(0x100000001, 1460, 4200, 1.9, 1.6, 1.0, 0.71, 0.84, 1, 2, 1466, 16,
			[[3, 1800, 512], [4, 1200, 256], [1, 1200, 256]], [6, 4, 9, 0, 12, 20]),
		_army(0x100000002, 1452, 3100, 1.4, 1.5, 0.9, 0.38, 0.55, 2, 1, -1, 1 | 8,
			[[1, 2100, 256], [2, 1000, 256]], [2, 1, 3, 0, 5, 14]),
		_army(0x100000003, 1204, 2000, 1.1, 1.3, 1.0, 0.92, 0.95, 0, 0, -1, 0,
			[[0, 1500, 256], [6, 500, 256]], [28, 30, 25, 0, 30, 40]),
	]
	return {
		"country_handle": 0x100000000,
		"current_day": day,
		"population": 214000,
		"good_ids": good_ids,
		"cell_names": {1204: "N1204", 1388: "N1388", 977: "N977",
			1502: "N1502", 1460: "N1460", 1452: "N1452", 1466: "N1466",
			1210: "N1210"},
		"country_names": {3: "CHIYUAN"},
		"army_names": {0x100000001: "A1", 0x100000002: "A2",
			0x100000003: "A3"},
		"military": {
			"available": true,
			"facade": null,
			"country_handle": 0x100000000,
			"country_handles": {3: 0x300000003},
			"region_names": {1460: "QINGYANG", 1452: "LUOYAN",
				1466: "QINGYANG"},
			"cell_owners": {"owners": PackedInt32Array([
				0, 0, 0, 3, 3, 3,
				0, 0, 0, 3, 3, 3,
				0, 0, 0, 3, 3, 3,
				0, 0, 0, 3, 3, 3])},
			"snapshot": snapshot,
			"armies": armies,
			"catalog": {"ok": true, "units": units, "categories": categories,
				"gear": [_gear("iron_weapons", "铁兵器", 0, 2.4, 2.6, 1.0),
					_gear("horses", "战马", 2, 0.25, -0.3, 2.0)],
				"display_names": names, "category_names": category_names,
				"unit_tech": unit_tech,
				"descriptions": {
					"bronze_spearmen": "青铜兵器与皮甲让步兵第一次拥有稳定的攻防配比。",
					"legionaries": "军需体系支撑的重装步兵，攻防俱佳。",
					"cavalry": "马匹与铁兵器结合的机动部队。",
					"heavy_cavalry": "人马俱甲的冲击骑兵，机动力略降而攻防大幅提高。",
					"field_artillery": "马拉火炮随军机动，无视 50% 工事。",
					"musketeers": "火绳枪让密集射击成为可能。",
					"riflemen": "线膛步枪让散兵成为主力。",
				}},
			# 已研究四项军事科技：名册应只剩 4 张卡，未解锁的 3 种进图鉴。
			"researched_tech_ids": PackedStringArray([
				"tech.bronze_casting", "tech.military.standing_army",
				"tech.military.mounted_warfare", "tech.military.field_artillery"]),
			"tech_gate_known": true,
		},
	}


static func _unit(index: int, id: String, unit_class: int, militia: bool, era: int,
		attack: float, defense: float, speed: float, days: int, slots: Array,
		tech: String = "") -> Dictionary:
	var equipment: Array = []
	for slot in slots:
		equipment.append({"category": slot[0], "min_quality": slot[1],
			"qty_per_100": int(slot[2]) * 1000, "weight_q16": Q16 / 2})
	return {"index": index, "id": id, "class": unit_class, "militia": militia, "era": era,
		"attack_q16": int(attack * Q16), "defense_q16": int(defense * Q16),
		"speed_q16": int(speed * Q16), "fortification_ignore_q16": 0,
		"training_days": days, "equipment": equipment,
		"unlock_bit": -1 if tech.is_empty() else index}


static func _gear(id: String, name: String, slot: int, attack: float, defense: float,
		speed: float) -> Dictionary:
	return {"id": id, "name": name, "slot": slot, "gun": false, "vehicle": false,
		"complexity": 0, "tech": "", "per_100": 12000, "attack_q16": int(attack * Q16),
		"defense_q16": int(defense * Q16), "speed_q16": int(speed * Q16), "upgrades": []}


static func _category(index: int, id: String, goods: Array, qualities: Array) -> Dictionary:
	return {"index": index, "id": id, "goods": PackedInt32Array(goods),
		"qualities": PackedInt32Array(qualities)}


static func _barracks(cell: int, posts: int, present: int, foreign: int, quota: int,
		pending: int, paused: bool, disrepair: bool) -> Dictionary:
	return {"cell": cell, "post_count": posts, "present": present, "foreign": foreign,
		"open": maxi(0, posts - present - pending), "quota": quota, "pending_enlist": pending,
		"paused": paused, "disrepair": disrepair, "fort_tier": 1, "college_tier": -1}


static func _training(id: int, cell: int, from_unit: int, to_unit: int, count: int,
		total: int, done: int, ready: bool, quality_q8: int) -> Dictionary:
	return {"id": id, "cell": cell, "from_unit": from_unit, "to_unit": to_unit,
		"count": count, "days_total": total, "days_done": done, "equipment_ready": ready,
		"quality_q8": quality_q8}


static func _army(handle: int, cell: int, heads: int, attack: float, defense: float,
		speed: float, morale: float, organization: float, stance: int, mission: int,
		target: int, flags: int, lots: Array, supply: Array) -> Dictionary:
	var composition: Array = []
	for lot in lots:
		composition.append({"unit": lot[0], "count": lot[1], "quality_q8": lot[2],
			"condition_q16": Q16})
	return {"handle": handle, "owner_slot": 0, "cell": cell, "headcount": heads,
		"attack_q16": int(attack * Q16), "defense_q16": int(defense * Q16),
		"speed_q16": int(speed * Q16), "morale_q16": int(morale * Q16),
		"organization_q16": int(organization * Q16),
		"supply_ratio_q16": int(clampf(float(supply[0]) / 10.0, 0.0, 1.0) * Q16),
		"ration_ratio_q16": int(clampf(float(supply[0]) / 6.0, 0.0, 1.0) * Q16),
		"pay_ratio_q16": int(0.82 * Q16), "engagement": 3 if flags & 16 else -1, "stance": stance, "mission": mission,
		"target_cell": target, "flags": flags, "reinforce_enabled": true,
		"composition": composition, "supply_days": PackedInt64Array(supply), "convoys": []}


## Hard dependency of the fixture mount: the UI reports every missing name, so the
## harness fails loudly instead of depending on the fixture's own name tables.
static func session_model(session) -> Dictionary:
	var model := fixture_model()
	model["generator"] = session.generator()
	model["player_controller"] = session.controller()
	model["military"]["player_controller"] = session.controller()
	var snap: Dictionary = model.military.snapshot
	snap.country = model.country_handle
	snap.wars[0].merge({"aim": 3, "aim_value": 2000, "aim_progress_bp": 6300,
		"aim_obsolete": false, "recommended_front": 31})
	snap.published_day = model.current_day
	snap.published_revision = 1
	snap.declarations = {
		"country": snap.country, "published_day": snap.published_day, "published_revision": snap.published_revision,
		"rows": [{"slot": 3, "handle": model.military.country_handles[3], "capital_cell": -1,
			"cells": 16, "adjoining": true, "war": true, "truce_until": -1,
			"can_declare": false, "reason": "war_already_active"}],
	}
	snap.war_events = session.controller().military_events_probe()
	snap.war_events.reverse()
	for event in snap.war_events:
		event.war_id = 7
	snap.front_edge_wars = PackedInt32Array([7, 7, 7])
	snap.front_edge_ids = PackedInt64Array([31, 31, 32])
	snap.fronts = [{"war_id": 7, "front_id": 31, "active": true, "edges": 2, "order": 1,
		"assigned_corps": 1, "objective_candidates": [1466],
		"supply_flow": [{"class_id": 0, "daily_need": 900, "fulfilled": 850, "requested": 900,
			"local_orders": 620, "remaining": 280, "reasons": {"market": 280}}]},
		{"war_id": 7, "front_id": 32, "active": true, "edges": 1, "order": 0,
		"assigned_corps": 0, "uncovered": true}]
	snap.fronts[0].period_days = 14
	snap.fronts[0].periods = [{"samples": 14, "last": 415, "control": -3, "arrivals": 840, "losses": 1260,
		"heads": 4200, "organization_q16": 45875, "ration_q16": 41943, "short_days": 7, "ration_days": 12},
		{"samples": 12, "last": 401, "heads": 4620, "organization_q16": 53740, "ration_q16": 53740}]
	snap.front_alerts = [{"war_id": 7, "front_id": 32, "code": "uncovered", "level": 2},
		{"war_id": 7, "front_id": 31, "code": "supply", "level": 1, "short_classes": 1,
		"class_id": 0, "fulfilled": 850, "daily_need": 900}]
	snap.corps = [{"id": 101, "name": "北方军团 · 青川河谷联合远征军第一军团", "front_id": 31, "closing": false,
		"priority": 2, "activity": 1, "actual_heads": 4200, "target_heads": 5000, "incoming_heads": 800,
		"fill_status": "marching", "fill_days": 6, "organization_q16": 55050, "morale_q16": 46530,
		"supply_q16": 39321, "ration_q16": 65536, "pay_ratio_q16": 53740, "arrived_30": 100,
		"losses_30": 12, "paid_payroll_30": 3700000, "quota_daily_cost": 155000,
		"history": [{"day": 411, "arrived": 100, "lost": 12, "payroll": 3700000}],
		"army_handles": [0x100000001], "int_pairs": PackedInt32Array([0, 3000, 1, 1500, 2, 500])}]
	snap.corps[0].deployments = {32: {"status": "ready", "days": 6, "daily_cost": 130200, "daily_rations": 4200}}
	snap.reserve_options = PackedInt32Array([5, 10, 20, 30])
	snap.mobilization = 0
	snap.mobilization_preview = []
	for target in [22000, 27500, 33000, 44000]:
		snap.mobilization_preview.append({"target": target, "recruits": 3360, "employed": 850, "release": 0,
			"field_limit": 22000, "daily_cost_delta": 8900000, "ration_delta": 3360, "training_days": 16,
			"cash_short": false, "ration_short": true, "posts_short": target > 22000})
	snap.reserve_policy = 1
	snap.reserve_coverage = [{"class_id": 0, "daily_need": 900, "fulfilled": 850, "weakest_cell": 1460, "least_days": 2}]
	snap.supply_network = {"inventory": [{"good": 7, "local": 0, "warehouse": 6100, "carriers": 0, "transit": 1200,
			"ordered": 650, "earliest": 417, "blocked": 0, "delayed": 0}],
		"batches": [{"id": 502, "origin": 1204, "current": 1388, "destination": 1452, "good": 7,
			"qty": 1200, "status": "in_transit", "departed": 410, "eta": 417}]}
	return model


## Stand-in for MapGenerator + PlayerController on the paths the military panel
## reads: region names, the Country territory map, neighbour indices and the
## military event ring. Every other method is genuinely absent, so a wrong call
## fails instead of silently succeeding.
class FixtureSession:
	const OWNERS := [
		0, 0, 0, 0, 3, 3, 3, 3,
		0, 0, 0, 0, 3, 3, 3, 3,
		0, 0, 0, 0, 3, 3, 3, 3,
		0, 0, 0, 0, 3, 3, 3, 3,
	]

	func generator() -> Object:
		return FakeGenerator.new()

	func controller() -> Object:
		return FakeController.new()


class FakeMap:
	## 4 rows x N columns, odd-r offsets, east-west wrap (the production layout).
	func neighbor_indices_packed() -> PackedInt32Array:
		var total := FixtureSession.OWNERS.size()
		var rows := 4
		var width := total / rows
		var out := PackedInt32Array()
		out.resize(total * 6)
		for cell in range(total):
			var row := cell / width
			var column := cell % width
			var odd := 1 if (row & 1) == 1 else 0
			var offsets := [Vector2i(1, 0), Vector2i(odd, -1), Vector2i(odd - 1, -1),
				Vector2i(odd - 1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
			for direction in range(6):
				var delta: Vector2i = offsets[direction]
				var next_row := row + delta.y
				var next_col := column + delta.x
				if next_row < 0 or next_row >= rows:
					out[cell * 6 + direction] = -1
					continue
				if next_col < 0:
					next_col += width
				elif next_col >= width:
					next_col -= width
				out[cell * 6 + direction] = next_row * width + next_col
		return out


class FakeExt:
	func get_country_cell_snapshot() -> PackedInt32Array:
		return PackedInt32Array(FixtureSession.OWNERS)


class FakeGenerator:
	func get_data_core_world_ext() -> Object:
		return FakeExt.new()

	func current_map() -> Object:
		return FakeMap.new()

	func region_name_for_cell(_cell: int) -> String:
		return "QINGYANG"

	func get_military_facade() -> Object:
		return null


class FakeController:
	func get_player_country_handle() -> int:
		return 0x100000000

	func military_events_probe(_limit: int = 512) -> Array:
		return [
			{"id": 11, "day": 404, "type": 42, "cell": 1460, "i0": 0, "i1": 3,
				"i2": 40632, "value": 320},
			{"id": 12, "day": 405, "type": 43, "cell": 1466, "i0": 0, "i1": 3,
				"i2": 3, "value": 0},
			{"id": 13, "day": 406, "type": 42, "cell": 1452, "i0": 3, "i1": 0,
				"i2": 30000, "value": 180},
			{"id": 14, "day": 407, "type": 46, "cell": 1388, "i0": 3, "i1": 0,
				"i2": 502, "value": 12000},
			{"id": 15, "day": 408, "type": 40, "cell": -1, "i0": 3, "i1": 0,
				"i2": 9, "value": 0},
		]

	func military_front_probe() -> Dictionary:
		return {"keys": PackedInt32Array([1460 * 6, 1460 * 6 + 1, 1452 * 6 + 3]),
			"progress": PackedByteArray([255, 200, 255])}

	func military_truce_until(_slot: int) -> int:
		return -1

	func battle_log_probe() -> Dictionary:
		return {"available": true, "count": 2, "newest": "1460|7"}

	func get_country_facade() -> Object:
		return null

	func begin_military_arm_order(army: int, mode: String, radius: int) -> Dictionary:
		if army <= 0:
			return {"ok": false, "message": "no army"}
		_armed_mode = mode
		_armed_radius = radius
		return {"ok": true, "mode": mode, "radius": radius}

	var _armed_mode := ""
	var _armed_radius := 0

	func military_arm_order() -> Dictionary:
		return {"army": 0, "mode": _armed_mode, "radius": _armed_radius, "target": -1}

	func cancel_military_arm_order() -> void:
		_armed_mode = ""
		_armed_radius = 0

	# The workspace talks to the controller through request_command; nothing is
	# queued here because these checks only exercise the targeting handshake.
	func request_command(_id: StringName, _args: Dictionary = {}) -> Dictionary:
		return {"ok": true, "code": "queued", "message": ""}
