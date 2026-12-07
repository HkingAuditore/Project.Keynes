class_name EraRewardCatalog
extends RefCounted

const PoolScript = preload("res://scripts/effect/era_reward_pool.gd")
const OptionScript = preload("res://scripts/effect/era_reward_option.gd")
const SelectorScript = preload("res://scripts/effect/era_reward_target_selector.gd")
const WeightRuleScript = preload("res://scripts/effect/era_reward_weight_rule.gd")
const CommandTemplateScript = preload("res://scripts/effect/era_reward_command_template.gd")
const EffectCommandScript = preload("res://scripts/effect/effect_command.gd")
const EffectDefinitionScript = preload("res://scripts/effect/effect_definition.gd")
const EffectInstructionScript = preload("res://scripts/effect/effect_instruction.gd")
const EarlyDefs = preload("res://scripts/effect/era_reward_definitions_early.gd")
const LateDefs = preload("res://scripts/effect/era_reward_definitions_late.gd")
const RewardText = preload("res://scripts/effect/era_reward_text.gd")

const Q16_ONE := 65536
const POOL_COUNT := 10
const OPTIONS_PER_POOL := 9
const FALLBACKS_PER_POOL := 3
const MAX_TARGETS := 32
const MAX_COMMANDS_PER_OPTION := 128

enum Eligibility {
	ALWAYS = 0,
	TERRITORY_AT_LEAST = 1,
	CASH_AT_LEAST = 2,
	RESEARCH_BEHIND = 3,
	SIGNAL_AT_LEAST = 4,
	TREASURY_STOCK_AT_LEAST = 5,
}

enum WeightCondition {
	NONE = 0,
	LOW_CASH = 1,
	WIDE_TERRITORY = 2,
	RESEARCH_BEHIND = 3,
	HAS_SIGNALS = 4,
	SIGNAL_PRESENT = 5,
	ROUTE_COMPLETED = 6,
}

static func _raw_pools() -> Array:
	var combined: Array = []
	combined.append_array(EarlyDefs.pools())
	combined.append_array(LateDefs.pools())
	return combined


static func _convert_terms(raw_terms: Array) -> Array[Dictionary]:
	var terms: Array[Dictionary] = []
	for row in raw_terms:
		var tuple: Array = row
		terms.append({
			"stat": String(tuple[0]),
			"operation": int(tuple[1]),
			"value": float(tuple[2]),
		})
	return terms


static func all_option_modifier_specs() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for pool_def in _raw_pools():
		var era_id := String(pool_def.era_id)
		for opt_def in pool_def.options:
			var option_id := StringName("era_reward.%s.%s" % [era_id, String(opt_def.id)])
			specs.append({
				"option_id": option_id,
				"definition_key": modifier_definition_key(option_id),
				"terms": _convert_terms(opt_def.terms),
			})
	return specs


static func build_pools() -> Array[Resource]:
	var pools: Array[Resource] = []
	var raw_pools := _raw_pools()
	for pool_index in raw_pools.size():
		var pool_def: Dictionary = raw_pools[pool_index]
		var era_id := String(pool_def.era_id)
		var pool := PoolScript.new()
		pool.stable_id = StringName("era_reward.pool.%s" % era_id)
		pool.trigger_technology_id = StringName(pool_def.trigger_tech)
		pool.era_id = StringName(era_id)
		pool.era_title = String(pool_def.era_title)
		pool.final_pool = bool(pool_def.final)
		var options_raw: Array = pool_def.options
		for opt_index in options_raw.size():
			pool.options.append(_build_option(pool_index, era_id, options_raw[opt_index]))
		pools.append(pool)
	return pools


