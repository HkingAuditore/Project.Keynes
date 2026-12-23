extends SceneTree

const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")
const BonusScript = preload("res://scripts/country/country_ai_development_bonus.gd")

var _failures := 0


func _init() -> void:
	_run()
	quit(1 if _failures > 0 else 0)


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		push_error("  [FAIL] %s" % label)


func _approx(actual: float, expected: float, eps: float = 0.001) -> bool:
	return absf(actual - expected) <= eps


func _run() -> void:
	var ext := DCWorldExt.new()
	var facade := ModifierFacadeScript.new()
	var cfg: Dictionary = facade.configure(ext, 16)
	_check(bool(cfg.get("ok", false)), "modifier catalog with AI development bonuses compiles and configures")
	if not bool(cfg.get("ok", false)):
		return

	var player_handle := (1 << 32) | 0
	var foreign_a := (1 << 32) | 1
	var foreign_b := (1 << 32) | 2

	# 1. Easy tier applies nothing (baseline parity).
	var easy_res: Dictionary = BonusScript.apply_for_foreign_countries(
		facade, PackedInt64Array([player_handle, foreign_a, foreign_b]),
		PackedInt64Array([player_handle]), "easy", 0)
	_check(bool(easy_res.get("ok", false)) and int(easy_res.get("applied", -1)) == 0,
		"easy tier applies zero modifiers for baseline parity")
	ext.run_modifier_daily(0)
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.0),
		"easy tier leaves foreign research efficiency at 1.0")

	# 2. Hard tier applies to foreign handles only and excludes player handle.
	var hard_res: Dictionary = BonusScript.apply_for_foreign_countries(
		facade, PackedInt64Array([player_handle, foreign_a, foreign_b]),
		PackedInt64Array([player_handle]), "hard", 1)
	_check(bool(hard_res.get("ok", false)) and int(hard_res.get("applied", 0)) == 2 and int(hard_res.get("skipped", 0)) == 1,
		"hard tier applies to 2 foreign countries and skips player")
	ext.run_modifier_daily(1)

	_check(_approx(float(facade.explain_stat(1, player_handle, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.0),
		"player research efficiency remains 1.0")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.45),
		"hard foreign research efficiency is 1.45x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.research.cost_factor", 1.0).get("effective_value", 0.0)), 0.80),
		"hard foreign research cost factor is 0.80x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.construction.cost_factor", 1.0).get("effective_value", 0.0)), 0.75),
		"hard foreign construction cost factor is 0.75x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.construction.time_factor", 1.0).get("effective_value", 0.0)), 0.70),
		"hard foreign construction time factor is 0.70x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.population.death_factor", 1.0).get("effective_value", 0.0)), 0.82),
		"hard foreign population death factor is 0.82x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.trade.capacity_factor", 1.0).get("effective_value", 0.0)), 1.30),
		"hard foreign trade capacity factor is 1.30x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.military.barracks_capacity_factor", 1.0).get("effective_value", 0.0)), 1.35),
		"hard foreign barracks capacity factor is 1.35x")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.military.training_time_factor", 1.0).get("effective_value", 0.0)), 0.75),
		"hard foreign training time factor is 0.75x")

	# 3. Re-applying extreme replaces hard cleanly without double stacking.
	var ext_res: Dictionary = BonusScript.apply_for_foreign_countries(
		facade, PackedInt64Array([foreign_a]), PackedInt64Array([player_handle]), "extreme", 2)
	_check(bool(ext_res.get("ok", false)) and int(ext_res.get("removed", 0)) == 1 and int(ext_res.get("applied", 0)) == 1,
		"switching hard -> extreme replaces prior bonus cleanly")
	ext.run_modifier_daily(2)
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.80),
		"extreme foreign research efficiency is 1.80x without stacking")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.population.death_factor", 1.0).get("effective_value", 0.0)), 0.72),
		"extreme foreign death factor is 0.72x")

	# 4. Persistence round-trip preserves AI development bonuses.
	var saved: PackedByteArray = facade.capture_domain_state(1)
	_check(not saved.is_empty(), "capture_domain_state produces non-empty bytes")
	facade.clear_domain_state(1)
	var restored: Dictionary = facade.restore_domain_state(1, saved)
	_check(bool(restored.get("ok", false)), "restore_domain_state succeeds")
	_check(_approx(float(facade.explain_stat(1, foreign_a, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.80),
		"restored extreme foreign research efficiency stays 1.80x")
	_check(_approx(float(facade.explain_stat(1, foreign_b, 0, &"country.research.science_efficiency", 1.0).get("effective_value", 0.0)), 1.45),
		"restored hard foreign research efficiency stays 1.45x")

	print("=== country ai development bonus: %d failures ===" % _failures)
