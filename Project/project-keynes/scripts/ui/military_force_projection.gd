extends RefCounted

## Builds the readiness and force roster chapters.


static func overview_model(owner: MilitaryViewModel) -> Dictionary:
	var soldiers := int(owner._snapshot.get("soldiers_total", 0))
	var militia := int(owner._snapshot.get("soldiers_militia", 0))
	var trained := int(owner._snapshot.get("soldiers_trained", 0))
	var training := int(owner._snapshot.get("soldiers_training", 0))
	var target := int(owner._snapshot.get("effective_target", 0))
	var deficit := maxi(0, target - soldiers)
	var spend := owner.spend_breakdown()
	var pay_ratio := MilitaryViewModel._ratio(owner._snapshot.get("pay_ratio_30_q16", 0))
	var readiness := owner.army_readiness()
	var kpis := [
		{"id": "soldiers", "title": "兵力", "value": float(soldiers), "kind": "count",
			"icon": &"military.unit.line",
			"caption": ("目标 %s · 缺 %s" % [MilitaryViewModel._count(target), MilitaryViewModel._count(deficit)]) if deficit > 0
				else "目标 %s · 已达成" % MilitaryViewModel._count(target),
			"tone": "warn" if deficit > 0 else ""},
		{"id": "spend", "title": "日军费", "value": float(spend.total), "kind": "money",
			"icon": &"military.army.pay", "caption": "军饷实付 %s" % MilitaryViewModel._percent(pay_ratio),
			"tone": "risk" if pay_ratio < 0.5 else ("warn" if pay_ratio < 0.8 else "")},
		{"id": "morale", "title": "士气", "value": float(readiness.morale), "kind": "percent",
			"icon": &"military.army.morale", "caption": readiness.morale_caption,
			"tone": "risk" if float(readiness.morale) < 0.4 and int(readiness.count) > 0 else ""},
		{"id": "supply", "title": "补给满足", "value": float(readiness.supply), "kind": "percent",
			"icon": &"military.army.supply", "caption": readiness.supply_caption,
			"tone": "risk" if float(readiness.supply) < 0.5 and int(readiness.count) > 0 else ""},
	]
	if int(readiness.count) == 0:
		kpis[2]["kind"] = "text"
		kpis[2]["text"] = "—"
		kpis[3]["kind"] = "text"
		kpis[3]["text"] = "—"
	var garrisoned := int(owner._snapshot.get("soldiers_garrisoned", 0))
	var field := int(owner._snapshot.get("soldiers_in_armies", 0))
	return {
		"ok": true,
		"kpis": kpis,
		"composition": [
			{"label": "正规军", "text": MilitaryViewModel._count(trained), "value": trained,
				"color": UITokens.DOSSIER_VERDIGRIS},
			{"label": "民兵", "text": MilitaryViewModel._count(militia), "value": militia,
				"color": UITokens.DOSSIER_UMBER},
		],
		"training_note": "其中在训 %s 人" % MilitaryViewModel._count(training) if training > 0 else "",
		"deployment": [
			{"label": "驻防", "text": MilitaryViewModel._count(garrisoned), "value": garrisoned,
				"color": UITokens.DOSSIER_SLATE},
			{"label": "野战部队", "text": MilitaryViewModel._count(field), "value": field,
				"color": UITokens.DOSSIER_OXBLOOD},
		],
		"deployment_total": "%d 支部队" % owner._armies.size(),
		"spend": spend.segments,
		"wars": owner.war_cards(),
		"insights": owner._overview_insights(soldiers, deficit, pay_ratio, readiness),
	}



static func spend_breakdown(owner: MilitaryViewModel) -> Dictionary:
	var payroll := int(owner._snapshot.get("spend_payroll_30", 0)) / 30
	var procurement := int(owner._snapshot.get("spend_procurement_30", 0)) / 30
	var upkeep := int(owner._snapshot.get("spend_upkeep_30", 0)) / 30
	var total := payroll + procurement + upkeep
	return {
		"total": float(total) / MilitaryViewModel.MONEY_SCALE,
		"total_raw": total,
		"segments": [
			{"label": "军饷", "text": MilitaryViewModel._money_text(payroll), "value": payroll,
				"color": UITokens.DOSSIER_BRASS},
			{"label": "军需采购", "text": MilitaryViewModel._money_text(procurement), "value": procurement,
				"color": UITokens.DOSSIER_VERDIGRIS},
			{"label": "维护", "text": MilitaryViewModel._money_text(upkeep), "value": upkeep,
				"color": UITokens.DOSSIER_UMBER},
		],
	}


