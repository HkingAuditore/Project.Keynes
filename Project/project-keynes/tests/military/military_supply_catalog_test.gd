extends SceneTree

## 补给候选表的作者期回归测试。
##
## 曾经 `supply.ammunition` 被写成 Dictionary、`supply.upkeep` 被写成
## `"primary_equipment_slot"`，编译器 `_compile_supply` 对这两种类型直接
## `continue`，于是两类候选 goods 为空：采购侧与消费侧都跳过，24 个兵种的
## 维护数值与 16 个兵种的弹药消耗永远不结算，却仍计入 `use.need` 拉低补给率。
## 这里把「候选非空」和「非法值必须报错」钉死，防止再次静默退化。
##
##   godot --headless --path Project/project-keynes \
##       -s res://tests/military/military_supply_catalog_test.gd

const CompilerScript = preload("res://scripts/military/military_catalog_compiler.gd")

const CATALOG_PATH := "res://data/military/military_catalog.json"
const SUPPLY_FODDER := 1
const SUPPLY_AMMUNITION := 2
const SUPPLY_FUEL := 3
const SUPPLY_UPKEEP := 4
const SUPPLY_EQUIPMENT := 5

var _failures := PackedStringArray()


func _init() -> void:
	_check_shipped_supply_rows()
	_check_facilities()
	var raw := _raw_catalog()
	var initial := _compile(raw)
	_check_eras(raw, initial)
	_expect("three mobilization eras", initial.get("mobilization_bp", []).size() == 15)
	var modified := raw.duplicate(true)
	for bad in [[], [1], [[0, 10000, 12000]], [[1, 10000, 12000, 14000, 16000]],
			[[0, 1, 2, 3, 4]], [[0, 10000, 11000, 11000, 16000]], [[0, 10000, true, 14000, 16000]],
			[[0, 10000, 11000.5, 14000, 16000]], [[0, 10000, 11000, 14000, 100001]],
			[raw.mobilization_bp[0], raw.mobilization_bp[0]]]:
		modified.mobilization_bp = bad
		_expect("reject invalid mobilization %s" % str(bad), _compile(modified).get("reason") == "military_bad_mobilization")
	modified = raw.duplicate(true)
	modified.mobilization_bp[2][4] += 100
	var revised := _compile(modified)
	_expect("mobilization affects catalog identity", revised.get("ok") == true and revised.catalog_hash != initial.catalog_hash)
	_expect("eleven front widths", initial.get("frontage", []).size() == 11)
	for bad in [null, [], [10], [0, 20, 40, 80, 150, 300, 600, 900, 1200, 1500, 1800],
			[10, 20, 40, 80, 150, 300, 299, 900, 1200, 1500, 1800], [10, 20, 40, 80, 150, 300, 600, 900, 1200, 1500],
			[10, 20.5, 40, 80, 150, 300, 600, 900, 1200, 1500, 1800], [10, "20", 40, 80, 150, 300, 600, 900, 1200, 1500, 1800],
			[10, 20, 40, 80, 150, 300, 600, 900, 1200, 1500, 1000001], raw.frontage + [1900]]:
		modified = raw.duplicate(true)
		modified.frontage = bad
		_expect("reject invalid front width %s" % str(bad), _compile(modified).get("reason") == "military_bad_frontage")
	modified = raw.duplicate(true)
	modified.erase("frontage")
	_expect("reject missing front width", _compile(modified).get("reason") == "military_bad_frontage")
	modified = raw.duplicate(true)
	modified.frontage[10] += 1
	_expect("front width affects catalog identity", _compile(modified).get("catalog_hash") != initial.catalog_hash)
	_expect("shipped reserve horizons", initial.get("reserve_days") == PackedInt32Array([5, 10, 20, 30]))
	for invalid in [[1, 2, 3], [0, 10, 20, 30], [1, 2, 2, 4], [1, 2, 3.5, 4], [1, "2", 3, 4], [1, 2, 3, 366]]:
		raw.reserve_days = invalid
		_expect("reject invalid reserve horizon %s" % str(invalid), _compile(raw).get("reason") == "military_bad_reserve_days")
	raw.reserve_days = [4, 12, 25, 35]
	var custom := _compile(raw)
	_expect("reserve changes catalog identity", custom.get("ok") == true and custom.catalog_hash != initial.catalog_hash)
	_check_unsupported_marker_is_rejected()
	_check_bad_type_is_rejected()
	_check_empty_demand_row_is_rejected()
	if _failures.is_empty():
		print("=== military supply catalog: ok ===")
		quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("=== military supply catalog: %d failures ===" % _failures.size())
	quit(1)


