extends RefCounted

## 仅分析年报快照。阈值以比例表示，跨领域排序先比分档，再比同口径的恶化幅度。
const LOW_LEVELS := {
	"needs": [0.60, 0.80], "satisfaction_avg": [0.50, 0.70],
	"employment": [0.60, 0.80], "utilization": [0.40, 0.65],
}
const ISSUE_ORDER := ["needs", "satisfaction_avg", "employment", "utilization", "gdp",
	"treasury", "natural", "shortage", "loss"]


static func analyze(report: Dictionary, previous: Dictionary) -> Dictionary:
	var result := {}
	# 开卷与历史查询共用同一份只读输入。只等待本次纯数据任务，不等待网络。
	var task := WorkerThreadPool.add_task(_evaluate.bind(report, previous, result))
	WorkerThreadPool.wait_for_task_completion(task)
	return result


static func _facts(report: Dictionary) -> Dictionary:
	var facts: Dictionary = report.get("totals", {}).duplicate()
	var averages: PackedInt64Array = report.get("quality_average", PackedInt64Array())
	if facts.get("population", 0) > 0:
		for index in mini(3, averages.size()):
			facts[["satisfaction_avg", "needs", "employment"][index]] = averages[index]
		if facts.has("gdp"):
			facts["per_capita"] = float(facts.gdp) / facts.population
	if facts.has("births") and facts.has("deaths"):
		facts["natural"] = facts.births - facts.deaths
	if report.has("new_technologies"):
		facts["new_tech"] = report.new_technologies.size()
	var tax := 0
	var all_taxes := true
	for key in ["income_tax", "consumption_tax", "business_tax", "import_tax", "export_tax"]:
		all_taxes = all_taxes and facts.has(key)
		tax += int(facts.get(key, 0))
	if all_taxes:
		facts["tax"] = tax
	for row in report.get("closing", {}).get("goods", []):
		if row.get("secondary", 0) > facts.get("shortage", 0):
			facts["shortage"] = row.secondary
			facts["good_id"] = row.id
	if facts.has("output") and facts.has("climate_loss"):
		var potential := float(facts.output) + float(facts.climate_loss)
		if potential > 0:
			facts["loss"] = float(facts.climate_loss) / potential
	return facts


static func _evaluate(report: Dictionary, previous: Dictionary, result: Dictionary) -> void:
	var facts := _facts(report)
	var comparable: bool = report.get("complete", false) and previous.get("complete", false) \
		and previous.get("year", -2) == report.get("year", 0) - 1 \
		and previous.get("country_handle") == report.get("country_handle")
	var before := _facts(previous) if comparable else {}
	var issues: Array[Dictionary] = []
	for key in ISSUE_ORDER:
		if not facts.has(key):
			continue
		var value := float(facts[key])
		var old: Variant = before.get(key)
		if key == "utilization" and before.get("buildings", 0) == 0:
			old = null
		var level := 0
		var drop := 0.0
		if LOW_LEVELS.has(key):
			if key == "utilization" and facts.get("buildings", 0) <= 0:
				continue
			var limits: Array = LOW_LEVELS[key]
			level = 3 if value / 65536.0 < limits[0] else (2 if value / 65536.0 < limits[1] else 0)
			if key == "needs" and report.get("grade_cap", -1) in [5, 3]:
				level = {5: 3, 3: 2}.get(report.grade_cap, 0)
			if old != null:
				drop = (old - value) / 65536.0
		elif key == "natural" and value < 0:
			var population := maxf(1, facts.get("population", 0))
			level = 3 if -value >= 0.05 * population else 1
			if old != null and before.get("population", 0) > 0:
				drop = float(old) / before.population - value / population
		elif key == "shortage":
			level = 2 if value >= 49152 else (1 if value >= 32768 else 0)
			if old != null and facts.good_id == before.good_id:
				drop = (value - old) / 65536.0
		elif key == "loss":
			level = 3 if value >= 0.25 else (1 if value >= 0.10 else 0)
			if old != null:
				drop = value - old
		elif key in ["gdp", "treasury"]:
			if value < 0:
				level = 3
			if old != null and old > 0:
				drop = (old - value) / old
		var threshold: float = {"treasury":0.20, "shortage":0.25}.get(key, 0.05)
		if drop >= threshold:
			level = maxi(level, 2 if drop >= threshold * 2 else 1)
		if level > 0:
			issues.append({"key": key, "level": level, "drop": drop, "order": issues.size()})
	issues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.level != b.level:
			return a.level > b.level
		if a.drop != b.drop:
			return a.drop > b.drop
		return a.order < b.order)
	var selected: Array[String] = []
	for issue in issues:
		if issue.key in ["needs", "satisfaction_avg"] and ("needs" in selected or "satisfaction_avg" in selected):
			continue
		selected.append(issue.key)
		if selected.size() == 3:
			break
	result.merge({"facts": facts, "before": before, "selected": selected})
