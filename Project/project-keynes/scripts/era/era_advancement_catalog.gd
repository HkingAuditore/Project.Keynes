class_name EraAdvancementCatalog
extends RefCounted

## Static Era Advancement rules (docs/cpp-dots-runtime/era-advancement-runtime.md §3).
##
## Index convention: era indices follow `technology_network.json` `eras[]`
## (0 = stone … 10 = intelligent). A *target* era is the era the player is
## advancing into, so rules exist for target eras 1..10. Advancing into target
## era `t` grants `eras[t].milestone_id`; the stone milestone
## (`tech.settled_knowledge`, era 0) is granted alongside the agrarian milestone
## when the first advancement completes (see `prelude_milestone_ids()`), so its
## static buff is preserved without triggering an early era-reward choice while
## procurement is still in progress. Era-reward pools exist for target eras 1..10.
##
## Goods quantities are fixed-point GOODS_SCALE units (1 unit = 1000).
## required = floor + per_cell × frozen territory cells.

const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const ValidatorScript = preload("res://scripts/technology/technology_network_validator.gd")

const GOODS_SCALE := 1000
## v5：门槛从 0.8 降到 0.6。0.8 时全树必修 328/416（79%），玩家无法放弃任何支线；
## 0.6 时必修约 60%，每代留下 20–40% 的可放弃空间，构筑才真正存在。
## v7（2026-11-19）：0.6 → 0.45。玩家反馈「升时代要求的科技量太多」：0.6 时每代必修
## 14–33 项（石器 33/54、农耕 31/51、王国 32/52），科技条是晋升里最长的一关。0.45 后每代
## 必修 11–25 项，约留 55% 可放弃空间；科技仍是必达条件，只是不再要求跑完大半个时代。
const TECH_COMPLETION_RATIO := 0.45
const CONDITIONS_REQUIRED := 3
const HIGH_ERA_SHARE_THRESHOLD_BP := 3000
const HIGH_ERA_SHARE_MIN_TARGET_ERA := 3
const MIN_TARGET_ERA := 1
const MAX_ERA_INDEX := 10

const CONDITION_KEYS := ["tech", "population", "buildings", "trade"]
const CONDITION_LABELS := {
	"tech": "本时代科技（必需）",
	"population": "国家人口",
	"buildings": "建筑数量",
	"trade": "本时代贸易次数",
}

## Index = target era (0 unused). Population / built units / trade orders.
## v6：人口与建筑的基数、每格要求一律降到 v5 的 1/3（原值 ÷3 后四舍五入取整），
## 贸易次数不变。三项经济条件依旧是「基数 + 每格 × 地块数」，曲线形状与原版一致。
const POPULATION_THRESHOLDS := [0, 83, 250, 667, 1667, 4167, 10000, 25000, 62500,
	150000, 333333]
const BUILDING_THRESHOLDS := [0, 333, 667, 1333, 2333, 4000, 6667, 10667, 16667, 25000,
	36667]
const TRADE_ORDER_THRESHOLDS := [0, 250, 750, 2000, 5000, 11000, 22500, 45000, 90000,
	175000, 350000]
## Total gate = national base above + per-cell requirement × currently owned cells.
const POPULATION_PER_CELL := [0, 17, 33, 67, 125, 208, 333, 500, 750, 1000, 1500]
const BUILDINGS_PER_CELL := [0, 67, 100, 133, 167, 200, 233, 267, 300, 333, 400]
const TRADE_ORDERS_PER_CELL := [0, 50, 100, 200, 400, 800, 1500, 3000, 6000, 12000, 24000]
## Scale the authored goods basket by 50× in the first transition up to 265× in the last.
const PROCUREMENT_MULTIPLIERS := [0, 50, 60, 75, 90, 110, 135, 160, 190, 225, 265]