func _expect(label: String, condition: bool, detail: String = "") -> void:
	if not condition:
		_failures.append("%s%s" % [label, "" if detail.is_empty() else " :: " + detail])


func _raw_catalog() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func _economy_catalog() -> Dictionary:
	return EconomyCatalog.compile_native_catalog()


func _technology_catalog() -> Dictionary:
	return TechnologyCatalog.compile_native_catalog()


func _compile(raw: Dictionary) -> Dictionary:
	return CompilerScript.compile_from_data(raw, _economy_catalog(), _technology_catalog())


func _with_supply(raw: Dictionary, key: String, value: Variant) -> Dictionary:
	var copy := raw.duplicate(true)
	var supply: Dictionary = (copy.get("supply", {}) as Dictionary).duplicate(true)
	supply[key] = value
	copy["supply"] = supply
	return copy


## 正式目录：四类有需求的补给类都要有候选；equipment 类走装备槽路径，
## 允许为空；validate() 也必须放行。
func _check_shipped_supply_rows() -> void:
	var raw := _raw_catalog()
	_expect("shipped catalog is readable", not raw.is_empty())
	if raw.is_empty():
		return
	var compiled := _compile(raw)
	_expect("shipped catalog compiles", bool(compiled.get("ok", false)),
		String(compiled.get("reason", "")))
	if not bool(compiled.get("ok", false)):
		return
	var rows: Array = compiled.get("supply_goods", [])
	_expect("supply_goods has 6 rows", rows.size() == 6, str(rows.size()))
	if rows.size() != 6:
		return
	for supply_class in [SUPPLY_FODDER, SUPPLY_AMMUNITION, SUPPLY_FUEL, SUPPLY_UPKEEP]:
		var row: PackedInt32Array = rows[supply_class]
		_expect("supply class %d has candidate goods" % supply_class,
			not row.is_empty(), str(row))
	var equipment_row: PackedInt32Array = rows[SUPPLY_EQUIPMENT]
	_expect("equipment class intentionally has no candidate row",
		equipment_row.is_empty())
	var validated := CompilerScript.validate(raw, _economy_catalog(), _technology_catalog())
	_expect("validate() accepts the shipped catalog", bool(validated.get("ok", false)),
		String(validated.get("reason", "")) + " " + str(validated.get("problems", [])))


## 未实现的字符串标记不能再被静默跳过。
func _check_unsupported_marker_is_rejected() -> void:
	var raw := _raw_catalog()
	if raw.is_empty():
		return
	var compiled := _compile(_with_supply(raw, "upkeep", "primary_equipment_slot"))
	_expect("unsupported supply marker is rejected", not bool(compiled.get("ok", false)),
		String(compiled.get("reason", "")))
	_expect("rejection names the class",
		String(compiled.get("reason", "")).contains("upkeep"),
		String(compiled.get("reason", "")))


## Dictionary 形式（原本的 ammunition）同样必须报错，而不是产出空候选。
func _check_bad_type_is_rejected() -> void:
	var raw := _raw_catalog()
	if raw.is_empty():
		return
	var compiled := _compile(_with_supply(raw, "ammunition",
		{"category": "ammunition", "min_quality": 1}))
	_expect("Dictionary supply value is rejected", not bool(compiled.get("ok", false)),
		String(compiled.get("reason", "")))
	_expect("rejection names the class",
		String(compiled.get("reason", "")).contains("ammunition"),
		String(compiled.get("reason", "")))


## 即使类型合法（空 Array），「有单位需求却无候选」也必须在 validate 阶段失败。
func _check_empty_demand_row_is_rejected() -> void:
	var raw := _raw_catalog()
	if raw.is_empty():
		return
	var validated := CompilerScript.validate(
		_with_supply(raw, "upkeep", []), _economy_catalog(), _technology_catalog())
	_expect("empty upkeep row with demand is rejected", not bool(validated.get("ok", false)),
		str(validated.get("problems", [])))
	var found := false
	for problem in validated.get("problems", []):
		if String(problem).contains("upkeep has demand but no candidate goods"):
			found = true
	_expect("validation names the empty demanded class", found,
		str(validated.get("problems", [])))


