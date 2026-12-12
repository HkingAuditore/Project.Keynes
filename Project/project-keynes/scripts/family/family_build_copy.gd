extends RefCounted
## Shared read-only typography. Never infer magnitude, sign of utility or activation from prose.
const THEMES := ["田园", "商路", "百工", "学术", "开拓", "民生", "治事"]
const COLORS := [Color("486541"), Color("205765"), Color("924525"), Color("394c70"), Color("9d5827"), Color("94382f"), Color("664658")]
const GROUPS := [
	"afforestation corn_expert rain_prayer cold_resist rain_farming valley_farm tide_living drought_stores shared_water overfish rural_urban_symbiosis",
	"trade_zealot market_boom branch_network trade_nation market_bully crossroads_emporium trade_sparks_industry guild_putting_out famine_broker prefecture_chamber guild_consortium gold_rush_frenzy",
	"production_boost mountain_vein many_resources industry_cluster thrift_output one_industry_city city_chain lucky_pair specialized_industry versatile_crafts complete_chain local_monopoly century_shop furnace_devours_woods district_full_chain speculative_bubble",
	"knowledge_spread family_learning overseas_scholars ancestral_precept",
	"expansionism city_founder remote_kin colonial_tribute hinterland_stronghold",
	"birth_plenty birth_decline hedonism hardship heat_stress branching_households wealthy_few_heirs baby_boom_expansion work_relief many_trades",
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

static func rules(definition: Resource) -> Dictionary:
	var key := String(definition.key).trim_prefix("family.effect.")
	var direct: Array = DIRECT.get(key, ["", "", "", ""])
	return {"id":key, "theme":theme_index(key), "condition":definition.appearance_condition,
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
	for pair in [["该家族分支所在的本地块", "本城"], ["当本地为河流或洪泛平原且发生降雨时，本地块及距离1内邻居地块会获得以下效果：", "沿河或洪泛平原降雨 → 本城及邻格"], ["该家族所在的本地块", "本城"],
			["该家族自身", "本族"], ["该家族拥有的建筑", "家族建筑"], ["该家族", "本族"],
			["会持续获得以下效果：", " · "], ["会获得以下效果：", " · "], ["获得以下效果：", " · "],
			["当本族成功开拓一个新地块时，新开拓的地块 · 初始人口直接增加", "开拓成功 → 新城人口 +"],
			["次跨地区贸易便叠加1层：每层使本地块", "次跨地区贸易到货 → 每层"],
			["每当本家族开拓落户成功或异地分支威望晋升时，起源母城与主城叠加1层：每层", "开拓落户或异地晋升 → 母城与主城每层"],
			["，并一次性增加公共人口", "，另获公共人口 +"], ["当本地为洪泛平原时，本城 · ", "洪泛平原 → "],
			["本地每完成", "本城每"], ["产量提高", "产量 +"], ["产量降低", "产量 −"], ["直接增加", " +"], ["最多累积", "上限"]]:
		body = body.replace(pair[0], pair[1])
	return body


static func trait_text(item: Dictionary) -> String:
	var text := String(item.get("description", "")).trim_suffix("。")
	return text.replace("需求的消费量", "需求").replace("的可能性", "倾向").replace("增加 ", " ↑").replace("减少 ", " ↓").replace("增加", " ↑").replace("减少", " ↓")


static func build_lines(build: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for row: Dictionary in build.get("rows", []):
		var linked := int(row.get("provider", 0)) != 0
		var line := ("◆ " if linked else "◇ ") + String(row.combo)
		if linked and not String(row.get("provider_surname", "")).is_empty():
			line += " · %s氏" % row.provider_surname
		if int(row.get("threshold", 0)) > 1:
			line += "  %d/%d · 到货 +%d" % [row.get("progress", 0), row.threshold, row.delta]
		if row.get("rule_id") == "diaspora":
			line += " · 新城落户 %d日" % row.duration_days
		if row.has("stacks"):
			line += "  %d/%d层" % [row.stacks, row.cap]
			if row.stacks > 0: line += " · 余%d日" % maxi(0, int(row.expiry_day) - int(build.day))
		elif row.has("water_bp"):
			if row.water_bp > 0: line += " · 水利 +%s%%" % (float(row.water_bp) / 100.0)
			if row.skill_bp > 0: line += " · 精耕 +%s%%" % (float(row.skill_bp) / 100.0)
			if not row.floodplain: line += " · 需要洪泛平原"
			elif not linked: line += " · 等待邻格水利与降雨"
		elif int(row.get("bonus_bp", 0)) > 0:
			line += " · 农业 +%s%%" % (float(row.bonus_bp) / 100.0)
		lines.append(line)
	return lines
