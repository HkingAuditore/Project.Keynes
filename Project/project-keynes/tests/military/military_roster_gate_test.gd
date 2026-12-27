extends SceneTree

## 兵种名册的数据管线测试：编译目录带中文名与所需科技 → CountryViewModel 合并 →
## MilitaryViewModel 用「国家已研究科技」过滤。跑的是正式路径（不是截图夹具手搓模型），
## 所以这条链一断，兵力页就会退回英文 id、并把没解锁的兵种塞回配置表。
##
##   godot --path Project/project-keynes -s res://tests/military/military_roster_gate_test.gd

var _country_view_model_script: GDScript
var _military_view_model_script: GDScript
const CompilerScript = preload("res://scripts/military/military_catalog_compiler.gd")

const Q16 := 65536

var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# Load the UI after project startup so the test releases its scene resources at exit.
	_country_view_model_script = load("res://scripts/ui/country_view_model.gd")
	_military_view_model_script = load("res://scripts/ui/military_view_model.gd")
	_check_compiler_carries_authored_copy()
	_check_country_model_wires_names_and_gate()
	_check_gate_filters_roster_and_codex()
	_check_unknown_gate_shows_everything()
	if _failures.is_empty():
		print("=== military roster gate: ok ===")
		quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("=== military roster gate: %d failures ===" % _failures.size())
	quit(1)


func _expect(label: String, condition: bool, detail: String = "") -> void:
	if not condition:
		_failures.append("%s%s" % [label, "" if detail.is_empty() else " :: " + detail])


## 编译目录必须把作者写的中文名、描述与所需科技透传给 UI，否则面板只能显示 id。
func _check_compiler_carries_authored_copy() -> void:
	var compiled := CompilerScript.compile(_economy_catalog(), _technology_catalog())
	_expect("compiler accepts the shipped catalog", bool(compiled.get("ok", false)),
		String(compiled.get("reason", "")))
	if not bool(compiled.get("ok", false)):
		return
	var units: Array = compiled.get("units", [])
	var by_id := {}
	for unit_value in units:
		var unit: Dictionary = unit_value
		by_id[String(unit.get("id", ""))] = unit
	var standing: Dictionary = by_id.get("standing", {})
	_expect("compiled unit carries its authored name", String(standing.get("name", "")) == "常备军",
		String(standing.get("name", "")))
	_expect("compiled unit carries its description",
		not String(standing.get("description", "")).is_empty())
	_expect("compiled unit carries its technology id",
		String(standing.get("tech", "")) == "tech.military.standing_army",
		String(standing.get("tech", "")))
	_expect("militia is gated behind war bands",
		String(by_id.get("militia", {}).get("tech", "")) == "tech.military.war_bands",
		String(by_id.get("militia", {}).get("tech", "")))
	_expect("conscripts are gated behind conscription",
		String(by_id.get("conscript", {}).get("tech", "")) == "tech.military.conscription",
		String(by_id.get("conscript", {}).get("tech", "")))
	_expect("every gear piece is named and gated", (compiled.get("gear", []) as Array).all(
		func(row) -> bool: return not String(row.name).is_empty() and String(row.tech).begins_with("tech.")))
	var categories: Array = compiled.get("categories", [])
	var named := 0
	for category_value in categories:
		var category: Dictionary = category_value
		if not String(category.get("name", "")).is_empty():
			named += 1
	_expect("every equipment category is named", named == categories.size(),
		"%d/%d" % [named, categories.size()])


## CountryViewModel 是唯一把「原生数值 + 作者文案 + 国家科技」装到一起的地方。
func _check_country_model_wires_names_and_gate() -> void:
	var standing_tech := _unit_tech("standing")
	var model := _country_model(_researched([standing_tech]))
	var section: Dictionary = model.get("military", {})
	_expect("military section is available", bool(section.get("available", false)),
		String(section.get("reason", "")))
	_expect("military section reports a known technology gate",
		bool(section.get("tech_gate_known", false)))
	_expect("military section forwards the researched technology ids",
		(section.get("researched_tech_ids", PackedStringArray()) as PackedStringArray).has(
			standing_tech))
	var catalog: Dictionary = section.get("catalog", {})
	var display_names: Dictionary = catalog.get("display_names", {})
	_expect("catalog display names are authored Chinese",
		String(display_names.get("standing", "")) == "常备军",
		String(display_names.get("standing", "")))
	_expect("catalog category names are authored Chinese",
		String((catalog.get("category_names", {}) as Dictionary).get("iron_weapons", "")) == "铁兵器",
		String((catalog.get("category_names", {}) as Dictionary).get("iron_weapons", "")))
	_expect("catalog gear carries authored name and technology",
		(catalog.get("gear", []) as Array).any(func(row) -> bool:
			return row.get("id") == "horses" and row.get("name") == "战马" \
				and row.get("tech") == "tech.horse_domestication" \
				and "tech.horse_domestication" in row.get("good_techs", [])))
	_expect("catalog maps unit id to its required technology",
		String((catalog.get("unit_tech", {}) as Dictionary).get("standing", "")) ==
			standing_tech)
	_expect("catalog maps conscripts to conscription",
		String((catalog.get("unit_tech", {}) as Dictionary).get("conscript", "")) ==
			_unit_tech("conscript"))


