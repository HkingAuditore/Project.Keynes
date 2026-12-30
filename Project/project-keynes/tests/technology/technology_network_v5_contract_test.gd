extends SceneTree

## v5 科技树契约：守住"单根 + 三档成本 + 通道预算 + 地理覆盖"四条不变量。
## 用法：
##   godot --headless --path <project> --script res://tests/technology/technology_network_v5_contract_test.gd
## 与旧的 technology_network_design_test 不同，这里不锁具体建筑清单，
## 只锁"设计意图"，因此不会因为内容增删而失效。

const NETWORK_PATH := "res://data/technology/technology_network.json"
const ROOT_ID := "tech.early_knowledge_institution"
const ROOT_NAME := "思考"
const TIER_RATIO := [0.55, 1.0, 1.8]
const TIER_TOLERANCE := 0.06
const TIER_UNITS := {
	"stone": 400, "agrarian": 4500, "kingdom": 20000, "empire": 100000,
	"exploration": 400000, "enlightenment": 1800000, "steam": 7000000,
	"electrical": 28000000, "atomic": 100000000, "information": 380000000,
	"intelligent": 1200000000,
}

const BUDGETS := {
	"country.economy_output_factor": 1.00,
	"country.output.agriculture_factor": 2.40,
	"country.output.extractive_factor": 2.65,
	"country.output.manufacturing_factor": 5.50,
	"country.output.energy_factor": 1.60,
	"country.output.knowledge_factor": 2.10,
	"country.production.input_factor": 1.45,
	"country.construction.cost_factor": 1.15,
	"country.construction.time_factor": 1.00,
	"country.trade.capacity_factor": 7.10,
	"country.trade.speed_factor": 4.40,
	"country.research.cost_factor": 0.91,
	"country.research.institution_output_factor": 1.40,
	"country.research.agriculture_efficiency": 2.41,
	"country.research.engineering_efficiency": 2.41,
	"country.research.science_efficiency": 3.30,
	"country.research.society_efficiency": 2.70,
	"country.population.death_factor": 0.90,
}
const FAMILY_BUDGET := 0.80
const GEO_BUDGET := 0.75
const GOOD_OUTPUT_BUDGET := 0.75
const MIN_GEO_NODES := 30
const MIN_RULE_TERMS := 15


func _fail(message: String) -> void:
	printerr("V5 CONTRACT FAIL: " + message)