static func _build_option(pool_index: int, era_id: String, spec: Dictionary) -> Resource:
	var option := OptionScript.new()
	option.stable_id = StringName("era_reward.%s.%s" % [era_id, String(spec.id)])
	option.title = String(spec.title)
	option.archetype = String(spec.archetype)
	option.mechanism_tag = String(spec.mechanism_tag)
	option.flavor = String(spec.flavor)
	option.synergy_hint = String(spec.synergy_hint)
	option.icon_id = StringName(spec.icon)
	var terms := _convert_terms(spec.terms)
	var split := RewardText.split_effect_lines(terms)
	option.positive_lines = split.positive
	option.negative_lines = split.negative
	option.description = RewardText.build_summary(option.positive_lines, option.negative_lines)
	option.base_weight = 100 + pool_index * 4
	option.fallback = bool(spec.fallback)
	var elig: Array = spec.elig
	if not option.fallback and elig.size() >= 2:
		option.eligibility_code = int(elig[0])
		option.eligibility_threshold = int(elig[1])
		option.weight_rules = _build_weight_rules(spec.hint)
	var selector := SelectorScript.new()
	selector.entity_type = SelectorScript.EntityType.COUNTRY
	selector.ranking = SelectorScript.Ranking.STABLE_HANDLE_ASC
	selector.top_n = 1
	selector.minimum_targets = 1
	var command := EffectCommandScript.new()
	command.action = 1
	command.domain = 1
	command.opcode = 1
	command.target_resolver = 1
	command.value_mode = 0
	command.value_q16 = Q16_ONE
	command.duration_days = -1
	command.stacks = 1
	command.command_key = &"era_reward.modifier"
	command.definition_key = modifier_definition_key(option.stable_id)
	var command_template := CommandTemplateScript.new()
	command_template.command = command
	command_template.target_selector = selector
	option.commands = [command_template]
	return option


static func _build_weight_rules(hint: Array) -> Array[Resource]:
	var rules: Array[Resource] = []
	if hint.size() < 5:
		return rules
	var base_rule := WeightRuleScript.new()
	base_rule.condition_code = int(hint[0])
	base_rule.threshold = int(hint[1])
	base_rule.multiplier_q16 = 98304
	base_rule.reason = String(hint[2])
	rules.append(base_rule)
	var signal_id := String(hint[3])
	if not signal_id.is_empty():
		var signal_rule := WeightRuleScript.new()
		signal_rule.condition_code = WeightCondition.SIGNAL_PRESENT
		signal_rule.signal_id = StringName(signal_id)
		signal_rule.multiplier_q16 = 90112
		signal_rule.reason = "本国已发现相契合的资源或地理证据"
		rules.append(signal_rule)
	var route_prefix := String(hint[4])
	if not route_prefix.is_empty():
		var route_rule := WeightRuleScript.new()
		route_rule.condition_code = WeightCondition.ROUTE_COMPLETED
		route_rule.route_tag_prefix = StringName(route_prefix)
		route_rule.multiplier_q16 = 81920
		route_rule.reason = "契合本国既有科技发展路线"
		rules.append(route_rule)
	return rules


static func modifier_definition_key(option_id: StringName) -> StringName:
	return StringName("%s.modifier" % String(option_id))


static func effect_definitions() -> Array[Resource]:
	var definitions: Array[Resource] = []
	for pool in build_pools():
		for option in pool.options:
			var definition := EffectDefinitionScript.new()
			definition.key = StringName("%s.effect" % String(option.stable_id))
			definition.version = 1
			definition.cadence_days = 3650
			var end := EffectInstructionScript.new()
			end.op = 12
			definition.instructions = [end]
			for template in option.commands:
				definition.commands.append(template.command)
			definitions.append(definition)
	return definitions


