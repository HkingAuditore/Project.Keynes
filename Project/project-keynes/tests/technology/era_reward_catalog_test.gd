extends SceneTree

const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const EraRewardCatalogScript = preload("res://scripts/effect/era_reward_catalog.gd")
const EffectDomainCatalogScript = preload("res://scripts/effect/effect_domain_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")

func _init() -> void:
	var technology := TechnologyCatalogScript.compile_native_catalog()
	assert(bool(technology.get("ok", false)))
	var reward := EraRewardCatalogScript.compile_native_catalog(technology)
	assert(bool(reward.get("ok", false)))
	assert(reward.era_reward_pool_ids.size() == EraRewardCatalogScript.POOL_COUNT)
	assert(reward.era_reward_option_ids.size() ==
		EraRewardCatalogScript.POOL_COUNT * EraRewardCatalogScript.OPTIONS_PER_POOL)
	assert(reward.era_reward_option_offsets.size() ==
		EraRewardCatalogScript.POOL_COUNT + 1)
	assert(reward.era_reward_rule_codes.has(
		EraRewardCatalogScript.WeightCondition.SIGNAL_PRESENT))
	assert(reward.era_reward_rule_codes.has(
		EraRewardCatalogScript.WeightCondition.ROUTE_COMPLETED))
	assert(reward.era_reward_rule_signal_indices.size() ==
		reward.era_reward_rule_codes.size())
	assert(reward.era_reward_rule_route_technology_offsets.size() ==
		reward.era_reward_rule_codes.size() + 1)
	assert(not reward.era_reward_rule_route_technology_indices.is_empty())
	for pool in range(EraRewardCatalogScript.POOL_COUNT):
		assert(int(reward.era_reward_option_offsets[pool + 1]) -
			int(reward.era_reward_option_offsets[pool]) ==
			EraRewardCatalogScript.OPTIONS_PER_POOL)
		var fallbacks := 0
		for option in range(reward.era_reward_option_offsets[pool],
				reward.era_reward_option_offsets[pool + 1]):
			fallbacks += int(reward.era_reward_option_fallback[option])
			assert(int(reward.era_reward_command_offsets[option + 1]) -
				int(reward.era_reward_command_offsets[option]) >= 1)
		assert(fallbacks == EraRewardCatalogScript.FALLBACKS_PER_POOL)
	for top_n in reward.era_reward_selector_top_n:
		assert(int(top_n) >= 1 and int(top_n) <= 32)
	var modifier = ModifierCatalogScript.load_default()
	var modifier_ir: Dictionary = modifier.compile_native_catalog()
	assert(bool(modifier_ir.get("ok", false)))
	var reward_modifiers := 0
	for key in modifier_ir.definition_keys:
		if String(key).begins_with("era_reward."):
			reward_modifiers += 1
	assert(reward_modifiers == reward.era_reward_option_ids.size())
	var effect = EffectDomainCatalogScript.build()
	assert(effect != null)
	var effect_ir: Dictionary = effect.compile_native_catalog()
	assert(bool(effect_ir.get("ok", false)))
	assert(effect_ir.era_reward_pool_ids.size() == EraRewardCatalogScript.POOL_COUNT)
	assert(not effect_ir.era_reward_pool_ids.has("era_reward.pool.stone"))
	assert(effect_ir.era_reward_option_archetypes.size() == reward.era_reward_option_ids.size())
	assert(effect_ir.era_reward_option_positive_lines.size() >= reward.era_reward_option_ids.size())
	assert(effect_ir.era_reward_option_negative_lines.size() >= reward.era_reward_option_ids.size())
	var ext := DCWorldExt.new()
	var configured: Dictionary = ext.configure_effects(_without_ok(effect_ir))
	assert(bool(configured.get("ok", false)), String(configured.get("reason", "")))
	# Exhaustive runtime verification: apply EVERY single one of the 90 era-reward
	# modifier definitions on a live country handle and assert EVERY term changes
	# its stat to the exact authored value (neither silently clamped nor no-op).
	var ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")
	ext.create_entities(1)
	var modifiers = ModifierFacadeScript.new()
	var mod_cfg: Dictionary = modifiers.configure(ext, 4)
	assert(bool(mod_cfg.get("ok", false)), String(mod_cfg.get("reason", "")))
	var verified_terms := 0
	var failures := PackedStringArray()
	var seq := 1
	for spec in EraRewardCatalogScript.all_option_modifier_specs():
		var def_key: StringName = spec.definition_key
		var country_handle := (1 << 32) | seq
		var req_id: int = modifiers.queue_apply(
			def_key,
			{"domain": ModifierFacadeScript.Domain.COUNTRY,
			 "scope": ModifierFacadeScript.Scope.ENTITY,
			 "entity_handle": country_handle},
			{"type": 0x45524152, "id": seq},
			-1, 1, 0, 200)
		if req_id <= 0:
			failures.append("apply failed for %s" % String(def_key))
			seq += 1
			continue
		ext.run_modifier_daily(0)
		for term in spec.terms:
			var stat := String(term.stat)
			var op := int(term.operation)
			var val := float(term.value)
			var baseline := 0.5 if stat == "country.ideology.opinion_factor_floor" else (0.0 if op == 0 else 1.0)
			var actual := float(ext.evaluate_modifier_stat(1, country_handle, 0, stat, baseline))
			var expected := (baseline + val) if op == 0 else (baseline * val)
			if is_equal_approx(actual, baseline):
				failures.append("no-op term on %s stat=%s baseline=%s actual=%s" % [
					String(def_key), stat, str(baseline), str(actual)])
			elif absf(actual - expected) > 0.002:
				failures.append("value mismatch on %s stat=%s expected=%s actual=%s" % [
					String(def_key), stat, str(expected), str(actual)])
			else:
				verified_terms += 1
		seq += 1
	if not failures.is_empty():
		for f in failures:
			push_error("[FAIL] " + f)
		print("[FAIL] era reward catalog: %d term failures" % failures.size())
		quit(1)
		return
	print("[PASS] era reward catalog: %d pools / %d options / %d live modifier terms verified" % [
		reward.era_reward_pool_ids.size(), reward.era_reward_option_ids.size(), verified_terms])
	quit(0)

func _without_ok(source: Dictionary) -> Dictionary:
	var out := source.duplicate(false)
	out.erase("ok")
	return out
