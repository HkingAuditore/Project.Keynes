extends RefCounted
## Shared read-only typography. Never infer magnitude, sign of utility or activation from prose.
const THEMES := ["田园", "商路", "百工", "学术", "开拓", "民生", "治事"]
const COLORS := [Color("486541"), Color("205765"), Color("924525"), Color("394c70"), Color("9d5827"), Color("94382f"), Color("664658")]
const GROUPS := [
	"afforestation corn_expert rain_prayer cold_resist rain_farming valley_farm tide_living drought_stores shared_water overfish rural_urban_symbiosis simple_building_agriculture_output simple_good_grain_output simple_good_fish_output simple_good_logs_output simple_good_cotton_fiber_output simple_building_pastoral_camp_output simple_building_freshwater_fishing_camp_output simple_building_deadwood_gathering_camp_output simple_good_livestock_products_output simple_good_rice_grain_output simple_good_vegetables_output simple_good_flax_fiber_output simple_good_medicinal_herbs_output simple_good_gathered_plants_output simple_regen_timber simple_regen_freshwater_fish simple_regen_marine_fish simple_regen_pasture simple_regen_wild_game simple_extract_timber simple_extract_freshwater_fish simple_extract_marine_fish simple_extract_wild_game",
	"trade_zealot market_boom branch_network trade_nation market_bully crossroads_emporium trade_sparks_industry guild_putting_out famine_broker prefecture_chamber guild_consortium gold_rush_frenzy canal_transshipment simple_trade simple_trade_grain simple_trade_iron_ore simple_trade_coal simple_trade_cloth simple_trade_logs simple_trade_beverages simple_trade_fine_clothing simple_trade_pottery simple_trade_salt",
	"production_boost mountain_vein many_resources industry_cluster thrift_output one_industry_city city_chain lucky_pair specialized_industry versatile_crafts complete_chain local_monopoly century_shop furnace_devours_woods district_full_chain speculative_bubble mine_smelter_union district_monoculture hinterland_tribute simple_building_manufacturing_output simple_building_extractive_output simple_building_brewery_output simple_building_pottery_kiln_output simple_good_raw_stone_output simple_good_wrought_iron_output simple_good_copper_output simple_good_coal_output simple_good_gold_output simple_good_cloth_output simple_good_clothing_output simple_good_beverages_output simple_good_tools_output simple_good_processed_food_output simple_building_bloomery_output simple_building_cottage_weaving_output simple_building_lumber_plant_output simple_building_processed_food_plant_output simple_good_salt_output simple_good_clay_output simple_good_bricks_output simple_good_lumber_output simple_good_leather_output simple_good_paper_output simple_good_steel_output simple_good_glass_output simple_good_pottery_output simple_good_furniture_output simple_good_iron_ore_output simple_good_copper_ore_output simple_good_charcoal_output simple_good_edible_oil_output simple_good_electricity_output simple_good_fine_clothing_output simple_good_soap_output simple_good_prepared_staples_output simple_inputs simple_input_logs simple_input_coal simple_input_iron_ore simple_input_copper_ore simple_input_grain simple_input_cloth simple_input_tools simple_input_charcoal simple_input_lumber simple_input_clay simple_input_steel simple_input_electricity simple_input_paper simple_input_leather simple_input_crude_oil simple_input_raw_stone simple_input_salt simple_extract_coal simple_extract_iron_ore simple_extract_copper_ore simple_extract_gold_ore simple_extract_oil simple_extract_salt simple_extract_stone simple_extract_sulfur simple_extract_bauxite simple_extract_rare_earth simple_extract_clay",
	"knowledge_spread family_learning overseas_scholars ancestral_precept simple_building_knowledge_output",
	"expansionism city_founder remote_kin colonial_tribute hinterland_stronghold",
	"birth_plenty birth_decline hedonism hardship heat_stress branching_households wealthy_few_heirs baby_boom_expansion work_relief many_trades district_heating simple_need_staple_food_consumption_cut simple_need_clothing_consumption simple_need_clothing_consumption_cut simple_good_processed_food_consumption simple_need_education_culture_consumption simple_need_home_energy_consumption_cut simple_good_beverages_consumption simple_need_staple_food_consumption simple_need_household_goods_consumption simple_need_household_goods_consumption_cut simple_need_luxury_consumption simple_need_durable_goods_consumption simple_good_pottery_consumption simple_good_adobe_brick_consumption simple_consumption_cut simple_need_protein simple_need_produce simple_need_hygiene simple_need_seasoning simple_need_recreation simple_need_domestic_wares simple_need_housing simple_need_work_equipment simple_need_healthcare simple_birth simple_household_clothing simple_household_grain simple_household_furniture simple_household_pottery simple_household_logs simple_household_paper simple_household_household_appliances simple_household_processed_food simple_household_cloth simple_household_soap simple_household_fish simple_satisfaction simple_satisfaction_agricultural_worker simple_satisfaction_industrial_worker simple_satisfaction_merchant simple_satisfaction_scholar simple_satisfaction_artisan simple_satisfaction_miner simple_satisfaction_forager simple_satisfaction_unemployed simple_satisfaction_tenant_farmer simple_satisfaction_subsistence_farmer",
	"patronage_house retain_lineage absorb_all new_nobility split_dowry break_with_past siphon_metropolis district_kin_network tribute_metropolis oligarch_rivalry tax_farmer_magnate",
]
const ROMAN := ["Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"]

