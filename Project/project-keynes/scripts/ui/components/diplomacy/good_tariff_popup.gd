extends PanelContainer
class_name DiplomacyGoodTariffPopup

## 点击商品后弹出的二级面板：展示该物资行情，并用滑动条分别调整对该国此物资的进口税与出口税倍率。

signal tariff_requested(good_index: int, direction: int, mult_bp: int, source: Control)
signal closed

const IconBadgeScene = preload("res://scenes/ui/icon_badge.tscn")
const PaperRule = preload("res://scripts/ui/components/military/military_paper_rule.gd")

const DIR_IMPORT := 1
const DIR_EXPORT := 2
const SLIDER_MIN_PCT := -200
const SLIDER_MAX_PCT := 500
const SLIDER_STEP_PCT := 10

var _good: Dictionary = {}
var _import_bp := -1
var _export_bp := -1
var _base_import_bp := -1
var _base_export_bp := -1
var _default_import_bp := 10000
var _default_export_bp := 10000
var _can_tariff := false
var _block_tip := ""
var _return_focus: Control = null
var _syncing := false

var _icon: IconBadge
var _title: Label
var _subtitle: Label
var _facts_label: Label
var _import_ctrl: Dictionary = {}
var _export_ctrl: Dictionary = {}
var _status_label: Label
var _close_button: Button


func _init() -> void:
	visible = false
	z_index = 2
	theme_type_variation = &"PKPaperPopup"
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(468, 0)
	_build_ui()


func open_for(good: Dictionary, country_name: String, import_override: int, export_override: int,
		base_import_bp: int, base_export_bp: int, default_import_bp: int, default_export_bp: int,
		can_tariff: bool, block_tip: String, source: Control) -> void:
	_good = good
	_import_bp = import_override
	_export_bp = export_override
	_base_import_bp = base_import_bp
	_base_export_bp = base_export_bp
	_default_import_bp = default_import_bp
	_default_export_bp = default_export_bp
	_can_tariff = can_tariff
	_block_tip = block_tip
	_return_focus = source
	_status_label.text = ""
	_status_label.visible = false

	var stable_id := String(good.get("id", ""))
	_icon.set_semantic(StringName(stable_id if stable_id.begins_with("good.") else "good.%s" % stable_id))
	_title.text = String(good.get("name", ""))
	_subtitle.text = "%s市场 · 单品进出口关税" % country_name

	var their_p := float(good.get("their_price", 0.0))
	var has_ours := bool(good.get("has_ours", false))
	var our_p := float(good.get("our_price", 0.0))
	var anchor := float(good.get("cost_anchor", 0.0))
	var stock := float(good.get("stock", 0.0))
	var shortage := roundi(float(good.get("shortage", 0.0)) * 100.0)
	var lines := PackedStringArray()
	var price_line := "对方均价 %s" % _price_text(their_p)
	if has_ours:
		price_line += " · 本国均价 %s（价差 %s）" % [_price_text(our_p), _pct_text(float(good.get("vs_ours_pct", 0.0)))]
	elif anchor > 0.0:
		price_line += " · 成本基准 %s（溢价 %s）" % [_price_text(anchor), _pct_text(float(good.get("vs_anchor_pct", 0.0)))]
	lines.append(price_line)
	lines.append("市场库存 %s · 紧缺度 %d%%" % [UITokens.format_compact_number_cn(stock, 1), shortage])
	_facts_label.text = "\n".join(lines)

	_sync_direction(DIR_IMPORT)
	_sync_direction(DIR_EXPORT)

	visible = true
	_recenter()
	call_deferred("_recenter")
	UIAnimation.crossfade(self)
	_close_button.grab_focus()


func _recenter() -> void:
	if not visible:
		return
	var min_sz := get_combined_minimum_size()
	size = Vector2(maxf(468.0, min_sz.x), min_sz.y)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()


func set_status(text: String) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func slider_for(direction: int) -> HSlider:
	var ctrl := _import_ctrl if direction == DIR_IMPORT else _export_ctrl
	return ctrl.get("slider", null) as HSlider