## Goods are chosen from what a country can already produce in the era it is
## leaving (technology tags of each good resolve to that era or earlier).
## They must also be **actually buyable**: the first advancement happens in the
## opening economy, whose local market only trades clothing / game_meat /
## gathered_plants / logs (verified in a real session). A good that nobody
## produces yet stalls the purchase forever at partial progress — flint did.
## Each procurement row defines a functional category (`category_id`, `category_name`)
## backed by pairwise-disjoint substitutable `candidate_good_ids` (all producible in
## the era the country is leaving or earlier). `good_id` remains the canonical primary
## good so legacy callers, icons, and save migrations continue to work seamlessly.
const PROCUREMENT := [
	[],
	# stone -> agrarian
	[{"category_id": "stone_building_material", "category_name": "营建原材", "good_id": "logs",
			"candidate_good_ids": ["logs", "raw_stone", "turf_block", "reed_bundle"],
			"per_cell": 20 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "stone_staple_food", "category_name": "基础口粮", "good_id": "gathered_plants",
			"candidate_good_ids": ["gathered_plants", "fish", "prepared_staples", "wheat_grain", "rice_grain", "corn_grain", "potatoes"],
			"per_cell": 30 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "stone_protein_raiment", "category_name": "狩猎衣被", "good_id": "game_meat",
			"candidate_good_ids": ["game_meat", "clothing", "raw_hide", "fur"],
			"per_cell": 15 * GOODS_SCALE, "floor": 30 * GOODS_SCALE}],
	# agrarian -> kingdom
	[{"category_id": "agrarian_masonry", "category_name": "营造砌材", "good_id": "adobe_brick",
			"candidate_good_ids": ["adobe_brick", "bricks", "raw_stone", "lumber"],
			"per_cell": 25 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "agrarian_vessels_cloth", "category_name": "盛储织物", "good_id": "pottery",
			"candidate_good_ids": ["pottery", "cloth", "clothing", "reed_bundle"],
			"per_cell": 15 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "agrarian_early_tools", "category_name": "早期工具", "good_id": "copper_tools",
			"candidate_good_ids": ["copper_tools", "bronze_tools", "chipped_stone_tools", "flint"],
			"per_cell": 5 * GOODS_SCALE, "floor": 12 * GOODS_SCALE}],
	# kingdom -> empire
	[{"category_id": "kingdom_masonry_binder", "category_name": "砖石灰浆", "good_id": "bricks",
			"candidate_good_ids": ["bricks", "adobe_brick", "lime", "limestone"],
			"per_cell": 25 * GOODS_SCALE, "floor": 80 * GOODS_SCALE},
		{"category_id": "kingdom_metallurgy", "category_name": "冶铸金属", "good_id": "wrought_iron",
			"candidate_good_ids": ["wrought_iron", "tools", "bronze_tools", "copper_tools", "copper"],
			"per_cell": 8 * GOODS_SCALE, "floor": 25 * GOODS_SCALE},
		{"category_id": "kingdom_records_wares", "category_name": "典籍器皿", "good_id": "manuscripts",
			"candidate_good_ids": ["manuscripts", "paper", "glassware", "pottery"],
			"per_cell": 4 * GOODS_SCALE, "floor": 12 * GOODS_SCALE},
		{"category_id": "kingdom_heavy_timber_stone", "category_name": "大宗石木", "good_id": "raw_stone",
			"candidate_good_ids": ["raw_stone", "lumber", "construction_components"],
			"per_cell": 30 * GOODS_SCALE, "floor": 90 * GOODS_SCALE}],
	# empire -> exploration
	[{"category_id": "empire_craft_tools", "category_name": "工匠器械", "good_id": "tools",
			"candidate_good_ids": ["tools", "steel_blades", "wrought_iron", "bronze_tools"],
			"per_cell": 8 * GOODS_SCALE, "floor": 30 * GOODS_SCALE},
		{"category_id": "empire_ship_timber", "category_name": "舟车木作", "good_id": "lumber",
			"candidate_good_ids": ["lumber", "construction_components", "logs"],
			"per_cell": 30 * GOODS_SCALE, "floor": 100 * GOODS_SCALE},
		{"category_id": "empire_textiles_leather", "category_name": "衣被织革", "good_id": "cloth",
			"candidate_good_ids": ["cloth", "clothing", "fine_clothing", "leather", "leather_goods", "footwear"],
			"per_cell": 20 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "empire_furnishings", "category_name": "日用器物", "good_id": "furniture",
			"candidate_good_ids": ["furniture", "fine_furniture", "metal_housewares", "glassware", "soap"],
			"per_cell": 10 * GOODS_SCALE, "floor": 30 * GOODS_SCALE}],
	# exploration -> enlightenment
	[{"category_id": "exploration_paper_media", "category_name": "纸张卷册", "good_id": "paper",
			"candidate_good_ids": ["paper", "manuscripts", "packaging"],
			"per_cell": 20 * GOODS_SCALE, "floor": 80 * GOODS_SCALE},
		{"category_id": "exploration_mineral_binder", "category_name": "硅酸盐材", "good_id": "lime",
			"candidate_good_ids": ["lime", "glass", "bricks", "raw_stone"],
			"per_cell": 15 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "exploration_print_maritime", "category_name": "印本远航", "good_id": "printed_materials",
			"candidate_good_ids": ["printed_materials", "oceanic_vessels", "glassware"],
			"per_cell": 12 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "exploration_precision_metal", "category_name": "精工器物", "good_id": "tools",
			"candidate_good_ids": ["tools", "steel_blades", "metal_housewares", "explosives"],
			"per_cell": 12 * GOODS_SCALE, "floor": 50 * GOODS_SCALE}],
	# enlightenment -> steam
	[{"category_id": "enlightenment_industrial_fuel", "category_name": "工业燃料", "good_id": "coal",
			"candidate_good_ids": ["coal", "charcoal"],
			"per_cell": 60 * GOODS_SCALE, "floor": 250 * GOODS_SCALE},
		{"category_id": "enlightenment_structural_metal", "category_name": "结构金属", "good_id": "wrought_iron",
			"candidate_good_ids": ["wrought_iron", "copper", "bronze_tools"],
			"per_cell": 25 * GOODS_SCALE, "floor": 100 * GOODS_SCALE},
		{"category_id": "enlightenment_modern_masonry", "category_name": "近代建材", "good_id": "cement",
			"candidate_good_ids": ["cement", "bricks", "lime", "construction_components"],
			"per_cell": 20 * GOODS_SCALE, "floor": 80 * GOODS_SCALE},
		{"category_id": "enlightenment_prime_movers", "category_name": "动力与精密", "good_id": "steam_engines",
			"candidate_good_ids": ["steam_engines", "precision_tools", "scientific_instruments", "tools"],
			"per_cell": 2 * GOODS_SCALE, "floor": 8 * GOODS_SCALE}],
	# steam -> electrical
	[{"category_id": "steam_structural_steel", "category_name": "工业钢铁", "good_id": "steel",
			"candidate_good_ids": ["steel", "wrought_iron"],
			"per_cell": 30 * GOODS_SCALE, "floor": 150 * GOODS_SCALE},
		{"category_id": "steam_heavy_machinery", "category_name": "重型装备", "good_id": "railway_equipment",
			"candidate_good_ids": ["railway_equipment", "steam_engines", "industrial_machinery", "agricultural_machinery", "machine_parts"],
			"per_cell": 4 * GOODS_SCALE, "floor": 20 * GOODS_SCALE},
		{"category_id": "steam_modern_concrete", "category_name": "现代建材", "good_id": "concrete",
			"candidate_good_ids": ["concrete", "cement", "glass", "construction_components"],
			"per_cell": 30 * GOODS_SCALE, "floor": 150 * GOODS_SCALE},
		{"category_id": "steam_chemical_inputs", "category_name": "近代化工", "good_id": "industrial_chemicals",
			"candidate_good_ids": ["industrial_chemicals", "coke", "fertilizer", "dyestuff", "explosives"],
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE}],
	# electrical -> atomic
	[{"category_id": "electrical_power_gear", "category_name": "电力器材", "good_id": "electrical_equipment",
			"candidate_good_ids": ["electrical_equipment", "electricity", "batteries", "wire"],
			"per_cell": 8 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "electrical_drive_systems", "category_name": "动力总成", "good_id": "electric_motor",
			"candidate_good_ids": ["electric_motor", "engines", "automobiles", "industrial_machinery"],
			"per_cell": 5 * GOODS_SCALE, "floor": 25 * GOODS_SCALE},
		{"category_id": "electrical_modern_energy", "category_name": "现代燃料", "good_id": "refined_fuel",
			"candidate_good_ids": ["refined_fuel", "crude_oil", "coke", "coal"],
			"per_cell": 30 * GOODS_SCALE, "floor": 150 * GOODS_SCALE},
		{"category_id": "electrical_precision_parts", "category_name": "精密机件", "good_id": "machine_parts",
			"candidate_good_ids": ["machine_parts", "precision_tools", "scientific_instruments", "steel"],
			"per_cell": 8 * GOODS_SCALE, "floor": 40 * GOODS_SCALE}],
	# atomic -> information
	[{"category_id": "atomic_polymers", "category_name": "高分子材", "good_id": "plastics",
			"candidate_good_ids": ["plastics", "petrochemicals", "synthetic_fiber", "synthetic_rubber", "industrial_chemicals"],
			"per_cell": 30 * GOODS_SCALE, "floor": 150 * GOODS_SCALE},
		{"category_id": "atomic_electronics", "category_name": "电子电工", "good_id": "electronic_components",
			"candidate_good_ids": ["electronic_components", "radio_equipment", "insulated_cable", "household_appliances", "electrical_equipment"],
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "atomic_biomed_chemicals", "category_name": "现代医药", "good_id": "pharmaceuticals",
			"candidate_good_ids": ["pharmaceuticals", "antibiotics", "detergent", "processed_food"],
			"per_cell": 15 * GOODS_SCALE, "floor": 75 * GOODS_SCALE},
		{"category_id": "atomic_advanced_machinery", "category_name": "先进装备", "good_id": "industrial_machinery",
			"candidate_good_ids": ["industrial_machinery", "aluminum", "stainless_steel", "automobiles"],
			"per_cell": 6 * GOODS_SCALE, "floor": 30 * GOODS_SCALE}],
	# information -> intelligent
	[{"category_id": "info_computing_systems", "category_name": "计算终端", "good_id": "computers",
			"candidate_good_ids": ["computers", "industrial_machinery", "scientific_instruments"],
			"per_cell": 10 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "info_integrated_circuits", "category_name": "集成电路", "good_id": "semiconductors",
			"candidate_good_ids": ["semiconductors", "electronic_components"],
			"per_cell": 10 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "info_telecom_networks", "category_name": "现代通信", "good_id": "telecom_equipment",
			"candidate_good_ids": ["telecom_equipment", "radio_equipment", "insulated_cable"],
			"per_cell": 6 * GOODS_SCALE, "floor": 40 * GOODS_SCALE}],
]