static func theme_index(key: String) -> int:
	var id := key.trim_prefix("family.effect.")
	for i in GROUPS.size():
		if id in String(GROUPS[i]).split(" "): return i
	return -1


# A magnitude is not necessarily a percentage. Only define a unit for programs
# whose command consumes that exact quantity; keep native prose for other programs.
const DIRECT := {
	"trade_sparks_industry": ["每层制造产量", "商路织造", "trade.arrival", "i003_manufacturing"],
	"valley_farm": ["农业产量", "联渠共耕", "terrain.floodplain", "i030_floodplain"],
	"colonial_tribute": ["", "同乡远拓", "settlement.claim", "i025_pioneer"],
}

# Search vocabulary only. Never determines eligibility, magnitude or rewards.
# Each value starts with mechanism role and scope, followed by searchable terms.
const PLAY := {
	"simple_building_agriculture_output":"起点 本城 常驻 农业",
	"simple_building_manufacturing_output":"起点 本城 常驻 工业",
	"simple_building_extractive_output":"起点 本城 常驻 产业",
	"simple_building_knowledge_output":"起点 本城 常驻 知识",
	"simple_building_brewery_output":"起点 本城 常驻 建筑 生产",
	"simple_building_pottery_kiln_output":"起点 本城 常驻 建筑 生产",
	"simple_good_grain_output":"起点 本城 常驻 商品 生产",
	"simple_good_fish_output":"起点 本城 常驻 商品 生产",
	"simple_good_logs_output":"起点 本城 常驻 商品 生产",
	"simple_good_raw_stone_output":"起点 本城 常驻 商品 生产",
	"simple_good_wrought_iron_output":"起点 本城 常驻 商品 生产",
	"simple_good_copper_output":"起点 本城 常驻 商品 生产",
	"simple_good_coal_output":"起点 本城 常驻 商品 生产",
	"simple_good_gold_output":"起点 本城 常驻 商品 生产",
	"simple_good_cotton_fiber_output":"起点 本城 常驻 商品 生产",
	"simple_good_cloth_output":"起点 本城 常驻 商品 生产",
	"simple_good_clothing_output":"起点 本城 常驻 商品 生产",
	"simple_good_beverages_output":"起点 本城 常驻 商品 生产",
	"simple_good_tools_output":"起点 本城 常驻 商品 生产",
	"simple_good_processed_food_output":"起点 本城 常驻 商品 生产",
	"simple_need_staple_food_consumption_cut":"起点 本城 常驻 消费",
	"simple_need_clothing_consumption":"起点 本城 常驻 消费",
	"simple_need_clothing_consumption_cut":"起点 本城 常驻 消费",
	"simple_good_processed_food_consumption":"起点 本城 常驻 商品 消费",
	"simple_need_education_culture_consumption":"起点 本城 常驻 消费",
	"simple_need_home_energy_consumption_cut":"起点 本城 常驻 消费",
	"simple_good_beverages_consumption":"起点 本城 常驻 商品 消费",
	"simple_building_pastoral_camp_output":"起点 本城 常驻 建筑 生产",
	"simple_building_freshwater_fishing_camp_output":"起点 本城 常驻 建筑 生产",
	"simple_building_deadwood_gathering_camp_output":"起点 本城 常驻 建筑 生产",
	"simple_building_bloomery_output":"起点 本城 常驻 建筑 生产",
	"simple_building_cottage_weaving_output":"起点 本城 常驻 建筑 生产",
	"simple_building_lumber_plant_output":"起点 本城 常驻 建筑 生产",
	"simple_building_processed_food_plant_output":"起点 本城 常驻 建筑 生产",
	"simple_need_staple_food_consumption":"起点 本城 常驻 消费",
	"simple_need_household_goods_consumption":"起点 本城 常驻 消费",
	"simple_need_household_goods_consumption_cut":"起点 本城 常驻 消费",
	"simple_need_luxury_consumption":"起点 本城 常驻 消费",
	"simple_need_durable_goods_consumption":"起点 本城 常驻 消费",
	"simple_good_pottery_consumption":"起点 本城 常驻 商品 消费",
	"simple_good_adobe_brick_consumption":"起点 本城 常驻 商品 消费",
	"simple_good_livestock_products_output":"起点 本城 常驻 商品 生产",
	"simple_consumption_cut":"起点 本城 常驻 消费",
	"simple_good_rice_grain_output":"起点 本城 常驻 商品 生产",
	"simple_good_vegetables_output":"起点 本城 常驻 商品 生产",
	"simple_good_salt_output":"起点 本城 常驻 商品 生产",
	"simple_good_clay_output":"起点 本城 常驻 商品 生产",
	"simple_good_bricks_output":"起点 本城 常驻 商品 生产",
	"simple_good_lumber_output":"起点 本城 常驻 商品 生产",
	"simple_good_leather_output":"起点 本城 常驻 商品 生产",
	"simple_good_paper_output":"起点 本城 常驻 商品 生产",
	"simple_good_steel_output":"起点 本城 常驻 商品 生产",
	"simple_good_glass_output":"起点 本城 常驻 商品 生产",
	"simple_good_pottery_output":"起点 本城 常驻 商品 生产",
	"simple_good_furniture_output":"起点 本城 常驻 商品 生产",
	"simple_good_iron_ore_output":"起点 本城 常驻 商品 生产",
	"simple_good_copper_ore_output":"起点 本城 常驻 商品 生产",
	"simple_good_flax_fiber_output":"起点 本城 常驻 商品 生产",
	"simple_good_charcoal_output":"起点 本城 常驻 商品 生产",
	"simple_good_edible_oil_output":"起点 本城 常驻 商品 生产",
	"simple_good_electricity_output":"起点 本城 常驻 商品 生产",
	"simple_good_fine_clothing_output":"起点 本城 常驻 商品 生产",
	"simple_good_soap_output":"起点 本城 常驻 商品 生产",
	"simple_good_medicinal_herbs_output":"起点 本城 常驻 商品 生产",
	"simple_good_gathered_plants_output":"起点 本城 常驻 商品 生产",
	"simple_good_prepared_staples_output":"起点 本城 常驻 商品 生产",
	"simple_need_protein":"起点 本城 常驻 消费",
	"simple_need_produce":"起点 本城 常驻 消费",
	"simple_need_hygiene":"起点 本城 常驻 消费",
	"simple_need_seasoning":"起点 本城 常驻 消费",
	"simple_need_recreation":"起点 本城 常驻 消费",
	"simple_need_domestic_wares":"起点 本城 常驻 消费",
	"simple_need_housing":"起点 本城 常驻 消费",
	"simple_need_work_equipment":"起点 本城 常驻 消费",
	"simple_need_healthcare":"起点 本城 常驻 消费",
	"simple_birth":"起点 本城 常驻 人口",
	"simple_regen_timber":"起点 本城 常驻 资源",
	"simple_regen_freshwater_fish":"起点 本城 常驻 资源",
	"simple_regen_marine_fish":"起点 本城 常驻 资源",
	"simple_regen_pasture":"起点 本城 常驻 资源",
	"simple_regen_wild_game":"起点 本城 常驻 资源",
	"simple_trade":"起点 本城 常驻 贸易",
	"simple_trade_grain":"起点 本城 常驻 贸易 商品",
	"simple_trade_iron_ore":"起点 本城 常驻 贸易 商品",
	"simple_trade_coal":"起点 本城 常驻 贸易 商品",
	"simple_trade_cloth":"起点 本城 常驻 贸易 商品",
	"simple_trade_logs":"起点 本城 常驻 贸易 商品",
	"simple_trade_beverages":"起点 本城 常驻 贸易 商品",
	"simple_trade_fine_clothing":"起点 本城 常驻 贸易 商品",
	"simple_trade_pottery":"起点 本城 常驻 贸易 商品",
	"simple_trade_salt":"起点 本城 常驻 贸易 商品",
	"simple_inputs":"起点 本城 常驻 生产",
	"simple_input_logs":"起点 本城 常驻 生产 商品",
	"simple_input_coal":"起点 本城 常驻 生产 商品",
	"simple_input_iron_ore":"起点 本城 常驻 生产 商品",
	"simple_input_copper_ore":"起点 本城 常驻 生产 商品",
	"simple_input_grain":"起点 本城 常驻 生产 商品",
	"simple_input_cloth":"起点 本城 常驻 生产 商品",
	"simple_input_tools":"起点 本城 常驻 生产 商品",
	"simple_input_charcoal":"起点 本城 常驻 生产 商品",
	"simple_input_lumber":"起点 本城 常驻 生产 商品",
	"simple_input_clay":"起点 本城 常驻 生产 商品",
	"simple_input_steel":"起点 本城 常驻 生产 商品",
	"simple_input_electricity":"起点 本城 常驻 生产 商品",
	"simple_input_paper":"起点 本城 常驻 生产 商品",
	"simple_input_leather":"起点 本城 常驻 生产 商品",
	"simple_input_crude_oil":"起点 本城 常驻 生产 商品",
	"simple_input_raw_stone":"起点 本城 常驻 生产 商品",
	"simple_input_salt":"起点 本城 常驻 生产 商品",
	"simple_extract_coal":"起点 本城 常驻 资源",
	"simple_extract_iron_ore":"起点 本城 常驻 资源",
	"simple_extract_copper_ore":"起点 本城 常驻 资源",
	"simple_extract_gold_ore":"起点 本城 常驻 资源",
	"simple_extract_timber":"起点 本城 常驻 资源",
	"simple_extract_oil":"起点 本城 常驻 资源",
	"simple_extract_salt":"起点 本城 常驻 资源",
	"simple_extract_stone":"起点 本城 常驻 资源",
	"simple_extract_sulfur":"起点 本城 常驻 资源",
	"simple_extract_bauxite":"起点 本城 常驻 资源",
	"simple_extract_rare_earth":"起点 本城 常驻 资源",
	"simple_extract_clay":"起点 本城 常驻 资源",
	"simple_extract_freshwater_fish":"起点 本城 常驻 资源",
	"simple_extract_marine_fish":"起点 本城 常驻 资源",
	"simple_extract_wild_game":"起点 本城 常驻 资源",
	"simple_household_clothing":"起点 本城 常驻 消费 商品",
	"simple_household_grain":"起点 本城 常驻 消费 商品",
	"simple_household_furniture":"起点 本城 常驻 消费 商品",
	"simple_household_pottery":"起点 本城 常驻 消费 商品",
	"simple_household_logs":"起点 本城 常驻 消费 商品",
	"simple_household_paper":"起点 本城 常驻 消费 商品",
	"simple_household_household_appliances":"起点 本城 常驻 消费 商品",
	"simple_household_processed_food":"起点 本城 常驻 消费 商品",
	"simple_household_cloth":"起点 本城 常驻 消费 商品",
	"simple_household_soap":"起点 本城 常驻 消费 商品",
	"simple_household_fish":"起点 本城 常驻 消费 商品",
	"simple_satisfaction":"起点 本城 常驻 人口",
	"simple_satisfaction_agricultural_worker":"起点 本城 常驻 人口",
	"simple_satisfaction_industrial_worker":"起点 本城 常驻 人口",
	"simple_satisfaction_merchant":"起点 本城 常驻 人口",
	"simple_satisfaction_scholar":"起点 本城 常驻 人口",
	"simple_satisfaction_artisan":"起点 本城 常驻 人口",
	"simple_satisfaction_miner":"起点 本城 常驻 人口",
	"simple_satisfaction_forager":"起点 本城 常驻 人口",
	"simple_satisfaction_unemployed":"起点 本城 常驻 人口",
	"simple_satisfaction_tenant_farmer":"起点 本城 常驻 人口",
	"simple_satisfaction_subsistence_farmer":"起点 本城 常驻 人口",
	"birth_plenty":"起点 本城 常驻 人口",
	"birth_decline":"起点 本城 常驻 人口",
	"production_boost":"起点 本城 常驻 生产",
	"hedonism":"转化 本城 常驻 消费 代价",
	"afforestation":"起点 本城 常驻 林业",
	"corn_expert":"放大 本城 谷物 农业",
	"rain_prayer":"起点 本城 常驻 降雨",
	"cold_resist":"放大 本城 寒冷",
	"expansionism":"兑现 新城 开拓 人口",
	"hardship":"转化 本城 短缺 消费",
	"trade_zealot":"兑现 本城 到货 贸易 人口",
	"rain_farming":"放大 本城 降雨 农业",
	"heat_stress":"放大 本城 炎热 人口",
	"valley_farm":"放大 本城 洪泛平原 农业",
	"tide_living":"放大 本城 沿海",
	"mountain_vein":"放大 本城 山地 矿产",
	"drought_stores":"放大 本城 旱灾",
	"many_resources":"放大 本城 资源 多元",
	"industry_cluster":"放大 本城 建筑 工业 门槛",
	"thrift_output":"放大 本城 资源 生产",
	"work_relief":"转化 本城 失业",
	"market_boom":"转化 本城 到货 贸易 门槛",
	"city_founder":"兑现 本城 晋升 聚落",
	"ancestral_precept":"兑现 国家 时代",
	"knowledge_spread":"放大 同区 建筑 知识",
	"shared_water":"传播 同区 降雨 河流 洪泛平原 农业",
	"branch_network":"放大 分支 扩张 贸易",
	"overfish":"转化 本城 资源 代价",
	"many_trades":"放大 本城 建筑 多元",
	"one_industry_city":"放大 本城 建筑 专精",
	"city_chain":"放大 本城 产业链",
	"trade_nation":"放大 国家 贸易",
	"patronage_house":"传播 国家 常驻",
	"branching_households":"起点 本族 常驻 人口",
	"market_bully":"转化 本族 常驻 贸易",
	"lucky_pair":"兑现 本族 建造 投资",
	"retain_lineage":"传播 子族 分家 继承",
	"absorb_all":"传播 子族 分家 继承",
	"split_dowry":"传播 子族 分家 继承",
	"break_with_past":"传播 子族 分家 继承",
	"specialized_industry":"放大 本族 资产 专精 代价",
	"versatile_crafts":"放大 本族 产业 多元",
	"complete_chain":"放大 本族 产业链",
	"local_monopoly":"放大 本族 产业链 专精",
	"remote_kin":"放大 分支 扩张",
	"family_learning":"转化 本族 人口 知识",
	"century_shop":"放大 本族 经营 建筑",
	"new_nobility":"兑现 分支 晋升 威望",
	"wealthy_few_heirs":"转化 本族 财富 人口",
	"rural_urban_symbiosis":"转化 同区 农业 工业",
	"crossroads_emporium":"起点 同区 商品 贸易",
	"guild_putting_out":"传播 同区 工业 农业",
	"siphon_metropolis":"转化 同区 人口 代价",
	"furnace_devours_woods":"转化 同区 建筑 工业 代价",
	"famine_broker":"转化 同区 短缺 贸易",
	"district_full_chain":"放大 同区 产业链",
	"prefecture_chamber":"放大 同区 治所 贸易",
	"district_kin_network":"传播 同区 分支",
	"guild_consortium":"放大 同区 多元 贸易",
	"tribute_metropolis":"转化 同区 治所 代价",
	"hinterland_stronghold":"放大 同区 分支",
	"oligarch_rivalry":"放大 同区 家族 竞争",
	"trade_sparks_industry":"转化 本城 到货 贸易 工业 叠层",
	"overseas_scholars":"传播 同区 到货 贸易 知识 叠层",
	"baby_boom_expansion":"转化 本城 人口 投资 叠层",
	"colonial_tribute":"兑现 母城 开拓 晋升 分支 叠层",
	"speculative_bubble":"转化 本城 建造 代价 叠层",
	"gold_rush_frenzy":"转化 本城 到货 贸易 人口 叠层",
	"tax_farmer_magnate":"转化 本族 税负 建造 贸易 叠层 代价",
	"district_heating":"传播 同区 寒冷 消费",
	"mine_smelter_union":"放大 同区 矿产 工业 生产",
	"canal_transshipment":"放大 同区 河流 沿海 贸易",
	"district_monoculture":"放大 同区 专精 代价",
	"hinterland_tribute":"放大 同区 治所 资源 工业",
}

