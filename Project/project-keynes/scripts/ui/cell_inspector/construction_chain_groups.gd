extends RefCounted

## 产线 / 升级族折叠与高频诊断筛选的纯数据逻辑。
##
## 只读目录列与已发布快照（card_metrics / existing_counts），不读实时模拟状态，
## 也不写回任何状态。主粮折叠（construction_staple_groups.gd）保持原样，
## 本模块跳过已带 fold / fold_member 的行，把其余同产线 / 同升级族建筑折成二级卡。


const DIAGNOSTIC_SCOPES := ["owned", "pending", "loss", "short_staff", "upgradeable"]
const BROWSE_SCOPES := ["overview", "buildable"]


## 为目录中每座建筑计算规范分组键：优先合并同一 upgrade_family_id 关联的
## industry_chain_id（兼容如 glassmaking / glass_making 的拼写差异及空 chain 的
## 官营升级族如 fortification）；两者均为空时返回 ""（原样透传）。
static func chain_group_keys(columns: Dictionary) -> PackedStringArray:
	var type_ids: PackedStringArray = columns.get("building_type_ids", PackedStringArray())
	var chains: PackedStringArray = columns.get("building_industry_chain_ids", PackedStringArray())
	var families: PackedStringArray = columns.get("building_upgrade_family_ids", PackedStringArray())
	var count := type_ids.size()
	var keys := PackedStringArray()
	keys.resize(count)
	if count == 0:
		return keys

	# 先统计每个 upgrade_family 关联了多少不同的 industry_chain；
	# 若跨多个 chain（或全无 chain），统一以 "family:<id>" 作为规范键。
	var family_chains: Dictionary = {}
	for tid in count:
		var fam := String(families[tid]).strip_edges() if tid < families.size() else ""
		if fam.is_empty():
			continue
		var chain := String(chains[tid]).strip_edges() if tid < chains.size() else ""
		if not family_chains.has(fam):
			family_chains[fam] = {}
		if not chain.is_empty():
			(family_chains[fam] as Dictionary)[chain] = true

	var chain_to_family_key: Dictionary = {}
	for fam in family_chains.keys():
		var linked: Dictionary = family_chains[fam]
		if linked.size() > 1:
			var fam_key := "family:%s" % String(fam)
			for ch in linked.keys():
				if not chain_to_family_key.has(ch):
					chain_to_family_key[ch] = fam_key

	for tid in count:
		var chain := String(chains[tid]).strip_edges() if tid < chains.size() else ""
		var fam := String(families[tid]).strip_edges() if tid < families.size() else ""
		if not chain.is_empty():
			if chain_to_family_key.has(chain):
				keys[tid] = String(chain_to_family_key[chain])
			else:
				keys[tid] = "chain:%s" % chain
		elif not fam.is_empty():
			keys[tid] = "family:%s" % fam
		else:
			keys[tid] = ""
	return keys


static func _tier_values(type_id: int, entry: Dictionary, columns: Dictionary) -> Vector3i:
	var ranks: PackedInt32Array = columns.get("building_maturity_ranks", PackedInt32Array())
	var tiers: PackedInt32Array = columns.get("building_upgrade_tiers", PackedInt32Array())
	var steps: PackedInt32Array = columns.get("building_progression_steps", PackedInt32Array())
	var rank := int(entry.get("maturity_rank",
		int(ranks[type_id]) if type_id >= 0 and type_id < ranks.size() else 0))
	var tier := int(entry.get("upgrade_tier",
		int(tiers[type_id]) if type_id >= 0 and type_id < tiers.size() else 0))
	var step := int(entry.get("progression_step",
		int(steps[type_id]) if type_id >= 0 and type_id < steps.size() else 0))
	return Vector3i(rank, tier, step)


static func _tier_greater(a: Vector3i, b: Vector3i) -> bool:
	if a.x != b.x:
		return a.x > b.x
	if a.y != b.y:
		return a.y > b.y
	return a.z > b.z


