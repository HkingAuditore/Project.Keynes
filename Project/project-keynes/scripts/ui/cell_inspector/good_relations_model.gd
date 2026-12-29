class_name GoodRelationsModel
extends RefCounted

## 物资替代品与品级关系的只读投影。
## 从静态目录（GoodProfileRegistry、NeedProfile、ConsumptionPlanProfile）
## 提取两类关系，并叠加当前格已发布的市场快照（market_rows）价格与库存：
## 1. 居民消费替代（按需求组内的满足品级由低到高排列）
## 2. 工业生产替代（按原料替代角色内的质量等级与效率由低到高排列）

const Q16_ONE := 65536.0
const NEEDS_DIR := "res://data/economy/needs"
const PLANS_DIR := "res://data/economy/consumption_plans"

const SUBSTITUTION_ROLE_LABELS := {
	"classical_construction": "古典建材",
	"industrial_construction": "工业建材",
	"primitive_construction": "原始建材",
	"solid_fuel": "固体燃料",
	"smelting_fuel": "冶炼燃料",
	"conductor_metal": "导电金属",
	"structural_metal": "结构金属",
	"ferrous_stock": "铁系原料",
	"primitive_lashing": "原始绑扎材料",
	"primitive_clothing_material": "原始制衣材料",
	"natural_spinnable_fiber": "天然纤维",
	"starchy_staple": "淀粉主食",
	"cereal_grain": "谷物",
	"baking_grain": "烘焙谷物",
	"brewing_feedstock": "酿造原料",
	"tools": "工具",
	"melee_arms": "近战兵器",
	"firearms": "轻武器",
	"ordnance": "重型火炮/导弹",
	"body_armor": "护具甲胄",
	"ammunition": "弹药",
}

const MILITARY_GEAR_ROLES := {
	"melee_arms": true,
	"firearms": true,
	"ordnance": true,
	"body_armor": true,
	"ammunition": true,
}

static var _cache_loaded := false
static var _good_meta_by_id: Dictionary = {}
static var _need_names: Dictionary = {}
static var _need_tiers: Dictionary = {}
static var _consumer_groups_by_need: Dictionary = {}
static var _needs_by_good: Dictionary = {}
static var _goods_by_role: Dictionary = {}


static func build(good_id: String, market_rows: Array = []) -> Dictionary:
	_ensure_loaded()
	var gid := good_id.strip_edges()
	if gid.is_empty():
		return {}

	var market_by_good := _index_market_rows(market_rows)
	var consumer_groups := _build_consumer_groups(gid, market_by_good)
	var production_roles := _build_production_roles(gid, market_by_good)

	var tier_badge := _compute_tier_badge(gid, consumer_groups, production_roles)
	return {
		"good_id": gid,
		"tier_badge": tier_badge,
		"consumer_groups": consumer_groups,
		"production_roles": production_roles,
	}