static func search_terms(key: String) -> String:
	return PLAY.get(key.trim_prefix("family.effect."), "")

# Both national and dispatch search describe the published source branch.
# Never attribute an origin's cooperation or current stack to the destination.
static func has_active(build: Dictionary) -> bool:
	if not build.get("applied_keys", []).is_empty(): return true
	for rule: Dictionary in build.get("rows", []):
		if not rule.get("projected", false) and (rule.get("stacks", 0) > 0 or rule.get("bonus_bp", 0) > 0): return true
	return false

# Invert only explicit native links within one domestic registry page. Rows are
# private name-decorated copies; build dictionaries can still alias the publication.
static func attach_assists(rows: Array, day: int) -> void:
	var branches := {}
	for row: Dictionary in rows:
		var build: Dictionary = row.get("build", {})
		if build.get("day") != day or build.get("cell") != row.cell or row.cell < 0: continue
		if not row.get("family_handle", 0) or not row.get("stable_id", 0): continue
		if build.get("stable_id") != row.stable_id: continue
		var key := [row.family_handle, row.cell]
		branches[key] = {} if branches.has(key) else row
	var seen := {}
	for target: Dictionary in branches.values():
		if target.is_empty(): continue
		for link: Dictionary in target.build.rows:
			if link.get("projected", true) or link.get("beneficiary") != target.family_handle: continue
			var provider := int(link.get("provider", 0))
			if not provider or provider == target.family_handle: continue
			var source: Dictionary = branches.get([provider, link.get("provider_cell")], {})
			if source.is_empty() or link.get("provider_stable_id") != source.stable_id: continue
			if target.stable_id == source.stable_id or not link.get("rule_id") or not link.get("combo"): continue
			var identity := [provider, source.cell, target.family_handle, target.cell, link.rule_id]
			if seen.has(identity): continue
			seen[identity] = true
			if not source.build.has("assists"):
				source.build = source.build.duplicate()
				source.build.assists = []
			source.build.assists.append({"combo":link.combo, "name":target.name, "city":target.city})

