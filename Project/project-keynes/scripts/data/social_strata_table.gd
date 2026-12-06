@tool
extends Resource
class_name SocialStrataTable

## 仅供 UI 展示的社会阶层分组：
## - groups：宏观大类（生产关系维度，供悬停展板与卷宗总览共用）
## - strata：九个细阶层，每个细阶层严格归属于唯一一个父级大类（group）
## 不进入 catalog hash，不影响意识形态、税制或任何模拟规则。

const DEFAULT_PATH := "res://data/ui/social_strata.tres"

## 每项：{id, name, icon, color}
@export var groups: Array[Dictionary] = []
## 每项：{id, name, icon, color, group, professions: PackedStringArray}
@export var strata: Array[Dictionary] = []
@export var fallback_stratum: StringName = &"workers"
@export var fallback_group: StringName = &"employees"

static var _default: SocialStrataTable = null

var _index_by_profession: Dictionary = {}
var _fallback_index := -1
var _group_index_by_stratum: PackedInt32Array = PackedInt32Array()
var _fallback_group_index := -1


static func load_default() -> SocialStrataTable:
	if _default == null:
		_default = load(DEFAULT_PATH) as SocialStrataTable
	return _default


func group_count() -> int:
	return groups.size()


func group(index: int) -> Dictionary:
	return groups[index] if index >= 0 and index < groups.size() else {}


func group_id(index: int) -> String:
	return String(group(index).get("id", ""))


func group_index_of(group_id_value: String) -> int:
	for index in range(groups.size()):
		if String(groups[index].get("id", "")) == group_id_value:
			return index
	return -1


func stratum_count() -> int:
	return strata.size()


func stratum(index: int) -> Dictionary:
	return strata[index] if index >= 0 and index < strata.size() else {}


func stratum_id(index: int) -> String:
	return String(stratum(index).get("id", ""))


func index_of(stratum_id_value: String) -> int:
	for index in range(strata.size()):
		if String(strata[index].get("id", "")) == stratum_id_value:
			return index
	return -1


func stratum_index_for(profession_id: String) -> int:
	if _index_by_profession.is_empty():
		_rebuild_index()
	return int(_index_by_profession.get(profession_id, _fallback_index))


func group_index_for_stratum(stratum_index: int) -> int:
	if _group_index_by_stratum.size() != strata.size():
		_rebuild_index()
	if stratum_index < 0 or stratum_index >= _group_index_by_stratum.size():
		return _fallback_group_index
	return int(_group_index_by_stratum[stratum_index])


func group_index_for_profession(profession_id: String) -> int:
	return group_index_for_stratum(stratum_index_for(profession_id))


func group_for_stratum(stratum_index: int) -> Dictionary:
	return group(group_index_for_stratum(stratum_index))


func strata_indices_in_group(group_index: int) -> PackedInt32Array:
	if _group_index_by_stratum.size() != strata.size():
		_rebuild_index()
	var out := PackedInt32Array()
	for index in range(_group_index_by_stratum.size()):
		if int(_group_index_by_stratum[index]) == group_index:
			out.append(index)
	return out


## 未归类的职业落到 fallback；返回缺失归类的职业，供测试守住映射完整性。
func unmapped(profession_ids: PackedStringArray) -> PackedStringArray:
	if _index_by_profession.is_empty():
		_rebuild_index()
	var missing := PackedStringArray()
	for profession_id in profession_ids:
		if not _index_by_profession.has(String(profession_id)):
			missing.append(String(profession_id))
	return missing


## 严守每个细阶层必须唯一归属于一个已声明的父级大类。
func unmapped_strata() -> PackedStringArray:
	var missing := PackedStringArray()
	for index in range(strata.size()):
		var parent_id := String(strata[index].get("group", ""))
		if parent_id.is_empty() or group_index_of(parent_id) < 0:
			missing.append(stratum_id(index))
	return missing


func _rebuild_index() -> void:
	_index_by_profession.clear()
	_fallback_index = 0
	for index in range(strata.size()):
		var entry: Dictionary = strata[index]
		if StringName(entry.get("id", "")) == fallback_stratum:
			_fallback_index = index
		for profession_id in entry.get("professions", PackedStringArray()):
			_index_by_profession[String(profession_id)] = index

	_fallback_group_index = 0 if not groups.is_empty() else -1
	for g in range(groups.size()):
		if StringName(groups[g].get("id", "")) == fallback_group:
			_fallback_group_index = g
			break
	_group_index_by_stratum.resize(strata.size())
	for index in range(strata.size()):
		var parent_id := String(strata[index].get("group", ""))
		var g_idx := group_index_of(parent_id)
		_group_index_by_stratum[index] = g_idx if g_idx >= 0 else _fallback_group_index