## 变体排序：可建在前 → 成熟档降序 → 升级档降序 → 演进序降序 → 评分降序 → 造价升序 → type_id 升序。
static func chain_variant_before(a: Dictionary, b: Dictionary) -> bool:
	var a_eligible := bool(a.get("eligible", false))
	var b_eligible := bool(b.get("eligible", false))
	if a_eligible != b_eligible:
		return a_eligible
	var a_tier: Vector3i = a.get("_tier", Vector3i(int(a.get("maturity_rank", 0)),
		int(a.get("upgrade_tier", 0)), int(a.get("progression_step", 0))))
	var b_tier: Vector3i = b.get("_tier", Vector3i(int(b.get("maturity_rank", 0)),
		int(b.get("upgrade_tier", 0)), int(b.get("progression_step", 0))))
	if a_tier != b_tier:
		return _tier_greater(a_tier, b_tier)
	var a_score := int(a.get("score", 0))
	var b_score := int(b.get("score", 0))
	if a_score != b_score:
		return a_score > b_score
	var a_cash := int(a.get("cash_required", 0))
	var b_cash := int(b.get("cash_required", 0))
	if a_cash != b_cash:
		return a_cash < b_cash
	return int(a.get("type_id", 0)) < int(b.get("type_id", 0))


## 计算每个已解锁建筑是否在同一产线 / 升级族中存在严格更高档的已解锁建筑。
## 返回 { building_id: {"obsolete": bool, "target_building_id": String, "target_name": String, "group_key": String} }。
static func compute_upgrade_info(entries: Array, columns: Dictionary) -> Dictionary:
	var keys := chain_group_keys(columns)
	var best_by_key: Dictionary = {}
	var members_by_key: Dictionary = {}
	for raw in entries:
		var entry: Dictionary = raw
		var tid := int(entry.get("type_id", -1))
		if tid < 0 or tid >= keys.size():
			continue
		var key := String(keys[tid])
		if key.is_empty():
			continue
		var tier := _tier_values(tid, entry, columns)
		if not members_by_key.has(key):
			members_by_key[key] = []
		(members_by_key[key] as Array).append({"entry": entry, "tier": tier})
		if not best_by_key.has(key):
			best_by_key[key] = {"entry": entry, "tier": tier}
		else:
			var prev: Dictionary = best_by_key[key]
			var prev_tier: Vector3i = prev["tier"]
			var prev_entry: Dictionary = prev["entry"]
			if _tier_greater(tier, prev_tier):
				best_by_key[key] = {"entry": entry, "tier": tier}
			elif tier == prev_tier:
				var e_elig := bool(entry.get("eligible", false))
				var p_elig := bool(prev_entry.get("eligible", false))
				if e_elig and not p_elig:
					best_by_key[key] = {"entry": entry, "tier": tier}
				elif e_elig == p_elig and int(entry.get("score", 0)) > int(prev_entry.get("score", 0)):
					best_by_key[key] = {"entry": entry, "tier": tier}

	var out: Dictionary = {}
	for key in members_by_key.keys():
		var best: Dictionary = best_by_key[key]
		var best_tier: Vector3i = best["tier"]
		var best_entry: Dictionary = best["entry"]
		var best_id := String(best_entry.get("building_id", ""))
		var best_name := String(best_entry.get("name", best_id))
		for raw_member in (members_by_key[key] as Array):
			var member: Dictionary = raw_member
			var entry: Dictionary = member["entry"]
			var tier: Vector3i = member["tier"]
			var bid := String(entry.get("building_id", ""))
			if bid.is_empty():
				continue
			if _tier_greater(best_tier, tier):
				out[bid] = {
					"obsolete": true,
					"target_building_id": best_id,
					"target_name": best_name,
					"group_key": String(key),
				}
	return out


static func is_loss(metrics: Dictionary) -> bool:
	if metrics.is_empty():
		return false
	if int(metrics.get("profit", 0)) < 0:
		return true
	return String(metrics.get("alert", "")) == "亏损停产"


static func is_short_staff_or_halted(metrics: Dictionary) -> bool:
	if metrics.is_empty():
		return false
	var alert := String(metrics.get("alert", ""))
	if not alert.is_empty():
		return true
	var filled := int(metrics.get("filled", 0))
	var required := int(metrics.get("required", 0))
	if required > 0 and filled < required:
		return true
	var output := int(metrics.get("output", 0))
	var profit := int(metrics.get("profit", 0))
	if output <= 0 and profit <= 0:
		return true
	return false


static func matches_scope(scope: String, existing: int, pending: int, ordered: int,
		eligible: bool, metrics: Dictionary, upgrade_meta: Dictionary) -> bool:
	match scope:
		"owned":
			return existing > 0
		"pending":
			return pending > 0 or ordered > 0
		"buildable":
			return eligible
		"loss":
			return existing > 0 and is_loss(metrics)
		"short_staff":
			return existing > 0 and is_short_staff_or_halted(metrics)
		"upgradeable":
			return existing > 0 and bool(upgrade_meta.get("obsolete", false))
	return true


