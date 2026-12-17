class_name InspectorTaxHub
extends VBoxContainer

## 地块检查器「税务」独立页签组件：
## 集中管理本地 5 条默认税率、当前全部单项覆写、按分组轴快速添加覆写，
## 以及复制/粘贴/存方案/启动地图税务刷涂。

const TaxGroupMapScript = preload("res://scripts/country/tax_group_map.gd")
const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTaxSheetScript = preload("res://scripts/ui/components/touch_tax_sheet.gd")
const TaxLaneScene := preload("res://scenes/ui/object_tax_lane.tscn")

signal override_requested(scope: String, kind: String, item_id: String, rate: int, mode: int)
signal reset_requested(scope: String, kind: String, item_id: String)
signal group_override_requested(kind: String, item_ids: PackedStringArray, rate: int, mode: int)
signal group_reset_requested(kind: String, item_ids: PackedStringArray)
signal apply_profile_requested(profile: Dictionary)
signal clear_all_requested()
signal paint_mode_requested(profile: Dictionary)

const KIND_ORDER := ["income", "consumption", "business", "import", "export"]
const KIND_LABELS := {
	"income": "所得税",
	"consumption": "交易税",
	"business": "营业税",
	"import": "进口税",
	"export": "出口税",
}

var _data: Dictionary = {}
var _editors: Array[TaxLaneEditor] = []
var _selected_kind := "business"
var _selected_axis := ""
var _search_text := ""
var _expanded_groups: Dictionary = {}

var _status_label: Label
var _paste_button: Button
var _copy_button: Button
var _save_button: Button
var _paint_button: Button
var _clear_button: Button
var _defaults_box: VBoxContainer
var _overrides_header: Label
var _overrides_box: VBoxContainer
var _kind_picker: OptionButton
var _axis_picker: OptionButton
var _search_input: LineEdit
var _browser_box: VBoxContainer
var _save_dialog: ConfirmationDialog
var _save_name_input: LineEdit


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)


func set_hub_data(data: Dictionary) -> void:
	_data = data.duplicate(true)
	if _defaults_box == null:
		_build_skeleton()
	_rebuild_all()


func tax_editors() -> Array[TaxLaneEditor]:
	return _editors.duplicate()


