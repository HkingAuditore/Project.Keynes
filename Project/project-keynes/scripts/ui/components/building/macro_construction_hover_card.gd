class_name MacroConstructionHoverCard
extends PanelContainer

## 宏观建造模式下的鼠标跟随建造浮卡（所见即所得：造价 + 人力/储量 + 左键建造/不可建原因）。

const MoneyIconScene := preload("res://scenes/ui/money_icon.tscn")
const MONEY_SCALE := 10000.0
const CURSOR_OFFSET := Vector2(18.0, 18.0)

var _title_label: Label
var _cost_row: HBoxContainer
var _cost_icon: TextureRect
var _cost_label: Label
var _meta_label: Label
var _action_label: Label


func _init() -> void:
	visible = false
	top_level = true
	z_index = 45
	theme_type_variation = &"PKPaperCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	add_child(margin)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 10)
	box.add_child(header)

	_title_label = Label.new()
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_title_label.add_theme_font_size_override("font_size", 14)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_cost_row = HBoxContainer.new()
	_cost_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost_row.add_theme_constant_override("separation", 3)
	_cost_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_cost_row)

	_cost_icon = MoneyIconScene.instantiate() as TextureRect
	_cost_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MoneyDisplay.apply_icon(_cost_icon, 13)
	_cost_row.add_child(_cost_icon)

	_cost_label = Label.new()
	_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_cost_label.add_theme_font_size_override("font_size", 13)
	_cost_row.add_child(_cost_label)

	_meta_label = Label.new()
	_meta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meta_label.add_theme_font_size_override("font_size", 12)
	_meta_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	box.add_child(_meta_label)

	_action_label = Label.new()
	_action_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_action_label.add_theme_font_size_override("font_size", 12)
	box.add_child(_action_label)


func show_for_entry(entry: Dictionary, count: int, reason_text: String = "") -> void:
	if entry.is_empty():
		hide_card()
		return
	var cell_name := String(entry.get("cell_name", ""))
	var dname := String(entry.get("district_name", ""))
	_title_label.text = "%s%s" % [cell_name, (" · %s" % dname) if not dname.is_empty() else ""]

	var eligible := bool(entry.get("eligible", false))
	var cost_gold := float(entry.get("cash_required", 0)) / MONEY_SCALE
	if eligible:
		_cost_row.visible = true
		_cost_icon.visible = cost_gold > 0.0
		_cost_label.text = UITokens.format_compact_number_cn(cost_gold) if cost_gold > 0.0 else "免费"
		var existing := int(entry.get("existing_count", 0))
		var labor := int(entry.get("free_labor", 0))
		var reserve := int(entry.get("resource_reserve", 0))
		var parts := PackedStringArray([
			"已有 %d" % existing,
			"失业 %s人" % UITokens.format_compact_number_cn(labor, 0),
		])
		if reserve > 0:
			parts.append("储量 %s" % UITokens.format_compact_number_cn(reserve))
		_meta_label.text = "  ·  ".join(parts)
		_meta_label.visible = true
		_action_label.text = "左键建造 ×%d" % maxi(1, count)
		_action_label.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	else:
		_cost_row.visible = false
		_meta_label.visible = false
		_action_label.text = reason_text if not reason_text.is_empty() else "当前不可建造"
		_action_label.add_theme_color_override("font_color", UITokens.DOSSIER_UMBER)

	visible = true
	set_process(true)
	reset_size()
	_sync_to_mouse()


func hide_card() -> void:
	visible = false
	set_process(false)


func _process(_delta: float) -> void:
	if not visible:
		set_process(false)
		return
	_sync_to_mouse()


func _sync_to_mouse() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var mouse := vp.get_mouse_position()
	var vp_size := vp.get_visible_rect().size
	var card_size := get_combined_minimum_size()
	var pos := mouse + CURSOR_OFFSET
	if pos.x + card_size.x > vp_size.x - 12.0:
		pos.x = mouse.x - card_size.x - 14.0
	if pos.y + card_size.y > vp_size.y - 12.0:
		pos.y = mouse.y - card_size.y - 14.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_size.x - card_size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - card_size.y - 8.0))
	global_position = pos