static var _eras_cache: Array[Dictionary] = []


static func era_metadata() -> Array[Dictionary]:
	if _eras_cache.is_empty():
		_eras_cache = TechnologyCatalogScript.public_era_metadata()
	return _eras_cache


static func era_count() -> int:
	return era_metadata().size()


static func era_name(era_index: int) -> String:
	var eras := era_metadata()
	if era_index < 0 or era_index >= eras.size():
		return ""
	return String(eras[era_index].get("display_name", ""))


static func era_id(era_index: int) -> String:
	var eras := era_metadata()
	if era_index < 0 or era_index >= eras.size():
		return ""
	return String(eras[era_index].get("id", ""))


static func milestone_id(era_index: int) -> StringName:
	var eras := era_metadata()
	if era_index < 0 or era_index >= eras.size():
		return &""
	return StringName(eras[era_index].get("milestone_id", ""))


static func is_valid_target(target_era: int) -> bool:
	return target_era >= MIN_TARGET_ERA and target_era <= MAX_ERA_INDEX \
		and target_era < era_count()


static func uses_high_era_share(target_era: int) -> bool:
	return is_valid_target(target_era) and target_era >= HIGH_ERA_SHARE_MIN_TARGET_ERA


static func min_qualifying_era(target_era: int) -> int:
	return maxi(1, target_era - 3) if uses_high_era_share(target_era) else 0


