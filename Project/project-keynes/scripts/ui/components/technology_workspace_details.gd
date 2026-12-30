extends RefCounted

## Display helpers borrow the host per call; state and signal receivers stay there.


static func _refresh_detail(host, refresh_relations: bool = true) -> void:
	var index = host._selected_technology
	if index < 0:
		index = int(host._available.selected_technology()) if host._available != null else -1
	if index < 0:
		index = int(host._tree.selected_technology()) if host._tree != null else -1
	if index < 0 or index >= host._definitions.size():
		host._detail_signature = ""
		host._detail.show_empty()
		return
	host._selected_technology = index
	var research_states: PackedInt32Array = host._research.get(
		"technology_states", PackedInt32Array()).duplicate()
	if not host._optimistic_queue.is_empty():
		var offsets: PackedInt32Array = host._research.get(
			"queue_offsets", PackedInt32Array()).duplicate()
		var technologies: PackedInt32Array = host._research.get(
			"queue_technology_indices", PackedInt32Array()).duplicate()
		host._overlay_optimistic_into(research_states, offsets, technologies, false)
	var states = host._presentation_states(research_states)
	var state = int(states[index]) if index < states.size() else 0
	var definition: Dictionary = host._definitions[index]
	if host._is_retired(index):
		# Only a legacy queued token can be selected (via its queue row): show
		# it with the remove action and nothing else.
		host._detail_signature = ""
		if state == 3:
			host._detail.show_retired_queued(index, definition)
		else:
			host._selected_technology = -1
			host._detail.show_empty()
		return
	if not TechnologyTreeView.presents_state(state):
		if not refresh_relations and host._detail_signature == "unknown:%d" % index:
			return
		host._detail_signature = "unknown:%d" % index
		host._detail.show_unknown(host._condition_items(index, states), state, index)
		return
	var progress: PackedInt64Array = host._research.get(
		"technology_progress", PackedInt64Array())
	# Compare in the runtime's scaled units. cost_points is an integer point
	# count and rounds to 0 for cheap nodes, which pinned their gauge at 0%.
	var cost = maxf(1.0, float(definition.get("cost_points_scaled",
		int(definition.get("cost_points", 1)) * host.POINT_SCALE)))
	var earned = float(progress[index]) if index < progress.size() else 0.0
	host._detail.set_schedule(host._schedule_text(index, state))
	var note := ""
	if host._player_controller is PlayerController and not host._player_controller.clan_guide.dawn:
		note = host._player_controller.panel_access.council.technology_note(index)
	var prefix := "%d:%s:" % [index, note]
	if not refresh_relations and host._detail_signature.begins_with(prefix):
		host._detail.update_progress(state, earned / cost, definition)
		return
	var relations = host._relations_for(index, states)
	relations["council_note"] = note
	# Relation rows are the only part that allocates nodes, so they are rebuilt
	# only when the selection or any related state actually changed.
	var signature = prefix + "%d:%s:%d" % [state, host._relation_signature(relations), hash(host._detail.subjects)]
	if signature == host._detail_signature:
		host._detail.refresh_conditions(relations.condition_items)
		host._detail.update_progress(state, earned / cost, definition)
		return
	host._detail_signature = signature
	var domain = host._domain_index_of(definition)
	host._detail.show_technology(index, definition, state, earned / cost,
		host._domain_accent(domain),
		String(host._era_names.get(String(definition.get("era_id", "")),
			String(definition.get("era_id", "")))),
		host._domain_name(domain), relations)


static func _relation_signature(host, relations: Dictionary) -> String:
	var parts = PackedStringArray()
	for group in ["prerequisites", "hard_successors", "branch_successors", "applications"]:
		for entry in relations.get(group, []) as Array:
			parts.append("%d" % int((entry as Dictionary).get("state", 0)))
		parts.append("/")
	for entry in relations.get("snowball_items", []) as Array:
		parts.append(String((entry as Dictionary).get("text", "")))
		parts.append("~")
	var tm: Dictionary = relations.get("territory_match", {})
	parts.append("%d:%d" % [1 if bool(tm.get("territory_known", false)) else 0, int(tm.get("count", -1))])
	return "".join(parts)


