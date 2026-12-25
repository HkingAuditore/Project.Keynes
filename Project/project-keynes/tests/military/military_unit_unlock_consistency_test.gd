extends SceneTree

## 兵种 / 装备解锁链的跨目录回归测试。
##
## 两套解锁语义从未绑定：军事目录的 `units[].tech`、`gear[].tech` 决定能否编入
## （空串 = 恒解锁），`GoodProfile.technology_tags` 决定物资解锁（运行时 ANY）。
## 兵种只决定组织方式，不带装备；战力来自军团的装备配比。因此这里钉住：
## 每个兵种和装备都有科技门；每件装备的物资在科技齐备后可生产；装备解锁时
## 暂时无法生产的只报告，不当作失败（编制可以先留空）。
##
##   godot --headless --path Project/project-keynes \
##       -s res://tests/military/military_unit_unlock_consistency_test.gd

const CompilerScript = preload("res://scripts/military/military_catalog_compiler.gd")

const MILITARY_PATH := "res://data/military/military_catalog.json"
const NETWORK_PATH := "res://data/technology/technology_network.json"
const BUILDING_DIR := "res://data/economy/buildings"
const MILITIA_TECH := "tech.military.war_bands"
const CONSCRIPT_TECH := "tech.military.conscription"
const MUSKETEER_TECH := "tech.gunpowder_weapons"
const SUPPLY_CLASS_COUNT := 6
const SUPPLY_CLASS_IDS := ["ration", "fodder", "ammunition", "fuel", "upkeep", "equipment"]

var _failures := PackedStringArray()
var _economy: Dictionary = {}
var _nodes: Dictionary = {}
var _producers: Dictionary = {}


func _init() -> void:
	_economy = EconomyCatalog.compile_native_catalog()
	_nodes = _technology_nodes()
	_producers = _load_producers()
	_check_day_zero_unlock_contract()
	_check_militia_gate()
	_check_gear_supply_chain()
	_check_conscript_gate()
	_check_matchlock_example()
	_check_guard_detects_regression()
	_check_native_training()
	if _failures.is_empty():
		print("=== military unit unlock consistency: ok ===")
		quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("=== military unit unlock consistency: %d failures ===" % _failures.size())
	quit(1)


func _expect(label: String, condition: bool, detail: String = "") -> void:
	if not condition:
		_failures.append("%s%s" % [label, "" if detail.is_empty() else " :: " + detail])


func _read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func _technology_nodes() -> Dictionary:
	var by_id := {}
	for node_value in _read_json(NETWORK_PATH).get("nodes", []):
		if node_value is Dictionary:
			var node: Dictionary = node_value
			by_id[String(node.get("id", ""))] = node
	return by_id


func _closure_of(tech_id: String, graph: Dictionary) -> Dictionary:
	var out := {}
	_collect_prerequisites(tech_id, out, graph)
	return out


func _collect_prerequisites(tech_id: String, out: Dictionary, graph: Dictionary) -> void:
	if tech_id.is_empty() or out.has(tech_id):
		return
	out[tech_id] = true
	if not graph.has(tech_id):
		return
	var node: Dictionary = graph[tech_id]
	for parent in node.get("hard_prerequisite_ids", []):
		_collect_prerequisites(String(parent), out, graph)


## 与原生 cell_has_requirements 的 ANY 语义同源：只看 `tech.` 前缀的标签，
## 数据取自正式经济目录（而不是重读 .tres，避免与编译口径漂移）。
func _good_technology_tags() -> Dictionary:
	var ids: Array = []
	for good_id in _economy.get("good_ids", []):
		ids.append(String(good_id))
	var tags: Array = []
	for tag in _economy.get("good_technology_tags", []):
		tags.append(String(tag))
	var offsets: Array = []
	for offset in _economy.get("good_technology_tag_offsets", []):
		offsets.append(int(offset))
	_expect("economy catalog exposes good technology tags",
		not ids.is_empty() and offsets.size() >= ids.size() + 1,
		"goods=%d tags=%d offsets=%d" % [ids.size(), tags.size(), offsets.size()])
	var out := {}
	for i in range(ids.size()):
		var list := PackedStringArray()
		if i + 1 < offsets.size():
			for t in range(offsets[i], mini(offsets[i + 1], tags.size())):
				var tag := String(tags[t]).strip_edges()
				if tag.begins_with("tech."):
					list.append(tag)
		out[ids[i]] = list
	return out


func _economy_good_ids() -> Array:
	var ids: Array = []
	for good_id in _economy.get("good_ids", []):
		ids.append(String(good_id))
	return ids


