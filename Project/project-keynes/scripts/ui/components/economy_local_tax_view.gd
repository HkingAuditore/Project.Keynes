class_name EconomyLocalTaxView
extends VBoxContainer

## 国家财政面板「区划税率总览」视图：
## 汇总展示本国全部行政区划的税制状态（国家默认税率 vs 特化区划税率），
## 支持一键定位区划治所、跳转「政务 -> 行政区划」编辑区划税率、或一键重置为国家默认税制。

const TouchUI = preload("res://scripts/ui/touch_ui.gd")

signal locate_cell_requested(cell_idx: int)
signal edit_district_tax_requested(district_id: int)
signal inspect_district_requested(district_id: int)
signal clear_district_tax_requested(district_id: int)
# Legacy compatibility signals (no-op / rerouted by workspace)
signal paint_mode_requested(profile: Dictionary)
signal clear_cell_tax_requested(cell_idx: int)

var _districts: Array = []
var _search_text := ""
var _header_label: Label
var _list_box: VBoxContainer


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_skeleton()


func set_districts(districts_snapshot: Dictionary, needle: String = "") -> void:
	var rows: Array = []
	if bool(districts_snapshot.get("ok", false)):
		for raw in districts_snapshot.get("districts", []):
			if raw is Dictionary:
				rows.append((raw as Dictionary).duplicate(true))
	_districts = rows
	_search_text = needle.strip_edges().to_lower()
	_rebuild()


## Backward-compatible wrapper if callers pass an array of zone/district dicts.
func set_zones(zones: Array, needle: String = "") -> void:
	_districts = zones.duplicate(true)
	_search_text = needle.strip_edges().to_lower()
	_rebuild()


func _build_skeleton() -> void:
	var btn_h := 44.0 if TouchUI.is_touch() else 32.0
	var top_row := HFlowContainer.new()
	top_row.add_theme_constant_override("h_separation", 8)
	top_row.add_theme_constant_override("v_separation", 6)
	add_child(top_row)

	_header_label = Label.new()
	_header_label.theme_type_variation = &"PKSectionTitle"
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_header_label)

	var manage_btn := _make_btn("前往政务管理行政区划", btn_h, func() -> void:
		inspect_district_requested.emit(0), &"PKPrimaryButton")
	top_row.add_child(manage_btn)

	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 8)
	add_child(_list_box)


func _rebuild() -> void:
	for child in _list_box.get_children():
		_list_box.remove_child(child)
		child.queue_free()

	var custom_count := 0
	var filtered: Array = []
	for raw in _districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var has_custom := bool(d.get("has_custom_tax", false))
		if has_custom:
			custom_count += 1
		var did := int(d.get("district_id", 0))
		var is_cap := bool(d.get("is_capital", false))
		var nm := String(d.get("name_override", d.get("name", ""))).strip_edges()
		if nm.is_empty():
			nm = "首都行政区" if is_cap else ("行政区 #%d" % did if did > 0 else String(d.get("coord", "行政区")))
		var center := int(d.get("center_cell", d.get("cell", -1)))
		var tp: Dictionary = d.get("tax_policy", {})
		var ov_count := (tp.get("overrides", []) as Array).size()
		var tax_desc := ("已设特化区划税率（%d 项细目覆写）" % ov_count if ov_count > 0 else "已设特化区划税率") \
			if has_custom else "沿用国家默认税率"
		var summary := "治所 #%d · %d 格 · %s" % [
			center, int(d.get("cell_count", 0)), tax_desc,
		]
		if _search_text.is_empty() or nm.to_lower().contains(_search_text) \
				or summary.to_lower().contains(_search_text):
			filtered.append({"raw": d, "name": nm, "center": center, "did": did,
				"has_custom": has_custom, "summary": summary, "is_cap": is_cap})

	_header_label.text = "行政区划税率总览：共 %d 个区划（其中 %d 个已设特化税率）" % [
		_districts.size(), custom_count]
	if filtered.is_empty():
		var empty := Label.new()
		empty.text = "当前暂无行政区划数据。可在地图选中己方陆地地块设立行政中心，并在「政务 -> 行政区划」配置区划税率。" \
			if _districts.is_empty() else "没有匹配搜索条件的行政区划。"
		empty.theme_type_variation = &"PKMutedLabel"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list_box.add_child(empty)
		return

	# Sort custom-tax districts first, then capital, then by district_id.
	filtered.sort_custom(func(a, b):
		if bool(a.has_custom) != bool(b.has_custom):
			return bool(a.has_custom)
		if bool(a.is_cap) != bool(b.is_cap):
			return bool(a.is_cap)
		return int(a.did) < int(b.did))

	var btn_h := 42.0 if TouchUI.is_touch() else 30.0
	for item in filtered:
		var did := int(item.did)
		var center := int(item.center)
		var has_custom := bool(item.has_custom)
		var card := PanelContainer.new()
		card.theme_type_variation = &"PKPaperCard"
		_list_box.add_child(card)
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 12)
		margin.add_theme_constant_override("margin_top", 8)
		margin.add_theme_constant_override("margin_right", 12)
		margin.add_theme_constant_override("margin_bottom", 8)
		card.add_child(margin)
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		row.add_theme_constant_override("v_separation", 6)
		margin.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var name_lbl := Label.new()
		name_lbl.text = "%s%s" % [String(item.name), " [首都]" if bool(item.is_cap) else ""]
		name_lbl.theme_type_variation = &"PKSectionTitle"
		info.add_child(name_lbl)
		var sum_lbl := Label.new()
		sum_lbl.text = String(item.summary)
		sum_lbl.theme_type_variation = &"PKMutedLabel"
		sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(sum_lbl)

		if center >= 0:
			row.add_child(_make_btn("定位治所", btn_h, func() -> void:
				locate_cell_requested.emit(center)))
		if did > 0:
			row.add_child(_make_btn("精细调税", btn_h, func() -> void:
				edit_district_tax_requested.emit(did), &"PKPrimaryButton"))
			row.add_child(_make_btn("政务详情", btn_h, func() -> void:
				inspect_district_requested.emit(did)))
			if has_custom:
				row.add_child(_make_btn("重置为默认", btn_h, func() -> void:
					clear_district_tax_requested.emit(did)))


static func _make_btn(text: String, height: float, handler: Callable,
		variation: StringName = &"PKIconButton") -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0.0, height)
	btn.focus_mode = Control.FOCUS_NONE
	btn.theme_type_variation = variation
	btn.pressed.connect(handler)
	return btn