static func empty_message_for_scope(scope: String) -> String:
	match scope:
		"loss":
			return "当前暂无亏损建筑"
		"short_staff":
			return "当前暂无缺岗或停工建筑"
		"upgradeable":
			return "当前暂无可升级或已过时建筑"
		"owned":
			return "当前地块暂无已建建筑"
		"pending":
			return "当前地块暂无在建建筑"
		"buildable":
			return "当前地块暂无可建建筑"
	return "暂无符合条件的建筑"


## 把非主粮且属于同一产线 / 升级族的条目折成一级分组卡。
## 单建筑分组免折叠直接透出；已带 fold / fold_member 的行（主粮）原样保留。
static func fold_chain_entries(entries: Array, columns: Dictionary,
		expanded_chains: Dictionary = {}, existing_counts: Dictionary = {},
		card_metrics: Dictionary = {}, upgrade_info: Dictionary = {},
		sector_ids: PackedStringArray = PackedStringArray(),
		sectors: PackedInt32Array = PackedInt32Array()) -> Array:
	var keys := chain_group_keys(columns)
	var groups: Dictionary = {}
	var slots: Array = []

	for raw in entries:
		var entry: Dictionary = raw
		if entry.has("fold") or entry.has("fold_member"):
			slots.append({"kind": "passthrough", "entry": entry})
			continue
		var tid := int(entry.get("type_id", -1))
		var key := String(keys[tid]) if tid >= 0 and tid < keys.size() else ""
		if key.is_empty():
			slots.append({"kind": "passthrough", "entry": entry})
			continue
		var enriched := entry.duplicate()
		enriched["_tier"] = _tier_values(tid, entry, columns)
		if not groups.has(key):
			groups[key] = []
			slots.append({"kind": "group", "key": key})
		(groups[key] as Array).append(enriched)

	var rows: Array = []
	for slot_raw in slots:
		var slot: Dictionary = slot_raw
		if String(slot["kind"]) == "passthrough":
			rows.append(slot["entry"])
			continue
		var key := String(slot["key"])
		var variants: Array = groups[key]
		variants.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return chain_variant_before(a, b))
		if variants.size() <= 1:
			var single: Dictionary = (variants[0] as Dictionary).duplicate()
			single.erase("_tier")
			rows.append(single)
			continue

		var clean_variants: Array = []
		var eligible_count := 0
		var has_loss := false
		var has_short_staff := false
		var has_obsolete := false
		for v_raw in variants:
			var v: Dictionary = (v_raw as Dictionary).duplicate()
			v.erase("_tier")
			clean_variants.append(v)
			if bool(v.get("eligible", false)):
				eligible_count += 1
			var v_tid := int(v.get("type_id", -1))
			var v_id := String(v.get("building_id", ""))
			var v_existing := int(existing_counts.get(v_tid, 0))
			if v_existing > 0:
				var m: Dictionary = card_metrics.get(v_id, {})
				if is_loss(m):
					has_loss = true
				elif is_short_staff_or_halted(m):
					has_short_staff = true
				var u: Dictionary = upgrade_info.get(v_id, {})
				if bool(u.get("obsolete", false)):
					has_obsolete = true

		var head: Dictionary = clean_variants[0]
		var head_tid := int(head.get("type_id", -1))
		var head_sector := ""
		if head_tid >= 0 and head_tid < sectors.size():
			var sec_idx := int(sectors[head_tid])
			if sec_idx >= 0 and sec_idx < sector_ids.size():
				head_sector = String(sector_ids[sec_idx])
		var open := expanded_chains.has(key)

		var hint_text := ""
		var hint_tone := "muted"
		if has_loss:
			hint_text = "含亏损"
			hint_tone = "risk"
		elif has_short_staff:
			hint_text = "含缺岗/停工"
			hint_tone = "risk"
		elif has_obsolete:
			hint_text = "含旧档"
			hint_tone = "warn"
		else:
			var preview_names := PackedStringArray()
			for i in mini(2, clean_variants.size()):
				var cname := String((clean_variants[i] as Dictionary).get("name", ""))
				if not cname.is_empty():
					preview_names.append(cname)
			hint_text = " · ".join(preview_names)

		var card := {
			"row_key": "##chain_%s" % key,
			"index": int(head.get("index", -1)),
			"type_id": head_tid,
			"building_id": String(head.get("building_id", "")),
			"name": String(head.get("name", "")),
			"icon": head.get("icon", &"economy.building"),
			"eligible": bool(head.get("eligible", false)),
			"reason_code": String(head.get("reason_code", "")),
			"tech_locked": bool(head.get("tech_locked", false)),
			"cash_required": int(head.get("cash_required", 0)),
			"market_used": int(head.get("market_used", 0)),
			"score": int(head.get("score", 0)),
			"days": int(head.get("days", 0)),
			"maturity_rank": int(head.get("maturity_rank", 0)),
			"fold": {
				"kind": "chain_card",
				"chain": key,
				"rank": int(head.get("maturity_rank", 0)),
				"variants": clean_variants,
				"variant_count": clean_variants.size(),
				"eligible_count": eligible_count,
				"expanded": open,
				"has_loss": has_loss,
				"has_short_staff": has_short_staff,
				"has_obsolete": has_obsolete,
				"hint_text": hint_text,
				"hint_tone": hint_tone,
			},
			"fold_action": {
				"kind": "toggle_chain",
				"chain": key,
				"expanded": open,
				"variant_count": clean_variants.size(),
			},
		}
		if not head_sector.is_empty():
			card["sector_override"] = head_sector
		rows.append(card)
		if not open:
			continue
		for v in clean_variants:
			var member: Dictionary = (v as Dictionary).duplicate()
			member["fold_member"] = {
				"chain": key,
				"depth": 1,
			}
			if not head_sector.is_empty():
				member["sector_override"] = head_sector
			rows.append(member)
	return rows


