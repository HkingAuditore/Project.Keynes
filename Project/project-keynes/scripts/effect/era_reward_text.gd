class_name EraRewardText
extends RefCounted

## Translates real era-reward modifier terms into transparent, player-facing
## positive and negative lines so card copy can never drift from runtime math.

const STAT_META := {
	# Output
	"country.output.agriculture_factor": {"label": "全国农业产出", "lower_better": false, "kind": "pct"},
	"country.output.extractive_factor": {"label": "全国采掘产出", "lower_better": false, "kind": "pct"},
	"country.output.manufacturing_factor": {"label": "全国制造业产出", "lower_better": false, "kind": "pct"},
	"country.output.energy_factor": {"label": "全国能源产出", "lower_better": false, "kind": "pct"},
	"country.output.knowledge_factor": {"label": "全国知识产出", "lower_better": false, "kind": "pct"},
	# Research
	"country.research.agriculture_efficiency": {"label": "农业领域科研效率", "lower_better": false, "kind": "pct"},
	"country.research.engineering_efficiency": {"label": "工程领域科研效率", "lower_better": false, "kind": "pct"},
	"country.research.science_efficiency": {"label": "科学领域科研效率", "lower_better": false, "kind": "pct"},
	"country.research.society_efficiency": {"label": "社会领域科研效率", "lower_better": false, "kind": "pct"},
	"country.research.cost_factor": {"label": "科技研发成本", "lower_better": true, "kind": "pct"},
	"country.research.institution_output_factor": {"label": "科研机构产出", "lower_better": false, "kind": "pct"},
	# Economy efficiency & livelihood
	"country.production.input_factor": {"label": "生产原料消耗", "lower_better": true, "kind": "pct"},
	"country.household.consumption_factor": {"label": "居民消费支出", "lower_better": true, "kind": "pct"},
	"country.resource.use_factor": {"label": "自然资源开采消耗", "lower_better": true, "kind": "pct"},
	"country.population.death_factor": {"label": "人口死亡率", "lower_better": true, "kind": "pct"},
	"country.construction.cost_factor": {"label": "建筑建造成本", "lower_better": true, "kind": "pct"},
	"country.construction.time_factor": {"label": "建筑建造工期", "lower_better": true, "kind": "pct"},
	# Trade
	"country.trade.capacity_factor": {"label": "国内贸易运力", "lower_better": false, "kind": "pct"},
	"country.trade.speed_factor": {"label": "国内贸易流通速度", "lower_better": false, "kind": "pct"},
	"country.trade.loss_factor": {"label": "贸易运输损耗", "lower_better": true, "kind": "pct"},
	"country.trade.good.wool.capacity_factor": {"label": "羊毛贸易运力", "lower_better": false, "kind": "pct"},
	"country.trade.good.horses.speed_factor": {"label": "马匹贸易速度", "lower_better": false, "kind": "pct"},
	"country.trade.good.spices.capacity_factor": {"label": "香料贸易运力", "lower_better": false, "kind": "pct"},
	"country.trade.good.iron_ore.capacity_factor": {"label": "铁矿石贸易运力", "lower_better": false, "kind": "pct"},
	"country.trade.good.salt.speed_factor": {"label": "食盐贸易速度", "lower_better": false, "kind": "pct"},
	"country.trade.good.cloth.capacity_factor": {"label": "布匹贸易运力", "lower_better": false, "kind": "pct"},
	"country.trade.good.glass.capacity_factor": {"label": "玻璃贸易运力", "lower_better": false, "kind": "pct"},
	# Climate resilience
	"country.climate.drought_loss_factor": {"label": "干旱灾害损失", "lower_better": true, "kind": "pct"},
	"country.climate.flood_loss_factor": {"label": "洪涝灾害损失", "lower_better": true, "kind": "pct"},
	"country.climate.cold_stress_factor": {"label": "严寒灾害损失", "lower_better": true, "kind": "pct"},
	"country.climate.heat_stress_factor": {"label": "酷热灾害损失", "lower_better": true, "kind": "pct"},
	# Ideology build & synergy
	"country.ideology.point_gain_factor": {"label": "理念点数获取", "lower_better": false, "kind": "pct"},
	"country.ideology.understanding_gain_factor": {"label": "理念理解度积累", "lower_better": false, "kind": "pct"},
	"country.ideology.reroll_cost_factor": {"label": "理念重抽成本", "lower_better": true, "kind": "pct"},
	"country.ideology.point_population_factor": {"label": "人口贡献理念点", "lower_better": false, "kind": "pct"},
	"country.ideology.point_building_factor": {"label": "建筑贡献理念点", "lower_better": false, "kind": "pct"},
	"country.ideology.point_trade_factor": {"label": "贸易贡献理念点", "lower_better": false, "kind": "pct"},
	"country.ideology.opinion_factor_floor": {"label": "理念民意系数下限", "lower_better": false, "kind": "points"},
	"country.ideology.school_strength_factor.agrarian": {"label": "农本学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.school_strength_factor.commerce": {"label": "商贸学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.school_strength_factor.learning": {"label": "求知学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.school_strength_factor.mobilization": {"label": "动员学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.school_strength_factor.industry": {"label": "工业学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.school_strength_factor.harmony": {"label": "和谐学派理念强度", "lower_better": false, "kind": "pct"},
	"country.ideology.era_decay_floor_bp": {"label": "理念时代衰减保底", "lower_better": false, "kind": "bp"},
	"country.ideology.offer_choice_bonus": {"label": "理念抽卡候选槽位", "lower_better": false, "kind": "int"},
	# Military stats & doctrine rules
	"country.military.attack_factor": {"label": "军队攻击力", "lower_better": false, "kind": "pct"},
	"country.military.defense_factor": {"label": "军队防御力", "lower_better": false, "kind": "pct"},
	"country.military.speed_factor": {"label": "军队行军速度", "lower_better": false, "kind": "pct"},
	"country.military.logistics_move_factor": {"label": "后勤机动效率", "lower_better": false, "kind": "pct"},
	"country.military.supply_transport_factor": {"label": "军需补给运力", "lower_better": false, "kind": "pct"},
	"country.military.supply_consumption_factor": {"label": "军队补给消耗", "lower_better": true, "kind": "pct"},
	"country.military.barracks_capacity_factor": {"label": "兵营征训容量", "lower_better": false, "kind": "pct"},
	"country.military.levy_rate": {"label": "全国动员征召率", "lower_better": false, "kind": "pct"},
	"country.military.wage_factor": {"label": "军队军饷开支", "lower_better": true, "kind": "pct"},
	"country.military.training_time_factor": {"label": "部队训练周期", "lower_better": true, "kind": "pct"},
	"country.military.desertion_factor": {"label": "部队逃兵率", "lower_better": true, "kind": "pct"},
	"country.military.casualty_factor": {"label": "战斗伤亡率", "lower_better": true, "kind": "pct"},
	"country.military.attrition_factor": {"label": "非战斗损耗", "lower_better": true, "kind": "pct"},
	"country.military.organization_recovery_factor": {"label": "组织度恢复速度", "lower_better": false, "kind": "pct"},
	"country.military.morale_add": {"label": "军队基础士气", "lower_better": false, "kind": "points"},
	"country.military.fortification_factor": {"label": "要塞防御工事强度", "lower_better": false, "kind": "pct"},
	"country.military.frontage_factor": {"label": "战场展开宽度", "lower_better": false, "kind": "pct"},
	"country.military.militia_factor": {"label": "地方民兵战力", "lower_better": false, "kind": "pct"},
	"country.military.occupation_tax_efficiency": {"label": "占领区征税效率", "lower_better": false, "kind": "pct"},
	"country.military.naval_transport_factor": {"label": "海上投送运力", "lower_better": false, "kind": "pct"},
	"country.military.vision_add": {"label": "战略侦察视野", "lower_better": false, "kind": "int"},
	"country.military.convoy_escort_factor": {"label": "商船护航效率", "lower_better": false, "kind": "pct"},
	"country.military.rule.mutual_support": {"label": "解锁战术「互相支援」", "lower_better": false, "kind": "rule"},
	"country.military.rule.last_stand": {"label": "解锁战术「背水一战」", "lower_better": false, "kind": "rule"},
	"country.military.rule.blitz": {"label": "解锁战术「闪电突击」", "lower_better": false, "kind": "rule"},
	"country.military.rule.hold_the_line": {"label": "解锁战术「固守防线」", "lower_better": false, "kind": "rule"},
	"country.military.rule.encirclement": {"label": "解锁战术「合围歼灭」", "lower_better": false, "kind": "rule"},
	"country.military.rule.home_ground": {"label": "解锁战术「本土作战」", "lower_better": false, "kind": "rule"},
}


static func split_effect_lines(terms: Array) -> Dictionary:
	var positive := PackedStringArray()
	var negative := PackedStringArray()
	for term_val in terms:
		var term: Dictionary = term_val
		var stat := String(term.get("stat", ""))
		var op := int(term.get("operation", 2))
		var value := float(term.get("value", 1.0))
		var meta: Dictionary = STAT_META.get(stat, {
			"label": stat, "lower_better": false, "kind": "pct",
		})
		var label := String(meta.label)
		var lower_better := bool(meta.lower_better)
		var kind := String(meta.kind)
		var line := ""
		var is_positive := true
		if kind == "rule":
			line = "%s（战力系数 +%d%%）" % [label, int(round(value * 100.0))]
			is_positive = value > 0.0
		elif kind == "int":
			var iv := int(round(value))
			line = "%s %+d" % [label, iv]
			is_positive = (iv < 0) if lower_better else (iv > 0)
		elif kind == "bp":
			var pct := int(round(value / 100.0))
			line = "%s %+d%%" % [label, pct]
			is_positive = (pct < 0) if lower_better else (pct > 0)
		elif kind == "points":
			var sign_str := "+" if value >= 0.0 else ""
			line = "%s %s%.2f" % [label, sign_str, value]
			is_positive = (value < 0.0) if lower_better else (value > 0.0)
		else:
			var delta := (value - 1.0) * 100.0 if op == 2 else value * 100.0
			var rounded := int(round(delta))
			var sign_str := "+" if rounded >= 0 else ""
			line = "%s %s%d%%" % [label, sign_str, rounded]
			is_positive = (delta < 0.0) if lower_better else (delta > 0.0)
		if is_positive:
			positive.append(line)
		else:
			negative.append(line)
	return {"positive": positive, "negative": negative}


static func build_summary(positive: PackedStringArray, negative: PackedStringArray) -> String:
	var parts := PackedStringArray()
	if not positive.is_empty():
		parts.append("增益：" + "；".join(positive))
	if not negative.is_empty():
		parts.append("代价：" + "；".join(negative))
	return "\n".join(parts)