func reset_button_for(direction: int) -> Button:
	var ctrl := _import_ctrl if direction == DIR_IMPORT else _export_ctrl
	return ctrl.get("reset", null) as Button


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(420, 0)
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)

	_icon = IconBadgeScene.instantiate()
	_icon.custom_minimum_size = Vector2(32, 32)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_icon)

	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)

	_title = Label.new()
	_title.theme_type_variation = &"PKDossierHeading"
	names.add_child(_title)

	_subtitle = Label.new()
	_subtitle.theme_type_variation = &"PKDossierCaption"
	names.add_child(_subtitle)

	_close_button = Button.new()
	_close_button.custom_minimum_size = Vector2(64, 32)
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_button.theme_type_variation = &"PKSlipButton"
	_close_button.text = "关闭"
	_close_button.pressed.connect(close)
	UIAnimation.bind_tactile_button(_close_button)
	head.add_child(_close_button)

	_facts_label = Label.new()
	_facts_label.custom_minimum_size = Vector2(420, 0)
	_facts_label.theme_type_variation = &"PKDossierBody"
	_facts_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_facts_label)

	var r1 := PaperRule.new()
	r1.seed_value = 51
	col.add_child(r1)

	_import_ctrl = _build_direction_section(col, "对该国此物资 · 进口税", DIR_IMPORT)

	var r2 := PaperRule.new()
	r2.seed_value = 67
	col.add_child(r2)

	_export_ctrl = _build_direction_section(col, "对该国此物资 · 出口税", DIR_EXPORT)

	_status_label = Label.new()
	_status_label.theme_type_variation = &"PKDossierCaption"
	_status_label.visible = false
	col.add_child(_status_label)


func _build_direction_section(parent: Control, title: String, direction: int) -> Dictionary:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	parent.add_child(head)

	var heading := Label.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.theme_type_variation = &"PKDossierKicker"
	heading.text = title
	head.add_child(heading)

	var value_lbl := Label.new()
	value_lbl.theme_type_variation = &"PKDossierValue"
	value_lbl.add_theme_font_size_override("font_size", 15)
	head.add_child(value_lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)

	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.min_value = SLIDER_MIN_PCT
	slider.max_value = SLIDER_MAX_PCT
	slider.step = SLIDER_STEP_PCT
	slider.scrollable = true
	slider.value_changed.connect(_on_slider_changed.bind(direction))
	slider.drag_ended.connect(_on_slider_drag_ended.bind(direction, slider))
	row.add_child(slider)

	var reset_btn := Button.new()
	reset_btn.custom_minimum_size = Vector2(76, 28)
	reset_btn.theme_type_variation = &"PKSlipButton"
	reset_btn.text = "恢复默认"
	reset_btn.pressed.connect(_on_reset_pressed.bind(direction, reset_btn))
	UIAnimation.bind_tactile_button(reset_btn)
	row.add_child(reset_btn)

	var note := Label.new()
	note.custom_minimum_size = Vector2(420, 0)
	note.theme_type_variation = &"PKDossierCaption"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(note)
	return {"slider": slider, "value": value_lbl, "reset": reset_btn, "note": note}


func _on_slider_changed(value: float, direction: int) -> void:
	if _syncing:
		return
	var bp := roundi(value) * 100
	if direction == DIR_IMPORT:
		_import_bp = bp
	else:
		_export_bp = bp
	_refresh_direction_labels(direction)


func _on_slider_drag_ended(_value_changed: bool, direction: int, slider: HSlider) -> void:
	if _syncing:
		return
	var good_idx := int(_good.get("good_index", -1))
	if good_idx < 0:
		return
	var bp := roundi(slider.value) * 100
	if direction == DIR_IMPORT:
		_import_bp = bp
	else:
		_export_bp = bp
	_refresh_direction_labels(direction)
	tariff_requested.emit(good_idx, direction, bp, slider)
	set_status("已递交，次日生效")


