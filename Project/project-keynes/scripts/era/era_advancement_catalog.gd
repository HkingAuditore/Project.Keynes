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
## v8：取消「高时代职业/建筑占比」硬门槛（置 0），全部时代回归直观的「4 选 3」总量门槛
## （科技必需 + 人口/建筑/贸易任选其二）；时代进步感改由「本时代新产（era_signature）」
## 双层收购篮承担，杜绝用旧时代低阶物资混过晋升收购。
const HIGH_ERA_SHARE_THRESHOLD_BP := 0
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
## v11（2026-12-30）：在 v9 基础上，人口基数与每格要求上调至 2×，
## 建筑基数与每格要求下调至约 1/4（四舍五入取整，1格农耕 150 人 / 75 座）。
const POPULATION_THRESHOLDS := [0, 124, 376, 1000, 2500, 6250, 15000, 37500, 93750,
	225000, 500000]
const BUILDING_THRESHOLDS := [0, 63, 125, 250, 438, 750, 1250, 2000, 3125, 4688,
	6875]
## v10（2026-12-29）：本时代贸易次数改为前低后高的递增曲线（相对旧值约 4×→50×），
## 7 格王国→帝国 3400→51000，贴近实际存档中人口/科技进度节奏。
const TRADE_ORDER_THRESHOLDS := [0, 1000, 7500, 30000, 100000, 275000, 675000,
	1600000, 3600000, 8000000, 17500000]
## Total gate = national base above + per-cell requirement × currently owned cells.
const POPULATION_PER_CELL := [0, 26, 50, 100, 188, 312, 500, 750, 1126, 1500, 2250]
const BUILDINGS_PER_CELL := [0, 12, 19, 25, 31, 38, 44, 50, 56, 63, 75]
const TRADE_ORDERS_PER_CELL := [0, 200, 1000, 3000, 8000, 20000, 45000, 100000, 240000,
	540000, 1200000]
## Scale the authored goods basket by 50× in the first transition up to 265× in the last.
const PROCUREMENT_MULTIPLIERS := [0, 50, 60, 75, 90, 110, 135, 160, 190, 225, 265]