static func _relations_for(host, index: int, states: PackedInt32Array) -> Dictionary:
	var definition: Dictionary = host._definitions[index]
	var hard_ids: PackedStringArray = definition.get(
		"prerequisite_ids", PackedStringArray())
	if host._is_application_definition(definition):
		hard_ids = definition.get("required_technology_ids", definition.get(
			"application_foundation_ids", PackedStringArray()))
	var rationales: PackedStringArray = definition.get(
		"prerequisite_rationales", PackedStringArray())
	var prerequisites: Array = []
	var prerequisite_ids: PackedStringArray = hard_ids
	for prerequisite_cursor in range(prerequisite_ids.size()):
		var prerequisite_id = String(prerequisite_ids[prerequisite_cursor])
		var prerequisite_index = int(host._technology_indices.get(prerequisite_id, -1))
		if prerequisite_index < 0 or host._is_retired(prerequisite_index):
			continue
		var reason = String(rationales[prerequisite_cursor]) \
			if prerequisite_cursor < rationales.size() else ""
		prerequisites.append(host._relation_entry_with_rationale(
			prerequisite_index, states, reason))
	var hard_successors: Array = []
	var selected_id = String(definition.get("id", ""))
	for target_index in range(host._definitions.size()):
		if host._is_retired(target_index):
			continue
		var target: Dictionary = host._definitions[target_index]
		var target_hard_ids: PackedStringArray = target.get(
			"prerequisite_ids", PackedStringArray())
		var rationale_index = target_hard_ids.find(selected_id)
		if rationale_index < 0:
			continue
		var target_rationales: PackedStringArray = target.get(
			"prerequisite_rationales", PackedStringArray())
		var reason = String(target_rationales[rationale_index]) \
			if rationale_index < target_rationales.size() else ""
		hard_successors.append(host._relation_entry_with_rationale(
			target_index, states, reason))
	var branch_successors = host._authored_relation_entries(definition,
		"branch_successor_ids", "branch_successor_rationales", states)
	var applications = host._authored_relation_entries(definition,
		"application_target_ids", "application_target_rationales", states)
	if not host._is_application_definition(definition):
		for target_index in range(host._research_definition_count, host._definitions.size()):
			var application: Dictionary = host._definitions[target_index]
			var required_ids: PackedStringArray = application.get(
				"required_technology_ids", PackedStringArray())
			if required_ids.has(selected_id):
				applications.append(host._relation_entry(target_index, states))
	var state_val := int(states[index]) if index >= 0 and index < states.size() else 0
	var compass = host._state.compass
	var snowball_items: Array = compass.multiplier_lines(definition, state_val) if compass != null else []
	var territory_match: Dictionary = compass.territory_match(index) if compass != null else {}
	return {
		"prerequisites": prerequisites,
		"hard_successors": hard_successors,
		"branch_successors": branch_successors,
		"applications": applications,
		"condition_items": host._condition_items(index, states),
		"snowball_items": snowball_items,
		"territory_match": territory_match,
	}


static func _authored_relation_entries(host, definition: Dictionary, ids_key: String,
		rationales_key: String, states: PackedInt32Array) -> Array:
	var out: Array = []
	var ids: PackedStringArray = definition.get(ids_key, PackedStringArray())
	var rationales: PackedStringArray = definition.get(rationales_key, PackedStringArray())
	for cursor in range(ids.size()):
		var target_index = int(host._technology_indices.get(String(ids[cursor]), -1))
		if target_index < 0 or host._is_retired(target_index):
			continue
		var rationale = String(rationales[cursor]) if cursor < rationales.size() else ""
		out.append(host._relation_entry_with_rationale(target_index, states, rationale))
	return out