func _build_skeleton() -> void:
	var btn_h := 42.0 if TouchUI.is_touch() else 30.0
	var actions := UIControlParts.h_flow_container()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	add_child(actions)

	_copy_button = _make_button("复制税制", btn_h, _on_copy_pressed)
	_paste_button = _make_button("粘贴套用", btn_h, _on_paste_pressed)
	_save_button = _make_button("存为方案", btn_h, _on_save_profile_pressed)
	_paint_button = _make_button("刷涂到地图", btn_h, _on_paint_pressed, &"PKPrimaryButton")
	_clear_button = _make_button("清空全格", btn_h, _on_clear_all_pressed)
	for btn in [_paint_button, _copy_button, _paste_button, _save_button, _clear_button]:
		actions.add_child(btn)

	_status_label = UIControlParts.label()
	_status_label.theme_type_variation = &"PKMutedLabel"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status_label)

	var def_title := _make_section_label("本地默认税率（未改项沿用国家）")
	add_child(def_title)
	_defaults_box = UIControlParts.v_box_container()
	_defaults_box.add_theme_constant_override("separation", 6)
	add_child(_defaults_box)

	add_child(UIControlParts.h_separator())
	_overrides_header = _make_section_label("已生效本地单项覆写")
	add_child(_overrides_header)
	_overrides_box = UIControlParts.v_box_container()
	_overrides_box.add_theme_constant_override("separation", 6)
	add_child(_overrides_box)

	add_child(UIControlParts.h_separator())
	add_child(_make_section_label("按分组添加 / 批量覆写本地税率"))
	var filter_row := UIControlParts.h_flow_container()
	filter_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_row.add_theme_constant_override("h_separation", 6)
	filter_row.add_theme_constant_override("v_separation", 6)
	add_child(filter_row)

	_kind_picker = UIControlParts.option_button()
	_kind_picker.fit_to_longest_item = false
	_kind_picker.clip_text = true
	_kind_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_kind_picker.custom_minimum_size = Vector2(104.0, btn_h)
	for kind in KIND_ORDER:
		_kind_picker.add_item(String(KIND_LABELS.get(kind, kind)))
		_kind_picker.set_item_metadata(_kind_picker.item_count - 1, kind)
	_kind_picker.item_selected.connect(_on_kind_selected)
	filter_row.add_child(_kind_picker)

	_axis_picker = UIControlParts.option_button()
	_axis_picker.fit_to_longest_item = false
	_axis_picker.clip_text = true
	_axis_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_axis_picker.custom_minimum_size = Vector2(116.0, btn_h)
	_axis_picker.item_selected.connect(_on_axis_selected)
	filter_row.add_child(_axis_picker)

	_search_input = UIControlParts.line_edit()
	_search_input.placeholder_text = "搜索职业/物资/建筑…"
	_search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_input.custom_minimum_size = Vector2(140.0, btn_h)
	_search_input.text_changed.connect(_on_search_changed)
	filter_row.add_child(_search_input)

	_browser_box = UIControlParts.v_box_container()
	_browser_box.add_theme_constant_override("separation", 6)
	add_child(_browser_box)

	_save_dialog = ConfirmationDialog.new()
	_save_dialog.title = "保存为特区税制方案"
	_save_name_input = UIControlParts.line_edit()
	_save_name_input.placeholder_text = "例如：自由港 / 农业补贴区"
	_save_dialog.add_child(_save_name_input)
	_save_dialog.confirmed.connect(_on_save_dialog_confirmed)
	add_child(_save_dialog)


func _rebuild_all() -> void:
	_editors.clear()
	var editable := bool(_data.get("editable", false))
	var overrides: Array = _data.get("active_overrides", [])
	var reset_targets: Array = _data.get("reset_targets", [])
	_copy_button.disabled = false
	_paste_button.visible = editable
	_paste_button.disabled = not TaxProfileStoreScript.has_clipboard()
	_save_button.visible = editable
	_paint_button.visible = editable
	_clear_button.visible = editable
	_clear_button.disabled = reset_targets.is_empty()
	_status_label.text = "仅可查看他国政策。" if not editable else (
		"本地已覆写 %d 项；点击税率可直接调整，或复制/刷涂到多格。" % reset_targets.size()
		if not reset_targets.is_empty() else "当前全部沿用国家默认税率。"
	)
	_rebuild_defaults()
	_rebuild_active_overrides(overrides)
	_sync_kind_and_axis_pickers()
	_rebuild_browser()


func _rebuild_defaults() -> void:
	_clear_children(_defaults_box)
	var default_lanes: Array = _data.get("default_lanes", [])
	var trade_editors: Array[TaxLaneEditor] = []
	for raw in default_lanes:
		var lane: Dictionary = raw
		var editor := _spawn_lane(lane, _defaults_box)
		var kind := String(lane.get("kind", ""))
		if kind in ["consumption", "import", "export"]:
			trade_editors.append(editor)
	if TouchUI.is_touch() and trade_editors.size() > 1:
		for editor in trade_editors:
			editor.set_touch_sheet_opener(func(active_editor: TaxLaneEditor) -> void:
				var lanes: Array = []
				var init_idx := 0
				for i in range(trade_editors.size()):
					if is_instance_valid(trade_editors[i]):
						if trade_editors[i] == active_editor:
							init_idx = lanes.size()
						lanes.append(trade_editors[i].to_touch_sheet_lane())
				TouchTaxSheetScript.open_for_node(active_editor, "此地交易与关税", lanes, init_idx))