static func branch_terms(row: Dictionary) -> String:
	var words := PackedStringArray([row.name, row.city, " ".join(row.names), " ".join(row.trait_names)])
	for key in row.effect_keys:
		var index := theme_index(key)
		if index >= 0: words.append(THEMES[index])
		words.append(search_terms(key))
	if row.dispatchable > 0: words.append("可派遣")
	for rule: Dictionary in row.build.rows:
		words.append(rule.combo)
		words.append("有协作来源" if rule.provider else "尚缺协作")
	for aid: Dictionary in row.build.get("assists", []):
		words.append("协助 %s %s %s" % [aid.combo, aid.name, aid.city])
	if has_active(row.build): words.append("效果生效中 增益生效中")
	return " ".join(words).to_lower()


# Display semantics for locally bound, permanent city modifiers covered by
# family_branch_base_rules_test. Do not infer activation from a nonzero scalar:
# triggered and terrain-dependent effects can share the same scalar at 0 and I.
const BASE_CITY := {
	"birth_plenty":"family.charter.city.birth_boost",
	"birth_decline":"family.charter.city.birth_cut",
	"production_boost":"family.city.production_boost_high",
	"hedonism":"family.charter.city.hedonism",
}

static func base_caption(definition: Resource, key: String) -> String:
	var values: PackedInt32Array = definition.magnitude_by_prestige_q16
	var expected := "family.city." + key if key.begins_with("simple_") else String(BASE_CITY.get(key, ""))
	if expected.is_empty() or definition.target_selector_kind != FamilyEffectDefinition.TargetSelectorKind.SOURCE_CELL \
			or definition.lifecycle != FamilyEffectDefinition.Lifecycle.PERMANENT or not definition.conditions.is_empty() \
			or definition.commands.size() != 1 or String(definition.commands[0].definition_key) != expected \
			or values.size() != 6 or values[0] <= 0 or values[0] != values[1]:
		return "Ⅰ档预览"
	return "基础档"


