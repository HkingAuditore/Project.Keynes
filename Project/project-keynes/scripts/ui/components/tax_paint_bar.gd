class_name TaxPaintBar
extends PanelContainer

## PC + 移动端双端地图「税务刷涂」底部悬浮控制条。
##
## 支持三种画笔：
## 1. profile : 套用特区税制方案（复制的税制 / 保存的方案 / 内置方案），支持「替换/合并」
## 2. single  : 单税种快刷（选择 1 条税种 + 税率/定额，移动端走 TouchTaxSheet）
## 3. eraser  : 橡皮擦（清空所选地块的全部本地覆写，恢复沿用国家）

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTaxSheetScript = preload("res://scripts/ui/components/touch_tax_sheet.gd")
const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")

signal brush_changed(brush: Dictionary)
signal stroke_mode_changed(continuous: bool)
signal reference_overlay_changed(mode: int)
signal apply_requested()
signal undo_requested()
signal clear_selection_requested()
signal close_requested()

const BRUSH_PROFILE := "profile"
const BRUSH_SINGLE := "single"
const BRUSH_ERASER := "eraser"
const KIND_ORDER := ["income", "consumption", "business", "import", "export"]
const KIND_LABELS := {
	"income": "所得税",
	"consumption": "交易税",
	"business": "营业税",
	"import": "进口税",
	"export": "出口税",
}

var _brush_mode := BRUSH_PROFILE
var _continuous_stroke := false
var _replace_existing := true
var _profiles: Array[Dictionary] = []
var _selected_profile: Dictionary = {}
var _single_kind := "consumption"
var _single_rate := 0
var _single_mode := 0
var _selected_count := 0
var _can_undo := false

var _mode_profile_btn: Button
var _mode_single_btn: Button
var _mode_eraser_btn: Button
var _profile_picker: OptionButton
var _replace_toggle: CheckButton
var _single_kind_picker: OptionButton
var _single_rate_spin: SpinBox
var _single_mode_picker: OptionButton
var _single_touch_btn: Button
var _stroke_toggle: Button
var _overlay_picker: OptionButton
var _selection_label: Label
var _status_label: Label
var _apply_btn: Button
var _undo_btn: Button
var _clear_btn: Button
var _close_btn: Button


func _init() -> void:
	visible = false
	theme_type_variation = &"PKArchivePanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_ui()


func open_with_profile(profile: Dictionary = {}) -> void:
	_reload_profiles(profile)
	_brush_mode = BRUSH_PROFILE
	_continuous_stroke = false
	_selected_count = 0
	visible = true
	move_to_front()
	_refresh_controls()
	brush_changed.emit(current_brush())


func close_bar() -> void:
	visible = false


func is_open() -> bool:
	return visible


func current_reference_overlay_mode() -> int:
	if _overlay_picker == null or _overlay_picker.selected < 0:
		return OverlayMode.MODE.ADMIN_DISTRICTS
	return _overlay_picker.get_item_id(_overlay_picker.selected)


func is_continuous_stroke() -> bool:
	return _continuous_stroke


func set_selected_count(count: int) -> void:
	_selected_count = maxi(0, count)
	_refresh_selection_ui()


func set_undo_available(can_undo: bool) -> void:
	_can_undo = can_undo
	if _undo_btn != null:
		_undo_btn.disabled = not _can_undo


func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
		_status_label.visible = not text.is_empty()


func current_brush() -> Dictionary:
	match _brush_mode:
		BRUSH_ERASER:
			return {"mode": BRUSH_ERASER}
		BRUSH_SINGLE:
			return {
				"mode": BRUSH_SINGLE,
				"kind": _single_kind,
				"rate": _single_rate,
				"assessment_mode": _single_mode,
			}
		_:
			var prof := _selected_profile.duplicate(true)
			prof["clear_existing"] = _replace_existing
			return {"mode": BRUSH_PROFILE, "profile": prof}