## 只研究常备军：常备军可用，征召兵不可用；民兵受战团组织门控。
func _check_gate_filters_roster_and_codex() -> void:
	var standing_tech := _unit_tech("standing")
	var conscript_tech := _unit_tech("conscript")
	var militia_tech := _unit_tech("militia")
	_expect("militia unlock tech is war bands", militia_tech == "tech.military.war_bands", militia_tech)
	var pre_war_vm = _military_view_model_script.new()
	pre_war_vm.configure(_country_model(_researched(["tech.early_knowledge_institution"])))
	var militia_idx: int = pre_war_vm.unit_index("militia")
	_expect("militia stays locked without war bands", not pre_war_vm.unit_unlocked(militia_idx))
	_expect("locked militia names its gate",
		pre_war_vm.technology_name(pre_war_vm.unit_unlock_tech(militia_idx)) == "战团组织",
		pre_war_vm.technology_name(pre_war_vm.unit_unlock_tech(militia_idx)))
	var vm = _military_view_model_script.new()
	vm.configure(_country_model(_researched([standing_tech, militia_tech])))
	var standing: int = vm.unit_index("standing")
	var conscript: int = vm.unit_index("conscript")
	_expect("standing army index resolves", standing >= 0)
	_expect("conscript index resolves", conscript >= 0)
	_expect("researched unit is unlocked", vm.unit_unlocked(standing))
	_expect("unresearched unit is locked", not vm.unit_unlocked(conscript))
	_expect("locked unit names its gate",
		vm.technology_name(vm.unit_unlock_tech(conscript)) == "征发制度",
		vm.technology_name(vm.unit_unlock_tech(conscript)))
	_expect("militia unlocks with war bands", vm.unit_unlocked(vm.unit_index("militia")))
	var levy_vm = _military_view_model_script.new()
	levy_vm.configure(_country_model(_researched([conscript_tech])))
	_expect("conscripts unlock with conscription",
		levy_vm.unit_unlocked(levy_vm.unit_index("conscript")))
	var facts: Dictionary = vm.unit_facts(standing)
	_expect("unit facts show a display name", String(facts.get("name", "")) == "常备军", String(facts.get("name", "")))
	_expect("unit facts report the attack", float(facts.get("attack", 0.0)) > 0.0)
	_expect("gate counts the locked units", vm.locked_unit_count() > 0, str(vm.locked_unit_count()))
	_expect("national shares stay deleted", not vm.build("forces").has("units"))


## 拿不到国家科技快照时（离线/夹具）不能过滤，否则面板会一片空白。
func _check_unknown_gate_shows_everything() -> void:
	var model := _country_model(PackedStringArray())
	model["country_facade"] = null
	var vm = _military_view_model_script.new()
	vm.configure(model)
	_expect("unknown gate is reported", not vm.gate_known())
	_expect("unknown gate unlocks everything",
		vm.unit_unlocked(vm.unit_index("conscript")))
	_expect("unknown gate filters nothing", vm.locked_unit_count() == 0)


# ── fixtures ─────────────────────────────────────────────────────────────

## 只用紧凑目录（原生 catalog_view 的形状）跑合并，避免测试依赖世界生成。
func _country_model(researched: PackedStringArray) -> Dictionary:
	var compiled := CompilerScript.compile(_economy_catalog(), _technology_catalog())
	var view := _catalog_view(compiled)
	var model := {
		"country_handle": 0x100000000,
		"current_day": 40,
		"good_ids": PackedStringArray(),
	}
	var vm = _country_view_model_script.new()
	var section := {
		"available": true,
		"facade": null,
		"country_handle": 0x100000000,
		"snapshot": _country_snapshot(),
		"armies": [],
		"catalog": vm.call("_merge_military_catalog", compiled, view),
		"researched_tech_ids": researched,
		"tech_gate_known": not researched.is_empty(),
	}
	model["military"] = section
	model["country_facade"] = FakeCountryFacade.new(researched) if not researched.is_empty() else null
	return model