static func rules(definition: Resource) -> Dictionary:
	var key := String(definition.key).trim_prefix("family.effect.")
	var direct: Array = DIRECT.get(key, ["", "", "", ""])
	var tags := search_terms(key).split(" ", false)
	var outputs := PackedStringArray()
	for command in definition.commands: outputs.append(String(command.command_key))
	return {"base_caption":base_caption(definition, key), "role":tags[0] if tags.size() >= 2 else "", "scope":tags[1] if tags.size() >= 2 else "",
		"tags":tags, "outputs":outputs, "triggers":definition.trigger_definition_keys_by_tier,
		"cadence_days":definition.cadence_days, "program_max_stacks":definition.max_stacks,
		"exclusions":definition.exclusion_keys, "id":key, "theme":theme_index(key), "condition":definition.appearance_condition,
		"target":definition.target_copy, "domain":definition.target_domain,
		"operation":definition.operation, "selector":definition.target_selector_kind,
		"tech":definition.prerequisite_technology_keys, "tech_any":definition.prerequisite_technology_any,
		"magnitude":definition.magnitude_by_prestige_q16, "metric":direct[0],
		"unit":"authored", "parameter_unit":"q16", "combo":direct[1],
		"input":direct[2], "trait":direct[3], "lifecycle":definition.lifecycle,
		"stack_policy":definition.stack_policy, "duration":definition.duration_days}