static func compile_native_catalog(technology_catalog: Dictionary) -> Dictionary:
	var pools := build_pools()
	var technology_ids: PackedStringArray = technology_catalog.get(
		"technology_ids", PackedStringArray())
	var out := {
		"era_reward_pool_ids": PackedStringArray(),
		"era_reward_pool_titles": PackedStringArray(),
		"era_reward_trigger_technology_indices": PackedInt32Array(),
		"era_reward_pool_final": PackedByteArray(),
		"era_reward_option_offsets": PackedInt32Array([0]),
		"era_reward_option_ids": PackedStringArray(),
		"era_reward_option_titles": PackedStringArray(),
		"era_reward_option_descriptions": PackedStringArray(),
		"era_reward_option_icons": PackedStringArray(),
		"era_reward_option_archetypes": PackedStringArray(),
		"era_reward_option_mechanism_tags": PackedStringArray(),
		"era_reward_option_flavors": PackedStringArray(),
		"era_reward_option_synergy_hints": PackedStringArray(),
		"era_reward_option_positive_offsets": PackedInt32Array([0]),
		"era_reward_option_positive_lines": PackedStringArray(),
		"era_reward_option_negative_offsets": PackedInt32Array([0]),
		"era_reward_option_negative_lines": PackedStringArray(),
		"era_reward_option_weights": PackedInt32Array(),
		"era_reward_option_fallback": PackedByteArray(),
		"era_reward_option_eligibility_codes": PackedInt32Array(),
		"era_reward_option_eligibility_thresholds": PackedInt64Array(),
		"era_reward_rule_offsets": PackedInt32Array([0]),
		"era_reward_rule_codes": PackedInt32Array(),
		"era_reward_rule_thresholds": PackedInt64Array(),
		"era_reward_rule_multipliers_q16": PackedInt32Array(),
		"era_reward_rule_reasons": PackedStringArray(),
		"era_reward_rule_signal_indices": PackedInt32Array(),
		"era_reward_rule_route_technology_offsets": PackedInt32Array([0]),
		"era_reward_rule_route_technology_indices": PackedInt32Array(),
		"era_reward_command_offsets": PackedInt32Array([0]),
		"era_reward_command_definition_keys": PackedStringArray(),
		"era_reward_command_effect_keys": PackedStringArray(),
		"era_reward_selector_entity_types": PackedInt32Array(),
		"era_reward_selector_filter_codes": PackedInt32Array(),
		"era_reward_selector_rankings": PackedInt32Array(),
		"era_reward_selector_top_n": PackedInt32Array(),
		"era_reward_selector_minimum": PackedInt32Array(),
	}
	var pool_seen := {}
	var option_seen := {}
	if pools.size() != POOL_COUNT:
		return {"ok": false, "reason": "era_reward_pool_count_invalid"}
	for pool in pools:
		if pool == null or pool_seen.has(pool.stable_id) or pool.options.size() != OPTIONS_PER_POOL:
			return {"ok": false, "reason": "era_reward_pool_invalid"}
		pool_seen[pool.stable_id] = true
		var trigger := technology_ids.find(String(pool.trigger_technology_id))
		if trigger < 0:
			return {"ok": false, "reason": "era_reward_trigger_technology_missing"}
		out.era_reward_pool_ids.append(String(pool.stable_id))
		out.era_reward_pool_titles.append(pool.era_title)
		out.era_reward_trigger_technology_indices.append(trigger)
		out.era_reward_pool_final.append(1 if pool.final_pool else 0)
		var fallback_count := 0
		for option in pool.options:
			if option == null or option_seen.has(option.stable_id) or option.commands.is_empty():
				return {"ok": false, "reason": "era_reward_option_invalid"}
			option_seen[option.stable_id] = true
			fallback_count += 1 if option.fallback else 0
			if option.fallback and option.eligibility_code != Eligibility.ALWAYS:
				return {"ok": false, "reason": "era_reward_fallback_conditional"}
			out.era_reward_option_ids.append(String(option.stable_id))
			out.era_reward_option_titles.append(option.title)
			out.era_reward_option_descriptions.append(option.description)
			out.era_reward_option_icons.append(String(option.icon_id))
			out.era_reward_option_archetypes.append(option.archetype)
			out.era_reward_option_mechanism_tags.append(option.mechanism_tag)
			out.era_reward_option_flavors.append(option.flavor)
			out.era_reward_option_synergy_hints.append(option.synergy_hint)
			for line in option.positive_lines:
				out.era_reward_option_positive_lines.append(line)
			out.era_reward_option_positive_offsets.append(
				out.era_reward_option_positive_lines.size())
			for line in option.negative_lines:
				out.era_reward_option_negative_lines.append(line)
			out.era_reward_option_negative_offsets.append(
				out.era_reward_option_negative_lines.size())
			out.era_reward_option_weights.append(option.base_weight)
			out.era_reward_option_fallback.append(1 if option.fallback else 0)
			out.era_reward_option_eligibility_codes.append(option.eligibility_code)
			out.era_reward_option_eligibility_thresholds.append(option.eligibility_threshold)
			for rule in option.weight_rules:
				if rule == null or rule.multiplier_q16 <= 0:
					return {"ok": false, "reason": "era_reward_weight_rule_invalid"}
				out.era_reward_rule_codes.append(rule.condition_code)
				out.era_reward_rule_thresholds.append(rule.threshold)
				out.era_reward_rule_multipliers_q16.append(rule.multiplier_q16)
				out.era_reward_rule_reasons.append(rule.reason)
				var signal_index := -1
				if not String(rule.signal_id).is_empty():
					signal_index = (technology_catalog.get(
						"research_signal_ids", PackedStringArray()) as PackedStringArray).find(
							String(rule.signal_id))
					if signal_index < 0:
						return {"ok": false, "reason": "era_reward_signal_rule_unknown",
							"signal_id": String(rule.signal_id)}
				out.era_reward_rule_signal_indices.append(signal_index)
				var route_prefix := String(rule.route_tag_prefix)
				var route_matches := 0
				if not route_prefix.is_empty():
					var route_offsets: PackedInt32Array = technology_catalog.get(
						"technology_route_tag_offsets", PackedInt32Array())
					var route_tags: PackedStringArray = technology_catalog.get(
						"technology_route_tags", PackedStringArray())
					for technology_index in range(technology_ids.size()):
						for route_index in range(route_offsets[technology_index],
								route_offsets[technology_index + 1]):
							if String(route_tags[route_index]).begins_with(route_prefix):
								out.era_reward_rule_route_technology_indices.append(
									technology_index)
								route_matches += 1
								break
					if route_matches == 0:
						return {"ok": false, "reason": "era_reward_route_rule_unknown",
							"route_tag_prefix": route_prefix}
				out.era_reward_rule_route_technology_offsets.append(
					out.era_reward_rule_route_technology_indices.size())
			out.era_reward_rule_offsets.append(out.era_reward_rule_codes.size())
			var expanded_bound := 0
			for template in option.commands:
				if template == null or template.command == null or template.target_selector == null:
					return {"ok": false, "reason": "era_reward_command_template_invalid"}
				if not _command_whitelisted(template.command):
					return {"ok": false, "reason": "era_reward_command_not_whitelisted"}
				var selector = template.target_selector
				if selector.top_n < 1 or selector.top_n > MAX_TARGETS \
						or selector.minimum_targets < 1 or selector.minimum_targets > selector.top_n:
					return {"ok": false, "reason": "era_reward_selector_bound_invalid"}
				if selector.entity_type < SelectorScript.EntityType.COUNTRY \
						or selector.entity_type > SelectorScript.EntityType.PERSON \
						or selector.ranking < SelectorScript.Ranking.STABLE_HANDLE_ASC \
						or selector.ranking > SelectorScript.Ranking.PRESTIGE_DESC:
					return {"ok": false, "reason": "era_reward_selector_kind_invalid"}
				if option.fallback and (selector.entity_type != \
						SelectorScript.EntityType.COUNTRY or selector.top_n != 1):
					return {"ok": false, "reason": "era_reward_fallback_target_invalid"}
				expanded_bound += selector.top_n
				out.era_reward_command_definition_keys.append(
					String(template.command.definition_key))
				out.era_reward_command_effect_keys.append(
					"%s.effect" % String(option.stable_id))
				out.era_reward_selector_entity_types.append(selector.entity_type)
				out.era_reward_selector_filter_codes.append(selector.filter_code)
				out.era_reward_selector_rankings.append(selector.ranking)
				out.era_reward_selector_top_n.append(selector.top_n)
				out.era_reward_selector_minimum.append(selector.minimum_targets)
			if expanded_bound > MAX_COMMANDS_PER_OPTION:
				return {"ok": false, "reason": "era_reward_option_command_limit_exceeded"}
			out.era_reward_command_offsets.append(out.era_reward_command_definition_keys.size())
		if fallback_count != FALLBACKS_PER_POOL:
			return {"ok": false, "reason": "era_reward_fallback_count_invalid"}
		out.era_reward_option_offsets.append(out.era_reward_option_ids.size())
	out["ok"] = true
	return out


static func _command_whitelisted(command: Resource) -> bool:
	if command.action == 1:
		return command.domain >= 0 and command.domain <= 3 \
			and command.opcode in [1, 2]
	if command.action == 2:
		return command.domain == 1 and command.opcode == 4
	if command.action == 3:
		return command.domain == 2 and command.opcode in [1, 2, 3, 4, 5, 6, 7, 8]
	if command.action in [4, 5]:
		return command.opcode > 0
	return false