## Derives dense era index tables for every building type (latest era among its
## technology_tags and required_technology_tags) and every profession (earliest
## era among buildings that own or employ it; unemployed / unreferenced = 0).
static func compile_era_tables(technology_catalog: Dictionary,
		economy_catalog: Dictionary) -> Dictionary:
	var era_order: PackedStringArray = technology_catalog.get(
		"technology_era_ids_ordered", PackedStringArray())
	var tech_ids: PackedStringArray = technology_catalog.get(
		"technology_ids", PackedStringArray())
	var tech_eras: PackedStringArray = technology_catalog.get(
		"technology_era_ids", PackedStringArray())
	var tech_era_by_id := {}
	for i in range(mini(tech_ids.size(), tech_eras.size())):
		var rank := era_order.find(String(tech_eras[i]))
		if rank >= 0:
			tech_era_by_id[String(tech_ids[i])] = rank
	var bldg_ids: PackedStringArray = economy_catalog.get(
		"building_type_ids", PackedStringArray())
	var tag_offsets: PackedInt32Array = economy_catalog.get(
		"building_technology_tag_offsets", PackedInt32Array())
	var tags: PackedStringArray = economy_catalog.get(
		"building_technology_tags", PackedStringArray())
	var req_offsets: PackedInt32Array = economy_catalog.get(
		"building_required_technology_tag_offsets", PackedInt32Array())
	var req_tags: PackedStringArray = economy_catalog.get(
		"building_required_technology_tags", PackedStringArray())
	var building_eras := PackedInt32Array()
	building_eras.resize(bldg_ids.size())
	for b in range(bldg_ids.size()):
		var best := 0
		if b + 1 < tag_offsets.size():
			for i in range(maxi(0, int(tag_offsets[b])), mini(int(tag_offsets[b + 1]), tags.size())):
				var rank := int(tech_era_by_id.get(String(tags[i]), -1))
				if rank > best:
					best = rank
		if b + 1 < req_offsets.size():
			for i in range(maxi(0, int(req_offsets[b])), mini(int(req_offsets[b + 1]), req_tags.size())):
				var rank := int(tech_era_by_id.get(String(req_tags[i]), -1))
				if rank > best:
					best = rank
		building_eras[b] = best
	var prof_ids: PackedStringArray = economy_catalog.get(
		"profession_ids", PackedStringArray())
	var profession_eras := PackedInt32Array()
	profession_eras.resize(prof_ids.size())
	profession_eras.fill(-1)
	var owners: PackedInt32Array = economy_catalog.get(
		"building_owner_profession_ids", PackedInt32Array())
	var emp_offsets: PackedInt32Array = economy_catalog.get(
		"building_employee_offsets", PackedInt32Array())
	var emp_ids: PackedInt32Array = economy_catalog.get(
		"building_employee_profession_ids", PackedInt32Array())
	for b in range(building_eras.size()):
		var b_era := int(building_eras[b])
		if b < owners.size():
			var owner := int(owners[b])
			if owner >= 0 and owner < profession_eras.size() \
					and (profession_eras[owner] < 0 or b_era < profession_eras[owner]):
				profession_eras[owner] = b_era
		if b + 1 < emp_offsets.size():
			for i in range(maxi(0, int(emp_offsets[b])), mini(int(emp_offsets[b + 1]), emp_ids.size())):
				var emp := int(emp_ids[i])
				if emp >= 0 and emp < profession_eras.size() \
						and (profession_eras[emp] < 0 or b_era < profession_eras[emp]):
					profession_eras[emp] = b_era
	for p in range(profession_eras.size()):
		if profession_eras[p] < 0:
			profession_eras[p] = 0
	return {
		"building_type_eras": building_eras,
		"profession_eras": profession_eras,
	}