func _check_facilities() -> void:
	var raw := _raw_catalog()
	var economy := _economy_catalog()
	var tech := _technology_catalog()
	var compiled := CompilerScript.compile_from_data(raw, economy, tech)
	var expected := {"army_depot": 0, "supply_warehouse": 3, "transport_hub": 4, "supply_station": 5}
	for row in compiled.get("state_buildings", []):
		if not expected.has(row.id):
			continue
		var index := int(row.economy_building_id)
		_expect("distinct roles for %s" % row.id, row.role == expected[row.id] and
			economy.building_state_roles[index] == row.role + 1)
		var profile = load("res://data/economy/buildings/%s.tres" % row.id)
		_expect("economy bill and technology match for %s" % row.id,
			row.unlock_bit >= 0 and row.unlock_tech_id in profile.technology_tags and
			row.build_days == profile.construction_days and row.material_qty == profile.construction_quantities and
			row.capacity > 0 and not row.repair_goods.is_empty())
		expected.erase(row.id)
	_expect("all supply roles and existing high-tier barracks present", expected.is_empty(), str(expected))
	for row in raw.state_buildings:
		if row.id != "supply_warehouse":
			continue
		row.capacity = 0
		var bad := CompilerScript.compile_from_data(raw, economy, tech)
		_expect("zero capacity warehouse rejected", bad.get("reason") == "military_bad_supply_facility: supply_warehouse")
		row.role = "barracks"
		bad = CompilerScript.compile_from_data(raw, economy, tech)
		_expect("role mismatch rejected", bad.get("reason") == "military_state_building_role_mismatch: supply_warehouse")
		row.role = "unknown_network_role"
		bad = CompilerScript.compile_from_data(raw, economy, tech)
		_expect("unknown role rejected", bad.get("reason") == "military_state_building_role_invalid: supply_warehouse")


func _check_eras(raw: Dictionary, compiled: Dictionary) -> void:
	if not compiled.get("ok", false): return
	var tech := _technology_catalog().duplicate(true)
	var economy := _economy_catalog()
	var ids: PackedInt32Array = tech.technology_era_milestone_indices
	_expect("preserve Country era order", compiled.get("era_milestones") == ids)
	for invalid in [ids.slice(1), [], null]:
		tech.technology_era_milestone_indices = invalid
		_expect("reject malformed era table", CompilerScript.compile_from_data(raw, economy, tech).get("reason") == "military_bad_era_milestones")
	for invalid in [-1, tech.technology_ids.size(), ids[1]]:
		var bad := ids.duplicate()
		bad[0] = invalid
		tech.technology_era_milestone_indices = bad
		_expect("reject invalid era technology %d" % invalid, CompilerScript.compile_from_data(raw, economy, tech).get("reason") == "military_bad_era_milestones")
	var swapped := ids.duplicate()
	swapped[4] = ids[8]
	swapped[8] = ids[4]
	tech.technology_era_milestone_indices = swapped
	var changed := CompilerScript.compile_from_data(raw, economy, tech)
	_expect("era identity affects catalog hash", changed.get("ok", false) and changed.catalog_hash != compiled.catalog_hash)
	var units := {}
	for unit in compiled.units: units[unit.id] = unit
	for sample in [["militia", 0, SUPPLY_FUEL, 0.0, 0.0], ["cavalry", 2, SUPPLY_FODDER, 2.0, 3.0],
			["field_artillery", 4, SUPPLY_AMMUNITION, 0.1, 3.5], ["tank_corps", 8, SUPPLY_FUEL, 1.0, 3.0],
			["drone_swarm", 10, SUPPLY_FUEL, 1.0, 2.5]]:
		var unit: Dictionary = units.get(sample[0], {})
		_expect("%s idle rate and combat increment" % sample[0], unit.get("era") == sample[1]
			and is_equal_approx(unit.supply_idle[sample[2]], sample[3])
			and is_equal_approx(unit.supply_combat[sample[2]], sample[4]))
