extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")
const EffectDomainCatalogScript = preload("res://scripts/effect/effect_domain_catalog.gd")
const EraRewardCatalogScript = preload("res://scripts/effect/era_reward_catalog.gd")

var _failures := 0

func _test_multiple_milestones() -> void:
	var batch := _fixture(912345, true)
	if not batch.get("ok", false):
		_expect("two milestones can share one command day", false)
		return
	var ext: Object = batch.ext
	var active: Dictionary = ext.get_era_reward_offer()
	_expect("first reward remains visible with one waiting", active.get("queued_offers") == 1)
	var saved: PackedByteArray = ext.capture_effect_state()
	var damaged := saved.duplicate()
	damaged.resize(damaged.size() - 6)
	_expect("truncated queued alternative preserves current offer", not ext.restore_effect_state(damaged).get("ok", true)
		and ext.get_era_reward_offer().get("queued_offers") == 1)
	ext.clear_effect_state()
	_expect("queue survives PKEF restore", ext.restore_effect_state(saved).get("ok", false)
		and ext.get_era_reward_offer().get("queued_offers") == 1)
	for day in [4, 5]:
		var current: Dictionary = ext.get_era_reward_offer()
		_expect("next distinct reward in order %d" % day, current.status == "OPEN"
			and current.offer_generation == active.offer_generation + day - 4)
		_expect("accept first alternative %d" % day, ext.choose_era_reward(current.offer_generation, 0, day).get("ok", false))
		ext.dispatch_effect_native_modifier()
		ext.run_modifier_daily(day)
		ext.ack_effect_native_modifier()
		_expect("reject previous choice %d" % day, not ext.choose_era_reward(current.offer_generation, 0, day).get("ok", true))
	var done: Dictionary = ext.get_era_reward_offer()
	_expect("both rewards settled exactly once", done.get("queued_offers") == 0 and done.status == "RESOLVED"
		and done.milestone_technology != active.milestone_technology)