static func population_threshold(target_era: int, territory_count: int = 1) -> int:
	return int(POPULATION_THRESHOLDS[target_era]) + int(POPULATION_PER_CELL[target_era]) \
		* maxi(1, territory_count) if is_valid_target(target_era) else 0


static func building_threshold(target_era: int, territory_count: int = 1) -> int:
	return int(BUILDING_THRESHOLDS[target_era]) + int(BUILDINGS_PER_CELL[target_era]) \
		* maxi(1, territory_count) if is_valid_target(target_era) else 0


static func trade_order_threshold(target_era: int, territory_count: int = 1) -> int:
	return int(TRADE_ORDER_THRESHOLDS[target_era]) + int(TRADE_ORDERS_PER_CELL[target_era]) \
		* maxi(1, territory_count) if is_valid_target(target_era) else 0


static func procurement_goods(target_era: int) -> Array:
	if not is_valid_target(target_era):
		return []
	var rows := (PROCUREMENT[target_era] as Array).duplicate(true)
	for row: Dictionary in rows:
		row["floor"] = int(row.floor) * int(PROCUREMENT_MULTIPLIERS[target_era])
		row["per_cell"] = int(row.per_cell) * int(PROCUREMENT_MULTIPLIERS[target_era])
	return rows


## Required quantity (GOODS_SCALE units) for one procurement row.
static func required_quantity(row: Dictionary, territory_count: int) -> int:
	return int(row.get("floor", 0)) + int(row.get("per_cell", 0)) * maxi(1, territory_count)


