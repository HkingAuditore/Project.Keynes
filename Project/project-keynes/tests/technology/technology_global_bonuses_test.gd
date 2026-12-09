extends SceneTree

## 科技总览的全局加成要列出本国当前全部净效果，而不是只留最强的几条。
## 倍率按修饰器运行时的叠乘口径汇总；别国条目和只作用于单格的条目不进这张表。

const Bonuses = preload("res://scripts/ui/technology_global_bonuses.gd")

var _failures := 0


func _init() -> void:
	var compiled := {
		"stat_keys": [
			"country.output.agriculture_factor",
			"country.climate.cold_stress_factor",
			"country.ideology.offer_choice_bonus",
			"country.output.good.potato_factor",
		],
		"definition_keys": ["tech.a", "tech.b", "tech.cold", "tech.choice", "tech.other", "cell.local"],
		"definition_term_offsets": [1, 2, 3, 4, 5, 6],
		"term_stat_ids": [0, 0, 1, 2, 3, 3],
		"term_operations": [2, 2, 2, 0, 2, 2],
		"term_values": [1.10, 1.20, 0.90, 1.0, 1.50, 2.0],
	}
	var projected: Dictionary = Bonuses.project_sources(compiled, [
		{"bucket": "country", "rows": _rows(
			["tech.a", "tech.b", "tech.choice"], [11, 12, 13], [2, 2, 2])},
		{"bucket": "country", "global_only": true, "rows": _rows(
			["tech.cold", "cell.local"], [21, 22], [0, 1])},
		{"bucket": "economy", "global_only": true, "rows": _rows([], [], [])},
	])
	var groups: Array = projected.get("groups", [])
	var lines := _lines(groups)
	var joined := "\n".join(lines)
	_expect("stacks both agriculture multipliers", joined.contains("农业部门产出 ×1.32"))
	_expect("keeps the smaller climate bonus", joined.contains("寒冷损失 ×0.90"))
	_expect("keeps an additive country bonus", joined.contains("理念候选数量 +1"))
	_expect("does not truncate to the top four", lines.size() == 3)
	_expect("drops another country's multiplier", not joined.contains("×1.50"))
	_expect("drops a cell-scoped row listed beside globals", not joined.contains("×2.00"))
	var cold := _item(groups, "寒冷损失")
	_expect("a lower loss factor is beneficial", bool(cold.get("beneficial", false)))
	var agriculture := _item(groups, "农业部门产出")
	_expect("a higher output factor is beneficial", bool(agriculture.get("beneficial", false)))
	_expect("largest group leads", groups.size() >= 1 and String(groups[0].get("title", "")) == "产出")
	var identity := {
		"stat_keys": ["country.output.agriculture_factor"],
		"definition_keys": ["tech.flat"],
		"definition_term_offsets": [1],
		"term_stat_ids": [0],
		"term_operations": [2],
		"term_values": [1.0],
	}
	var unchanged: Dictionary = Bonuses.project_sources(identity, [
		{"bucket": "country", "rows": _rows(["tech.flat"], [1], [2])},
	])
	_expect("identity multiplier is omitted", (unchanged.get("groups", []) as Array).is_empty())
	var workspace := (load("res://scenes/ui/technology_workspace.tscn") as PackedScene).instantiate()
	get_root().add_child(workspace)
	_expect("research rail no longer shows the specialization summary",
		workspace.get_node_or_null("Root/Main/PolicyPanel/Scroll/Body/CompassSummary") == null)
	var bonus_list := workspace.get_node_or_null("Root/Main/OverviewHost/GlobalBonuses/List") as VBoxContainer
	_expect("overview hosts the global bonus list", bonus_list != null and bonus_list.has_method("set_groups"))
	if bonus_list != null:
		bonus_list.set_groups(groups, int(projected.get("signature", 1)))
		var shown: PackedStringArray = bonus_list.call("bonus_lines")
		_expect("overview list keeps every projected bonus", shown.size() == lines.size())
	workspace.queue_free()
	print("technology global bonuses: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


func _rows(keys: Array, handles: Array, scopes: Array) -> Dictionary:
	return {
		"ok": true,
		"definition_keys": keys,
		"handles": handles,
		"scopes": scopes,
		"stacks": [1, 1, 1, 1],
		"magnitude_q16": [65536, 65536, 65536, 65536],
	}


func _lines(groups: Array) -> PackedStringArray:
	var lines := PackedStringArray()
	for group_value in groups:
		for item_value in (group_value as Dictionary).get("items", []):
			var item: Dictionary = item_value
			lines.append("%s %s" % [String(item.label), String(item.value)])
	return lines


func _values(groups: Array) -> PackedStringArray:
	var values := PackedStringArray()
	for group_value in groups:
		for item_value in (group_value as Dictionary).get("items", []):
			values.append(String((item_value as Dictionary).value))
	return values


func _item(groups: Array, label: String) -> Dictionary:
	for group_value in groups:
		for item_value in (group_value as Dictionary).get("items", []):
			var item: Dictionary = item_value
			if String(item.label) == label:
				return item
	return {}


func _expect(label: String, ok: bool) -> void:
	if ok:
		return
	_failures += 1
	push_error("FAIL %s" % label)