func _init() -> void:
	_test_multiple_milestones()
	var first := _fixture(912345)
	if not bool(first.get("ok", false)):
		print("first fixture diagnostic: ", first)
	_expect("first deterministic fixture opens offer", bool(first.get("ok", false)))
	var second := _fixture(912345)
	if not bool(second.get("ok", false)):
		print("second fixture diagnostic: ", second)
	_expect("second deterministic fixture opens offer", bool(second.get("ok", false)))
	if bool(first.get("ok", false)) and bool(second.get("ok", false)):
		_expect("same seed produces byte-equivalent alternative ids and plan hash",
			int(first.offer.plan_hash) == int(second.offer.plan_hash)
			and _option_ids(first.offer) == _option_ids(second.offer))
		_expect("resource and geography evidence contributes visible reward weighting",
			_offer_has_reason(first.offer, "资源或地理证据"))
		var first_alt: Dictionary = (first.offer.alternatives as Array)[0]
		_expect("offer snapshot exposes structured archetype and effect lines",
			not String(first_alt.get("archetype", "")).is_empty()
			and not PackedStringArray(first_alt.get("positive_lines", PackedStringArray())).is_empty()
			and not PackedStringArray(first_alt.get("negative_lines", PackedStringArray())).is_empty())
		_expect("stone prelude milestone does not open an early reward offer",
			bool(first.get("stone_silent", false)))
		var ext: Object = first.ext
		var generation := int(first.offer.offer_generation)
		var chosen: Dictionary = ext.choose_era_reward(generation, 0, 3)
		_expect("formal native choice accepts current generation",
			bool(chosen.get("ok", false)))
		_expect("duplicate choice is rejected",
			not bool(ext.choose_era_reward(generation, 0, 3).get("ok", false)))
		var pending: Dictionary = ext.get_era_reward_offer()
		_expect("choice locks frozen offer pending ACK",
			String(pending.get("status", "")) == "SELECTED_PENDING")
		var saved: PackedByteArray = ext.capture_effect_state()
		var country_saved := _capture_country(first.country)
		_expect("PKEF captures frozen alternatives and pending transaction",
			not saved.is_empty())
		_expect("PKCN save waits for the pending Effect ACK",
			country_saved.is_empty())
		ext.clear_effect_state()
		var restored: Dictionary = ext.restore_effect_state(saved)
		_expect("PKCN/PKEF round trip preserves and audits selected pending offer",
			bool(restored.get("ok", false)) and String(
				ext.get_era_reward_offer().get("status", "")) == "SELECTED_PENDING")
		var legacy := saved.duplicate()
		legacy[4] = 6
		legacy[5] = 0
		legacy[6] = 0
		legacy[7] = 0
		var legacy_result: Dictionary = ext.restore_effect_state(legacy)
		_expect("legacy PKEF is rejected with stable era reward error",
			String(legacy_result.get("reason", "")) == "pkef_schema_unsupported")
		var dispatched: Dictionary = ext.dispatch_effect_native_modifier()
		_expect("selected span alone dispatches one Modifier transaction",
			int(dispatched.get("submitted_transactions", 0)) == 1)
		ext.run_modifier_daily(3)
		ext.ack_effect_native_modifier()
		var resolved: Dictionary = ext.get_era_reward_offer()
		_expect("offer resolves only after domain ACK",
			String(resolved.get("status", "")) == "RESOLVED")
		var option_id := String((first.offer.alternatives as Array)[0].option_id)
		var stat := ""
		var baseline := 1.0
		for spec in EraRewardCatalogScript.all_option_modifier_specs():
			if String(spec.option_id) == option_id and not spec.terms.is_empty():
				stat = String(spec.terms[0].stat)
				baseline = 0.0 if int(spec.terms[0].operation) == 0 else 1.0
				break
		var value := float(ext.evaluate_modifier_stat(
			1, int(first.handle), 0, stat, baseline))
		_expect("selected reward reaches existing country Modifier consumer",
			not stat.is_empty() and not is_equal_approx(value, baseline))
	print("era_reward_runtime_test: %s" % (
		"PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)

func _fixture(seed: int, multiple := false) -> Dictionary:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	if not bool(catalog.get("ok", false)):
		return {"ok": false}
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	var modifiers = ModifierFacadeScript.new()
	if not bool(modifiers.configure(ext, 4).get("ok", false)):
		return {"ok": false}
	var country = CountryFacadeScript.new()
	var c_cfg: Dictionary = country.configure(ext, 1, seed,
			load("res://data/country/default_country.tres"), catalog, null,
			modifiers.compiled_catalog())
	if not bool(c_cfg.get("ok", false)):
		return {"ok": false, "step": "country_configure", "detail": c_cfg}
	var c_boot: Dictionary = country.bootstrap(PackedByteArray([0]), {
		"country_ids": PackedStringArray(["country.reward_test"]),
		"country_names": PackedStringArray(["Reward Test"]),
		"country_cash": PackedInt64Array([10000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	})
	if not bool(c_boot.get("ok", false)):
		return {"ok": false, "step": "country_bootstrap", "detail": c_boot}
	var effect = EffectDomainCatalogScript.build()
	var effect_ir: Dictionary = effect.compile_native_catalog()
	effect_ir.erase("ok")
	var eff_cfg: Dictionary = ext.configure_effects(effect_ir)
	if not bool(eff_cfg.get("ok", false)):
		return {"ok": false, "step": "configure_effects", "detail": eff_cfg}
	var handle := int(country.cell_summary(0).country_handle)
	var evidence_sequence := 1
	for signal_id in [&"resource.fertile_soil", &"landform.river_valley",
			&"resource.stone", &"landform.forest"]:
		if not bool(country.discover_research_signal(handle, signal_id, 0, 1,
				0, evidence_sequence).get("ok", false)):
			return {"ok": false, "reason": "signal_submit_failed"}
		evidence_sequence += 1
	var bound: Dictionary = ext.bind_era_reward_player_country(handle)
	if not bool(bound.get("ok", false)):
		return {"ok": false, "step": "bind_player", "detail": bound}
	var g0: Dictionary = country.grant_technology(handle, &"tech.settled_knowledge",
			0, evidence_sequence)
	if not bool(g0.get("ok", false)):
		return {"ok": false, "step": "grant_stone", "detail": g0}
	evidence_sequence += 1
	ext.run_country_slice({"day_index": 0})
	ext.run_effect_daily(0)
	ext.dispatch_effect_native_modifier()
	ext.dispatch_effect_native_gameplay()
	ext.run_modifier_daily(0)
	ext.ack_effect_native_modifier()
	ext.run_gameplay_effects(0)
	ext.ack_effect_native_gameplay()
	ext.run_country_slice({"day_index": 1})
	var stone_silent := String(ext.get_era_reward_offer().get("status", "")) == "NONE"
	if not bool(country.grant_technology(handle, &"tech.agrarian_society",
			2, evidence_sequence).get("ok", false)):
		return {"ok": false, "reason": "agrarian_grant_failed"}
	if multiple and not country.grant_technology(handle, &"tech.kingdom_administration",
			2, evidence_sequence + 1).get("ok", false):
		return {"ok": false, "reason": "kingdom_grant_failed"}
	ext.run_country_slice({"day_index": 2})
	ext.run_effect_daily(2)
	ext.dispatch_effect_native_modifier()
	ext.dispatch_effect_native_gameplay()
	ext.run_modifier_daily(2)
	ext.ack_effect_native_modifier()
	ext.run_gameplay_effects(2)
	ext.ack_effect_native_gameplay()
	ext.run_country_slice({"day_index": 3})
	if multiple:
		# The second technology is still awaiting its own modifier ACK on day 3.
		ext.run_effect_daily(3)
		ext.dispatch_effect_native_modifier()
		ext.dispatch_effect_native_gameplay()
		ext.run_modifier_daily(3)
		ext.ack_effect_native_modifier()
		ext.run_gameplay_effects(3)
		ext.ack_effect_native_gameplay()
		ext.run_country_slice({"day_index": 4})
	var offer: Dictionary = ext.get_era_reward_offer()
	return {"ok": String(offer.get("status", "")) == "OPEN",
		"stone_silent": stone_silent,
		"ext": ext, "country": country, "handle": handle, "offer": offer,
		"effect_report": ext.get_effect_report(),
		"country_report": country.report()}

func _option_ids(offer: Dictionary) -> PackedStringArray:
	var ids := PackedStringArray()
	for row in offer.get("alternatives", []):
		ids.append(String(row.get("option_id", "")))
	return ids

func _offer_has_reason(offer: Dictionary, fragment: String) -> bool:
	for row in offer.get("alternatives", []):
		for reason in (row as Dictionary).get("reasons", PackedStringArray()):
			if String(reason).contains(fragment):
				return true
	return false

func _capture_country(country) -> PackedByteArray:
	var begun: Dictionary = country.begin_save(4096)
	if not bool(begun.get("ok", false)):
		return PackedByteArray()
	var bytes := PackedByteArray()
	while true:
		var chunk: PackedByteArray = country.read_save_chunk(4096)
		if chunk.is_empty():
			break
		bytes.append_array(chunk)
	var ended: Dictionary = country.end_save()
	return bytes if bool(ended.get("ok", false)) else PackedByteArray()

func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [OK] %s" % label)
	else:
		_failures += 1
		push_error("[FAIL] %s" % label)