static func _ensure_loaded() -> void:
	if _cache_loaded:
		return
	_cache_loaded = true
	_good_meta_by_id.clear()
	_need_names.clear()
	_need_tiers.clear()
	_consumer_groups_by_need.clear()
	_needs_by_good.clear()
	_goods_by_role.clear()

	# 1. Goods metadata and production substitution roles.
	for profile in GoodProfileRegistry.ordered():
		var gid := String(profile.id).strip_edges()
		if gid.is_empty():
			continue
		var dname := String(profile.display_name).strip_edges()
		var roles: Array[String] = []
		var raw_roles: PackedStringArray = profile.substitution_category_ids
		for raw_role in raw_roles:
			var r := String(raw_role).strip_edges()
			if not r.is_empty() and not roles.has(r):
				roles.append(r)
		var primary_cat := String(profile.category_id).strip_edges()
		if roles.is_empty() and not primary_cat.is_empty() and primary_cat != "misc":
			roles.append(primary_cat)

		var quality := int(profile.production_quality_level)
		var eff_q16 := int(profile.production_efficiency_q16)
		var raw_role_q: Dictionary = profile.substitution_category_quality_levels \
			if profile.substitution_category_quality_levels is Dictionary else {}
		var raw_role_eff: Dictionary = profile.substitution_category_efficiency_q16 \
			if profile.substitution_category_efficiency_q16 is Dictionary else {}
		var role_qualities := {}
		var role_efficiencies := {}
		for role in roles:
			role_qualities[role] = int(raw_role_q.get(role, raw_role_q.get(StringName(role), quality)))
			role_efficiencies[role] = int(raw_role_eff.get(role, raw_role_eff.get(StringName(role), eff_q16)))
		_good_meta_by_id[gid] = {
			"id": gid,
			"name": dname if not dname.is_empty() else gid,
			"roles": roles,
			"quality_level": quality,
			"efficiency_q16": eff_q16,
			"role_qualities": role_qualities,
			"role_efficiencies": role_efficiencies,
		}
		for role in roles:
			if not _goods_by_role.has(role):
				_goods_by_role[role] = []
			(_goods_by_role[role] as Array).append(gid)

	# Sort each production role low -> high role-specific quality, then efficiency, then id.
	for role in _goods_by_role.keys():
		var list: Array = _goods_by_role[role]
		list.sort_custom(func(a: String, b: String) -> bool:
			var ma: Dictionary = _good_meta_by_id.get(a, {})
			var mb: Dictionary = _good_meta_by_id.get(b, {})
			var qa := _role_quality(ma, role)
			var qb := _role_quality(mb, role)
			if qa != qb:
				return qa < qb
			var ea := _role_efficiency_q16(ma, role)
			var eb := _role_efficiency_q16(mb, role)
			if ea != eb:
				return ea < eb
			return a < b)

	# 2. Need display names & satisfaction tier.
	var need_paths := PackedStringArray()
	for file_name in ResourceLoader.list_directory(NEEDS_DIR):
		if file_name.get_extension().to_lower() == "tres":
			need_paths.append("%s/%s" % [NEEDS_DIR, file_name])
	need_paths.sort()
	for path in need_paths:
		var res = ResourceLoader.load(path, "Resource")
		if res == null:
			continue
		var nid := String(res.get("id")).strip_edges()
		if nid.is_empty():
			continue
		var nname := String(res.get("display_name")).strip_edges()
		_need_names[nid] = nname if not nname.is_empty() else nid
		_need_tiers[nid] = int(res.get("satisfaction_tier"))

	# 3. Consumption plan substitute variants (deduped across plans by need + good).
	var plan_paths := PackedStringArray()
	for file_name in ResourceLoader.list_directory(PLANS_DIR):
		if file_name.get_extension().to_lower() == "tres":
			plan_paths.append("%s/%s" % [PLANS_DIR, file_name])
	plan_paths.sort()

	# Canonical selection: prefer single-component variants over composite bundles.
	var seen_variant: Dictionary = {} # need_id -> { good_id -> entry }
	for path in plan_paths:
		var plan = ResourceLoader.load(path, "Resource")
		if plan == null:
			continue
		var need_ids: PackedStringArray = plan.get("need_ids")
		var need_offsets: PackedInt32Array = plan.get("need_variant_offsets")
		var var_offsets: PackedInt32Array = plan.get("variant_component_offsets")
		var comp_goods: PackedStringArray = plan.get("component_good_ids")
		var var_service: PackedInt32Array = plan.get("variant_service_q16")
		var var_grade: PackedInt32Array = plan.get("variant_satisfaction_grade_q16")
		var bonus_needs: PackedStringArray = plan.get("variant_bonus_need_ids")
		var bonus_ratios: PackedInt32Array = plan.get("variant_bonus_ratio_q16")
		var bonus_grades: PackedInt32Array = plan.get("variant_bonus_grade_q16")

		for n_idx in range(need_ids.size()):
			var nid := String(need_ids[n_idx]).strip_edges()
			if nid.is_empty() or n_idx + 1 >= need_offsets.size():
				continue
			var v_start := int(need_offsets[n_idx])
			var v_end := int(need_offsets[n_idx + 1])
			if not seen_variant.has(nid):
				seen_variant[nid] = {}
			var bucket: Dictionary = seen_variant[nid]
			for v_idx in range(v_start, v_end):
				if v_idx + 1 >= var_offsets.size():
					continue
				var c_start := int(var_offsets[v_idx])
				var c_end := int(var_offsets[v_idx + 1])
				var comp_count := maxi(0, c_end - c_start)
				if comp_count == 0 or c_end > comp_goods.size():
					continue
				var is_single := comp_count == 1
				var service_q16 := int(var_service[v_idx]) if v_idx < var_service.size() else 65536
				var grade_q16 := int(var_grade[v_idx]) if v_idx < var_grade.size() else 0
				var b_need := String(bonus_needs[v_idx]).strip_edges() if v_idx < bonus_needs.size() else ""
				var b_ratio := int(bonus_ratios[v_idx]) if v_idx < bonus_ratios.size() else 0
				var b_grade := int(bonus_grades[v_idx]) if v_idx < bonus_grades.size() else 0
				for c_idx in range(c_start, c_end):
					var gid := String(comp_goods[c_idx]).strip_edges()
					if gid.is_empty():
						continue
					var existing: Dictionary = bucket.get(gid, {})
					var keep := existing.is_empty()
					if not keep:
						var ex_single := bool(existing.get("is_single", false))
						var ex_grade := int(existing.get("grade_q16", 0))
						if is_single and not ex_single:
							keep = true
						elif is_single == ex_single and grade_q16 > ex_grade:
							keep = true
					if keep:
						bucket[gid] = {
							"good_id": gid,
							"is_single": is_single,
							"service_q16": service_q16,
							"grade_q16": grade_q16,
							"bonus_need_id": b_need if b_ratio > 0 else "",
							"bonus_ratio_q16": b_ratio if not b_need.is_empty() and b_ratio > 0 else 0,
							"bonus_grade_q16": b_grade if not b_need.is_empty() and b_ratio > 0 else 0,
						}

	for nid in seen_variant.keys():
		var bucket: Dictionary = seen_variant[nid]
		var items: Array = []
		for gid in bucket.keys():
			var entry: Dictionary = bucket[gid]
			items.append(entry)
			if not _needs_by_good.has(gid):
				_needs_by_good[gid] = []
			var nlist: Array = _needs_by_good[gid]
			if not nlist.has(nid):
				nlist.append(nid)
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ga := int(a.get("grade_q16", 0))
			var gb := int(b.get("grade_q16", 0))
			if ga != gb:
				return ga < gb
			var sa := int(a.get("service_q16", 65536))
			var sb := int(b.get("service_q16", 65536))
			if sa != sb:
				return sa < sb
			return String(a.get("good_id", "")) < String(b.get("good_id", "")))
		_consumer_groups_by_need[nid] = items

	for gid in _needs_by_good.keys():
		var nlist: Array = _needs_by_good[gid]
		nlist.sort()