## Headcount-weighted morale and supply across field armies.
static func army_readiness(owner: MilitaryViewModel) -> Dictionary:
	var heads := 0.0
	var morale := 0.0
	var supply := 0.0
	var worst_supply := 2.0
	var worst_name := ""
	var low_morale := 0
	for raw in owner._armies:
		var army := MilitaryViewModel._as_dict(raw)
		var count := float(maxi(0, int(army.get("headcount", 0))))
		var army_morale := MilitaryViewModel._ratio(army.get("morale_q16", MilitaryViewModel.Q16))
		var army_supply := MilitaryViewModel._ratio(army.get("supply_ratio_q16", MilitaryViewModel.Q16))
		heads += count
		morale += army_morale * count
		supply += army_supply * count
		if army_morale < 0.4:
			low_morale += 1
		if army_supply < worst_supply:
			worst_supply = army_supply
			worst_name = owner.army_name(army)
	var weighted_morale := morale / heads if heads > 0.0 else 0.0
	var weighted_supply := supply / heads if heads > 0.0 else 0.0
	return {
		"count": owner._armies.size(),
		"morale": weighted_morale,
		"supply": weighted_supply,
		"low_morale": low_morale,
		"worst_supply": worst_supply if worst_supply <= 1.0 else 0.0,
		"morale_caption": ("%d 支部队士气低落" % low_morale) if low_morale > 0
			else "",
		"supply_caption": ("最低 %s %s" % [worst_name, MilitaryViewModel._percent(worst_supply)])
			if not worst_name.is_empty() else "尚无野战部队",
	}



static func _overview_insights(owner: MilitaryViewModel, soldiers: int, deficit: int, pay_ratio: float,
		readiness: Dictionary) -> Array:
	var insights: Array = []
	if soldiers <= 0:
		insights.append(MilitaryViewModel._insight("no_soldiers", "尚无常备兵员",
			"military.building.barracks", UITokens.DOSSIER_OXBLOOD))
	elif deficit > 0:
		insights.append(MilitaryViewModel._insight("deficit",
			"缺编 %s 人" % MilitaryViewModel._count(deficit),
			"military.plan.target", UITokens.DOSSIER_BRASS))
	if pay_ratio > 0.0 and pay_ratio < 0.8:
		insights.append(MilitaryViewModel._insight("low_pay", "近 30 日军饷实付 %s" % MilitaryViewModel._percent(pay_ratio),
			"military.army.pay", UITokens.DOSSIER_OXBLOOD))
	if int(readiness.count) > 0 and float(readiness.worst_supply) < 0.5:
		insights.append(MilitaryViewModel._insight("supply", "%s · 补给不足" % String(readiness.supply_caption),
			"military.army.supply", UITokens.DOSSIER_OXBLOOD))
	if int(readiness.low_morale) > 0:
		insights.append(MilitaryViewModel._insight("morale", readiness.morale_caption,
			"military.army.morale", UITokens.DOSSIER_OXBLOOD))
	var waiting := 0
	for raw in MilitaryViewModel._as_array(owner._snapshot.get("training", null)):
		if not bool(MilitaryViewModel._as_dict(raw).get("equipment_ready", false)):
			waiting += 1
	if waiting > 0:
		insights.append(MilitaryViewModel._insight("equipment", "%d 笔训练待装备" % waiting,
			"military.plan.training", UITokens.DOSSIER_BRASS))
	return insights



static func _insight(id: String, text: String, icon: String, accent: Color) -> Dictionary:
	return {"id": id, "text": text, "icon": icon, "accent": accent}


# ── forces ───────────────────────────────────────────────────────────────
static func forces_model(owner: MilitaryViewModel) -> Dictionary:
	var barracks := MilitaryViewModel._as_array(owner._snapshot.get("barracks", null))
	return {
		"ok": true,
		"target_mode": int(owner._snapshot.get("target_mode", 0)),
		"target_value": int(owner._snapshot.get("target_value", 0)),
		"per_soldier_cost": int(owner._snapshot.get("per_soldier_cost", 0)),
		"daily_wage": float(owner._daily_wage) / MilitaryViewModel.MONEY_SCALE,
		"unlocked_count": owner.unlocked_unit_count(),
		"gate_known": owner.gate_known(),
		"quality_policy": int(owner._snapshot.get("quality_policy", 0)),
		"auto_retrain": bool(owner._snapshot.get("auto_retrain", true)),
		"levy_enabled": bool(owner._snapshot.get("levy_enabled", true)),
		"auto_discharge": bool(owner._snapshot.get("auto_discharge", false)),
		"barracks": owner.barracks_rows(barracks),
		"barracks_caption": "%d 座 · 兵额 %s" % [barracks.size(),
			MilitaryViewModel._count(owner._snapshot.get("post_count", 0))],
		"training": owner.training_rows(),
		"training_caption": "在训 %s 人" % MilitaryViewModel._count(owner._snapshot.get("soldiers_training", 0)),
	}