static func identity(card: Dictionary) -> int:
	var stable := int(card.get("stable_id", 0))
	return absi(stable if stable != 0 else String(card.get("family_name", "")).hash())


static func effect_text(item: Dictionary, level: int = 1) -> String:
	var tier := clampi(level, 1, 5) - 1
	# A modifier's input can be calibrated against a non-unit term. For example,
	# valley_farm has strength 9362 but the tier grants 10%, not 14.3%.
	var rows: PackedStringArray = item.get("prestige_descriptions", PackedStringArray())
	var body := rows[tier] if tier < rows.size() else String(item.get("description", ""))
	# Remove only a known tier heading and fixed boilerplate. All parameters, conditions,
	# targets, tradeoffs and durations remain in the same authoritative tier statement.
	body = body.trim_prefix("威望%s：" % ROMAN[tier]).strip_edges().trim_suffix("。")
	for pair in [["该家族分支所在的本地块", "本城"], ["当本地为河流或洪泛平原且发生降雨时，同行政区划全部地块会获得以下效果：", "沿河或洪泛平原降雨 → 同区全格"], ["该家族所在的本地块", "本城"],
			["该家族自身", "本族"], ["该家族拥有的建筑", "家族建筑"], ["该家族", "本族"],
			["会持续获得以下效果：", " · "], ["会获得以下效果：", " · "], ["获得以下效果：", " · "],
			["当本族成功开拓一个新地块时，新开拓的地块 · 初始人口直接增加", "开拓成功 → 新城人口 +"],
			["次跨地区贸易便叠加1层：每层使本地块", "次跨地区贸易到货 → 每层"],
			["每当本家族开拓落户成功或异地分支威望晋升时，起源母城与主城叠加1层：每层", "开拓落户或异地晋升 → 母城与主城每层"],
			["，并一次性增加公共人口", "，另获公共人口 +"], ["当本地为洪泛平原时，本城 · ", "洪泛平原 → "],
			["本地每完成", "本城每"], ["产量提高", "产量 +"], ["产量降低", "产量 −"], ["直接增加", " +"], ["最多累积", "上限"]]:
		body = body.replace(pair[0], pair[1])
	return body