## Goods are chosen from what a country can already produce in the era it is
## leaving (technology tags and hard inputs of each good resolve to that era or earlier).
## They must also be **actually buyable**: the first advancement happens in the
## opening economy, whose local market only trades clothing / meat /
## gathered_plants / logs (verified in a real session). A good that nobody
## produces yet stalls the purchase forever at partial progress — flint did.
##
## v8 双层收购架构（target_era >= 2）：
## - `era_signature = true`（本时代新产专槽，每代 2–3 槽）：严格限定离开该时代时新解锁的
##   代表性工艺产品，允许同代不同路线互替（防止内陆/和平流派卡死），禁止用旧时代低阶物资混充。
## - `era_signature = false`（当代配套槽，每代 1–2 槽）：支撑时代跃迁的同期基础建材、能源或原料。
## Each procurement row defines a functional category (`category_id`, `category_name`)
## backed by pairwise-disjoint substitutable `candidate_good_ids`. `good_id` remains the
## canonical primary good so legacy callers, icons, and save migrations continue to work.
const PROCUREMENT := [
	[],
	# stone -> agrarian（开局石器经济，确保首日市场即可购齐）
	[{"category_id": "stone_building_material", "category_name": "营建原材", "good_id": "logs",
			"candidate_good_ids": ["logs", "raw_stone", "adobe_brick"],
			"era_signature": false,
			"per_cell": 20 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "stone_staple_food", "category_name": "基础口粮", "good_id": "gathered_plants",
			"candidate_good_ids": ["gathered_plants", "fish", "prepared_staples", "grain", "rice_grain", "potatoes"],
			"era_signature": false,
			"per_cell": 30 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "stone_protein_raiment", "category_name": "狩猎衣被", "good_id": "meat",
			"candidate_good_ids": ["meat", "clothing", "raw_hide", "fur"],
			"era_signature": false,
			"per_cell": 15 * GOODS_SCALE, "floor": 30 * GOODS_SCALE}],
	# agrarian -> kingdom（农耕新产：铜器冶铸、砖木营造、织造盐饮 + 农牧配套）
	[{"category_id": "agrarian_copper_craft", "category_name": "铜器冶铸", "good_id": "copper_tools",
			"candidate_good_ids": ["copper_tools", "copper", "bronze_weapons"],
			"era_signature": true,
			"per_cell": 5 * GOODS_SCALE, "floor": 12 * GOODS_SCALE},
		{"category_id": "agrarian_bricks_lumber", "category_name": "砖木营造", "good_id": "bricks",
			"candidate_good_ids": ["bricks", "lumber"],
			"era_signature": true,
			"per_cell": 20 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "agrarian_textile_provisions", "category_name": "织造饮油", "good_id": "cloth",
			"candidate_good_ids": ["cloth", "beverages", "edible_oil"],
			"era_signature": true,
			"per_cell": 15 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "agrarian_supporting_base", "category_name": "农牧盐炭", "good_id": "charcoal",
			"candidate_good_ids": ["charcoal", "salt", "pottery", "adobe_brick", "wool", "livestock_products"],
			"era_signature": false,
			"per_cell": 20 * GOODS_SCALE, "floor": 50 * GOODS_SCALE}],
	# kingdom -> empire（王国新产：铁器冶锻、造纸玻璃、构件采煤 + 王国配套）
	[{"category_id": "kingdom_iron_forging", "category_name": "铁器冶锻", "good_id": "wrought_iron",
			"candidate_good_ids": ["wrought_iron", "tools", "iron_weapons", "iron_armor"],
			"era_signature": true,
			"per_cell": 8 * GOODS_SCALE, "floor": 25 * GOODS_SCALE},
		{"category_id": "kingdom_paper_glass", "category_name": "造纸玻璃", "good_id": "paper",
			"candidate_good_ids": ["paper", "glass"],
			"era_signature": true,
			"per_cell": 6 * GOODS_SCALE, "floor": 18 * GOODS_SCALE},
		{"category_id": "kingdom_masonry_coal", "category_name": "构件采煤", "good_id": "construction_components",
			"candidate_good_ids": ["construction_components", "coal", "leather", "fertilizer"],
			"era_signature": true,
			"per_cell": 20 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "kingdom_supporting_base", "category_name": "王国工建", "good_id": "bricks",
			"candidate_good_ids": ["bricks", "lumber", "horses", "charcoal"],
			"era_signature": false,
			"per_cell": 25 * GOODS_SCALE, "floor": 80 * GOODS_SCALE}],
	# empire -> exploration（帝国新产：典籍木器、华服日化、火药铜炮 + 帝国配套）
	[{"category_id": "empire_printing_craft", "category_name": "典籍木器", "good_id": "printed_materials",
			"candidate_good_ids": ["printed_materials", "furniture"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 30 * GOODS_SCALE},
		{"category_id": "empire_court_goods", "category_name": "华服日化", "good_id": "fine_clothing",
			"candidate_good_ids": ["fine_clothing", "soap"],
			"era_signature": true,
			"per_cell": 12 * GOODS_SCALE, "floor": 35 * GOODS_SCALE},
		{"category_id": "empire_gunpowder_ordnance", "category_name": "火药铜炮", "good_id": "black_powder",
			"candidate_good_ids": ["black_powder", "bronze_cannon", "sulfur"],
			"era_signature": true,
			"per_cell": 8 * GOODS_SCALE, "floor": 25 * GOODS_SCALE},
		{"category_id": "empire_supporting_base", "category_name": "帝国材器", "good_id": "tools",
			"candidate_good_ids": ["tools", "wrought_iron", "construction_components", "lumber"],
			"era_signature": false,
			"per_cell": 25 * GOODS_SCALE, "floor": 80 * GOODS_SCALE}],
	# exploration -> enlightenment（探索新产：远洋新材、火器炸药 + 典籍玻璃/造船工料配套）
	[{"category_id": "exploration_oceanic_rubber", "category_name": "远洋新材", "good_id": "oceanic_vessels",
			"candidate_good_ids": ["oceanic_vessels", "natural_rubber"],
			"era_signature": true,
			"per_cell": 8 * GOODS_SCALE, "floor": 30 * GOODS_SCALE},
		{"category_id": "exploration_firearms_explosives", "category_name": "火器炸药", "good_id": "explosives",
			"candidate_good_ids": ["explosives", "matchlocks"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 40 * GOODS_SCALE},
		{"category_id": "exploration_print_glass", "category_name": "典籍玻璃", "good_id": "printed_materials",
			"candidate_good_ids": ["printed_materials", "glass", "paper"],
			"era_signature": false,
			"per_cell": 15 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "exploration_metal_timber", "category_name": "造船工料", "good_id": "tools",
			"candidate_good_ids": ["tools", "lumber", "cloth", "wrought_iron"],
			"era_signature": false,
			"per_cell": 20 * GOODS_SCALE, "floor": 80 * GOODS_SCALE}],
	# enlightenment -> steam（启蒙新产：近代混凝土、近代食品 + 煤铁能源/启蒙工技配套）
	[{"category_id": "enlightenment_concrete", "category_name": "近代混凝土", "good_id": "concrete",
			"candidate_good_ids": ["concrete"],
			"era_signature": true,
			"per_cell": 20 * GOODS_SCALE, "floor": 80 * GOODS_SCALE},
		{"category_id": "enlightenment_processed_food", "category_name": "近代食品", "good_id": "processed_food",
			"candidate_good_ids": ["processed_food"],
			"era_signature": true,
			"per_cell": 15 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "enlightenment_coal_iron", "category_name": "煤铁能源", "good_id": "coal",
			"candidate_good_ids": ["coal", "wrought_iron", "tools"],
			"era_signature": false,
			"per_cell": 45 * GOODS_SCALE, "floor": 180 * GOODS_SCALE},
		{"category_id": "enlightenment_explosives_print", "category_name": "启蒙工技", "good_id": "explosives",
			"candidate_good_ids": ["explosives", "printed_materials", "oceanic_vessels", "glass"],
			"era_signature": false,
			"per_cell": 12 * GOODS_SCALE, "floor": 50 * GOODS_SCALE}],
	# steam -> electrical（蒸汽新产：工业钢材、蒸汽重机、近代化工 + 蒸汽基建配套）
	[{"category_id": "steam_industrial_steel", "category_name": "工业钢材", "good_id": "steel",
			"candidate_good_ids": ["steel", "rifles", "steel_artillery"],
			"era_signature": true,
			"per_cell": 25 * GOODS_SCALE, "floor": 120 * GOODS_SCALE},
		{"category_id": "steam_prime_machinery", "category_name": "蒸汽重机", "good_id": "steam_engines",
			"candidate_good_ids": ["steam_engines", "industrial_machinery", "railway_equipment"],
			"era_signature": true,
			"per_cell": 5 * GOODS_SCALE, "floor": 25 * GOODS_SCALE},
		{"category_id": "steam_industrial_chemicals", "category_name": "近代化工", "good_id": "industrial_chemicals",
			"candidate_good_ids": ["industrial_chemicals"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "steam_supporting_infra", "category_name": "蒸汽基建", "good_id": "concrete",
			"candidate_good_ids": ["concrete", "coal", "construction_components", "glass"],
			"era_signature": false,
			"per_cell": 30 * GOODS_SCALE, "floor": 150 * GOODS_SCALE}],
	# electrical -> atomic（电气新产：电力引擎、石油燃料、现代医药 + 重工基干配套）
	[{"category_id": "electrical_power_drive", "category_name": "电力引擎", "good_id": "electricity",
			"candidate_good_ids": ["electricity", "engines"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "electrical_oil_fuel", "category_name": "石油燃料", "good_id": "refined_fuel",
			"candidate_good_ids": ["refined_fuel", "crude_oil"],
			"era_signature": true,
			"per_cell": 25 * GOODS_SCALE, "floor": 120 * GOODS_SCALE},
		{"category_id": "electrical_pharma", "category_name": "现代医药", "good_id": "pharmaceuticals",
			"candidate_good_ids": ["pharmaceuticals"],
			"era_signature": true,
			"per_cell": 12 * GOODS_SCALE, "floor": 60 * GOODS_SCALE},
		{"category_id": "electrical_supporting_steel", "category_name": "重工基干", "good_id": "steel",
			"candidate_good_ids": ["steel", "industrial_machinery", "industrial_chemicals", "concrete"],
			"era_signature": false,
			"per_cell": 15 * GOODS_SCALE, "floor": 75 * GOODS_SCALE}],
	# atomic -> information（原子新产：电子电器、合成材料、轻金属核材 + 现代能源医药配套）
	[{"category_id": "atomic_electronics_appliances", "category_name": "电子电器", "good_id": "electronic_components",
			"candidate_good_ids": ["electronic_components", "radio_equipment", "electrical_equipment", "household_appliances"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "atomic_synthetic_polymers", "category_name": "合成材料", "good_id": "plastics",
			"candidate_good_ids": ["plastics", "synthetic_fiber", "ballistic_armor"],
			"era_signature": true,
			"per_cell": 25 * GOODS_SCALE, "floor": 120 * GOODS_SCALE},
		{"category_id": "atomic_light_nuclear_metals", "category_name": "轻金属核材", "good_id": "aluminum",
			"candidate_good_ids": ["aluminum", "nuclear_fuel", "rare_earth_metals"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 50 * GOODS_SCALE},
		{"category_id": "atomic_supporting_modern", "category_name": "现代能源医药", "good_id": "refined_fuel",
			"candidate_good_ids": ["refined_fuel", "pharmaceuticals", "automobiles", "engines"],
			"era_signature": false,
			"per_cell": 15 * GOODS_SCALE, "floor": 75 * GOODS_SCALE}],
	# information -> intelligent（信息新产：计算系统、电子与制导 + 先进材装配套）
	[{"category_id": "info_computing_systems", "category_name": "计算系统", "good_id": "computers",
			"candidate_good_ids": ["computers"],
			"era_signature": true,
			"per_cell": 8 * GOODS_SCALE, "floor": 45 * GOODS_SCALE},
		{"category_id": "info_precision_comms", "category_name": "电子与制导", "good_id": "electronic_components",
			"candidate_good_ids": ["electronic_components", "radio_equipment", "guided_munitions", "missile_launchers"],
			"era_signature": true,
			"per_cell": 10 * GOODS_SCALE, "floor": 55 * GOODS_SCALE},
		{"category_id": "info_supporting_materials", "category_name": "先进材装", "good_id": "plastics",
			"candidate_good_ids": ["plastics", "aluminum", "electrical_equipment", "nuclear_fuel"],
			"era_signature": false,
			"per_cell": 15 * GOODS_SCALE, "floor": 75 * GOODS_SCALE}],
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
	return HIGH_ERA_SHARE_THRESHOLD_BP > 0 and is_valid_target(target_era) \
		and target_era >= HIGH_ERA_SHARE_MIN_TARGET_ERA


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


## Whether `(target_era, primary_good_id)` is an era-signature procurement slot
## (strictly current-era newly unlocked products, no legacy early-era substitutes).
static func is_era_signature_slot(target_era: int, good_id: String) -> bool:
	if not is_valid_target(target_era):
		return false
	for row_value in PROCUREMENT[target_era]:
		var row: Dictionary = row_value
		if String(row.get("good_id", "")) == good_id:
			return bool(row.get("era_signature", false))
	return false