## Milestones granted before the target milestone when the country lacks them.
## Only the first advancement has a prelude: the stone milestone.
static func prelude_milestone_ids(target_era: int) -> Array[StringName]:
	var out: Array[StringName] = []
	if target_era == MIN_TARGET_ERA:
		out.append(milestone_id(0))
	return out


## Player-facing buff lines from a milestone's explicit modifier terms.
static func milestone_buff_lines(milestone_technology_id: StringName) -> PackedStringArray:
	var ids: Array[StringName] = [milestone_technology_id]
	return _aggregate_buff_lines(ids)


static func _milestone_terms(milestone_technology_id: StringName) -> Array:
	for definition in TechnologyCatalogScript.public_definitions():
		if StringName(definition.get("id", "")) == milestone_technology_id:
			return definition.get("modifier_terms", [])
	return []


## 多个里程碑的修饰词按「主语 + 统计项」累加后再出文案：首次晋升会同时授予
## 石器前置里程碑与目标里程碑，两边常出现同一主语（如全社会经济产出两次 +7%），
## 平铺出来会像笔误，也让玩家无法判断是否叠加。
static func _aggregate_buff_lines(ids: Array[StringName]) -> PackedStringArray:
	var order: Array[String] = []
	var cells := {}
	for id in ids:
		for term_value in _milestone_terms(id):
			var term: Dictionary = term_value
			var subject := ValidatorScript.modifier_effect_subject(term)
			var stat := String(term.get("stat", ""))
			var key := subject + "|" + stat
			if not cells.has(key):
				cells[key] = {"subject": subject, "stat": stat, "delta": 0.0}
				order.append(key)
			cells[key]["delta"] = float(cells[key]["delta"]) \
				+ ValidatorScript.modifier_delta_fraction(term)
	var out := PackedStringArray()
	for key in order:
		var cell: Dictionary = cells[key]
		out.append("%s %s" % [String(cell.subject), ValidatorScript.modifier_delta_text(
			float(cell.delta), String(cell.stat))])
	return out


## Buffs granted by advancing into `target_era`. `include_prelude` adds the
## stone milestone lines when that milestone will be granted too.
static func buff_lines(target_era: int, include_prelude: bool = false) -> PackedStringArray:
	if not is_valid_target(target_era):
		return PackedStringArray()
	var ids: Array[StringName] = []
	if include_prelude:
		ids.append_array(prelude_milestone_ids(target_era))
	ids.append(milestone_id(target_era))
	return _aggregate_buff_lines(ids)


## Every good id referenced by the rules (for catalog validation tests).
static func all_good_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for rows in PROCUREMENT:
		for row_value in rows:
			var row: Dictionary = row_value
			var primary := String(row.get("good_id", ""))
			if not primary.is_empty() and not out.has(primary):
				out.append(primary)
			for cand in row.get("candidate_good_ids", []):
				var gid := String(cand)
				if not gid.is_empty() and not out.has(gid):
					out.append(gid)
	return out


## Candidate good ids for `(target_era, primary_good_id)`.
static func candidate_good_ids_for(target_era: int, good_id: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not is_valid_target(target_era):
		return out
	for row_value in PROCUREMENT[target_era]:
		var row: Dictionary = row_value
		if String(row.get("good_id", "")) == good_id:
			for cand in row.get("candidate_good_ids", [good_id]):
				out.append(String(cand))
			return out
	return out