func _build_ui() -> void:
	var btn_h := 44.0 if TouchUI.is_touch() else 32.0
	var margin := UIControlParts.margin_container()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)

	var col := UIControlParts.v_box_container()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var top_row := UIControlParts.h_flow_container()
	top_row.add_theme_constant_override("h_separation", 6)
	top_row.add_theme_constant_override("v_separation", 6)
	col.add_child(top_row)

	var title := UIControlParts.label()
	title.text = "税务刷涂"
	title.theme_type_variation = &"PKSectionTitle"
	top_row.add_child(title)

	_mode_profile_btn = _make_btn("特区方案", btn_h, func() -> void: _set_brush_mode(BRUSH_PROFILE))
	_mode_single_btn = _make_btn("单税种快刷", btn_h, func() -> void: _set_brush_mode(BRUSH_SINGLE))
	_mode_eraser_btn = _make_btn("橡皮擦", btn_h, func() -> void: _set_brush_mode(BRUSH_ERASER))
	top_row.add_child(_mode_profile_btn)
	top_row.add_child(_mode_single_btn)
	top_row.add_child(_mode_eraser_btn)

	_stroke_toggle = _make_btn("交互：点选", btn_h, _on_stroke_toggled)
	_stroke_toggle.tooltip_text = "PC 可按住 Shift+左键拖拽连刷；切换「连续画笔」后单指/左键划过即可连选。"
	top_row.add_child(_stroke_toggle)

	_overlay_picker = UIControlParts.option_button()
	_overlay_picker.fit_to_longest_item = false
	_overlay_picker.clip_text = true
	_overlay_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_overlay_picker.custom_minimum_size = Vector2(132.0, btn_h)
	for entry in [
		["图层：行政区划", OverlayMode.MODE.ADMIN_DISTRICTS],
		["图层：GDP", OverlayMode.MODE.CELL_GDP],
		["图层：人口密度", OverlayMode.MODE.POPULATION_DENSITY],
		["图层：满意度", OverlayMode.MODE.SATISFACTION],
		["图层：农业产量", OverlayMode.MODE.AGRICULTURE_OUTPUT],
		["图层：工业产量", OverlayMode.MODE.INDUSTRY_OUTPUT],
		["图层：关闭", OverlayMode.MODE.NONE],
	]:
		_overlay_picker.add_item(String(entry[0]), int(entry[1]))
	_overlay_picker.select(0)
	_overlay_picker.item_selected.connect(func(index: int) -> void:
		reference_overlay_changed.emit(_overlay_picker.get_item_id(index)))
	top_row.add_child(_overlay_picker)

	var config_row := UIControlParts.h_flow_container()
	config_row.add_theme_constant_override("h_separation", 8)
	config_row.add_theme_constant_override("v_separation", 6)
	col.add_child(config_row)

	_profile_picker = UIControlParts.option_button()
	_profile_picker.fit_to_longest_item = false
	_profile_picker.clip_text = true
	_profile_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_profile_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_picker.custom_minimum_size = Vector2(180.0, btn_h)
	_profile_picker.item_selected.connect(_on_profile_selected)
	config_row.add_child(_profile_picker)

	_replace_toggle = UIControlParts.check_button()
	_replace_toggle.text = "替换原有覆写"
	_replace_toggle.button_pressed = true
	_replace_toggle.toggled.connect(func(pressed: bool) -> void:
		_replace_existing = pressed
		brush_changed.emit(current_brush()))
	config_row.add_child(_replace_toggle)

	_single_kind_picker = UIControlParts.option_button()
	_single_kind_picker.fit_to_longest_item = false
	_single_kind_picker.clip_text = true
	_single_kind_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_single_kind_picker.custom_minimum_size = Vector2(110.0, btn_h)
	for kind in KIND_ORDER:
		_single_kind_picker.add_item(String(KIND_LABELS.get(kind, kind)))
		_single_kind_picker.set_item_metadata(_single_kind_picker.item_count - 1, kind)
	_single_kind_picker.item_selected.connect(_on_single_kind_selected)
	config_row.add_child(_single_kind_picker)

	_single_mode_picker = UIControlParts.option_button()
	_single_mode_picker.fit_to_longest_item = false
	_single_mode_picker.clip_text = true
	_single_mode_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_single_mode_picker.custom_minimum_size = Vector2(78.0, btn_h)
	_single_mode_picker.add_item("%", 0)
	_single_mode_picker.add_item("定额", 1)
	_single_mode_picker.item_selected.connect(_on_single_mode_selected)
	config_row.add_child(_single_mode_picker)

	_single_rate_spin = UIControlParts.spin_box()
	_single_rate_spin.custom_minimum_size = Vector2(104.0, btn_h)
	_single_rate_spin.min_value = -1000.0
	_single_rate_spin.max_value = 100.0
	_single_rate_spin.step = 1.0
	_single_rate_spin.suffix = "%"
	_single_rate_spin.value_changed.connect(_on_single_spin_changed)
	config_row.add_child(_single_rate_spin)

	_single_touch_btn = _make_btn("调整税率：0%", btn_h, _on_single_touch_pressed)
	config_row.add_child(_single_touch_btn)

	var action_row := UIControlParts.h_flow_container()
	action_row.add_theme_constant_override("h_separation", 8)
	action_row.add_theme_constant_override("v_separation", 6)
	col.add_child(action_row)

	_selection_label = UIControlParts.label()
	_selection_label.theme_type_variation = &"PKSectionTitle"
	action_row.add_child(_selection_label)

	_apply_btn = _make_btn("应用到 0 格", btn_h, func() -> void: apply_requested.emit(), &"PKPrimaryButton")
	_undo_btn = _make_btn("撤销上次", btn_h, func() -> void: undo_requested.emit())
	_clear_btn = _make_btn("清空选区", btn_h, func() -> void: clear_selection_requested.emit())
	_close_btn = _make_btn("退出", btn_h, func() -> void: close_requested.emit())
	action_row.add_child(_apply_btn)
	action_row.add_child(_undo_btn)
	action_row.add_child(_clear_btn)
	action_row.add_child(_close_btn)

	_status_label = UIControlParts.label()
	_status_label.theme_type_variation = &"PKMutedLabel"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status_label)