func _init() -> void:
	var text := FileAccess.get_file_as_string(NETWORK_PATH)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("network is not a JSON object")
		quit(1)
		return
	var data: Dictionary = parsed
	var nodes: Array = data.get("nodes", [])
	var by_id := {}
	for value in nodes:
		var node: Dictionary = value
		by_id[String(node.get("id", ""))] = node

	var failures := 0

	# ---- 1. 单一源头
	var root: Dictionary = by_id.get(ROOT_ID, {})
	if root.is_empty():
		_fail("missing root %s" % ROOT_ID)
		failures += 1
	else:
		if String(nodes[0].get("id", "")) != ROOT_ID:
			_fail("root is not the first node")
			failures += 1
		if String(root.get("display_name", "")) != ROOT_NAME:
			_fail("root display name is not 思考")
			failures += 1
		if not (root.get("hard_prerequisite_ids", []) as Array).is_empty():
			_fail("root has prerequisites")
			failures += 1
		if float(root.get("cost_points", -1.0)) != 3000.0:
			_fail("root cost_points is not 3000 (opening treasury points)")
			failures += 1
		if bool(root.get("is_starting", true)) or bool(root.get("is_starter_eligible", true)):
			_fail("root must be researched using opening treasury points, not auto-granted")
			failures += 1

	# ---- 2. 全树可达
	var ancestor_cache := {}
	for value in nodes:
		var node: Dictionary = value
		var technology := String(node.get("id", ""))
		if technology == ROOT_ID:
			continue
		var seen := {}
		var stack: Array = (node.get("hard_prerequisite_ids", []) as Array).duplicate()
		while not stack.is_empty():
			var current := String(stack.pop_back())
			if seen.has(current) or not by_id.has(current):
				continue
			seen[current] = true
			stack.append_array(by_id[current].get("hard_prerequisite_ids", []))
		ancestor_cache[technology] = seen
		if not seen.has(ROOT_ID):
			_fail("%s does not descend from 思考" % technology)
			failures += 1

	# ---- 3. 三档成本
	var eras: Array = data.get("eras", [])
	for era_value in eras:
		var era: Dictionary = era_value
		var era_id := String(era.get("id", ""))
		var values := {}
		for value in nodes:
			var node: Dictionary = value
			if String(node.get("era_id", "")) != era_id:
				continue
			if bool(node.get("is_starter_eligible", false)):
				if float(node.get("cost_points", -1.0)) != 0.0:
					_fail("%s starter %s is not free" % [era_id, node.get("id")])
					failures += 1
				continue
			if String(node.get("id", "")) == ROOT_ID:
				continue
			if float(node.get("cost_points", 0.0)) <= 0.0:
				_fail("%s non-starter %s has zero cost_points" % [era_id, node.get("id")])
				failures += 1
				continue
			values[float(node.get("cost_points", 0.0))] = true
		# 农业时代突破档同时有 8000 与 8100。按设计基准检查每一个数值。
		var unit := float(TIER_UNITS.get(era_id, 0.0))
		if not _valid_cost_tiers(values.keys(), unit):
			_fail("%s expected three cost tiers around unit %.0f, got %s" % [era_id, unit, values.keys()])
			failures += 1

	if _valid_cost_tiers([2500, 8000, 8100], 4500.0) or _valid_cost_tiers([2500, 4500, 8100, 14400], 4500.0):
		_fail("tier validator accepted a missing middle tier or an outlier")
		failures += 1

	# ---- 4. 通道预算
	var totals := {}
	var counts := {}
	for value in nodes:
		var node: Dictionary = value
		for term_value in node.get("modifier_terms", []):
			var term: Dictionary = term_value
			var stat := String(term.get("stat", ""))
			totals[stat] = float(totals.get(stat, 0.0)) + absf(float(term.get("value", 0.0)))
			counts[stat] = int(counts.get(stat, 0)) + 1
	for stat_value in BUDGETS:
		var stat := String(stat_value)
		if float(totals.get(stat, 0.0)) > float(BUDGETS[stat]) + 0.0001:
			_fail("budget exceeded on %s: %.3f > %.3f" % [
				stat, float(totals.get(stat, 0.0)), float(BUDGETS[stat])])
			failures += 1
	for stat_value in totals:
		var stat := String(stat_value)
		if stat.begins_with("country.output.family."):
			if float(totals[stat]) > FAMILY_BUDGET + 0.0001:
				_fail("family budget exceeded on %s: %.3f" % [stat, float(totals[stat])])
				failures += 1
		elif stat.contains(".terrain.") or stat.contains(".landform."):
			if float(totals[stat]) > GEO_BUDGET + 0.0001:
				_fail("geo budget exceeded on %s: %.3f" % [stat, float(totals[stat])])
				failures += 1
		elif stat.begins_with("country.output.good."):
			if float(totals[stat]) > GOOD_OUTPUT_BUDGET + 0.0001:
				_fail("good output budget exceeded on %s: %.3f" % [stat, float(totals[stat])])
				failures += 1

	# ---- 4b. 科技树不得包含压低居民消费的负向消费修正
	for value in nodes:
		var node: Dictionary = value
		for term_value in node.get("modifier_terms", []):
			var term: Dictionary = term_value
			var stat := String(term.get("stat", ""))
			var val := float(term.get("value", 0.0))
			if (stat.begins_with("country.consumption.good.") or stat == "country.household.consumption_factor") and val < 0.0:
				_fail("%s reduces household consumption via %s = %.3f" % [node.get("id"), stat, val])
				failures += 1

	# ---- 5. 地理与军事通道覆盖
	var geo_nodes := 0
	for value in nodes:
		var node: Dictionary = value
		for term_value in node.get("modifier_terms", []):
			var stat := String((term_value as Dictionary).get("stat", ""))
			if stat.contains(".terrain.") or stat.contains(".landform."):
				geo_nodes += 1
				break
	if geo_nodes < MIN_GEO_NODES:
		_fail("geography coverage too low: %d < %d" % [geo_nodes, MIN_GEO_NODES])
		failures += 1
	var rule_terms := 0
	for stat_value in counts:
		if String(stat_value).begins_with("country.military.rule."):
			rule_terms += int(counts[stat_value])
	if rule_terms < MIN_RULE_TERMS:
		_fail("military doctrine coverage too low: %d < %d" % [rule_terms, MIN_RULE_TERMS])
		failures += 1

	# ---- 6. 无空节点
	for value in nodes:
		var node: Dictionary = value
		if (node.get("content_effects", []) as Array).is_empty() \
				and (node.get("modifier_terms", []) as Array).is_empty() \
				and (node.get("runtime_capability_tags", []) as Array).is_empty():
			_fail("%s has no effect at all" % node.get("id"))
			failures += 1


	# ---- 7. 每个节点至少要有一处能被感知到的数值或内容
	#       "可感知"有两种：① 有具体抓手（地理/条令/税制/营造/科研/投入/贸易/气候/资源）；
	#       ② 只有产出百分比但幅度 >= 2%。二者满足其一即可。
	for value in nodes:
		var node: Dictionary = value
		var terms: Array = node.get("modifier_terms", [])
		var has_content := not (node.get("content_effects", []) as Array).is_empty() \
			or not (node.get("runtime_capability_tags", []) as Array).is_empty()
		if has_content:
			continue
		var peak := 0.0
		var has_specific := false
		for term_value in terms:
			var term: Dictionary = term_value
			var stat := String(term.get("stat", ""))
			peak = maxf(peak, absf(float(term.get("value", 0.0))))
			if not stat.begins_with("country.output.") \
					and not stat.begins_with("country.economy_output_factor"):
				has_specific = true
			if stat.contains(".terrain.") or stat.contains(".landform."):
				has_specific = true
		if has_specific or peak >= 0.02:
			continue
		_fail("%s has no perceivable effect (peak=%.4f)" % [node.get("id"), peak])
		failures += 1

	print("V5 CONTRACT nodes=%d geo_nodes=%d rule_terms=%d failures=%d" % [
		nodes.size(), geo_nodes, rule_terms, failures])
	quit(0 if failures == 0 else 1)


func _valid_cost_tiers(costs: Array, unit: float) -> bool:
	if unit <= 0.0:
		return false
	var seen := {}
	for cost in costs:
		var matched := false
		for ratio in TIER_RATIO:
			var expected := unit * float(ratio)
			if absf(float(cost) - expected) <= expected * TIER_TOLERANCE:
				seen[ratio] = true
				matched = true
				break
		if not matched:
			return false
	return seen.size() == TIER_RATIO.size()
