extends RefCounted
class_name TechnologyGlobalBonuses

## 科技总览的全局加成：把本国身上已经生效的国家修饰，以及真正作用于全国的
## 全局范围修饰，按统计量汇总成玩家能读的净效果。只读目录与修饰器列表，
## 不截断条数，不改任何模拟状态。

const NetworkPresentation = preload("res://scripts/technology/technology_network_presentation.gd")
const CompassScript = preload("res://scripts/ui/technology_specialization_compass.gd")

const Q16_ONE := 65536.0
const FACTOR_EPSILON := 0.005
const ADD_EPSILON := 0.0005
const SCOPE_GLOBAL := 0

const _GROUP_ORDER := ["output", "upkeep", "research", "climate", "logistics", "military", "society", "other"]
const _GROUP_META := {
	"output": {"title": "产出", "icon": &"economy.crop"},
	"upkeep": {"title": "消耗", "icon": &"metric.treasury"},
	"research": {"title": "研究", "icon": &"metric.technology"},
	"climate": {"title": "气候", "icon": &"climate.weather"},
	"logistics": {"title": "建设与贸易", "icon": &"map.construction"},
	"military": {"title": "军事", "icon": &"country.military"},
	"society": {"title": "社会", "icon": &"metric.territory"},
	"other": {"title": "其他", "icon": &"metric.technology"},
}

static func project(generator, country_handle: int) -> Dictionary:
	if generator == null or country_handle <= 0 \
			or not generator.has_method("get_modifier_facade"):
		return _empty()
	var facade = generator.get_modifier_facade()
	if facade == null or not facade.has_method("list_for_target") \
			or not facade.has_method("compiled_catalog"):
		return _empty()
	var compiled: Dictionary = facade.compiled_catalog()
	if compiled.is_empty():
		return _empty()
	return project_sources(compiled, [
		{"rows": facade.list_for_target(ModifierFacade.Domain.COUNTRY, country_handle),
			"bucket": "country"},
		{"rows": facade.list_for_target(ModifierFacade.Domain.COUNTRY, 0),
			"bucket": "country", "global_only": true},
		{"rows": facade.list_for_target(ModifierFacade.Domain.ECONOMY, 0),
			"bucket": "economy", "global_only": true},
		{"rows": facade.list_for_target(ModifierFacade.Domain.GAMEPLAY, 0),
			"bucket": "gameplay", "global_only": true},
	])


## `sources` 每项为 {rows, bucket, global_only}。同一 bucket 内按句柄去重，
## 不同域的句柄空间互不混淆。
static func project_sources(compiled: Dictionary, sources: Array) -> Dictionary:
	var index := _build_index(compiled)
	if index.is_empty():
		return _empty()
	var seen := {}
	var add_map := {}
	var factor_map := {}
	for source_value in sources:
		var source: Dictionary = source_value
		var rows: Dictionary = source.get("rows", {})
		if not bool(rows.get("ok", false)):
			continue
		var bucket := String(source.get("bucket", "country"))
		var global_only := bool(source.get("global_only", false))
		var definitions := _packed_strings(rows.get("definition_keys", PackedStringArray()))
		var handles := _packed_ints(rows.get("handles", PackedInt32Array()))
		var scopes := _packed_ints(rows.get("scopes", PackedInt32Array()))
		var stacks := _packed_ints(rows.get("stacks", PackedInt32Array()))
		var magnitudes := _packed_ints(rows.get("magnitude_q16", PackedInt32Array()))
		for row_index in definitions.size():
			var scope := -1
			if row_index < scopes.size():
				scope = int(scopes[row_index])
			if global_only and scope != SCOPE_GLOBAL:
				continue
			var handle := row_index
			if row_index < handles.size():
				handle = int(handles[row_index])
			var seen_key := "%s:%d" % [bucket, handle]
			if seen.has(seen_key):
				continue
			seen[seen_key] = true
			var stack_count := 1
			if row_index < stacks.size():
				stack_count = int(stacks[row_index])
			var magnitude := int(Q16_ONE)
			if row_index < magnitudes.size():
				magnitude = int(magnitudes[row_index])
			for term in _terms_of(String(definitions[row_index]), index):
				_accumulate(term, stack_count, magnitude, add_map, factor_map)
	return _present(add_map, factor_map)