func _rebuild_active_overrides(overrides: Array) -> void:
	_clear_children(_overrides_box)
	_overrides_header.text = "已生效本地单项覆写（%d）" % overrides.size()
	if overrides.is_empty():
		var empty := UIControlParts.label()
		empty.text = "暂无本地单项覆写，可在下方按分组添加。"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.theme_type_variation = &"PKMutedLabel"
		_overrides_box.add_child(empty)
		return
	for raw in overrides:
		_spawn_lane(raw as Dictionary, _overrides_box)


func _sync_kind_and_axis_pickers() -> void:
	for i in range(_kind_picker.item_count):
		if String(_kind_picker.get_item_metadata(i)) == _selected_kind:
			_kind_picker.select(i)
			break
	var subject := _subject_for_kind(_selected_kind)
	var axes := TaxGroupMapScript.axes_for_subject(subject)
	_axis_picker.clear()
	for axis_val in axes:
		var axis: Dictionary = axis_val
		_axis_picker.add_item(String(axis.get("label", "")))
		_axis_picker.set_item_metadata(_axis_picker.item_count - 1, String(axis.get("id", "")))
	_axis_picker.add_item("不分组")
	_axis_picker.set_item_metadata(_axis_picker.item_count - 1, "flat")
	var found := false
	for i in range(_axis_picker.item_count):
		if String(_axis_picker.get_item_metadata(i)) == _selected_axis:
			_axis_picker.select(i)
			found = true
			break
	if not found and _axis_picker.item_count > 0:
		_axis_picker.select(0)
		_selected_axis = String(_axis_picker.get_item_metadata(0))


func _rebuild_browser() -> void:
	_clear_children(_browser_box)
	var items_by_kind: Dictionary = _data.get("items_by_kind", {})
	var items: Array = items_by_kind.get(_selected_kind, [])
	var needle := _search_text.strip_edges().to_lower()
	var filtered: Array = []
	for raw in items:
		var lane: Dictionary = raw
		if needle.is_empty() \
				or String(lane.get("item_label", "")).to_lower().contains(needle) \
				or String(lane.get("item_id", "")).to_lower().contains(needle):
			filtered.append(lane)
	if filtered.is_empty():
		var none_lbl := UIControlParts.label()
		none_lbl.text = "没有匹配的条目。"
		none_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none_lbl.theme_type_variation = &"PKMutedLabel"
		_browser_box.add_child(none_lbl)
		return
	var groups := _group_lanes(filtered)
	var editable := bool(_data.get("editable", false))
	var btn_h := 40.0 if TouchUI.is_touch() else 28.0
	for grp_value in groups:
		var grp: Dictionary = grp_value
		var grp_id := String(grp.get("id", ""))
		var grp_label := String(grp.get("label", ""))
		var lanes: Array = grp.get("lanes", [])
		var grp_key := "%s::%s::%s" % [_selected_kind, _selected_axis, grp_id]
		var expanded := bool(_expanded_groups.get(grp_key, groups.size() == 1 or not needle.is_empty()))

		var header := UIControlParts.h_box_container()
		header.add_theme_constant_override("separation", 6)
		_browser_box.add_child(header)

		var toggle_btn := _make_button("%s %s（%d）" % ["▾" if expanded else "▸", grp_label, lanes.size()],
			btn_h, func() -> void:
				_expanded_groups[grp_key] = not expanded
				_rebuild_browser())
		toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toggle_btn.clip_text = true
		toggle_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		header.add_child(toggle_btn)

		if editable and lanes.size() > 1:
			var item_ids := PackedStringArray()
			for lane_val in lanes:
				item_ids.append(String((lane_val as Dictionary).get("item_id", "")))
			var batch_btn := _make_button("整组调税", btn_h, func() -> void:
				_open_group_sheet(grp_label, _selected_kind, item_ids))
			header.add_child(batch_btn)

		if expanded:
			var sub_box := UIControlParts.v_box_container()
			sub_box.add_theme_constant_override("separation", 4)
			_browser_box.add_child(sub_box)
			var shown := mini(lanes.size(), 24)
			for i in range(shown):
				_spawn_lane(lanes[i] as Dictionary, sub_box)
			if lanes.size() > shown:
				var more := UIControlParts.label()
				more.text = "还有 %d 项未展开，可用搜索框精确定位或点「整组调税」。" % (lanes.size() - shown)
				more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				more.theme_type_variation = &"PKMutedLabel"
				sub_box.add_child(more)