static func _index_market_rows(market_rows: Array) -> Dictionary:
	var out := {}
	for raw in market_rows:
		if not (raw is Dictionary):
			continue
		var r: Dictionary = raw
		var gid := String(r.get("good_id", "")).strip_edges()
		if gid.is_empty():
			var rid := String(r.get("id", "")).strip_edges()
			if rid.begins_with("market_"):
				gid = rid.substr(7)
		if gid.is_empty():
			continue
		var price_raw := String(r.get("price", "—")).strip_edges()
		var price_clean := MoneyDisplay.strip_unit(price_raw)
		var price_val := float(r.get("price_float", 0.0))
		var has_price := price_val > 0.00001 and not price_clean.is_empty() and price_clean != "—"
		var stock_units := float(r.get("stock_units_float", 0.0))
		var shortage := float(r.get("shortage_float", 0.0))
		var risk := String(r.get("risk", "")).strip_edges()
		out[gid] = {
			"row_id": String(r.get("id", "market_%s" % gid)),
			"price_text": price_clean if has_price else "",
			"has_price": has_price,
			"stock_units": stock_units,
			"in_stock": stock_units > 0.0001 and shortage < 0.99,
			"shortage_ratio": shortage,
			"risk": risk,
		}
	return out


static func _build_consumer_groups(good_id: String, market_by_good: Dictionary) -> Array:
	var need_ids: Array = _needs_by_good.get(good_id, [])
	var filter_unlocked := not market_by_good.is_empty()
	var groups := []
	for raw_nid in need_ids:
		var nid := String(raw_nid)
		var raw_items: Array = _consumer_groups_by_need.get(nid, [])
		var unlocked_items: Array = []
		for raw_src in raw_items:
			var src: Dictionary = raw_src
			var gid := String(src.get("good_id", ""))
			if filter_unlocked and gid != good_id and not market_by_good.has(gid):
				continue
			unlocked_items.append(src)
		if unlocked_items.size() <= 1:
			continue

		# Compute dense tier rank by distinct satisfaction grade percentage so
		# goods with identical grade (e.g. grain / potatoes / rice = 40%) share
		# the exact same tier rank (平级).
		var distinct_grades: Array[int] = []
		for raw_src in unlocked_items:
			var gp := int(round(float((raw_src as Dictionary).get("grade_q16", 0)) * 100.0 / Q16_ONE))
			if not distinct_grades.has(gp):
				distinct_grades.append(gp)
		distinct_grades.sort()
		var rank_by_grade := {}
		for gi in range(distinct_grades.size()):
			rank_by_grade[distinct_grades[gi]] = gi + 1
		var total_tiers := distinct_grades.size()

		var items := []
		var current_tier := -1
		var current_grade_pct := 0
		for src_var in unlocked_items:
			var src: Dictionary = src_var
			var gid := String(src.get("good_id", ""))
			var meta: Dictionary = _good_meta_by_id.get(gid, {})
			var gname := String(meta.get("name", gid))
			var grade_q16 := int(src.get("grade_q16", 0))
			var grade_pct := int(round(float(grade_q16) * 100.0 / Q16_ONE))
			var service_mult := float(src.get("service_q16", 65536)) / Q16_ONE
			var b_need_id := String(src.get("bonus_need_id", ""))
			var b_need_name := String(_need_names.get(b_need_id, b_need_id)) if not b_need_id.is_empty() else ""
			var b_ratio_pct := int(round(float(src.get("bonus_ratio_q16", 0)) * 100.0 / Q16_ONE))
			var b_grade_pct := int(round(float(src.get("bonus_grade_q16", 0)) * 100.0 / Q16_ONE))
			var mkt: Dictionary = market_by_good.get(gid, {})
			var is_current := gid == good_id
			var tier_rank := int(rank_by_grade.get(grade_pct, 1))
			if is_current:
				current_tier = tier_rank
				current_grade_pct = grade_pct
			items.append({
				"good_id": gid,
				"row_id": String(mkt.get("row_id", "market_%s" % gid)),
				"name": gname,
				"icon_key": GoodProfileRegistry.icon_key(gid),
				"is_current": is_current,
				"is_composite": not bool(src.get("is_single", true)),
				"tier_rank": tier_rank,
				"tier_total": total_tiers,
				"grade_pct": grade_pct,
				"service_mult": service_mult,
				"bonus_need_id": b_need_id,
				"bonus_need_name": b_need_name,
				"bonus_ratio_pct": b_ratio_pct,
				"bonus_grade_pct": b_grade_pct,
				"has_market": not mkt.is_empty(),
				"has_price": bool(mkt.get("has_price", false)),
				"price_text": String(mkt.get("price_text", "")),
				"stock_units": float(mkt.get("stock_units", 0.0)),
				"in_stock": bool(mkt.get("in_stock", false)),
				"shortage_ratio": float(mkt.get("shortage_ratio", 0.0)),
				"risk": String(mkt.get("risk", "")),
			})
		groups.append({
			"need_id": nid,
			"need_name": String(_need_names.get(nid, nid)),
			"need_tier": int(_need_tiers.get(nid, 0)),
			"current_tier": current_tier,
			"total_tiers": total_tiers,
			"current_grade_pct": current_grade_pct,
			"items": items,
		})
	return groups


