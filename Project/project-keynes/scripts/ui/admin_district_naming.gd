extends RefCounted
## 行政区划统一显示名称解析器（纯展示层工具，不读模拟内部状态、不写存档）。
##
## 命名优先级（全仓 UI 与地图纸签共用同一口径）：
##   1. 玩家自定义名称（name_override，兼容测试 mock 中的 name 字段）
##   2. 首都区：有治所正式城名 → "{城名}直辖区"，否则 → "首都直辖区"
##   3. 非首都区：有治所正式城名 → "{城名}行政区"，否则 → 按本国内部非首都区
##      创建顺序（按 district_id 升序）给出中文序数 "第一辖区 / 第二辖区 / ..."，
##      绝不直接暴露跨国全局 district_id。

const _ZH_DIGITS: PackedStringArray = [
	"", "一", "二", "三", "四", "五", "六", "七", "八", "九",
]
const _SETTLEMENT_PAGE_LIMIT := 256
const _SETTLEMENT_MAX_PAGES := 16


static func ordinal_zh(n: int) -> String:
	if n <= 0:
		return ""
	if n < 10:
		return _ZH_DIGITS[n]
	if n < 20:
		return "十" + _ZH_DIGITS[n - 10]
	if n < 100:
		var tens := int(n / 10)
		var ones := n % 10
		return _ZH_DIGITS[tens] + "十" + _ZH_DIGITS[ones]
	return str(n)


static func custom_name_from_record(record: Dictionary) -> String:
	var override_name := String(record.get("name_override", "")).strip_edges()
	if not override_name.is_empty():
		return override_name
	return String(record.get("name", "")).strip_edges()


static func resolve_name(is_capital: bool, name_override: String = "",
		center_name: String = "", country_ordinal: int = 0) -> String:
	var custom := name_override.strip_edges()
	if not custom.is_empty():
		return custom
	var seat := center_name.strip_edges()
	if is_capital:
		return "首都直辖区" if seat.is_empty() else ("%s直辖区" % seat)
	if not seat.is_empty():
		return "%s行政区" % seat
	if country_ordinal > 0:
		return "第%s辖区" % ordinal_zh(country_ordinal)
	return "地方辖区"


static func country_ordinals(districts: Array) -> Dictionary:
	var non_cap_ids: Array[int] = []
	for raw in districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0 or bool(d.get("is_capital", false)):
			continue
		if not non_cap_ids.has(did):
			non_cap_ids.append(did)
	non_cap_ids.sort()
	var out: Dictionary = {}
	for i in range(non_cap_ids.size()):
		out[non_cap_ids[i]] = i + 1
	return out


static func resolve_country_map(districts: Array, settlement_names: Dictionary = {}) -> Dictionary:
	var ordinals := country_ordinals(districts)
	var out: Dictionary = {}
	for raw in districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var center := int(d.get("center_cell", -1))
		var custom := custom_name_from_record(d)
		var seat := String(settlement_names.get(center, "")).strip_edges()
		var ord_idx := int(ordinals.get(did, 0))
		out[did] = resolve_name(is_cap, custom, seat, ord_idx)
	return out


static func resolve_world_map(world_snap: Dictionary, settlement_names: Dictionary = {}) -> Dictionary:
	var dids: PackedInt32Array = world_snap.get("district_ids", PackedInt32Array())
	var slots: PackedInt32Array = world_snap.get("district_country_slots", PackedInt32Array())
	var centers: PackedInt32Array = world_snap.get("district_center_cells", PackedInt32Array())
	var overrides: PackedStringArray = world_snap.get("district_name_overrides", PackedStringArray())
	var capitals: PackedInt32Array = world_snap.get("country_capital_cells", PackedInt32Array())

	var capital_set: Dictionary = {}
	for cap_c in capitals:
		if int(cap_c) >= 0:
			capital_set[int(cap_c)] = true

	var non_cap_by_slot: Dictionary = {}
	for i in range(dids.size()):
		var did := int(dids[i])
		if did <= 0:
			continue
		var slot := int(slots[i]) if i < slots.size() else -1
		var center := int(centers[i]) if i < centers.size() else -1
		if capital_set.has(center):
			continue
		if not non_cap_by_slot.has(slot):
			non_cap_by_slot[slot] = []
		var arr: Array = non_cap_by_slot[slot]
		if not arr.has(did):
			arr.append(did)

	var ordinals: Dictionary = {}
	for slot_key in non_cap_by_slot.keys():
		var arr: Array = non_cap_by_slot[slot_key]
		arr.sort()
		for j in range(arr.size()):
			ordinals[int(arr[j])] = j + 1

	var out: Dictionary = {}
	for i in range(dids.size()):
		var did := int(dids[i])
		if did <= 0:
			continue
		var center := int(centers[i]) if i < centers.size() else -1
		var is_cap := capital_set.has(center)
		var custom := String(overrides[i]).strip_edges() if i < overrides.size() else ""
		var seat := String(settlement_names.get(center, "")).strip_edges()
		out[did] = resolve_name(is_cap, custom, seat, int(ordinals.get(did, 0)))
	return out


static func settlement_names_from_page(page: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if not bool(page.get("ok", false)):
		return out
	var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
	var names: PackedStringArray = page.get("settlement_names", PackedStringArray())
	var active: PackedByteArray = page.get("name_active", PackedByteArray())
	for i in range(cells.size()):
		var is_named := i < active.size() and int(active[i]) != 0
		if is_named and i < names.size():
			var nm := String(names[i]).strip_edges()
			if not nm.is_empty():
				out[int(cells[i])] = nm
	return out


static func collect_settlement_names(economy_facade, country_handle: int) -> Dictionary:
	var out: Dictionary = {}
	if economy_facade == null or country_handle <= 0 \
			or not economy_facade.has_method("country_economy_overview"):
		return out
	var offset := 0
	for _p in range(_SETTLEMENT_MAX_PAGES):
		var page: Dictionary = economy_facade.country_economy_overview(
			country_handle, "settlements", -1, -1, offset, _SETTLEMENT_PAGE_LIMIT)
		if not bool(page.get("ok", false)):
			break
		var chunk := settlement_names_from_page(page)
		for cell_idx in chunk.keys():
			out[cell_idx] = chunk[cell_idx]
		var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
		if cells.is_empty() or not bool(page.get("has_more", false)):
			break
		offset += cells.size()
	return out