static func _relation_entry_with_rationale(host, index: int, states: PackedInt32Array,
		rationale: String) -> Dictionary:
	var entry = host._relation_entry(index, states)
	if not rationale.is_empty() and int(entry.get("state", 0)) > 0:
		entry["name"] = "%s：%s" % [String(entry.name), rationale]
	return entry


static func _relation_entry(host, index: int, states: PackedInt32Array, prefix: String = "") -> Dictionary:
	var state = int(states[index]) if index < states.size() else 0
	if not TechnologyTreeView.presents_state(state):
		return {"name": "未知科技", "state": 0}
	var name = String((host._definitions[index] as Dictionary).get("display_name", ""))
	return {
		"name": ("%s · %s" % [prefix, name]) if not prefix.is_empty() else name,
		"state": state,
	}


static func _condition_items(host, index: int, states: PackedInt32Array) -> Array:
	if index < 0 or index >= host._definitions.size():
		return []
	var definition: Dictionary = host._definitions[index]
	if host._is_application_definition(definition):
		return host._application_condition_items(definition, states)
	var items: Array = []
	if host._is_retired(index):
		return items
	var evidence = host._signal_evidence()
	var reveal_spec: Dictionary = definition.get("reveal_condition", {})
	if not reveal_spec.is_empty():
		var reveal_result = host._evaluate_condition(reveal_spec, states, evidence)
		var reveal_met = (index < states.size() and states[index] >= 1) or bool(reveal_result.get("met", false))
		items.append({
			"text": "发现条件",
			"icon": &"technology.state.completed" if reveal_met else &"technology.state.locked",
			"accent": UITokens.GOOD if reveal_met else UITokens.WARN,
			"met": reveal_met,
		})
		for item_value in reveal_result.get("items", []) as Array:
			var item: Dictionary = item_value
			var inspiration = item.duplicate()
			if reveal_met:
				inspiration["skip_clue"] = true
			inspiration["depth"] = int(item.get("depth", 0)) + 1
			items.append(inspiration)
	var era_gate: Dictionary = _era_gate_item(host, definition, states)
	if not era_gate.is_empty():
		items.append(era_gate)
	var hard_ids: PackedStringArray = definition.get("prerequisite_ids", PackedStringArray())
	for hard_id in hard_ids:
		var hard_index = int(host._technology_indices.get(String(hard_id), -1))
		if host._is_retired(hard_index):
			continue
		var hard_state = int(states[hard_index]) if hard_index >= 0 and hard_index < states.size() else 0
		var hard_name = "未知科技"
		if TechnologyTreeView.presents_state(hard_state) and hard_index >= 0:
			hard_name = String((host._definitions[hard_index] as Dictionary).get("display_name", hard_name))
		var hard_met: bool = hard_state >= 5
		var jump_suffix: String = " ↗" if hard_index >= 0 and not hard_met else ""
		var entry: Dictionary = {
			"text": "需要先完成：%s%s" % [hard_name, jump_suffix],
			"icon": &"technology.state.completed" if hard_met else &"technology.state.locked",
			"accent": UITokens.GOOD if hard_met else UITokens.WARN,
			"met": hard_met,
		}
		if hard_index >= 0:
			entry["target_index"] = hard_index
		items.append(entry)
	var routes: Array = definition.get("research_routes", [])
	var route_start := items.size()
	var has_met_route := false
	if not routes.is_empty():
		items.append({"text": "研究路线 · 任意一条" if routes.size() > 1 else "研究路线", "icon": &"metric.technology"})
	for route_value in routes:
		var route: Dictionary = route_value
		var route_result = host._evaluate_condition(route.get("condition", {}) as Dictionary,
			states, evidence)
		var route_met = bool(route_result.get("met", false))
		has_met_route = has_met_route or route_met
		var presented = TechnologyTreeView.presents_state(int(states[index]) if index < states.size() else 0)
		var route_name = String(route.get("display_name", "研究条件")) if presented \
			else _unknown_route_label(routes.find(route_value) + 1, String(route.get("route_type", "")))
		var route_text = "研究条件 · %s" % route_name
		var atoms: Array = route_result.get("items", [])
		# The authored summary can omit practice thresholds. Use the actual
		# group below for those routes and keep narrative context elsewhere.
		if presented and not atoms.any(func(item): return item.has("development")):
			var description := String(route.get("description", "")).strip_edges()
			if not description.is_empty():
				route_text += "：" + description
		items.append({
			"text": route_text,
			"route": true,
			"icon": &"technology.state.completed" if route_met else &"technology.state.locked",
			"accent": UITokens.GOOD if route_met else UITokens.WARN,
			"met": route_met,
		})
		for route_item_value in atoms:
			var route_item: Dictionary = (route_item_value as Dictionary).duplicate()
			route_item["depth"] = int(route_item.get("depth", 0)) + 1
			items.append(route_item)
	if has_met_route:
		for i in range(route_start, items.size()):
			items[i]["skip_clue"] = true
	return items