func _group_lanes(lanes: Array) -> Array:
	if _selected_axis == "flat" or _selected_axis.is_empty():
		return [{"id": "all", "label": "全部条目", "lanes": lanes}]
	var catalog: Dictionary = _data.get("building_columns", {})
	if catalog.is_empty():
		return [{"id": "all", "label": "全部条目", "lanes": lanes}]
	var subject := _subject_for_kind(_selected_kind)
	var axis_res := TaxGroupMapScript.build_axis(catalog, _selected_axis, subject)
	if not bool(axis_res.get("ok", false)):
		return [{"id": "all", "label": "全部条目", "lanes": lanes}]
	var id_key := "building_ids" if subject == TaxGroupMapScript.SUBJECT_BUILDING \
		else ("good_ids" if subject == TaxGroupMapScript.SUBJECT_GOOD else "profession_ids")
	var member_ids: PackedStringArray = catalog.get(id_key, PackedStringArray())
	var member_groups: PackedInt32Array = axis_res.get("member_group_indices", PackedInt32Array())
	var group_ids: PackedStringArray = axis_res.get("group_ids", PackedStringArray())
	var group_labels: PackedStringArray = axis_res.get("group_labels", PackedStringArray())
	var id_to_group := {}
	for i in range(mini(member_ids.size(), member_groups.size())):
		id_to_group[String(member_ids[i])] = int(member_groups[i])
	var buckets := {}
	for lane_val in lanes:
		var lane: Dictionary = lane_val
		var g_idx := int(id_to_group.get(String(lane.get("item_id", "")), -1))
		if not buckets.has(g_idx):
			buckets[g_idx] = []
		(buckets[g_idx] as Array).append(lane)
	var out: Array = []
	for g_idx in range(group_ids.size()):
		if buckets.has(g_idx):
			out.append({
				"id": String(group_ids[g_idx]),
				"label": String(group_labels[g_idx]) if g_idx < group_labels.size() else String(group_ids[g_idx]),
				"lanes": buckets[g_idx],
			})
	if buckets.has(-1):
		out.append({"id": "other", "label": "其他", "lanes": buckets[-1]})
	return out if not out.is_empty() else [{"id": "all", "label": "全部条目", "lanes": lanes}]


func _open_group_sheet(group_label: String, kind: String, item_ids: PackedStringArray) -> void:
	var self_weak: WeakRef = weakref(self)
	var lane := {
		"kind": kind,
		"label": String(KIND_LABELS.get(kind, kind)),
		"value_text": "0",
		"mode": 0,
		"hint": "将此地「%s」共 %d 项统一设为该税率" % [group_label, item_ids.size()],
		"can_reset": true,
		"commit": func(text: String, mode: int) -> void:
			var target := self_weak.get_ref() as InspectorTaxHub
			if target == null:
				return
			var rate := _parse_rate_for_mode(text, mode)
			target.group_override_requested.emit(kind, item_ids, rate, mode),
		"reset": func() -> void:
			var target := self_weak.get_ref() as InspectorTaxHub
			if target != null:
				target.group_reset_requested.emit(kind, item_ids),
	}
	TouchTaxSheetScript.open_for_node(self, "%s · 本地整组" % group_label, [lane], 0)


