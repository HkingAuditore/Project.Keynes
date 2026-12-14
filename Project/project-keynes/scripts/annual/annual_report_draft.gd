extends RefCounted

const Analysis = preload("res://scripts/annual/annual_report_analysis.gd")
const AREAS := {
	"人口与就业": ["population", "births", "deaths", "employed", "job_capacity", "employment"],
	"经济与产业": ["gdp", "per_capita", "profit", "built", "utilization", "pending_buildings"],
	"市场与贸易": ["output", "sold", "trade_orders", "trade_value", "trade_quantity", "discarded"],
	"财政运行": ["tax", "income_tax", "treasury", "subsidies", "producer_support", "business_tax"],
	"人民生活": ["household_income", "household_expense", "funds", "needs", "satisfaction_avg"],
	"国家发展": ["new_tech", "technologies", "settlements", "settlements_founded", "settlements_upgraded", "research_consumed"],
}
const LABELS := {
	"population": "年末全国总人口为",
	"births": "本年出生",
	"deaths": "死亡",
	"employed": "年末就业人数为",
	"job_capacity": "各行业共提供工作岗位",
	"gdp": "本年国内生产总值为",
	"per_capita": "按年末人口计算，人均国内生产总值",
	"profit": "各行业经营盈余合计",
	"built": "本年新竣工建筑共",
	"utilization": "年末产能利用率为",
	"pending_buildings": "年末仍在建设的建筑共",
	"discarded": "本年废弃产出合计",
	"research_consumed": "本年科研使用科技点共",
	"output": "各行业本年共生产商品",
	"sold": "商品销售总量为",
	"trade_orders": "对外贸易共成交",
	"trade_value": "对外贸易成交总额",
	"trade_quantity": "成交商品总量",
	"tax": "本年各项税收收入合计",
	"subsidies": "本年财政实付补贴",
	"treasury": "年末国库资金余额为",
	"income_tax": "所得税收入",
	"producer_support": "生产单位实收扶持资金",
	"business_tax": "营业税收入",
	"household_income": "本年居民收入总额为",
	"household_expense": "居民消费支出合计",
	"funds": "截至年末，居民持有资金共",
	"needs": "全年基本需求平均满足率为",
	"satisfaction_avg": "居民综合满意度年均为",
	"employment": "全年就业人口占总人口的平均比重为",
	"new_tech": "本年新增科技",
	"technologies": "截至年末，全国已掌握科技共",
	"settlements": "年末有人居住的聚落共",
	"settlements_founded": "本年新设聚落",
	"settlements_upgraded": "聚落升级共",
}
const UNITS := {
	"job_capacity": "个",
	"built": "座",
	"pending_buildings": "座",
	"trade_orders": "单",
	"new_tech": "项",
	"technologies": "项",
	"settlements": "个",
	"settlements_founded": "个",
	"settlements_upgraded": "次",
}
const LOW_TEXT := {
	"needs": "居民基本需求满足率偏低",
	"satisfaction_avg": "居民综合满意度偏低",
	"employment": "就业人口占比较低",
	"utilization": "产能利用率偏低",
}
const FALL_TEXT := {
	"needs": "居民基本需求满足率回落",
	"satisfaction_avg": "居民综合满意度下降",
	"employment": "就业人口占比下降",
	"utilization": "产能利用率回落",
	"gdp": "经济产出下降",
	"treasury": "国库资金减少",
}

var facts: Dictionary
var before: Dictionary
var opening: Dictionary
var selected: Array
var kinds := {"per_capita":"money", "tax":"money", "employment":"ratio", "needs":"ratio", "satisfaction_avg":"ratio"}
var format_value: Callable
var complete: bool

func compose(report: Dictionary, previous: Dictionary, catalogs: Dictionary, metrics: Array, formatter: Callable) -> Dictionary:
	var analysis := Analysis.analyze(report, previous)
	facts = analysis.facts
	before = analysis.before
	selected = analysis.selected
	opening = report.get("opening", {})
	complete = report.get("complete", false)
	format_value = formatter
	for spec in metrics:
		kinds[spec[0]] = spec[2]
	var problems: Array[String] = []
	for key in selected:
		var prefix: String = ["一是", "二是", "三是"][problems.size()] if selected.size() > 1 else ""
		problems.append(prefix + _problem(key, catalogs))
	if problems.is_empty():
		problems.append("本年度各项主要指标未见突出异常。" if complete and facts.has("needs") and facts.has("gdp") else "本期可供比较的资料有限，尚难判断全年情况。")
	var review := _review(report, 5 if before.is_empty() else 4)
	var issue_length := "".join(problems).length()
	if "".join(review).length() + issue_length < 500 and not before.is_empty():
		review = _review(report, 5)
	if "".join(review).length() + issue_length > 800:
		review = _review(report, 3)
	return {"review": review, "problems": problems, "issue_keys": selected}


