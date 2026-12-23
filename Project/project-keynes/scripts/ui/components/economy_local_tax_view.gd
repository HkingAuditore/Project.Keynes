class_name EconomyLocalTaxView
extends VBoxContainer

## 国家财政面板「区划税率总览」视图：
## 汇总展示本国全部行政区划的税制状态（国家默认税率 vs 特化区划税率），
## 复用卡片节点池防止每日刷新销毁重建，并与地图共享 AdminDistrictPalette 色标。

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

signal locate_cell_requested(cell_idx: int)
signal edit_district_tax_requested(district_id: int)
signal inspect_district_requested(district_id: int)
signal clear_district_tax_requested(district_id: int)
# Legacy compatibility signals (no-op / rerouted by workspace)
signal paint_mode_requested(profile: Dictionary)
signal clear_cell_tax_requested(cell_idx: int)

var _districts: Array = []
var _country_slot := 0
var _search_text := ""
var _armed_clear_did := -1
var _header_label: Label
var _empty_label: Label
var _list_box: VBoxContainer
var _card_pool: Array[Dictionary] = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_skeleton()


func set_districts(districts_snapshot: Dictionary, needle: String = "") -> void:
	var rows: Array = []
	if bool(districts_snapshot.get("ok", false)):
		_country_slot = maxi(0, int(districts_snapshot.get("country_slot", 0)))
		for raw in districts_snapshot.get("districts", []):
			if raw is Dictionary:
				rows.append((raw as Dictionary).duplicate(true))
	_districts = rows
	_search_text = needle.strip_edges().to_lower()
	_rebuild()


func set_zones(zones: Array, needle: String = "") -> void:
	_districts = zones.duplicate(true)
	_search_text = needle.strip_edges().to_lower()
	_rebuild()


func _build_skeleton() -> void:
	var btn_h := 44.0 if TouchUI.is_touch() else 36.0
	var top_row := UIControlParts.h_flow_container()
	top_row.add_theme_constant_override("h_separation", 8)
	top_row.add_theme_constant_override("v_separation", 6)
	add_child(top_row)

	_header_label = Label.new()
	_header_label.theme_type_variation = &"PKSectionTitle"
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_header_label)

	var manage_btn := _make_btn("前往政务管理行政区划", btn_h, &"PKPrimaryButton")
	manage_btn.pressed.connect(func() -> void: inspect_district_requested.emit(0))
	top_row.add_child(manage_btn)

	_empty_label = Label.new()
	_empty_label.visible = false
	_empty_label.theme_type_variation = &"PKMutedLabel"
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_empty_label)

	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 8)
	add_child(_list_box)