## 统一的目录条目过滤 + 升级标记 + 折叠入口（先主粮，后产线/升级族）。
static func filter_and_fold_entries(visible_entries: Array, quotes_items: Array,
		local_existing: Dictionary, local_pending: Dictionary,
		card_metrics: Dictionary, columns: Dictionary,
		sector_ids: PackedStringArray, sectors: PackedInt32Array,
		resolved_sector: String, sector_index: int, sort_fn: Callable,
		fold_state: Dictionary, apply_folding: bool) -> Array:
	var upgrade_info := compute_upgrade_info(visible_entries, columns)
	for raw in visible_entries:
		var entry: Dictionary = raw
		var bid := String(entry.get("building_id", ""))
		if upgrade_info.has(bid):
			var u: Dictionary = upgrade_info[bid]
			entry["obsolete"] = bool(u.get("obsolete", false))
			entry["upgrade_target_name"] = String(u.get("target_name", ""))
	if sector_index < 0:
		visible_entries = visible_entries.filter(func(entry: Dictionary) -> bool:
			var item: Dictionary = quotes_items[entry.index]
			var tid := int(entry.get("type_id", -1))
			var bid := String(entry.get("building_id", ""))
			var existing := int(item.get("existing_count", local_existing.get(tid, 0)))
			var pending := int(item.get("pending_count", local_pending.get(tid, 0)))
			var ordered := int(item.get("ordered_count", 0))
			return matches_scope(resolved_sector, existing, pending, ordered,
				bool(entry.eligible), card_metrics.get(bid, {}), upgrade_info.get(bid, {})))
	visible_entries.sort_custom(sort_fn)
	if apply_folding and resolved_sector in BROWSE_SCOPES:
		var StapleGroups = preload("res://scripts/ui/cell_inspector/construction_staple_groups.gd")
		visible_entries = StapleGroups.fold_staple_entries(
			visible_entries, columns,
			fold_state.get("ranks", {}), fold_state.get("crops", {}))
		visible_entries = fold_chain_entries(
			visible_entries, columns, fold_state.get("chains", {}),
			local_existing, card_metrics, upgrade_info, sector_ids, sectors)
	if sector_index < 0:
		var groups := {}
		for entry in visible_entries:
			var fallback_sector: String = sector_ids[sectors[entry.type_id]]
			var override_sector: String = String(entry.get("sector_override", ""))
			var sector: String = override_sector if not override_sector.is_empty() else fallback_sector
			if not groups.has(sector):
				groups[sector] = []
			groups[sector].append(entry)
		visible_entries = []
		for sector in sector_ids:
			visible_entries.append_array(groups.get(sector, []))
	return visible_entries