## 从建筑 .tres 读产出关系：good_id -> [{building, tags, required}]。
## 运行时 building_available 用 technology_tags(ANY) + required_technology_tags(ALL)，
## 这里用同一口径；数据文件必须是能读到的，否则计数断言会拦下假 PASS。
func _packed_strings(text: String, key: String) -> PackedStringArray:
	var out := PackedStringArray()
	var regex := RegEx.new()
	if regex.compile("(?m)^\\s*" + key + "\\s*=\\s*PackedStringArray\\(([^)]*)\\)") != OK:
		return out
	var found := regex.search(text)
	if found == null:
		return out
	for part in String(found.get_string(1)).split(","):
		var value := String(part).strip_edges().replace("\"", "")
		if not value.is_empty():
			out.append(value)
	return out


func _tech_only(values: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for value in values:
		if String(value).begins_with("tech."):
			out.append(String(value))
	return out


func _load_producers() -> Dictionary:
	var out := {}
	var dir := DirAccess.open(BUILDING_DIR)
	_expect("building source directory is readable", dir != null)
	if dir == null:
		return out
	var count := 0
	for file_name in dir.get_files():
		if not String(file_name).ends_with(".tres"):
			continue
		var text := FileAccess.get_file_as_string(BUILDING_DIR + "/" + String(file_name))
		if text.is_empty():
			continue
		count += 1
		var outputs := _packed_strings(text, "output_good_ids")
		if outputs.is_empty():
			continue
		var tags := _tech_only(_packed_strings(text, "technology_tags"))
		var required := _tech_only(_packed_strings(text, "required_technology_tags"))
		for good_id in outputs:
			var key := String(good_id)
			if not out.has(key):
				out[key] = []
			(out[key] as Array).append({
				"building": String(file_name), "tags": tags, "required": required})
	_expect("building sources are loaded", count > 100, str(count))
	return out


func _producer_ready(good_id: String, closure: Dictionary) -> bool:
	for row_value in _producers.get(good_id, []):
		if not row_value is Dictionary:
			continue
		var row: Dictionary = row_value
		var direct: PackedStringArray = row.get("tags", PackedStringArray())
		var hit := direct.is_empty()
		for tag in direct:
			if closure.has(String(tag)):
				hit = true
		if not hit:
			continue
		var all_required := true
		var required: PackedStringArray = row.get("required", PackedStringArray())
		for tag in required:
			if not closure.has(String(tag)):
				all_required = false
		if all_required:
			return true
	return false


## 没有科技门的兵种或装备会让开局直接拿到它。
func _ungated_entries(raw: Dictionary) -> Array:
	var out: Array = []
	for key in ["units", "gear"]:
		for row_value in raw.get(key, []):
			if str((row_value as Dictionary).get("tech", "")).strip_edges().is_empty():
				out.append("%s/%s" % [key, str((row_value as Dictionary).get("id", ""))])
	return out


## 装备类别里唯一的那件物资。
func _gear_good(compiled: Dictionary, gear: Dictionary) -> String:
	var category: Dictionary = _categories_by_id(compiled).get(String(gear.get("category", "")), {})
	var goods: PackedInt32Array = category.get("goods", PackedInt32Array())
	var good_ids := _economy_good_ids()
	if goods.size() != 1 or goods[0] < 0 or goods[0] >= good_ids.size():
		return ""
	return String(good_ids[goods[0]])


func _categories_by_id(compiled: Dictionary) -> Dictionary:
	var out := {}
	for category_value in compiled.get("categories", []):
		if category_value is Dictionary:
			out[String((category_value as Dictionary).get("id", ""))] = category_value
	return out


func _compile(raw: Dictionary) -> Dictionary:
	return CompilerScript.compile_from_data(raw, _economy,
		TechnologyCatalog.compile_native_catalog())


func _unit_by_id(raw: Dictionary, unit_id: String) -> Dictionary:
	for unit_value in raw.get("units", []):
		if unit_value is Dictionary and str((unit_value as Dictionary).get("id", "")) == unit_id:
			return unit_value
	return {}


func _check_day_zero_unlock_contract() -> void:
	var raw := _read_json(MILITARY_PATH)
	_expect("shipped military catalog is readable", not raw.is_empty())
	_expect("technology network is readable", not _nodes.is_empty(), str(_nodes.size()))
	if raw.is_empty() or _nodes.is_empty():
		return
	var compiled := _compile(raw)
	_expect("shipped catalog compiles", bool(compiled.get("ok", false)),
		String(compiled.get("reason", "")))
	_expect("every unit and gear piece is gated", _ungated_entries(raw).is_empty(),
		str(_ungated_entries(raw)))
	for key in ["units", "gear"]:
		for row_value in raw.get(key, []):
			var tech_id := str((row_value as Dictionary).get("tech", ""))
			_expect("known unlock technology", _nodes.has(tech_id), tech_id)
	var militia := _unit_by_id(raw, "militia")
	_expect("militia is declared", not militia.is_empty())
	if not militia.is_empty():
		var has_demand := false
		for supply_key in ["supply_idle", "supply_combat"]:
			var row: Dictionary = militia.get(supply_key, {})
			for value in row.values():
				if float(value) > 0.0:
					has_demand = true
		_expect("militia has no unit-specific good demand",
			(militia.get("equipment", []) as Array).is_empty() and not has_demand)


func _check_gear_supply_chain() -> void:
	var raw := _read_json(MILITARY_PATH)
	if raw.is_empty():
		return
	var compiled := _compile(raw)
	if not bool(compiled.get("ok", false)):
		return
	var good_tags := _good_technology_tags()
	var checked := 0
	for gear_value in raw.get("gear", []):
		var gear: Dictionary = gear_value
		var id := String(gear.get("id", ""))
		var good_id := _gear_good(compiled, gear)
		checked += 1
		_expect("gear names one good", not good_id.is_empty(), id)
		_expect("gear good can be produced once technologies allow",
			_producer_ready(good_id, _nodes), "%s/%s" % [id, good_id])
		var closure := _closure_of(String(gear.get("tech", "")), _nodes)
		var tags: PackedStringArray = good_tags.get(good_id, PackedStringArray())
		var ready := (tags.is_empty() or Array(tags).any(func(tag) -> bool: return closure.has(String(tag)))) \
			and _producer_ready(good_id, closure)
		print("  [gear] %s %s" % [id, "can equip at unlock" if ready else "waits for later technology"])
	_expect("checked every gear piece", checked >= 15, str(checked))


func _check_militia_gate() -> void:
	var raw := _read_json(MILITARY_PATH)
	if raw.is_empty() or _nodes.is_empty():
		return
	var militia := _unit_by_id(raw, "militia")
	_expect("militia is declared for gate check", not militia.is_empty())
	if militia.is_empty():
		return
	_expect("militia is gated behind war bands",
		String(militia.get("tech", "")) == MILITIA_TECH, String(militia.get("tech", "")))
	_expect("war bands exists in technology network", _nodes.has(MILITIA_TECH))
	if not _nodes.has(MILITIA_TECH):
		return
	var war_bands: Dictionary = _nodes[MILITIA_TECH]
	_expect("war bands hard prerequisite is early knowledge institution",
		war_bands.get("hard_prerequisite_ids", []) == ["tech.early_knowledge_institution"],
		str(war_bands.get("hard_prerequisite_ids", [])))
	_expect("war bands has no terrain or resource reveal lock",
		(war_bands.get("reveal_condition", {}) as Dictionary).is_empty(),
		str(war_bands.get("reveal_condition", {})))


func _check_conscript_gate() -> void:
	var raw := _read_json(MILITARY_PATH)
	if raw.is_empty() or _nodes.is_empty():
		return
	var conscript := _unit_by_id(raw, "conscript")
	_expect("conscripts are declared", not conscript.is_empty())
	_expect("conscripts are gated behind conscription",
		String(conscript.get("tech", "")) == CONSCRIPT_TECH, String(conscript.get("tech", "")))
	_expect("conscription needs war bands",
		_closure_of(CONSCRIPT_TECH, _nodes).has(MILITIA_TECH))


## 火绳枪：军事科技解锁的同时，物资与生产建筑也要到位。
func _check_matchlock_example() -> void:
	var closure := _closure_of(MUSKETEER_TECH, _nodes)
	var tags: PackedStringArray = _good_technology_tags().get("matchlocks", PackedStringArray())
	_expect("gunpowder weapons unlocks matchlocks",
		Array(tags).any(func(tag) -> bool: return closure.has(String(tag))), str(tags))
	_expect("matchlocks have an unlocked producer", _producer_ready("matchlocks", closure))


func _check_native_training() -> void:
	var ext = ClassDB.instantiate("DCWorldExt")
	_expect("native training checks are available", ext != null and ext.has_method("runtime_military_self_test"))
	if ext == null or not ext.has_method("runtime_military_self_test"):
		return
	var result: Dictionary = ext.runtime_military_self_test()
	var report := String(result.get("reason", ""))
	for line in report.split("\n"):
		if line.contains("empty slot:"):
			print(line)
	_expect("native recruitment, training, battle strength and re-equipment", bool(result.get("ok", false)), report)


## 把任一门槛改回空串，防线必须报出来。
func _check_guard_detects_regression() -> void:
	var raw := _read_json(MILITARY_PATH)
	if raw.is_empty():
		return
	for sample in [["units", "militia"], ["units", "conscript"], ["gear", "rifles"]]:
		var regressed := raw.duplicate(true)
		for row_value in regressed.get(sample[0], []):
			if String((row_value as Dictionary).get("id", "")) == sample[1]:
				(row_value as Dictionary)["tech"] = ""
		_expect("guard rejects an ungated %s" % sample[1],
			_ungated_entries(regressed).has("%s/%s" % sample), str(_ungated_entries(regressed)))