# Only disclose catalog subjects whose technology has already been presented.
static func public_subjects(host, states: PackedInt32Array) -> Dictionary:
	var result := {}
	for i in range(mini(states.size(), host._definitions.size())):
		if not TechnologyTreeView.presents_state(states[i]):
			continue
		for binding in host._definitions[i].get("expected_bindings", []):
			var kind := int(binding.get("kind", -1))
			if kind in [1, 2]:
				result[("good" if kind == 1 else "building") + ":" + str(binding.id)] = true
	return result


static func _unknown_route_label(order: int, route_type: String) -> String:
	match route_type:
		"professional_knowledge":
			return "路线 %d（学术知识）" % order
		"industrial_practice":
			return "路线 %d（产业实践）" % order
		"institutional_capacity":
			return "路线 %d（组织制度）" % order
		_:
			return "路线 %d" % order


static func _unknown_condition_summaries(host, states: PackedInt32Array) -> Dictionary:
	var summaries := {}
	if host._tree == null or not host._tree.has_method("visible_node_indices"):
		return summaries
	var visible_indices: PackedInt32Array = host._tree.visible_node_indices()
	if visible_indices.is_empty():
		return summaries
	var evidence = host._signal_evidence()
	for index in visible_indices:
		if index < 0 or index >= host._definitions.size() or host._is_retired(index):
			continue
		var state := int(states[index]) if index < states.size() else 0
		if TechnologyTreeView.presents_state(state):
			continue
		var definition: Dictionary = host._definitions[index]
		if host._is_application_definition(definition):
			continue
		var total := 0
		var met := 0
		var reveal_spec: Dictionary = definition.get("reveal_condition", {})
		if not reveal_spec.is_empty():
			total += 1
			if state >= 1 or bool(host._evaluate_condition(reveal_spec, states, evidence).get("met", false)):
				met += 1
		var entry_id := String(definition.get("era_entry_milestone_id", ""))
		if not entry_id.is_empty():
			total += 1
			var entry_index := int(host._technology_indices.get(entry_id, -1))
			if entry_index >= 0 and entry_index < states.size() and int(states[entry_index]) >= 5:
				met += 1
		var hard_ids: PackedStringArray = definition.get("prerequisite_ids", PackedStringArray())
		for hard_id in hard_ids:
			var hard_index := int(host._technology_indices.get(String(hard_id), -1))
			if host._is_retired(hard_index):
				continue
			total += 1
			if hard_index >= 0 and hard_index < states.size() and int(states[hard_index]) >= 5:
				met += 1
		var routes: Array = definition.get("research_routes", [])
		if not routes.is_empty():
			total += 1
			for route_value in routes:
				var route: Dictionary = route_value
				if bool(host._evaluate_condition(route.get("condition", {}) as Dictionary,
						states, evidence).get("met", false)):
					met += 1
					break
		summaries[index] = {"met": met, "total": total, "state": state}
	return summaries