## Country rows and pinned cards must distinguish a future tier from a current yield.
static func branch_lines(names: PackedStringArray, current: PackedStringArray,
		preview: PackedStringArray, level: int) -> PackedStringArray:
	var lines := PackedStringArray()
	for i in names.size():
		var rule := current[i] if i < current.size() else ""
		if level == 0 and (rule.is_empty() or rule.begins_with("当前未达威望")) and i < preview.size() and not preview[i].is_empty():
			rule = "威望Ⅰ解锁 · " + effect_text({"description":preview[i]})
		else:
			rule = effect_text({"description":rule}, level)
		lines.append(names[i] + ("  " + rule if not rule.is_empty() else ""))
	return lines


# Display names are not unique. Only legacy views without IDs use a name join.
static func compact_branch(names: PackedStringArray, current: PackedStringArray,
		preview: PackedStringArray, level: int, build: Dictionary, keys: PackedStringArray) -> Dictionary:
	var rules := branch_lines(names, current, preview, level)
	var extra := PackedStringArray()
	var applied: PackedStringArray = build.get("applied_names", [])
	var ids: PackedStringArray = build.get("applied_keys", [])
	var marked := {}
	for i in applied.size():
		var idx := -1
		if build.has("applied_keys") and not keys.is_empty():
			if i < ids.size() and not ids[i].is_empty() and keys.count(ids[i]) == 1:
				idx = keys.find(ids[i])
		elif names.count(applied[i]) == 1:
			idx = names.find(applied[i])
		if idx < 0 or idx >= rules.size():
			if not extra.has(applied[i]): extra.append(applied[i])
		elif not marked.has(idx):
			marked[idx] = true
			rules[idx] = "已生效 · " + rules[idx]
	var status := build_lines(build, false)
	if not extra.is_empty(): status.append("已生效 · " + "、".join(extra))
	return {"rules":rules, "status":status}