func _rebuild() -> void:
	var buckets := Palette.assign_buckets_for_country(_districts, _country_slot)
	var name_map := DistrictNaming.resolve_country_map(_districts)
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
		var nm := String(name_map.get(did, DistrictNaming.resolve_name(is_cap))) if did > 0 \
			else String(d.get("coord", "行政区"))
		var center := int(d.get("center_cell", d.get("cell", -1)))
		var tp: Dictionary = d.get("tax_policy", {})
		var ov_count := (tp.get("overrides", []) as Array).size()
		var tax_desc := ("特化税制 · %d 项覆写" % ov_count if ov_count > 0 else "特化税制") \
			if has_custom else "沿用全国默认"
		var summary := "%d 格 · %s" % [int(d.get("cell_count", 0)), tax_desc]
		if _search_text.is_empty() or nm.to_lower().contains(_search_text) \
				or summary.to_lower().contains(_search_text):
			var bucket := int(buckets.get(did, Palette.fallback_bucket(did, _country_slot)))
			filtered.append({"name": nm, "center": center, "did": did,
				"has_custom": has_custom, "summary": summary, "is_cap": is_cap,
				"color": Palette.color_for_bucket(bucket)})

	_header_label.text = "行政区划税率总览：共 %d 个区划（%d 个特化税区）" % [_districts.size(), custom_count]
	if filtered.is_empty():
		_empty_label.text = "当前暂无行政区划数据。可在地图选中己方陆地设立治所，或在「政务 → 行政区划」规划。" \
			if _districts.is_empty() else "没有匹配搜索条件的行政区划。"
		_empty_label.visible = true
		for entry in _card_pool:
			(entry.card as Control).visible = false
		return
	_empty_label.visible = false

	filtered.sort_custom(func(a, b):
		if bool(a.has_custom) != bool(b.has_custom):
			return bool(a.has_custom)
		if bool(a.is_cap) != bool(b.is_cap):
			return bool(a.is_cap)
		return int(a.did) < int(b.did))

	for i in range(filtered.size()):
		var item: Dictionary = filtered[i]
		var slot: Dictionary = _ensure_card_slot(i)
		var did := int(item.did)
		var center := int(item.center)
		var has_custom := bool(item.has_custom)
		var is_cap := bool(item.is_cap)
		var swatch: Color = item.color
		slot.did = did
		slot.center = center
		(slot.icon as IconBadge).set_semantic(
			&"action.pin" if is_cap else (&"tax.section" if has_custom else &"metric.territory"), swatch)
		(slot.name_lbl as Label).text = "%s%s" % [String(item.name), " · 首都" if is_cap else ""]
		(slot.sum_lbl as Label).text = String(item.summary)
		(slot.btn_loc as Button).visible = center >= 0
		(slot.btn_edit as Button).visible = did > 0
		(slot.btn_pol as Button).visible = did > 0
		var btn_rst := slot.btn_reset as Button
		btn_rst.visible = did > 0 and has_custom
		btn_rst.text = "确认重置？" if _armed_clear_did == did else "重置为默认"
		(slot.card as Control).visible = true

	for i in range(filtered.size(), _card_pool.size()):
		(_card_pool[i].card as Control).visible = false


func _ensure_card_slot(idx: int) -> Dictionary:
	if idx < _card_pool.size():
		return _card_pool[idx]
	var btn_h := 44.0 if TouchUI.is_touch() else 36.0
	var card := PanelContainer.new()
	card.theme_type_variation = &"PKPaperCard"
	_list_box.add_child(card)
	var row := UIControlParts.h_flow_container()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 6)
	card.add_child(row)

	var badge_icon := IconBadge.new()
	badge_icon.custom_minimum_size = Vector2(24.0, 24.0)
	row.add_child(badge_icon)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = &"PKSectionTitle"
	info.add_child(name_lbl)
	var sum_lbl := Label.new()
	sum_lbl.theme_type_variation = &"PKMutedLabel"
	sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(sum_lbl)

	var btn_loc := _make_btn("定位治所", btn_h)
	var btn_edit := _make_btn("精细调税", btn_h, &"PKPrimaryButton")
	var btn_pol := _make_btn("政务详情", btn_h)
	var btn_reset := _make_btn("重置为默认", btn_h)
	for b in [btn_loc, btn_edit, btn_pol, btn_reset]:
		row.add_child(b)

	var slot := {
		"card": card, "icon": badge_icon, "name_lbl": name_lbl, "sum_lbl": sum_lbl,
		"btn_loc": btn_loc, "btn_edit": btn_edit, "btn_pol": btn_pol, "btn_reset": btn_reset,
		"did": 0, "center": -1,
	}
	btn_loc.pressed.connect(func() -> void:
		if int(slot.center) >= 0:
			locate_cell_requested.emit(int(slot.center)))
	btn_edit.pressed.connect(func() -> void:
		if int(slot.did) > 0:
			edit_district_tax_requested.emit(int(slot.did)))
	btn_pol.pressed.connect(func() -> void:
		if int(slot.did) > 0:
			inspect_district_requested.emit(int(slot.did)))
	btn_reset.pressed.connect(func() -> void:
		var d_id := int(slot.did)
		if d_id <= 0:
			return
		if _armed_clear_did != d_id:
			_armed_clear_did = d_id
			_rebuild()
			return
		_armed_clear_did = -1
		clear_district_tax_requested.emit(d_id))
	_card_pool.append(slot)
	return slot


static func _make_btn(text: String, height: float, variation: StringName = &"PKTabButton") -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0.0, height)
	btn.theme_type_variation = variation
	UIAnimation.bind_tactile_button(btn)
	return btn