static func _empty() -> Dictionary:
	return {"signature": 0, "groups": []}


static func _build_index(compiled: Dictionary) -> Dictionary:
	var stat_keys := _packed_strings(compiled.get("stat_keys", PackedStringArray()))
	var offsets := _packed_ints(compiled.get("definition_term_offsets", PackedInt32Array()))
	var term_stat_ids := _packed_ints(compiled.get("term_stat_ids", PackedInt32Array()))
	var term_ops := _packed_ints(compiled.get("term_operations", PackedInt32Array()))
	var term_vals := _packed_floats(compiled.get("term_values", PackedFloat64Array()))
	var keys := _packed_strings(compiled.get("definition_keys", PackedStringArray()))
	if keys.is_empty() or offsets.size() != keys.size() or stat_keys.is_empty():
		return {}
	var key_index := {}
	for cursor in keys.size():
		key_index[String(keys[cursor])] = cursor
	return {
		"key_index": key_index,
		"stat_keys": stat_keys,
		"offsets": offsets,
		"term_stat_ids": term_stat_ids,
		"term_ops": term_ops,
		"term_vals": term_vals,
	}


static func _terms_of(definition_key: String, index: Dictionary) -> Array:
	var key_index: Dictionary = index.get("key_index", {})
	if definition_key.is_empty() or not key_index.has(definition_key):
		return []
	var offsets: PackedInt32Array = index.get("offsets", PackedInt32Array())
	var term_stat_ids: PackedInt32Array = index.get("term_stat_ids", PackedInt32Array())
	var term_ops: PackedInt32Array = index.get("term_ops", PackedInt32Array())
	var term_vals: PackedFloat64Array = index.get("term_vals", PackedFloat64Array())
	var stat_keys: PackedStringArray = index.get("stat_keys", PackedStringArray())
	var definition_index := int(key_index[definition_key])
	var begin := 0 if definition_index <= 0 else int(offsets[definition_index - 1])
	var end := int(offsets[definition_index])
	var terms: Array = []
	for cursor in range(begin, mini(end, term_ops.size())):
		var stat_id := -1
		if cursor < term_stat_ids.size():
			stat_id = int(term_stat_ids[cursor])
		if stat_id < 0 or stat_id >= stat_keys.size():
			continue
		var value := 0.0
		if cursor < term_vals.size():
			value = float(term_vals[cursor])
		terms.append({
			"stat": String(stat_keys[stat_id]),
			"operation": int(term_ops[cursor]),
			"value": value,
		})
	return terms


static func _accumulate(term: Dictionary, stacks: int, magnitude_q16: int,
		add_map: Dictionary, factor_map: Dictionary) -> void:
	var stat := String(term.get("stat", ""))
	if stat.is_empty() or stacks == 0:
		return
	if not add_map.has(stat):
		add_map[stat] = 0.0
		factor_map[stat] = 1.0
	var magnitude := float(magnitude_q16) / Q16_ONE
	var value := float(term.get("value", 0.0))
	if not is_finite(value) or not is_finite(magnitude):
		return
	match int(term.get("operation", 0)):
		0:
			add_map[stat] = float(add_map[stat]) + value * float(stacks) * magnitude
		1:
			add_map[stat] = float(add_map[stat]) - value * float(stacks) * magnitude
		2:
			factor_map[stat] = float(factor_map[stat]) * _scaled_factor(value, stacks, magnitude)
		3:
			if not is_zero_approx(value):
				factor_map[stat] = float(factor_map[stat]) * _scaled_factor(1.0 / value, stacks, magnitude)


static func _scaled_factor(value: float, stacks: int, magnitude: float) -> float:
	return pow(1.0 + (value - 1.0) * magnitude, float(stacks))