## 时代闸：只有已晋升到上一时代的国家才能研究本代科技。满足时不占一行——
## 卡片顶部已经写了「时代」，再复述「已满足」只是噪音。
static func _era_gate_item(host, definition: Dictionary,
		states: PackedInt32Array) -> Dictionary:
	var entry_id := String(definition.get("era_entry_milestone_id", ""))
	if entry_id.is_empty():
		return {}
	var entry_index := int(host._technology_indices.get(entry_id, -1))
	if entry_index >= 0 and entry_index < states.size() and int(states[entry_index]) >= 5:
		return {}
	return {
		"text": "时代门槛：先晋升至「%s」" % host._era_label_for_milestone(entry_id),
		"icon": &"technology.state.locked",
		"accent": UITokens.WARN,
		"met": false,
	}


static func _signal_evidence(host) -> Dictionary:
	var snapshot: Dictionary = host._research.get("research_signal_snapshot", {})
	var dense_ids: PackedInt32Array = snapshot.get("signal_ids", PackedInt32Array())
	var counts: PackedInt32Array = snapshot.get("counts", PackedInt32Array())
	var first_days: PackedInt64Array = snapshot.get("first_days", PackedInt64Array())
	var first_cells: PackedInt32Array = snapshot.get("first_cells", PackedInt32Array())
	var evidence = {}
	for cursor in range(dense_ids.size()):
		evidence[int(dense_ids[cursor])] = {
			"count": int(counts[cursor]) if cursor < counts.size() else 0,
			"first_day": int(first_days[cursor]) if cursor < first_days.size() else -1,
			"first_cell": int(first_cells[cursor]) if cursor < first_cells.size() else -1,
		}
	var development_progress: Dictionary = host._development.get("progress_by_signal", {})
	for stable_id in development_progress:
		var signal_index = int(host._signal_indices.get(String(stable_id), -1))
		if signal_index < 0:
			continue
		var progress: Dictionary = development_progress[stable_id]
		var recorded := int((evidence.get(signal_index, {}) as Dictionary).get("count", 0))
		evidence[signal_index] = {
			"count": maxi(recorded, int(progress.get("completed", 0))),
			"development": progress,
		}
	return evidence


static func _evaluate_condition(host, spec: Dictionary, states: PackedInt32Array,
		evidence: Dictionary) -> Dictionary:
	if spec.has("kind"):
		return host._evaluate_condition_atom(spec, states, evidence)
	var children: Array = spec.get("children", [])
	var operator = int(spec.get("operator", host.ResearchConditionScript.Operator.ATOM))
	if operator == host.ResearchConditionScript.Operator.ATOM:
		return host._evaluate_condition_atom(spec.get("atom", {}), states, evidence)
	var nested := children.any(func(child): return child.has("children"))
	var child_results: Array = []
	var met_count = 0
	var items: Array = []
	for child in children:
		var result = host._evaluate_condition(child as Dictionary, states, evidence)
		child_results.append(result)
		met_count += 1 if bool(result.get("met", false)) else 0
		var first := true
		for item in result.get("items", []):
			if first and nested:
				item["ordinal"] = child_results.size()
			first = false
			item["depth"] = int(item.get("depth", 0)) + 1
			items.append(item)
	var met = false
	match operator:
		host.ResearchConditionScript.Operator.ALL_OF:
			met = met_count == children.size()
		host.ResearchConditionScript.Operator.ANY_OF:
			met = met_count > 0
		host.ResearchConditionScript.Operator.AT_LEAST:
			met = met_count >= int(spec.get("required_count", 1))
		host.ResearchConditionScript.Operator.NOT:
			met = child_results.size() == 1 and not bool(
				(child_results[0] as Dictionary).get("met", false))
	# Keep alternatives visible in details, but never recommend a satisfied group
	# or the positive evidence inside a negated condition.
	if met or operator == host.ResearchConditionScript.Operator.NOT:
		for item in items:
			item["skip_clue"] = true
	var rule = ""
	match operator:
		host.ResearchConditionScript.Operator.ALL_OF: rule = "以下条件全部满足"
		host.ResearchConditionScript.Operator.ANY_OF: rule = "以下条件任意满足一项"
		host.ResearchConditionScript.Operator.AT_LEAST:
			rule = "以下条件至少满足 %d 项" % int(spec.get("required_count", 1))
		host.ResearchConditionScript.Operator.NOT: rule = "以下条件不成立"
	if not rule.is_empty():
		items.push_front({"text": rule, "group_size": children.size(), "group_met": met_count,
			"met": met, "icon": &"technology.state.completed" if met else &"technology.state.locked",
			"accent": UITokens.GOOD if met else UITokens.WARN})
	return {"met": met, "items": items}


