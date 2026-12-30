extends SceneTree

const Compiler = preload("res://scripts/economy/technology_catalog_rule_compiler.gd")
const Cache = preload("res://scripts/game/loading_catalog_cache.gd")
var failures := 0


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)


func _init() -> void:
	var economy: Dictionary = load(Cache.DIRECTORY + "economy.res").columns
	var tech: Dictionary = load(Cache.DIRECTORY + "technology.res").columns
	_check(Cache._compatible_reductions(economy, tech), "rebaked economy and technology")
	for invalid in [null, {}, {"technology_reduction_schema": -1}, {"technology_reduction_schema": 2}]:
		_check(not Cache._compatible_reductions(economy, invalid), "invalid technology snapshot")
		_check(not Cache._compatible_reductions(invalid, tech), "invalid economy snapshot")
	_check(not tech.starter_eligible_technology_ids.is_empty(), "starter choices")
	for starter in tech.starter_eligible_technology_ids:
		_check(_reachable(tech, starter), "compiled discovery and research routes from " + starter)
	var cyclic := tech.duplicate(true)
	var root := int(tech.technology_ids.find("tech.early_knowledge_institution"))
	var first := int(tech.technology_reveal_condition_offsets[root])
	var end := int(tech.technology_reveal_condition_offsets[root + 1])
	for j in range(first, end):
		if tech.technology_reveal_condition_ops[j] == Compiler.CONDITION_PUSH_TECH_COMPLETED:
			cyclic.technology_reveal_condition_refs[j] = root
	_check(not _reachable(cyclic, "tech.hunting"), "reject circular root discovery")
	var current: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://data/technology/technology_network.json"))
	var good := Compiler._compile_explicit_modifier_term_ir(current.nodes)
	_check(good.get("ok", false), "current catalog")
	var old: Array = current.nodes.duplicate(true)
	for node in old:
		for term in node.modifier_terms:
			term.erase("reduction_weight")
	_check_rejected(old, "unweighted catalog")
	for arg in OS.get_cmdline_user_args():
		var prior = JSON.parse_string(FileAccess.get_file_as_string(arg))
		if prior is Dictionary and prior.get("nodes", []).size() == current.nodes.size():
			_check_rejected(prior.nodes, arg)
		else:
			_check(false, "unreadable historical network")
	for stat in Compiler.REDUCTION_STATS:
		var term := {"stat": stat, "operation": 0, "value": -0.01}
		var nodes := [{"id": "test", "modifier_terms": [term]}]
		_check_rejected(nodes, stat)
		for weight in [0.0, -1.0, NAN, INF, 1001.0, 0.5 / Compiler.WEIGHT_SCALE]:
			term.reduction_weight = weight
			_check_rejected(nodes, stat)
		term.reduction_weight = 0.5
		var result := Compiler._compile_explicit_modifier_term_ir(nodes)
		_check(result.get("ok", false) and result.technology_modifier_term_values[0] == -0.5, stat)
		term.operation = 2
		_check_rejected(nodes, stat)
	print("reduction catalog starters=", tech.starter_eligible_technology_ids.size(), " nodes=", tech.technology_ids.size(), " failures=", failures)
	quit(int(failures != 0))


func _check_rejected(nodes: Array, label: String) -> void:
	var result := Compiler._compile_explicit_modifier_term_ir(nodes)
	_check(not result.get("ok", true) and result.get("reason") == "technology_reduction_weight_invalid"
		and not result.has("technology_modifier_term_values"), label)


# Structural reachability assumes every external signal can eventually occur.
# Keep each era independent of future nodes, including alternative routes.
func _reachable(data: Dictionary, starter: String) -> bool:
	# Bootstrap grants the selected starter before the root can be discovered.
	var initial := int(data.technology_ids.find(starter))
	if initial < 0:
		return false
	var known := {initial: true}
	for era in data.technology_era_ids_ordered:
		var pending := []
		for i in data.technology_ids.size():
			if i != initial and data.technology_era_ids[i] == era:
				pending.append(i)
		while not pending.is_empty():
			var next := []
			for i in pending:
				if _eligible(data, "technology_reveal_condition", i, known) and _eligible(
						data, "technology_research_condition", i, known):
					known[i] = true
				else:
					next.append(i)
			if next.size() == pending.size():
				return false
			pending = next
	return known.size() == data.technology_ids.size()


func _eligible(data: Dictionary, prefix: String, index: int, known: Dictionary) -> bool:
	var offsets: PackedInt32Array = data[prefix + "_offsets"]
	if offsets[index] == offsets[index + 1]:
		return true
	var stack: Array[bool] = []
	for j in range(offsets[index], offsets[index + 1]):
		var ref := int(data[prefix + "_refs"][j])
		var op := int(data[prefix + "_ops"][j])
		match op:
			Compiler.CONDITION_PUSH_TECH_COMPLETED:
				stack.append(known.has(ref))
			Compiler.CONDITION_PUSH_SIGNAL_PRESENT, Compiler.CONDITION_PUSH_SIGNAL_COUNT:
				stack.append(true)
			Compiler.CONDITION_ALL_OF, Compiler.CONDITION_ANY_OF, Compiler.CONDITION_AT_LEAST:
				if ref <= 0 or ref > stack.size():
					return false
				var required := ref if op == Compiler.CONDITION_ALL_OF else 1
				if op == Compiler.CONDITION_AT_LEAST:
					required = int(data[prefix + "_values"][j])
				var matches := 0
				for child in ref:
					matches += int(stack.pop_back())
				stack.append(required > 0 and matches >= required)
			_:
				return false
	return stack.size() == 1 and stack[0]