func _on_reset_pressed(direction: int, btn: Button) -> void:
	var good_idx := int(_good.get("good_index", -1))
	if good_idx < 0:
		return
	if direction == DIR_IMPORT:
		_import_bp = -1
	else:
		_export_bp = -1
	_sync_direction(direction)
	tariff_requested.emit(good_idx, direction, -1, btn)
	set_status("已恢复默认，次日生效")


func _sync_direction(direction: int) -> void:
	var ctrl := _import_ctrl if direction == DIR_IMPORT else _export_ctrl
	var current_bp := _import_bp if direction == DIR_IMPORT else _export_bp
	var default_bp := _default_import_bp if direction == DIR_IMPORT else _default_export_bp
	var good_idx := int(_good.get("good_index", -1))
	var disabled := not _can_tariff or good_idx < 0
	var slider := ctrl.slider as HSlider
	var reset_btn := ctrl.reset as Button
	_syncing = true
	slider.value = float(default_bp if current_bp == -1 else current_bp) / 100.0
	_syncing = false
	slider.editable = not disabled
	slider.tooltip_text = _block_tip if disabled else "拖动调整倍率（-200% 补贴至 500% 五倍关税）"
	reset_btn.disabled = disabled or current_bp == -1
	_refresh_direction_labels(direction)


func _refresh_direction_labels(direction: int) -> void:
	var ctrl := _import_ctrl if direction == DIR_IMPORT else _export_ctrl
	var current_bp := _import_bp if direction == DIR_IMPORT else _export_bp
	var base_bp := _base_import_bp if direction == DIR_IMPORT else _base_export_bp
	var default_bp := _default_import_bp if direction == DIR_IMPORT else _default_export_bp
	var tax_name := "进口税" if direction == DIR_IMPORT else "出口税"
	var eff_mult := default_bp if current_bp == -1 else current_bp
	var val_lbl := ctrl.value as Label
	var note_lbl := ctrl.note as Label
	var reset_btn := ctrl.reset as Button
	reset_btn.disabled = not _can_tariff or int(_good.get("good_index", -1)) < 0 or current_bp == -1
	if current_bp == -1:
		val_lbl.text = "默认 (%s)" % _mult_label(default_bp)
		val_lbl.remove_theme_color_override("font_color")
	else:
		val_lbl.text = _mult_label(current_bp)
		if current_bp <= 5000:
			val_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		elif current_bp >= 20000:
			val_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		else:
			val_lbl.remove_theme_color_override("font_color")
	if not _can_tariff:
		note_lbl.text = _block_tip
		return
	var prefix := "跟随整国默认 · " if current_bp == -1 else "单品覆盖 · "
	if eff_mult < 0:
		var ref_bp := 1000 if base_bp <= 0 else base_bp
		var sub_bp := roundi(ref_bp * float(-eff_mult) / 10000.0)
		var sub_name := "进口补贴" if direction == DIR_IMPORT else "出口补贴"
		note_lbl.text = "%s实际%s %s（国库补贴）" % [prefix, sub_name, DiplomacyProjection.percent(sub_bp)]
	elif base_bp == 0:
		note_lbl.text = "本国未征%s，正倍率无效；拖至负值可发放补贴" % tax_name
	elif base_bp > 0:
		var actual := roundi(base_bp * float(eff_mult) / 10000.0)
		note_lbl.text = "%s实际%s %s（基础 %s）" % [prefix, tax_name, DiplomacyProjection.percent(actual), DiplomacyProjection.percent(base_bp)]
	else:
		note_lbl.text = "当前倍率：%s" % _mult_label(eff_mult)


static func _mult_label(bp: int) -> String:
	if bp < 0:
		return "补贴 %d%%" % absi(bp / 100)
	if bp == 0:
		return "免税 0%"
	return "%d%%" % (bp / 100)


static func _price_text(value: float) -> String:
	if value >= 100.0:
		return "%.0f" % value
	if value >= 10.0:
		return "%.1f" % value
	return "%.2f" % value


static func _pct_text(pct: float) -> String:
	var rounded := roundi(pct)
	return "+%d%%" % rounded if rounded > 0 else "%d%%" % rounded