static func _role_quality(meta: Dictionary, role: String) -> int:
	var rq: Dictionary = meta.get("role_qualities", {})
	return int(rq.get(role, meta.get("quality_level", 0)))


static func _role_efficiency_q16(meta: Dictionary, role: String) -> int:
	var re: Dictionary = meta.get("role_efficiencies", {})
	return int(re.get(role, meta.get("efficiency_q16", 65536)))


static func _build_production_roles(good_id: String, market_by_good: Dictionary) -> Array:
	var meta: Dictionary = _good_meta_by_id.get(good_id, {})
	var roles: Array = meta.get("roles", [])
	var filter_unlocked := not market_by_good.is_empty()
	var out := []
	for raw_role in roles:
		var role := String(raw_role)
		var gids: Array = _goods_by_role.get(role, [])
		var unlocked_gids: Array[String] = []
		for raw_gid in gids:
			var gid := String(raw_gid)
			if filter_unlocked and gid != good_id and not market_by_good.has(gid):
				continue
			unlocked_gids.append(gid)
		if unlocked_gids.size() <= 1:
			continue
		var is_military_gear := bool(MILITARY_GEAR_ROLES.get(role, false))
		var items := []
		var current_quality := 0
		for gid in unlocked_gids:
			var gm: Dictionary = _good_meta_by_id.get(gid, {})
			var gname := String(gm.get("name", gid))
			var quality := _role_quality(gm, role)
			var eff_pct := int(round(float(_role_efficiency_q16(gm, role)) * 100.0 / Q16_ONE))
			var is_current := gid == good_id
			if is_current:
				current_quality = quality
			var mkt: Dictionary = market_by_good.get(gid, {})
			items.append({
				"good_id": gid,
				"row_id": String(mkt.get("row_id", "market_%s" % gid)),
				"name": gname,
				"icon_key": GoodProfileRegistry.icon_key(gid),
				"is_current": is_current,
				"is_military_gear": is_military_gear,
				"quality_level": quality,
				"efficiency_pct": eff_pct,
				"has_market": not mkt.is_empty(),
				"has_price": bool(mkt.get("has_price", false)),
				"price_text": String(mkt.get("price_text", "")),
				"stock_units": float(mkt.get("stock_units", 0.0)),
				"in_stock": bool(mkt.get("in_stock", false)),
				"shortage_ratio": float(mkt.get("shortage_ratio", 0.0)),
				"risk": String(mkt.get("risk", "")),
			})
		out.append({
			"role_id": role,
			"role_name": String(SUBSTITUTION_ROLE_LABELS.get(role, role)),
			"is_military_gear": is_military_gear,
			"current_quality": current_quality,
			"items": items,
		})
	return out


static func _compute_tier_badge(good_id: String, consumer_groups: Array, production_roles: Array) -> String:
	if not consumer_groups.is_empty():
		var g: Dictionary = consumer_groups[0]
		var rank := int(g.get("current_tier", 0))
		var total := int(g.get("total_tiers", 0))
		var grade := int(g.get("current_grade_pct", 0))
		if rank > 0 and total > 1:
			return "品级 %d/%d · %d%%" % [rank, total, grade]
	if not production_roles.is_empty():
		var first_role: Dictionary = production_roles[0]
		var q := int(first_role.get("current_quality", 0))
		if q > 0:
			return ("装备代际 Lv.%d" if bool(first_role.get("is_military_gear", false)) else "原料质量 Lv.%d") % q
	return ""