static func militia_index(owner: MilitaryViewModel) -> int:
	var declared := int(owner._catalog.get("militia_unit", -1))
	if declared >= 0 and declared < owner._unit_rows.size() and owner.is_militia(declared):
		return declared
	for index in range(owner._unit_rows.size()):
		if owner.is_militia(index):
			return index
	return -1


static func locked_unit_count(owner: MilitaryViewModel) -> int:
	var count := 0
	for index in range(owner._unit_rows.size()):
		if not owner.is_militia(index) and not owner.unit_unlocked(index):
			count += 1
	return count



static func unlocked_unit_count(owner: MilitaryViewModel) -> int:
	var count := 0
	for index in range(owner._unit_rows.size()):
		if not owner.is_militia(index) and owner.unit_unlocked(index):
			count += 1
	return count



static func barracks_rows(owner: MilitaryViewModel, barracks: Array) -> Array:
	var rows: Array = []
	for raw in barracks:
		var entry := MilitaryViewModel._as_dict(raw)
		var cell := int(entry.get("cell", -1))
		var posts := int(entry.get("post_count", 0))
		var present := int(entry.get("present", 0))
		var paused := bool(entry.get("paused", false))
		var disrepair := bool(entry.get("disrepair", false))
		rows.append({
			"cell": cell,
			"name": owner.cell_name(cell),
			"posts": posts,
			"present": present,
			"fill": clampf(float(present) / float(posts), 0.0, 1.0) if posts > 0 else 0.0,
			"open": maxi(0, int(entry.get("open", 0))),
			"quota": int(entry.get("quota", 0)),
			"pending": int(entry.get("pending_enlist", 0)),
			"paused": paused,
			"disrepair": disrepair,
			"status": "失修" if disrepair else ("暂停" if paused else "招募中"),
			"icon": String(IconCatalog.military_building_semantic(
				"", "barracks", MilitaryViewModel._barracks_tier(posts))),
		})
	rows.sort_custom(func(a, b): return int(a.posts) > int(b.posts))
	return rows



static func _barracks_tier(posts: int) -> int:
	if posts <= 4:
		return 0
	if posts <= 10:
		return 1
	if posts <= 25:
		return 2
	if posts <= 50:
		return 3
	if posts <= 100:
		return 4
	if posts <= 200:
		return 5
	if posts <= 400:
		return 6
	return 7



static func training_rows(owner: MilitaryViewModel) -> Array:
	var rows: Array = []
	for raw in MilitaryViewModel._as_array(owner._snapshot.get("training", null)):
		var order := MilitaryViewModel._as_dict(raw)
		var done := int(order.get("days_done", 0))
		var total := maxi(1, int(order.get("days_total", 1)))
		var from_unit := int(order.get("from_unit", -1))
		var to_unit := int(order.get("to_unit", -1))
		var quality := clampi(int(round(float(order.get("quality_q8", 256)) / MilitaryViewModel.Q8)), 1, 5)
		rows.append({
			"id": int(order.get("id", 0)),
			"cell": int(order.get("cell", -1)),
			"cell_text": owner.cell_name(int(order.get("cell", -1))),
			"from_label": "民兵" if from_unit < 0 or owner.is_militia(from_unit) else owner.unit_name(from_unit),
			"to_label": owner.unit_name(to_unit),
			"icon": String(owner.unit_icon(to_unit)),
			"count": int(order.get("count", 0)),
			"quality_text": MilitaryViewModel.QUALITY_NAMES[quality],
			"ready": bool(order.get("equipment_ready", false)),
			"progress": clampf(float(done) / float(total), 0.0, 1.0),
			"progress_text": "%d/%d 日" % [done, total],
		})
	rows.sort_custom(func(a, b): return float(a.progress) > float(b.progress))
	return rows