static func _present(add_map: Dictionary, factor_map: Dictionary) -> Dictionary:
	var grouped := {}
	var signature_parts := PackedStringArray()
	for stat_key in add_map.keys():
		var stat := String(stat_key)
		var base := _baseline(stat)
		var effective := (base + float(add_map[stat])) * float(factor_map.get(stat, 1.0))
		if not is_finite(effective):
			continue
		if base == 1.0 and absf(effective - 1.0) < FACTOR_EPSILON:
			continue
		if base == 0.0 and absf(effective) < ADD_EPSILON:
			continue
		var label := NetworkPresentation.modifier_effect_subject({"stat": stat})
		if label.is_empty() or label == stat:
			continue
		var value_text := ""
		if base == 1.0:
			value_text = "×%.2f" % effective
		else:
			value_text = NetworkPresentation.modifier_delta_text(effective, stat)
		if value_text.is_empty():
			continue
		var group_id := _group_of(stat)
		var meta: Dictionary = _GROUP_META[group_id]
		var delta := effective - base
		var up_is_bad := CompassScript.is_inverse_good_stat(stat) \
			or (stat.contains(".tax.") and stat.ends_with("rate_bp"))
		var item := {
			"label": label,
			"value": value_text,
			"beneficial": delta < 0.0 if up_is_bad else delta > 0.0,
			"icon": meta.icon,
			"magnitude": absf(delta),
			"stat": stat,
		}
		if not grouped.has(group_id):
			grouped[group_id] = {
				"title": String(meta.title),
				"magnitude": 0.0,
				"items": [],
			}
		var group: Dictionary = grouped[group_id]
		group.magnitude = maxf(float(group.magnitude), absf(delta))
		(group.items as Array).append(item)
		signature_parts.append("%s|%s" % [stat, value_text])
	if grouped.is_empty():
		return _empty()
	var groups: Array = []
	for group_id in _GROUP_ORDER:
		if grouped.has(group_id):
			groups.append(grouped[group_id])
	for group_value in groups:
		var items: Array = (group_value as Dictionary).items
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(float(a.magnitude), float(b.magnitude)):
				return float(a.magnitude) > float(b.magnitude)
			return String(a.stat) < String(b.stat))
	signature_parts.sort()
	return {"signature": hash("\n".join(signature_parts)), "groups": groups}


static func _baseline(stat: String) -> float:
	if stat.ends_with("_bp") or stat.ends_with("_add") \
			or stat == "country.ideology.offer_choice_bonus":
		return 0.0
	return 1.0


static func _group_of(stat: String) -> String:
	if stat.begins_with("country.research."):
		return "research"
	if stat.begins_with("country.climate."):
		return "climate"
	if stat.begins_with("country.trade.") or stat.begins_with("country.construction."):
		return "logistics"
	if stat.begins_with("country.military.") or stat.begins_with("military."):
		return "military"
	if stat.begins_with("economy.profession.") or stat.begins_with("country.ideology.") \
			or stat.begins_with("country.tax."):
		return "society"
	if stat.begins_with("country.input.") or stat.begins_with("country.consumption.") \
			or stat.contains("use_factor") or stat.contains("cost_factor"):
		return "upkeep"
	if stat.begins_with("country.output.") or stat.begins_with("country.resource.") \
			or stat.begins_with("country.economy"):
		return "output"
	return "other"


static func _packed_strings(value) -> PackedStringArray:
	if value is PackedStringArray:
		return value
	var packed := PackedStringArray()
	if value is Array:
		for entry in value:
			packed.append(String(entry))
	return packed


static func _packed_ints(value) -> PackedInt32Array:
	if value is PackedInt32Array:
		return value
	var packed := PackedInt32Array()
	if value is Array:
		for entry in value:
			packed.append(int(entry))
	return packed


static func _packed_floats(value) -> PackedFloat64Array:
	if value is PackedFloat64Array:
		return value
	var packed := PackedFloat64Array()
	if value is Array:
		for entry in value:
			packed.append(float(entry))
	return packed
