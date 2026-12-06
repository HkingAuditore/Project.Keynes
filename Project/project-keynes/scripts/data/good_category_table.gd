@tool
extends Resource
class_name GoodCategoryTable

## 仅供 UI 展示的物资大类分组：把具体物资归入少量玩家可读的经济大类。
## 不进入 catalog hash，不影响配方替换、税制或任何模拟规则。

const DEFAULT_PATH := "res://data/ui/good_categories.tres"

## 每项：{id, name, icon, color, show_in_board: bool, goods: PackedStringArray}
@export var categories: Array[Dictionary] = []
@export var fallback_category: StringName = &"consumer"

static var _default: GoodCategoryTable = null

var _index_by_good: Dictionary = {}
var _fallback_index := -1


static func load_default() -> GoodCategoryTable:
	if _default == null:
		_default = load(DEFAULT_PATH) as GoodCategoryTable
	return _default


func category_count() -> int:
	return categories.size()


func category(index: int) -> Dictionary:
	return categories[index] if index >= 0 and index < categories.size() else {}


func category_id(index: int) -> String:
	return String(category(index).get("id", ""))


func category_name(index: int) -> String:
	return String(category(index).get("name", ""))


func index_of(category_id_value: String) -> int:
	for index in range(categories.size()):
		if String(categories[index].get("id", "")) == category_id_value:
			return index
	return -1


func is_shown_in_board(index: int) -> bool:
	return bool(category(index).get("show_in_board", true))


func category_index_for(good_id: String) -> int:
	if _index_by_good.is_empty():
		_rebuild_index()
	return int(_index_by_good.get(good_id, _fallback_index))


func category_id_for(good_id: String) -> String:
	return category_id(category_index_for(good_id))


## 未归类的物资落到 fallback；返回缺失归类的物资，供测试守住映射完整性。
func unmapped(good_ids: PackedStringArray) -> PackedStringArray:
	if _index_by_good.is_empty():
		_rebuild_index()
	var missing := PackedStringArray()
	for good_id in good_ids:
		if not _index_by_good.has(String(good_id)):
			missing.append(String(good_id))
	return missing


func duplicate_goods() -> PackedStringArray:
	var seen := {}
	var dupes := PackedStringArray()
	for index in range(categories.size()):
		for good_id in categories[index].get("goods", PackedStringArray()):
			var key := String(good_id)
			if seen.has(key):
				dupes.append(key)
			seen[key] = true
	return dupes


func _rebuild_index() -> void:
	_index_by_good.clear()
	_fallback_index = 0
	for index in range(categories.size()):
		var entry: Dictionary = categories[index]
		if StringName(entry.get("id", "")) == fallback_category:
			_fallback_index = index
		for good_id in entry.get("goods", PackedStringArray()):
			_index_by_good[String(good_id)] = index
