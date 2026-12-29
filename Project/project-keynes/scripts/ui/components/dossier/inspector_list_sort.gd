extends RefCounted
class_name InspectorListSort

## 地块详情左侧名录（人口 / 物资 / 建筑）的纯前台排序工具。
## 只对已发布帧的行字典排序并原地重排子节点顺序，不销毁/重建行控件。

static func sort_rows(row_key: String, rows: Array, column: String,
		descending: bool) -> Array:
	if column.is_empty() or rows.size() <= 1:
		return rows.duplicate(false)
	var indexed: Array = []
	indexed.resize(rows.size())
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		indexed[i] = {
			"row": row,
			"index": i,
			"key": _extract_key(row_key, row, column),
		}
	indexed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka: Dictionary = a["key"]
		var kb: Dictionary = b["key"]
		var va_missing := bool(ka["missing"])
		var vb_missing := bool(kb["missing"])
		if va_missing != vb_missing:
			return not va_missing
		if not va_missing:
			if bool(ka["is_text"]):
				var sa := String(ka["value"])
				var sb := String(kb["value"])
				if sa != sb:
					return sa > sb if descending else sa < sb
			else:
				var fa := float(ka["value"])
				var fb := float(kb["value"])
				if fa != fb:
					return fa > fb if descending else fa < fb
		return int(a["index"]) < int(b["index"]))
	var result: Array = []
	result.resize(indexed.size())
	for i in range(indexed.size()):
		result[i] = indexed[i]["row"]
	return result


static func apply_order(list_node: Control, row_key: String, rows: Array,
		row_refs: Dictionary, column: String, descending: bool) -> void:
	if list_node == null or not is_instance_valid(list_node) or rows.is_empty():
		return
	var ordered := sort_rows(row_key, rows, column, descending)
	var target_index := 0
	for raw in ordered:
		if not (raw is Dictionary):
			continue
		var row_id := String((raw as Dictionary).get("id", ""))
		if row_id.is_empty() or not row_refs.has(row_id):
			continue
		var refs: Dictionary = row_refs[row_id]
		var panel := refs.get("panel") as Control
		if panel == null or not is_instance_valid(panel) or panel.get_parent() != list_node:
			continue
		if panel.get_index() != target_index:
			list_node.move_child(panel, target_index)
		target_index += 1


static func setup_header(header: InspectorColumnHeader, header_spec: Dictionary,
		sort_state: Dictionary) -> void:
	header.lead_indent = float(header_spec.get("indent", header.lead_indent))
	header.configure_lead_sort(
		String(header_spec.get("lead_sort_id", "")),
		bool(header_spec.get("lead_default_desc", false)),
		String(header_spec.get("lead_tooltip", "")))
	header.set_columns(String(header_spec.get("lead", "")), header_spec.get("columns", []))
	header.set_sort(String(sort_state.get("column", "")),
		bool(sort_state.get("descending", true)))


static func bind_header(header: InspectorColumnHeader, list_node: Control,
		row_key: String, state: RefCounted, fallback_rows: Array) -> void:
	if header == null or not header.has_sortable_columns():
		return
	header.sort_changed.connect(func(sort_id: String, desc: bool) -> void:
		state.list_sort_by_key[row_key] = {"column": sort_id, "descending": desc}
		var current_rows: Array = state.list_last_rows.get(row_key, fallback_rows)
		apply_order(list_node, row_key, current_rows,
			list_node.get("_row_refs") as Dictionary, sort_id, desc))


static func _extract_key(row_key: String, row: Dictionary, column: String) -> Dictionary:
	if column == "name":
		var name_text := String(row.get("name", ""))
		return {"is_text": true, "value": name_text, "missing": name_text.is_empty()}
	match row_key:
		"cohort_rows":
			match column:
				"population":
					return _num_key(row, "population_raw")
				"wealth":
					return _num_key(row, "wealth_raw")
				"net":
					return _num_key(row, "net_pc_float")
				"satisfaction":
					return _num_key(row, "satisfaction_float")
		"market_rows":
			match column:
				"stock":
					return _num_key(row, "stock_units_float")
				"price":
					return _num_key(row, "price_float")
		"building_rows":
			match column:
				"count":
					return _num_key(row, "count_raw")
				"profit":
					return _num_key(row, "profit_raw")
				"utilization":
					return _num_key(row, "actual_utilization_float")
	return {"is_text": false, "value": 0.0, "missing": true}


static func _num_key(row: Dictionary, field: String) -> Dictionary:
	if not row.has(field):
		return {"is_text": false, "value": 0.0, "missing": true}
	var raw: Variant = row.get(field)
	if raw is int or raw is float:
		var v := float(raw)
		if is_nan(v):
			return {"is_text": false, "value": 0.0, "missing": true}
		return {"is_text": false, "value": v, "missing": false}
	return {"is_text": false, "value": 0.0, "missing": true}