func _reload_profiles(preferred: Dictionary) -> void:
	_profiles = TaxProfileStoreScript.list_all_profiles()
	if not preferred.is_empty():
		var clean := TaxProfileStoreScript.sanitize_profile(preferred)
		if not clean.is_empty():
			var matched := false
			for p in _profiles:
				if String(p.get("id", "")) == String(clean.get("id", "")):
					matched = true
					break
			if not matched:
				_profiles.insert(0, clean)
			_selected_profile = clean
	_profile_picker.clear()
	var select_idx := 0
	for i in range(_profiles.size()):
		var p: Dictionary = _profiles[i]
		_profile_picker.add_item("%s（%s）" % [
			String(p.get("name", "方案")), TaxProfileStoreScript.summarize_profile(p)])
		if String(p.get("id", "")) == String(_selected_profile.get("id", "")):
			select_idx = i
	if not _profiles.is_empty():
		_profile_picker.select(select_idx)
		_selected_profile = _profiles[select_idx].duplicate(true)
		_replace_existing = bool(_selected_profile.get("clear_existing", true))
		_replace_toggle.button_pressed = _replace_existing


func _set_brush_mode(mode: String) -> void:
	_brush_mode = mode
	_refresh_controls()
	brush_changed.emit(current_brush())


func _on_stroke_toggled() -> void:
	_continuous_stroke = not _continuous_stroke
	_refresh_controls()
	stroke_mode_changed.emit(_continuous_stroke)


func _on_profile_selected(index: int) -> void:
	if index >= 0 and index < _profiles.size():
		_selected_profile = _profiles[index].duplicate(true)
		_replace_existing = bool(_selected_profile.get("clear_existing", true))
		_replace_toggle.button_pressed = _replace_existing
		brush_changed.emit(current_brush())


func _on_single_kind_selected(index: int) -> void:
	_single_kind = String(_single_kind_picker.get_item_metadata(index))
	_refresh_controls()
	brush_changed.emit(current_brush())