func _review(report: Dictionary, limit: int) -> Array[String]:
	var review: Array[String] = []
	if complete:
		var intro := "本年度，"
		var trends: Array[String] = []
		for key in ["gdp", "population", "household_income"]:
			if key in selected or not facts.has(key):
				continue
			var base: Variant = before.get(key, opening.get(key) if key == "population" else null)
			if base == null or base == facts[key]:
				continue
			var subject: String = {"gdp":"经济总量", "population":"人口总量", "household_income":"居民收入总额"}[key]
			trends.append(subject + ("有所增加" if facts[key] > base else "有所减少"))
		if not trends.is_empty():
			intro += "，".join(trends) + "。"
		intro += "全国发展考核得分为%.2f分，评定等级为%s。" % [report.get("score_bp", 0) / 100.0, report.get("grade", "—")]
		if facts.has("territory") and facts.has("buildings"):
			intro += "截至年末，全国领土共%d格，境内共有建筑%d座。" % [facts.territory, facts.buildings]
		review.append(intro)
	else:
		review.append("本期统计覆盖不足一年，以下各项按实际记录列示，本期未作全年发展评级。")
	for area in AREAS:
		var sentences: Array[String] = []
		for key in AREAS[area]:
			if key in selected or not facts.has(key):
				continue
			if "natural" in selected and key in ["births", "deaths"]:
				continue
			if key == "per_capita" and "gdp" in selected:
				continue
			var compare: bool = sentences.is_empty() or key in ["employed", "treasury", "funds", "settlements"]
			sentences.append(_sentence(key, compare).trim_suffix("。"))
			if sentences.size() == limit:
				break
		var paragraph: String = area + "。"
		if sentences.is_empty():
			paragraph += "本期缺少可单列的统计资料。"
		else:
			for i in sentences.size():
				paragraph += sentences[i]
				var first_break := 2 if area == "人口与就业" else 1
				paragraph += "。" if i == sentences.size() - 1 or i == first_break else "，"
		review.append(paragraph)
	return review


func _sentence(key: String, compare: bool) -> String:
	var kind: String = kinds.get(key, "count")
	var label: String = LABELS[key]
	if not complete:
		label = label.replace("全年", "本期").replace("本年", "本期").replace("年末", "期末")
	var unit: String = UNITS.get(key, "金币" if kind == "money" else "")
	if kind == "goods" and key != "research_consumed":
		unit = "单位"
	var text := label + String(format_value.call(facts[key], kind)).replace(" 人", "人") + unit
	var old: Variant = before.get(key)
	var basis := "比上年"
	if old == null and key in ["population", "treasury", "utilization", "employed", "funds", "settlements"]:
		old = opening.get(key)
		basis = "比年初" if complete else "比期初"
	if compare and old != null:
		var delta := float(facts[key]) - float(old)
		var direction := "增加" if delta > 0 else "减少"
		if kind == "ratio" and absf(delta) < 3.2768:
			return text + "。"
		if delta == 0:
			text += "，与" + basis.substr(1) + "持平"
		elif kind == "ratio":
			text += "，%s%s%.2f个百分点" % [basis, "提高" if delta > 0 else "下降", absf(delta) / 655.36]
		elif old > 0 and absf(delta) * 100.0 / old >= 0.005:
			text += "，%s%s%.2f%%" % [basis, direction, absf(delta) * 100.0 / old]
		else:
			text += "，" + basis + direction + String(format_value.call(absf(delta), kind)) + unit
	return text + "。"


func _problem(key: String, catalogs: Dictionary) -> String:
	match key:
		"natural":
			return "人口自然减少。本期出生%d人，死亡%d人，死亡人数比出生人数多%d人。" % [facts.births, facts.deaths, -facts.natural]
		"shortage":
			var names: PackedStringArray = catalogs.get("good_names", PackedStringArray())
			var id := int(facts.good_id)
			var good := names[id] if id >= 0 and id < names.size() else "商品%d" % (id + 1)
			var change := _share_change("shortage", 65536.0) if before.get("good_id") == id else ""
			return "部分市场商品供应紧张。期末%s在国内各市场中的最高缺货比例为%s%s。" % [good, format_value.call(facts.shortage, "ratio"), change]
		"loss":
			var change := _share_change("loss", 1.0)
			return "本期气候造成产量损失%s单位，占实际产量与损失量之和的%.1f%%%s。" % [format_value.call(facts.climate_loss, "goods"), facts.loss * 100, change]
	var title: String = FALL_TEXT[key]
	if LOW_TEXT.has(key) and facts[key] / 65536.0 < Analysis.LOW_LEVELS[key][1]:
		title = LOW_TEXT[key]
	elif facts[key] < 0:
		title = "国内生产总值为负" if key == "gdp" else "国库余额为负"
	var evidence := _sentence(key, true)
	if LOW_TEXT.has(key) and before.has(key) and facts[key] > before[key]:
		title = title.replace("偏低", "仍然偏低").replace("占比较低", "占比仍然较低")
	return title + "。" + evidence


func _share_change(key: String, scale: float) -> String:
	if not before.has(key):
		return ""
	var change: float = (float(facts[key]) - before[key]) * 100.0 / scale
	if absf(change) < 0.05:
		return ""
	return "，比上年%s%.1f个百分点" % ["上升" if change > 0 else "下降", absf(change)]