static func _evaluate_condition_atom(host, atom: Dictionary, states: PackedInt32Array,
		evidence: Dictionary) -> Dictionary:
	var kind = int(atom.get("kind", -1))
	var stable_id = String(atom.get("id", atom.get("reference_id", "")))
	var required = maxi(1, int(atom.get("value", 1)))
	if kind == host.ResearchPredicateScript.Kind.TECH_COMPLETED:
		var technology_index = int(host._technology_indices.get(stable_id, -1))
		var technology_state = int(states[technology_index]) \
			if technology_index >= 0 and technology_index < states.size() else 0
		var met = technology_state >= 5
		var technology_name = "未知科技"
		if TechnologyTreeView.presents_state(technology_state) \
				and technology_index < host._definitions.size():
			technology_name = String((host._definitions[technology_index] as Dictionary).get(
				"display_name", technology_name))
		var can_jump: bool = technology_index >= 0 and not bool(host._is_retired(technology_index))
		var item: Dictionary = {
			"text": "前置科技：%s%s" % [technology_name, " ↗" if can_jump and not met else ""],
			"icon": &"technology.state.completed" if met else &"technology.state.locked",
			"accent": UITokens.GOOD if met else UITokens.WARN,
			"source_kind": "technology",
			"met": met,
		}
		if can_jump:
			item["target_index"] = technology_index
		return {
			"met": met,
			"items": [item],
		}
	if kind not in [host.ResearchPredicateScript.Kind.SIGNAL_PRESENT,
			host.ResearchPredicateScript.Kind.SIGNAL_COUNT]:
		return {"met": false, "items": []}
	var signal_index = int(host._signal_indices.get(stable_id, -1))
	var row: Dictionary = evidence.get(signal_index, {})
	if stable_id.begins_with("development."):
		var development: Dictionary = row.get("development", {})
		var definition = host._development_definition(stable_id)
		var qualifier = int(development.get("qualifier_threshold",
			definition.get("qualifier_threshold", required)))
		var current = int(development.get("current_value", -1))
		var target_days = maxi(1, int(development.get("target_days",
			definition.get("duration_days", 1))))
		var consecutive = int(development.get("consecutive_days", -1))
		var met = int(row.get("count", 0)) > 0 or int(development.get("completed", 0)) > 0 \
			or (current >= qualifier and consecutive >= target_days)
		var line: String = host._development_value_text(definition, current, qualifier, consecutive, target_days)
		if met:
			line = "已达成 · " + line.get_slice("\n", 0)
		return {
			"met": met,
			"items": [{
				"text": line,
				"development": definition,
				"days": consecutive if target_days > 1 else -1,
				"target_days": target_days,
				"icon": &"technology.state.completed" if met else &"technology.state.locked",
				"accent": UITokens.GOOD if met else UITokens.WARN,
				"source_kind": "signal",
				"met": met,
			}],
		}
	var count = int(row.get("count", 0))
	var target = required if kind == host.ResearchPredicateScript.Kind.SIGNAL_COUNT else 1
	var met = count >= target
	var name = String(host._signal_names.get(stable_id, stable_id))
	var source = ""
	if count > 0:
		source = "，首次记录：%s / 地块 %d" % [
			WorldClock.date_text_for_day(int(row.get("first_day", -1))), int(row.get("first_cell", -1))]
	return {
		"met": met,
		"items": [{
			"text": "%s：%s %d/%d%s" % [
				"证据" if met else "阻塞", name, count, target, source],
			"icon": &"technology.state.completed" if met else &"technology.state.locked",
			"accent": UITokens.GOOD if met else UITokens.WARN,
			"source_kind": "signal",
			"met": met,
		}],
	}