func _on_single_mode_selected(index: int) -> void:
	_single_mode = _single_mode_picker.get_item_id(index)
	_single_rate = 0
	_single_rate_spin.min_value = -100000.0 if _single_mode == 1 else -1000.0
	_single_rate_spin.max_value = 100000.0 if _single_mode == 1 else 100.0
	_single_rate_spin.suffix = "" if _single_mode == 1 else "%"
	_single_rate_spin.set_value_no_signal(0.0)
	_refresh_controls()
	brush_changed.emit(current_brush())


func _on_single_spin_changed(value: float) -> void:
	_single_rate = clampi(int(roundf(value * (10000.0 if _single_mode == 1 else 100.0))),
		-1000000000 if _single_mode == 1 else -100000,
		1000000000 if _single_mode == 1 else 10000)
	_refresh_controls()
	brush_changed.emit(current_brush())


func _on_single_touch_pressed() -> void:
	var self_weak: WeakRef = weakref(self)
	var raw_val := ("%.2f" % (float(_single_rate) / 10000.0)).trim_suffix("0").trim_suffix(".") \
		if _single_mode == 1 else ("%.2f" % (float(_single_rate) / 100.0)).trim_suffix("0").trim_suffix(".")
	TouchTaxSheetScript.open_for_node(self, "单税种快刷", [{
		"kind": _single_kind,
		"label": String(KIND_LABELS.get(_single_kind, _single_kind)),
		"value_text": raw_val,
		"mode": _single_mode,
		"hint": "将所选己方地块的该税种默认统一设为此值",
		"can_reset": false,
		"commit": func(text: String, mode: int) -> void:
			var target := self_weak.get_ref() as TaxPaintBar
			if target == null:
				return
			target._single_mode = mode
			var num := text.to_float() if (text.is_valid_int() or text.is_valid_float()) else 0.0
			target._single_rate = clampi(int(roundf(num * (10000.0 if mode == 1 else 100.0))),
				-1000000000 if mode == 1 else -100000,
				1000000000 if mode == 1 else 10000)
			target._refresh_controls()
			target.brush_changed.emit(target.current_brush()),
	}], 0)


func _refresh_controls() -> void:
	_mode_profile_btn.theme_type_variation = &"PKPrimaryButton" if _brush_mode == BRUSH_PROFILE else &"PKIconButton"
	_mode_single_btn.theme_type_variation = &"PKPrimaryButton" if _brush_mode == BRUSH_SINGLE else &"PKIconButton"
	_mode_eraser_btn.theme_type_variation = &"PKPrimaryButton" if _brush_mode == BRUSH_ERASER else &"PKIconButton"
	_stroke_toggle.text = "交互：连续画笔" if _continuous_stroke else "交互：点选"
	_stroke_toggle.theme_type_variation = &"PKPrimaryButton" if _continuous_stroke else &"PKIconButton"
	var is_profile := _brush_mode == BRUSH_PROFILE
	var is_single := _brush_mode == BRUSH_SINGLE
	var is_touch := TouchUI.is_touch()
	_profile_picker.visible = is_profile
	_replace_toggle.visible = is_profile
	_single_kind_picker.visible = is_single
	_single_mode_picker.visible = is_single and not is_touch
	_single_rate_spin.visible = is_single and not is_touch
	_single_touch_btn.visible = is_single and is_touch
	_single_touch_btn.text = "%s：%s" % [
		String(KIND_LABELS.get(_single_kind, _single_kind)),
		TaxLaneEditor._format_value(_single_rate, _single_mode),
	]
	_refresh_selection_ui()


func _refresh_selection_ui() -> void:
	_selection_label.text = "已选 %d 个己方地块" % _selected_count
	_apply_btn.text = "应用到 %d 格" % _selected_count
	_apply_btn.disabled = _selected_count <= 0
	_clear_btn.disabled = _selected_count <= 0
	_undo_btn.disabled = not _can_undo


static func _make_btn(text: String, height: float, handler: Callable,
		variation: StringName = &"PKIconButton") -> Button:
	var btn := UIControlParts.button()
	btn.text = text
	btn.custom_minimum_size = Vector2(0.0, height)
	btn.focus_mode = Control.FOCUS_NONE
	btn.theme_type_variation = variation
	btn.pressed.connect(handler)
	return btn
