extends PanelContainer
class_name DiplomacyGoodTariffPopup

## 点击商品后弹出的二级面板：展示该物资行情，并分别调整对该国此物资的进口税与出口税倍率。

signal tariff_requested(good_index: int, direction: int, mult_bp: int, source: Control)
signal closed

const IconBadgeScene = preload("res://scenes/ui/icon_badge.tscn")
const PaperRule = preload("res://scripts/ui/components/military/military_paper_rule.gd")

const DIR_IMPORT := 1
const DIR_EXPORT := 2
const RATES := [
	[-1, "默认"],
	[0, "免税"],
	[5000, "减半"],
	[10000, "原税"],
	[20000, "加倍"],
	[30000, "三倍"],
	[50000, "五倍"],
]

var _good: Dictionary = {}
var _import_bp := -1
var _export_bp := -1
var _can_tariff := false
var _block_tip := ""
var _return_focus: Control = null

var _icon: IconBadge
var _title: Label
var _subtitle: Label
var _facts_label: Label
var _import_note: Label
var _export_note: Label
var _import_buttons: Dictionary = {}
var _export_buttons: Dictionary = {}
var _status_label: Label
var _close_button: Button


func _init() -> void:
	visible = false
	z_index = 2
	theme_type_variation = &"PKPaperPopup"
	_build_ui()


func open_for(good: Dictionary, country_name: String, import_override: int, export_override: int,
		base_import_bp: int, base_export_bp: int, default_import_bp: int, default_export_bp: int,
		can_tariff: bool, block_tip: String, source: Control) -> void:
	_good = good
	_import_bp = import_override
	_export_bp = export_override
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

	_sync_group(_import_buttons, _import_bp, _import_note, "进口税", base_import_bp, default_import_bp)
	_sync_group(_export_buttons, _export_bp, _export_note, "出口税", base_export_bp, default_export_bp)

	visible = true
	reset_size()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	UIAnimation.crossfade(self)
	_close_button.grab_focus()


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


func rate_button(direction: int, mult_bp: int) -> Button:
	var group := _import_buttons if direction == DIR_IMPORT else _export_buttons
	return group.get(mult_bp, null) as Button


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
	_facts_label.theme_type_variation = &"PKDossierBody"
	_facts_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_facts_label)

	var r1 := PaperRule.new()
	r1.seed_value = 51
	col.add_child(r1)

	_import_note = _build_direction_section(col, "对该国此物资 · 进口税", DIR_IMPORT, _import_buttons)

	var r2 := PaperRule.new()
	r2.seed_value = 67
	col.add_child(r2)

	_export_note = _build_direction_section(col, "对该国此物资 · 出口税", DIR_EXPORT, _export_buttons)

	_status_label = Label.new()
	_status_label.theme_type_variation = &"PKDossierCaption"
	_status_label.visible = false
	col.add_child(_status_label)


func _build_direction_section(parent: Control, title: String, direction: int, store: Dictionary) -> Label:
	var heading := Label.new()
	heading.theme_type_variation = &"PKDossierKicker"
	heading.text = title
	parent.add_child(heading)

	var row := GridContainer.new()
	row.columns = 7
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	parent.add_child(row)

	for spec in RATES:
		var bp := int(spec[0])
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(54, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.toggle_mode = true
		btn.theme_type_variation = &"PKDossierChip"
		btn.text = String(spec[1])
		btn.pressed.connect(_on_rate_pressed.bind(direction, bp, btn))
		store[bp] = btn
		row.add_child(btn)

	var note := Label.new()
	note.theme_type_variation = &"PKDossierCaption"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(note)
	return note


func _on_rate_pressed(direction: int, mult_bp: int, btn: Button) -> void:
	var good_idx := int(_good.get("good_index", -1))
	if good_idx < 0:
		return
	if direction == DIR_IMPORT:
		_import_bp = mult_bp
		for bp in _import_buttons:
			(_import_buttons[bp] as Button).set_pressed_no_signal(int(bp) == _import_bp)
	else:
		_export_bp = mult_bp
		for bp in _export_buttons:
			(_export_buttons[bp] as Button).set_pressed_no_signal(int(bp) == _export_bp)
	tariff_requested.emit(good_idx, direction, mult_bp, btn)
	set_status("已递交，次日生效")


func _sync_group(store: Dictionary, current_bp: int, note_lbl: Label, tax_name: String,
		base_bp: int, default_bp: int) -> void:
	var good_idx := int(_good.get("good_index", -1))
	var disabled := not _can_tariff or good_idx < 0
	for bp in store:
		var btn := store[bp] as Button
		btn.set_pressed_no_signal(int(bp) == current_bp)
		btn.disabled = disabled
		btn.tooltip_text = _block_tip if disabled else ""
	if not _can_tariff:
		note_lbl.text = _block_tip
		return
	var eff_mult := default_bp if current_bp < 0 else current_bp
	if base_bp == 0:
		note_lbl.text = "本国未征%s，调整倍率当前无效" % tax_name
	elif base_bp > 0:
		var actual := roundi(base_bp * float(eff_mult) / 10000.0)
		var prefix := "跟随整国默认（%s）· " % _mult_text(default_bp) if current_bp < 0 else "单品覆盖（%s）· " % _mult_text(current_bp)
		note_lbl.text = "%s实际%s %s（基础 %s）" % [prefix, tax_name, DiplomacyProjection.percent(actual), DiplomacyProjection.percent(base_bp)]
	else:
		note_lbl.text = "当前倍率：%s" % _mult_text(eff_mult)


static func _mult_text(bp: int) -> String:
	for spec in RATES:
		if int(spec[0]) == bp:
			return String(spec[1])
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