static var _development_by_id := {}


static func _development_definition(host, signal_id: String) -> Dictionary:
	if _development_by_id.is_empty():
		for definition in host.DevelopmentAchievementCatalogScript.definitions():
			_development_by_id[definition.signal_id] = definition
	return _development_by_id.get(signal_id, {})


static func _application_state(host, definition: Dictionary,
		research_states: PackedInt32Array) -> int:
	if not host._is_application_definition(definition):
		return 0
	var required: PackedStringArray = definition.get(
		"required_technology_ids", definition.get(
			"application_foundation_ids", PackedStringArray()))
	if required.is_empty():
		return 0
	var all_completed = true
	for technology_id in required:
		var index = int(host._technology_indices.get(String(technology_id), -1))
		var state = int(research_states[index]) \
			if index >= 0 and index < research_states.size() else 0
		if not TechnologyTreeView.presents_state(state):
			return 0
		if state < 5:
			all_completed = false
	return 5 if all_completed else 2


static func _application_condition_items(host, definition: Dictionary,
		states: PackedInt32Array) -> Array:
	var items: Array = []
	var required: PackedStringArray = definition.get(
		"required_technology_ids", definition.get(
			"application_foundation_ids", PackedStringArray()))
	var primary_id = String(definition.get("primary_technology_id",
		String(required[0]) if not required.is_empty() else ""))
	for technology_id_value in required:
		var technology_id = String(technology_id_value)
		var index = int(host._technology_indices.get(technology_id, -1))
		var state = int(states[index]) if index >= 0 and index < states.size() else 0
		var met = state >= 5
		var name = "未知科技"
		if index >= 0 and TechnologyTreeView.presents_state(state):
			name = String((host._definitions[index] as Dictionary).get(
				"display_name", technology_id))
		items.append({
			"text": "%s：%s" % [
				"主科技" if technology_id == primary_id else "支撑科技", name],
			"icon": &"technology.state.completed" if met else &"technology.state.locked",
			"accent": UITokens.GOOD if met else UITokens.WARN,
			"met": met,
		})
	host._append_application_constraints(items, definition,
		"required_input_good_ids", "投入商品", "投产时核验")
	host._append_application_constraints(items, definition,
		"required_resource_ids", "自然资源", "建设地点核验")
	host._append_application_constraints(items, definition,
		"required_tile_condition_ids", "地块条件", "建设地点核验")
	host._append_application_constraints(items, definition,
		"required_terrain_ids", "地块条件", "建设地点核验")
	host._append_application_constraints(items, definition,
		"required_landform_ids", "地块条件", "建设地点核验")
	return items


static func _append_application_constraints(host, items: Array, definition: Dictionary,
		field: String, category: String, verification: String) -> void:
	for value in definition.get(field, []):
		var label = ""
		if value is Dictionary:
			label = String((value as Dictionary).get("display_name",
				(value as Dictionary).get("id", "")))
		else:
			label = str(value)
		if label.is_empty():
			continue
		items.append({
			"text": "%s：%s · %s" % [category, label, verification],
			"icon": &"technology.state.locked",
			"accent": UITokens.WARN,
			"met": false,
		})


static func _is_application_definition(host, definition: Dictionary) -> bool:
	return bool(definition.get("is_application", false)) \
		or String(definition.get("anchor_kind", "")) == "application" \
		or String(definition.get("id", "")).begins_with("app.")