static func trait_text(item: Dictionary) -> String:
	var text := String(item.get("description", "")).trim_suffix("。")
	return text.replace("需求的消费量", "需求").replace("的可能性", "倾向").replace("增加 ", " ↑").replace("减少 ", " ↓").replace("增加", " ↑").replace("减少", " ↓")


static func _percent(bp: int) -> String:
	return str(bp / 100) if bp % 100 == 0 else String.num(float(bp) / 100.0, 2)


static func build_lines(build: Dictionary, include_applied := true) -> PackedStringArray:
	var lines := PackedStringArray()
	for row: Dictionary in build.get("rows", []):
		var linked := int(row.get("provider", 0)) != 0
		var line := ("◆ " if linked else "◇ ") + String(row.combo)
		if linked and not String(row.get("provider_surname", "")).is_empty():
			line += " · %s氏" % row.provider_surname
		if int(row.get("threshold", 0)) > 1:
			line += "  %d/%d · 到货 +%d" % [row.get("progress", 0), row.threshold, row.delta]
		if int(row.get("workshop_days", 0)) > 0:
			line += " · 刷新时实业经营 +%d日" % row.workshop_days
		if row.get("rule_id") == "diaspora":
			line += " · 若开拓新城 %d日" % row.duration_days
		if row.has("stacks"):
			line += "  %d/%d层" % [row.stacks, row.cap]
			if row.stacks > 0 and row.has("stack_contribution_bp"):
				var metric := "制造" if row.rule_id == "loom" else "全产量"
				line += " · %s +%s%%" % [metric, _percent(row.stack_contribution_bp)]
			if row.stacks > 0: line += " · 余%d日" % maxi(0, int(row.expiry_day) - int(build.day))
		elif row.has("water_bp"):
			if row.water_bp > 0: line += " · 联动 +%s%%" % (_percent(row.water_bp))
			if row.skill_bp > 0: line += " · 精耕 +%s%%" % (_percent(row.skill_bp))
			if not row.floodplain: line += " · 需要洪泛平原"
			elif not linked: line += " · 等待同区水利与降雨"
		elif int(row.get("bonus_bp", 0)) > 0:
			line += " · 农业 +%s%%" % (_percent(row.bonus_bp))
		lines.append(line)
	for aid: Dictionary in build.get("assists", []):
		lines.append("◆ 协助%s · %s · %s" % [aid.name, aid.city, aid.combo])
	var applied: PackedStringArray = build.get("applied_names", PackedStringArray())
	if include_applied and not applied.is_empty(): lines.append("已生效 · " + "、".join(applied))
	return lines