func _spawn_lane(lane: Dictionary, parent: Control) -> TaxLaneEditor:
	var editor := TaxLaneScene.instantiate() as TaxLaneEditor
	parent.add_child(editor)
	editor.set_data(lane)
	editor.override_requested.connect(func(scope: String, kind: String, item_id: String, rate: int, mode: int) -> void:
		override_requested.emit(scope, kind, item_id, rate, mode))
	editor.reset_requested.connect(func(scope: String, kind: String, item_id: String) -> void:
		reset_requested.emit(scope, kind, item_id))
	_editors.append(editor)
	return editor


func _on_copy_pressed() -> void:
	var profile: Dictionary = _data.get("profile_snapshot", {})
	if profile.is_empty():
		return
	var copy := profile.duplicate(true)
	copy["name"] = "地块 #%d 税制" % int(_data.get("cell", -1))
	TaxProfileStoreScript.set_clipboard(copy)
	_paste_button.disabled = false
	_status_label.text = "已复制本地税制：%s" % TaxProfileStoreScript.summarize_profile(copy)


func _on_paste_pressed() -> void:
	if not TaxProfileStoreScript.has_clipboard():
		return
	apply_profile_requested.emit(TaxProfileStoreScript.get_clipboard())


func _on_save_profile_pressed() -> void:
	_save_name_input.text = "特区方案 %d" % (TaxProfileStoreScript.list_saved_profiles().size() + 1)
	_save_dialog.popup_centered(Vector2i(380, 140))


func _on_save_dialog_confirmed() -> void:
	var profile: Dictionary = _data.get("profile_snapshot", {}).duplicate(true)
	var name_text := _save_name_input.text.strip_edges()
	profile["name"] = name_text if not name_text.is_empty() else "未命名特区方案"
	var saved := TaxProfileStoreScript.save_profile(profile)
	if not saved.is_empty():
		_status_label.text = "已保存方案「%s」：%s" % [String(saved.get("name", "")),
			TaxProfileStoreScript.summarize_profile(saved)]


func _on_paint_pressed() -> void:
	var profile: Dictionary = _data.get("profile_snapshot", {}).duplicate(true)
	if profile.is_empty():
		profile = TaxProfileStoreScript.builtin_profiles()[0]
	else:
		profile["name"] = "地块 #%d 税制" % int(_data.get("cell", -1))
		TaxProfileStoreScript.set_clipboard(profile)
	paint_mode_requested.emit(profile)


func _on_clear_all_pressed() -> void:
	clear_all_requested.emit()


func _on_kind_selected(index: int) -> void:
	_selected_kind = String(_kind_picker.get_item_metadata(index))
	_selected_axis = ""
	_sync_kind_and_axis_pickers()
	_rebuild_browser()


func _on_axis_selected(index: int) -> void:
	_selected_axis = String(_axis_picker.get_item_metadata(index))
	_rebuild_browser()


func _on_search_changed(text: String) -> void:
	_search_text = text
	_rebuild_browser()


static func _subject_for_kind(kind: String) -> String:
	if kind == "income":
		return TaxGroupMapScript.SUBJECT_PROFESSION
	if kind == "business":
		return TaxGroupMapScript.SUBJECT_BUILDING
	return TaxGroupMapScript.SUBJECT_GOOD


static func _parse_rate_for_mode(text: String, mode: int) -> int:
	var value := text.to_float() if (text.is_valid_int() or text.is_valid_float()) else 0.0
	if mode == 1:
		return clampi(int(roundf(value * 10000.0)), -1000000000, 1000000000)
	return clampi(int(roundf(value * 100.0)), -100000, 10000)


static func _make_section_label(text: String) -> Label:
	var lbl := UIControlParts.label()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.theme_type_variation = &"PKSectionTitle"
	return lbl


static func _make_button(text: String, height: float, handler: Callable,
		variation: StringName = &"PKIconButton") -> Button:
	var btn := UIControlParts.button()
	btn.text = text
	btn.custom_minimum_size = Vector2(0.0, height)
	btn.focus_mode = Control.FOCUS_NONE
	btn.theme_type_variation = variation
	btn.pressed.connect(handler)
	return btn


static func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
