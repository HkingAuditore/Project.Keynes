extends SceneTree

## 产线 / 升级族折叠与高频筛选（亏损中、缺岗/停工、可升级/已过时）的契约测试。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/ui/construction_chain_fold_test.gd

const StapleGroups = preload("res://scripts/ui/cell_inspector/construction_staple_groups.gd")
const ChainGroups = preload("res://scripts/ui/cell_inspector/construction_chain_groups.gd")
const FoldState = preload("res://scripts/ui/cell_inspector/construction_fold_state.gd")
const Construction = preload("res://scripts/ui/cell_inspector/construction.gd")

const BUILDING_DIR := "res://data/economy/buildings"
const GOOD_DIR := "res://data/goods"
const SECTOR_IDS := ["agriculture", "extractive", "manufacturing", "energy", "knowledge", "military"]

var failures := 0


func _init() -> void:
	var goods := _scan_goods()
	var columns := _build_columns(goods)
	var entries := _build_entries(columns)
	var type_ids: PackedStringArray = columns["building_type_ids"]
	var sectors: PackedInt32Array = columns["building_economic_sectors"]
	var sector_ids := PackedStringArray(SECTOR_IDS)
	var keys := ChainGroups.chain_group_keys(columns)

	# A) 先主粮折叠再产线折叠：条目数显著收敛，且主粮档位卡原样保留。
	var after_staple: Array = StapleGroups.fold_staple_entries(entries, columns)
	var non_staple_ids := {}
	var staple_cards_before := 0
	for raw in after_staple:
		var r: Dictionary = raw
		if r.has("fold"):
			staple_cards_before += 1
		else:
			non_staple_ids[int(r.get("type_id", -1))] = true

	var collapsed: Array = Construction.fold_chain_entries(
		after_staple, columns, {}, {}, {}, {}, sector_ids, sectors)
	var chain_cards := 0
	var staple_cards_after := 0
	for raw in collapsed:
		var r: Dictionary = raw
		var kind := String((r.get("fold", {}) as Dictionary).get("kind", ""))
		if kind == "chain_card":
			chain_cards += 1
		elif kind == "rank_card":
			staple_cards_after += 1
	print("  catalog=%d after_staple=%d after_chain=%d chain_cards=%d staple_cards=%d" % [
		entries.size(), after_staple.size(), collapsed.size(), chain_cards, staple_cards_after])
	_expect("chain folding preserves all staple rank cards",
		staple_cards_after == staple_cards_before)
	_expect("chain folding dramatically shrinks catalog row count",
		collapsed.size() < 120 and chain_cards >= 40)

	# B) 全展开分区性：每个非主粮建筑恰好出现一次（不重不漏）。
	var expanded_chains := {}
	for k in keys:
		if not String(k).is_empty():
			expanded_chains[String(k)] = true
	var expanded: Array = Construction.fold_chain_entries(
		after_staple, columns, expanded_chains, {}, {}, {}, sector_ids, sectors)
	var seen := {}
	for raw in expanded:
		var r: Dictionary = raw
		if r.has("fold"):
			continue
		var tid := int(r.get("type_id", -1))
		seen[tid] = int(seen.get(tid, 0)) + 1
	var missing := PackedInt32Array()
	var duplicated := PackedInt32Array()
	for tid_var in non_staple_ids.keys():
		var tid := int(tid_var)
		if not seen.has(tid):
			missing.append(tid)
		elif int(seen[tid]) > 1:
			duplicated.append(tid)
	_expect("every non-staple building appears exactly once when expanded (%d)" % non_staple_ids.size(),
		missing.is_empty() and duplicated.is_empty() and seen.size() == non_staple_ids.size())

	# C) glassmaking / glass_making 通过 upgrade_family 合并；空 chain 的 fortification 仍分组。
	var kiln_idx := type_ids.find("classical_glass_kiln")
	var glass_idx := type_ids.find("glass_plant")
	_expect("glassmaking typo variants share one unified family group key",
		kiln_idx >= 0 and glass_idx >= 0 and keys[kiln_idx] == keys[glass_idx]
		and String(keys[kiln_idx]) == "family:glassmaking")
	var walls_idx := type_ids.find("stone_walls")
	var bunker_idx := type_ids.find("bunker_line")
	_expect("empty-chain fortification upgrade family still groups",
		walls_idx >= 0 and bunker_idx >= 0 and keys[walls_idx] == keys[bunker_idx]
		and String(keys[walls_idx]) == "family:fortification")

	# D) 跨部门产线展开时，子卡继承父卡 sector_override，不会被拆散。
	var deadwood_idx := type_ids.find("deadwood_gathering_camp")
	var timber_idx := type_ids.find("timber_collector")
	var logs_subset: Array = []
	for tid in [deadwood_idx, timber_idx]:
		if tid >= 0:
			logs_subset.append(entries[tid])
	var logs_key := String(keys[timber_idx]) if timber_idx >= 0 else ""
	var logs_expanded: Array = Construction.fold_chain_entries(
		logs_subset, columns, {logs_key: true}, {}, {}, {}, sector_ids, sectors)
	_expect("cross-sector chain children inherit parent sector_override",
		logs_expanded.size() == 3
		and String((logs_expanded[0] as Dictionary).get("fold", {}).get("kind", "")) == "chain_card"
		and String((logs_expanded[0] as Dictionary).get("sector_override", ""))
			== String((logs_expanded[1] as Dictionary).get("sector_override", ""))
		and String((logs_expanded[0] as Dictionary).get("sector_override", ""))
			== String((logs_expanded[2] as Dictionary).get("sector_override", "")))

	# E) 单建筑分组免折叠直接透出。
	var single_only := [entries[timber_idx]] if timber_idx >= 0 else []
	var single_result: Array = Construction.fold_chain_entries(
		single_only, columns, {}, {}, {}, {}, sector_ids, sectors)
	_expect("singleton chain unwraps without a group card",
		single_result.size() == 1 and not (single_result[0] as Dictionary).has("fold"))

	# F) 升级信息计算：同产线低档标记 obsolete 并指向最高档，最高档不标记。
	var upgrade_info := ChainGroups.compute_upgrade_info(entries, columns)
	_expect("lower-tier wild herb patch is marked obsolete pointing to highest unlocked tier",
		upgrade_info.has("wild_medicinal_herb_patch")
		and bool((upgrade_info["wild_medicinal_herb_patch"] as Dictionary).get("obsolete", false))
		and not upgrade_info.has("mechanized_herb_plantation"))
	_expect("research institution lower tiers are marked obsolete and top tier is not",
		upgrade_info.has("early_knowledge_institution")
		and not upgrade_info.has("machine_intelligence_institute"))

	# G) 折叠状态机：toggle_chain 正常切换，并拒绝空键与未知动作。
	var state := FoldState.new()
	_expect("fold state refuses empty chain id",
		not state.toggle({"kind": "toggle_chain", "chain": ""}))
	_expect("fold state refuses unknown action kind",
		not state.toggle({"kind": "toggle_unknown", "chain": "chain:herb_cultivation"}))
	_expect("fold state toggles valid chain on and off",
		state.toggle({"kind": "toggle_chain", "chain": "chain:herb_cultivation"})
		and (state.snapshot()["chains"] as Dictionary).has("chain:herb_cultivation")
		and state.toggle({"kind": "toggle_chain", "chain": "chain:herb_cultivation"})
		and not (state.snapshot()["chains"] as Dictionary).has("chain:herb_cultivation"))

	# H) 高频筛选谓词（含正例与必须拒绝的反例）。
	var healthy_prod := {"filled": 10, "required": 10, "output": 5000, "profit": 1000}
	var healthy_merchant := {"filled": 10, "required": 10, "output": 0, "profit": 2500}
	var losing_running := {"filled": 10, "required": 10, "output": 3000, "profit": -120}
	var losing_stopped := {"filled": 0, "required": 10, "output": 0, "profit": 0, "alert": "亏损停产"}
	var short_staffed := {"filled": 5, "required": 10, "output": 1000, "profit": 2500}
	var idle_zero := {"filled": 0, "required": 10, "output": 0, "profit": 0}
	var halted_resource := {"filled": 10, "required": 10, "output": 0, "profit": 0, "alert": "资源短缺"}
	var obsolete_meta := {"obsolete": true, "target_name": "药草园"}

	_expect("loss scope accepts negative profit and loss-suspended buildings",
		ChainGroups.matches_scope("loss", 1, 0, 0, true, losing_running, {})
		and ChainGroups.matches_scope("loss", 1, 0, 0, true, losing_stopped, {}))
	_expect("loss scope refuses healthy, merchant, unbuilt, and merely short-staffed buildings",
		not ChainGroups.matches_scope("loss", 1, 0, 0, true, healthy_prod, {})
		and not ChainGroups.matches_scope("loss", 1, 0, 0, true, healthy_merchant, {})
		and not ChainGroups.matches_scope("loss", 0, 0, 0, true, losing_running, {})
		and not ChainGroups.matches_scope("loss", 1, 0, 0, true, short_staffed, {}))
	_expect("short_staff scope accepts short-staffed, idle zero, and halted alert buildings",
		ChainGroups.matches_scope("short_staff", 1, 0, 0, true, short_staffed, {})
		and ChainGroups.matches_scope("short_staff", 1, 0, 0, true, idle_zero, {})
		and ChainGroups.matches_scope("short_staff", 1, 0, 0, true, halted_resource, {}))
	_expect("short_staff scope refuses healthy producers, profitable merchants, and unbuilt rows",
		not ChainGroups.matches_scope("short_staff", 1, 0, 0, true, healthy_prod, {})
		and not ChainGroups.matches_scope("short_staff", 1, 0, 0, true, healthy_merchant, {})
		and not ChainGroups.matches_scope("short_staff", 0, 0, 0, true, idle_zero, {})
		and not ChainGroups.matches_scope("short_staff", 1, 0, 0, true, losing_running, {}))
	_expect("upgradeable scope accepts built obsolete buildings and refuses unbuilt or latest-tier",
		ChainGroups.matches_scope("upgradeable", 1, 0, 0, true, healthy_prod, obsolete_meta)
		and not ChainGroups.matches_scope("upgradeable", 0, 0, 0, true, healthy_prod, obsolete_meta)
		and not ChainGroups.matches_scope("upgradeable", 1, 0, 0, true, healthy_prod, {}))

	# I) 折叠卡风险提示优先级：含亏损 > 含缺岗/停工 > 含旧档。
	var wild_herb_idx := type_ids.find("wild_medicinal_herb_patch")
	var herb_garden_idx := type_ids.find("medicinal_herb_garden")
	var herb_subset := [entries[wild_herb_idx], entries[herb_garden_idx]]
	var herb_existing := {wild_herb_idx: 2, herb_garden_idx: 1}
	var herb_upgrade := ChainGroups.compute_upgrade_info(herb_subset, columns)
	var loss_card := ChainGroups.fold_chain_entries(herb_subset, columns, {}, herb_existing,
		{"wild_medicinal_herb_patch": losing_running, "medicinal_herb_garden": short_staffed},
		herb_upgrade, sector_ids, sectors)[0] as Dictionary
	var staff_card := ChainGroups.fold_chain_entries(herb_subset, columns, {}, herb_existing,
		{"wild_medicinal_herb_patch": healthy_prod, "medicinal_herb_garden": short_staffed},
		herb_upgrade, sector_ids, sectors)[0] as Dictionary
	var obsolete_card := ChainGroups.fold_chain_entries(herb_subset, columns, {}, herb_existing,
		{"wild_medicinal_herb_patch": healthy_prod, "medicinal_herb_garden": healthy_prod},
		herb_upgrade, sector_ids, sectors)[0] as Dictionary
	_expect("collapsed chain card prioritizes risk hints (loss > short_staff > obsolete)",
		String(loss_card["fold"]["hint_text"]) == "含亏损"
		and String(loss_card["fold"]["hint_tone"]) == "risk"
		and String(staff_card["fold"]["hint_text"]) == "含缺岗/停工"
		and String(staff_card["fold"]["hint_tone"]) == "risk"
		and String(obsolete_card["fold"]["hint_text"]) == "含旧档"
		and String(obsolete_card["fold"]["hint_tone"]) == "warn")

	print("construction chain fold: %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(1 if failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1


func _scan_goods() -> Dictionary:
	var out := {}
	var dir := DirAccess.open(GOOD_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.ends_with(".tres"):
			var good = load("%s/%s" % [GOOD_DIR, name])
			if good != null:
				out[String(good.id)] = String(good.category_id)
		name = dir.get_next()
	dir.list_dir_end()
	return out


func _build_columns(goods: Dictionary) -> Dictionary:
	var good_ids := PackedStringArray(goods.keys())
	good_ids.sort()
	var good_index := {}
	for index in good_ids.size():
		good_index[good_ids[index]] = index
	var categories := PackedStringArray()
	for good_id in good_ids:
		categories.append(String(goods[good_id]))

	var rows: Array = []
	var dir := DirAccess.open(BUILDING_DIR)
	if dir == null:
		return {}
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			var profile = load("%s/%s" % [BUILDING_DIR, file_name])
			if profile != null and String(profile.id) != "":
				rows.append(profile)
		file_name = dir.get_next()
	dir.list_dir_end()
	rows.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))

	var type_ids := PackedStringArray()
	var ranks := PackedInt32Array()
	var tiers := PackedInt32Array()
	var steps := PackedInt32Array()
	var chains := PackedStringArray()
	var families := PackedStringArray()
	var offsets := PackedInt32Array()
	var out_goods := PackedInt32Array()
	var sectors := PackedInt32Array()
	for profile in rows:
		type_ids.append(String(profile.id))
		ranks.append(int(profile.maturity_rank))
		tiers.append(int(profile.upgrade_tier))
		steps.append(int(profile.progression_step))
		chains.append(String(profile.industry_chain_id))
		families.append(String(profile.upgrade_family_id))
		offsets.append(out_goods.size())
		sectors.append(maxi(0, SECTOR_IDS.find(String(profile.economic_sector_id))))
		for good_id in profile.output_good_ids:
			out_goods.append(int(good_index.get(String(good_id), -1)))
	offsets.append(out_goods.size())
	return {
		"building_type_ids": type_ids,
		"building_maturity_ranks": ranks,
		"building_upgrade_tiers": tiers,
		"building_progression_steps": steps,
		"building_industry_chain_ids": chains,
		"building_upgrade_family_ids": families,
		"building_output_offsets": offsets,
		"building_output_good_ids": out_goods,
		"good_ids": good_ids,
		"good_category_ids": categories,
		"building_economic_sectors": sectors,
	}


func _build_entries(columns: Dictionary) -> Array:
	var type_ids: PackedStringArray = columns["building_type_ids"]
	var ranks: PackedInt32Array = columns["building_maturity_ranks"]
	var entries: Array = []
	for type_id in type_ids.size():
		entries.append({
			"index": type_id,
			"type_id": type_id,
			"building_id": type_ids[type_id],
			"name": type_ids[type_id],
			"icon": &"economy.building",
			"eligible": true,
			"reason_code": "",
			"tech_locked": false,
			"cash_required": (type_ids.size() - type_id) * 1000,
			"market_used": 0,
			"score": (type_id * 37) % 1000,
			"days": 10,
			"maturity_rank": ranks[type_id],
		})
	return entries
