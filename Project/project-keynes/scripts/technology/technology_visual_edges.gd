extends RefCounted

const ResearchPredicateScript = preload("res://scripts/research/research_predicate.gd")
const ALLOWED_EDGE_KINDS := [
	"hard", "alternative", "application", "branch", "milestone_candidate",
]


## Rebuilds the deterministic visual-edge projection from authored relations.
static func build_visual_edges(payload: Dictionary) -> Array[Dictionary]:
	var nodes: Array = payload.get("nodes", [])
	var out: Array[Dictionary] = []
	var seen := {}
	for node_value in nodes:
		var node: Dictionary = node_value
		var target := String(node.get("id", ""))
		for source in node.get("hard_prerequisite_ids", []):
			_add_edge(out, seen, String(source), target, "hard")
		for route_value in node.get("research_routes", []):
			var route: Dictionary = route_value
			var alternatives := PackedStringArray()
			collect_technology_atoms(route.get("condition", {}), alternatives)
			for source in alternatives:
				_add_edge(out, seen, String(source), target, "alternative",
					String(route.get("id", "")))
		for branch_successor in node.get("branch_successor_ids", []):
			_add_edge(out, seen, target, String(branch_successor), "branch")
		for application in node.get("application_target_ids", []):
			_add_edge(out, seen, target, String(application), "application")
	for era_value in payload.get("eras", []):
		var era: Dictionary = era_value
		for candidate in era.get("milestone_candidate_ids", []):
			_add_edge(out, seen, String(candidate), String(era.get("milestone_id", "")),
				"milestone_candidate")
	var order := {}
	for index in range(nodes.size()):
		order[String((nodes[index] as Dictionary).get("id", ""))] = index
	out.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_key := "%08d|%08d|%s" % [int(order.get(String(left.from), 1 << 29)),
			int(order.get(String(left.to), 1 << 29)), String(left.kind)]
		var right_key := "%08d|%08d|%s" % [int(order.get(String(right.from), 1 << 29)),
			int(order.get(String(right.to), 1 << 29)), String(right.kind)]
		return left_key < right_key)
	return out


static func _add_edge(out: Array[Dictionary], seen: Dictionary, source: String,
		target: String, kind: String, route_id: String = "") -> void:
	if source.is_empty() or target.is_empty() or source == target or not ALLOWED_EDGE_KINDS.has(kind):
		return
	var key := "%s|%s|%s|%s" % [kind, source, target, route_id]
	if seen.has(key):
		return
	seen[key] = true
	var edge := {"from": source, "to": target, "kind": kind}
	if not route_id.is_empty():
		edge["route_id"] = route_id
	out.append(edge)


static func collect_technology_atoms(spec: Dictionary, out: PackedStringArray) -> void:
	if spec.is_empty():
		return
	if spec.has("kind"):
		if int(spec.kind) == ResearchPredicateScript.Kind.TECH_COMPLETED:
			var id := String(spec.get("id", ""))
			if not id.is_empty() and not out.has(id):
				out.append(id)
		return
	for child_value in spec.get("children", []):
		if child_value is Dictionary:
			collect_technology_atoms(child_value as Dictionary, out)