func _researched(ids: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for id in ids:
		out.append(String(id))
	return out


func _unit_tech(unit_id: String) -> String:
	var compiled := CompilerScript.compile(_economy_catalog(), _technology_catalog())
	for unit_value in compiled.get("units", []):
		var unit: Dictionary = unit_value
		if String(unit.get("id", "")) == unit_id:
			return String(unit.get("tech", ""))
	return ""


## 国家槽快照：名册只用到 daily_wage 与科技无关的计数，这里给最小可用集合。
func _country_snapshot() -> Dictionary:
	return {
		"ok": true, "country_slot": 0, "has_policy": true,
		"daily_wage": int(0.42 * 10000), "per_soldier_cost": int(0.42 * 10000),
		"target_mode": 0, "target_value": 0, "effective_target": 0,
		"barracks": [], "training": [], "wars": [],
	}


## 原生 catalog_view() 的形状：数值与 unlock_bit，没有名字。
func _catalog_view(compiled: Dictionary) -> Dictionary:
	var units: Array = []
	var source: Array = compiled.get("units", [])
	for index in range(source.size()):
		var unit: Dictionary = source[index]
		var equipment: Array = []
		for slot_value in unit.get("equipment", []):
			var slot: Dictionary = slot_value
			equipment.append({
				"category": int(slot.get("category", -1)),
				"min_quality": int(slot.get("min_quality", 1)),
				"qty_per_100": int(round(float(slot.get("per_100", 0.0)) * 1000.0)),
				"weight_q16": int(round(float(slot.get("weight", 1.0)) * Q16)),
			})
		var idle := PackedInt64Array()
		var combat := PackedInt64Array()
		for cls in range(6):
			idle.append(int(round(float((unit.get("supply_idle", PackedFloat32Array())
				as PackedFloat32Array)[cls]) * 1000.0)))
			combat.append(int(round(float((unit.get("supply_combat", PackedFloat32Array())
				as PackedFloat32Array)[cls]) * 1000.0)))
		units.append({
			"index": index,
			"id": String(unit.get("id", "")),
			"class": int(unit.get("class", 0)),
			"militia": bool(unit.get("militia", false)),
			"era": int(unit.get("era", 0)),
			"unlock_bit": int(unit.get("unlock_bit", -1)),
			"attack_q16": int(round(float(unit.get("attack", 1.0)) * Q16)),
			"defense_q16": int(round(float(unit.get("defense", 1.0)) * Q16)),
			"speed_q16": int(round(float(unit.get("speed", 1.0)) * Q16)),
			"fortification_ignore_q16": int(round(
				float(unit.get("fortification_ignore", 0.0)) * Q16)),
			"training_days": int(unit.get("training_days", 0)),
			"equipment": equipment,
			"supply_idle_per_100": idle,
			"supply_combat_per_100": combat,
		})
	var categories: Array = []
	var source_categories: Array = compiled.get("categories", [])
	for index in range(source_categories.size()):
		var category: Dictionary = source_categories[index]
		categories.append({
			"index": index,
			"id": String(category.get("id", "")),
			"goods": category.get("goods", PackedInt32Array()),
			"qualities": category.get("qualities", PackedInt32Array()),
		})
	var gear: Array = []
	var source_gear: Array = compiled.get("gear", [])
	for index in range(source_gear.size()):
		var row: Dictionary = source_gear[index]
		gear.append({"index": source.size() + index, "id": String(row.id), "slot": int(row.slot),
			"unlock_bit": int(row.unlock_bit)})
	return {
		"ok": true,
		"gear": gear,
		"militia_unit": 0,
		"units": units,
		"categories": categories,
		"state_buildings": compiled.get("state_buildings", []),
		"unlock_tech_ids": compiled.get("unlock_tech_ids", PackedInt32Array()),
	}


## 经济/科技目录用真实工程数据：军事目录的 id 必须在这两份目录里解析成功。
func _economy_catalog() -> Dictionary:
	return EconomyCatalog.compile_native_catalog()


func _technology_catalog() -> Dictionary:
	return TechnologyCatalog.compile_native_catalog()


class FakeCountryFacade:
	var _researched: PackedStringArray

	func _init(researched: PackedStringArray) -> void:
		_researched = researched

	func snapshot(_handle: int) -> Dictionary:
		return {"ok": true, "technology_ids": _researched}
