extends SceneTree

## 政务紧凑快照不含税务段时，区划税制必须回退到全国基准，不能显示成 0%。
##   godot --headless --path Project/project-keynes \
##     --script res://tests/ui/politics_district_tax_snapshot_test.gd

const ViewModelScript := preload("res://scripts/ui/country_view_model.gd")
const Snapshots := preload("res://scripts/ui/country_section_snapshots.gd")
const TAX_INHERIT := -2147483648
const TAX_MODE_INHERIT := -1

var _failures := PackedStringArray()


class CountingFacade:
	var tax_calls := 0
	var fiscal_calls := 0
	var snapshot_calls := 0
	var tax_policy := {}
	var fiscal := {}
	var country_snapshot := {}

	func tax_policy_snapshot(_handle: int) -> Dictionary:
		tax_calls += 1
		return tax_policy

	func fiscal_snapshot(_handle: int) -> Dictionary:
		fiscal_calls += 1
		return fiscal

	func snapshot(_handle: int) -> Dictionary:
		snapshot_calls += 1
		return country_snapshot

	func political_regime_catalog_view() -> Dictionary:
		return {"ok": true, "definitions": []}


class GeneratorStub:
	var facade: CountingFacade

	func get_country_facade():
		return facade


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [PASS] %s" % msg)
	else:
		push_error("  [FAIL] %s" % msg)
		_failures.append(msg)


func _inherit_policy() -> Dictionary:
	return {
		"defaults": PackedInt32Array([
			TAX_INHERIT, TAX_INHERIT, TAX_INHERIT, TAX_INHERIT, TAX_INHERIT]),
		"default_modes": PackedInt32Array([
			TAX_MODE_INHERIT, TAX_MODE_INHERIT, TAX_MODE_INHERIT,
			TAX_MODE_INHERIT, TAX_MODE_INHERIT]),
		"overrides": [],
		"empty": true,
	}


func _districts() -> Dictionary:
	return {
		"ok": true,
		"country_slot": 0,
		"district_limit": 1,
		"district_radius_cost": 45,
		"water_capability": 0,
		"total_owned_land_cells": 1,
		"uncovered_cells": PackedInt32Array(),
		"districts": [{
			"district_id": 1,
			"center_cell": 3,
			"is_capital": true,
			"name_override": "咸阳直辖区",
			"cells": PackedInt32Array([3]),
			"cell_count": 1,
			"has_custom_tax": false,
			"tax_policy": _inherit_policy(),
		}],
	}


func _national_tax(income_bp: int) -> Dictionary:
	return {
		"ok": true,
		"default_rates_basis_points": PackedInt32Array([
			income_bp, income_bp, income_bp, 0, 0]),
		"default_assessment_modes": PackedInt32Array([0, 0, 0, 0, 0]),
	}


func _owner(facade: CountingFacade) -> CountryViewModel:
	var owner := ViewModelScript.new() as CountryViewModel
	var generator := GeneratorStub.new()
	generator.facade = facade
	owner._generator = generator
	return owner


func _kind_texts(dossier: Dictionary) -> PackedStringArray:
	var districts: Array = dossier.get("districts", [])
	if districts.is_empty():
		return PackedStringArray()
	var summary: Dictionary = (districts[0] as Dictionary).get("tax_summary", {})
	var kinds: Array = summary.get("kinds", [])
	var texts := PackedStringArray()
	for raw in kinds:
		texts.append(String((raw as Dictionary).get("rate_text", "")))
	return texts


func _run() -> void:
	var facade := CountingFacade.new()
	facade.tax_policy = _national_tax(500)
	facade.fiscal = {
		"ok": true,
		"collected": PackedInt64Array([67000, 0, 0, 0, 0]),
		"subsidy_paid": PackedInt64Array([0, 0, 0, 0, 0]),
	}
	facade.country_snapshot = {"ok": true, "technology_ids": PackedStringArray(["tech.fire"])}
	var politics_only := {
		"ok": true,
		"politics": {"regime_key": "subsidized_construction"},
		"districts": _districts(),
	}
	var missing: Dictionary = Snapshots.build_politics_snapshot(_owner(facade), 7, politics_only)
	var dossier: Dictionary = missing.get("districts_dossier", {})
	var texts := _kind_texts(dossier)
	_check(bool(dossier.get("ok", false)), "politics dossier builds without the economy section")
	_check(facade.tax_calls == 1 and facade.fiscal_calls == 1 and facade.snapshot_calls == 1,
		"missing tax, fiscal, and technology fields fall back to the country facade")
	_check(texts == PackedStringArray(["5%", "5%", "5%", "0%", "0%"]),
		"inherited district lanes show the national baseline (got %s)" % ", ".join(texts))
	_check(is_equal_approx(float(dossier.get("total_collected_daily", -1.0)), 6.7),
		"national daily tax uses the fiscal snapshot, not an empty sum")
	var summary: Dictionary = ((dossier.get("districts", []) as Array)[0] as Dictionary).get("tax_summary", {})
	var kinds: Array = summary.get("kinds", [])
	var all_inherited := true
	for raw in kinds:
		if bool((raw as Dictionary).get("is_custom_default", true)):
			all_inherited = false
	_check(all_inherited, "unchanged district lanes stay marked as inheriting the national rate")

	var embedded_facade := CountingFacade.new()
	embedded_facade.tax_policy = _national_tax(500)
	var embedded := politics_only.duplicate(true)
	embedded["tax_policy"] = _national_tax(1000)
	embedded["fiscal"] = {
		"ok": true,
		"collected": PackedInt64Array([10000, 0, 0, 0, 0]),
	}
	embedded["country_snapshot"] = {"technology_ids": PackedStringArray()}
	var kept: Dictionary = Snapshots.build_politics_snapshot(_owner(embedded_facade), 7, embedded)
	var kept_texts := _kind_texts(kept.get("districts_dossier", {}))
	_check(embedded_facade.tax_calls == 0 and embedded_facade.fiscal_calls == 0
		and embedded_facade.snapshot_calls == 0,
		"a compact snapshot that already carries tax data is not queried again")
	_check(kept_texts == PackedStringArray(["10%", "10%", "10%", "0%", "0%"]),
		"embedded national rates stay on the dossier (got %s)" % ", ".join(kept_texts))
	_check(is_equal_approx(float(kept.get("districts_dossier", {}).get("total_collected_daily", -1.0)), 1.0),
		"embedded fiscal collected amount is summed as national daily tax")

	if _failures.is_empty():
		print("PASS politics_district_tax_snapshot_test")
		quit(0)
	else:
		print("FAIL politics_district_tax_snapshot_test (%d)" % _failures.size())
		quit(1)
