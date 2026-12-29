extends PanelContainer
class_name BuildingOptionRow

## 产业卡展示本地经营数据，完整建材报价和配方由悬浮详情承载。
## 折叠组卡（档位卡 / 多变体作物选项）使用右侧竖向展开拉手（▶ / ◀）向右展开，
## 底部不再复用建造按钮；单变体的作物选项仍然直接建造。
##
## 触摸档只在轻点卡片内容时打开报价详情，底部操作区和展开拉手各自处理点击。

signal build_requested(building_id: StringName)
signal macro_pick_requested(building_id: StringName, building_name: String)
signal demolition_requested(building_id: StringName, owner: int)
signal hover_started(row: Dictionary, source: Control)
signal hover_ended()
signal fold_toggled(action: Dictionary)

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const TouchInspectable := preload("res://scripts/ui/components/touch_inspectable.gd")
const CASH_FONT_SIZE := 15
const TOUCH_TAP_SLOP := 12.0

var building_id := ""
var _row_data: Dictionary = {}
var _fold_action: Dictionary = {}

var _blocked := false
var _pending := false
var _touch_press := false
var _touch_press_pos := Vector2.ZERO
var _card_style: StyleBoxFlat
var _fold_closed_style: StyleBoxFlat
var _fold_open_style: StyleBoxFlat
var _fold_child_style: StyleBoxFlat
var _macro_pick_mode := false

@onready var _icon: IconBadge = $Shell/Row/Summary/Icon
@onready var _name: Label = $Shell/Row/Summary/Name
@onready var _owned_badge: Label = %OwnedBadge
@onready var _meta: Label = $Shell/Row/MetaLine/Meta
@onready var _meta_icon: IconBadge = $Shell/Row/MetaLine/Icon
@onready var _staff: Label = $Shell/Row/StaffLine/Staff
@onready var _staff_icon: IconBadge = $Shell/Row/StaffLine/Icon
@onready var _gauge: ProgressBar = $Shell/Row/StaffLine/Gauge
@onready var _output: Label = $Shell/Row/OutputLine/Output
@onready var _output_icon: IconBadge = $Shell/Row/OutputLine/Icon
@onready var _group_hint: Label = %GroupHint
@onready var _actions: Control = $Shell/Row/Actions
@onready var _cash_row: Control = %BuildButton/Action/CashRow
@onready var _cash_icon: TextureRect = %BuildButton/Action/CashRow/CashIcon
@onready var _cash: Label = %BuildButton/Action/CashRow/Cash
@onready var _build: Button = %BuildButton
@onready var _demolish: Button = $Shell/Row/Actions/Demolish
@onready var _fold_handle: Button = %FoldHandle
@onready var _confirm: Timer = $Confirm


func _ready() -> void:
	if _build.pressed.is_connected(_on_build_pressed):
		return
	_init_card_styles()
	MoneyDisplay.apply_icon(_cash_icon, CASH_FONT_SIZE)
	%BuildButton/Action/Add.set_semantic(&"action.add")
	_build.pressed.connect(_on_build_pressed)
	_build.resized.connect(_fit_price)
	_demolish.pressed.connect(_on_demolish_pressed)
	_fold_handle.pressed.connect(_on_fold_handle_pressed)
	_confirm.timeout.connect(_apply_button_state)
	visibility_changed.connect(_cancel_confirmation)
	_owned_badge.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	_output.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	gui_input.connect(_on_card_gui_input)
	set_process_input(false)
	if TouchUI.is_touch():
		_build.custom_minimum_size = Vector2(72, 44)
		_demolish.custom_minimum_size = Vector2(44, 44)
		_fold_handle.custom_minimum_size = Vector2(32, 0)
		TouchInspectable.bind_disabled_reason(_build, "暂不可建造",
			func() -> String: return String(_row_data.get("reason_text", "")))
	_apply_button_state()


func _init_card_styles() -> void:
	var base := get_theme_stylebox("panel") as StyleBoxFlat
	if base == null:
		return
	_card_style = base
	_fold_closed_style = base.duplicate() as StyleBoxFlat
	_fold_closed_style.bg_color = Color(0.935, 0.875, 0.745, 1.0)
	_fold_closed_style.border_width_right = 2
	_fold_closed_style.border_color = Color(0.24, 0.45, 0.37, 0.78)
	_fold_open_style = base.duplicate() as StyleBoxFlat
	_fold_open_style.bg_color = Color(0.918, 0.945, 0.908, 1.0)
	_fold_open_style.border_width_left = 2
	_fold_open_style.border_color = Color(0.18, 0.46, 0.35, 0.82)
	_fold_child_style = base.duplicate() as StyleBoxFlat
	_fold_child_style.bg_color = Color(0.958, 0.945, 0.882, 1.0)
	_fold_child_style.border_width_left = 3
	_fold_child_style.border_color = Color(0.22, 0.48, 0.38, 0.68)


func set_row(row: Dictionary, pending: bool = false) -> void:
	if _build == null:
		_ready()
	if building_id != String(row.get("building_id", "")) or int(row.get("existing_count", 0)) <= 0 or \
			_row_data.get("demolition_owner", -1) != row.get("demolition_owner", -1) or \
			_row_data.get("military_index", -1) != row.get("military_index", -1) or \
			bool(_row_data.get("can_demolish", false)) != bool(row.get("can_demolish", false)) or \
			int(_row_data.get("build_count", 1)) != int(row.get("build_count", 1)):
		_confirm.stop()
	_row_data = row.duplicate(true)
	building_id = String(row.get("building_id", ""))
	_fold_action = row.get("fold_action", {}) if row.has("fold_action") else {}
	_blocked = not bool(row.get("eligible", false)) and not _is_group()
	_pending = pending and not _is_group()
	_icon.set_semantic(StringName(row.get("icon", &"economy.building")),
		UITokens.DOSSIER_UMBER if _blocked else UITokens.DOSSIER_INK_SOFT)
	_name.text = String(row.get("name", "建筑"))
	_name.tooltip_text = _name.text
	if _owned_badge != null:
		var owned_text := owned_badge_text(row)
		_owned_badge.text = owned_text
		_owned_badge.visible = not owned_text.is_empty()
		if _owned_badge.visible:
			_owned_badge.tooltip_text = count_detail(row)
	_apply_staff(row)
	_apply_output(row)
	_apply_status(row)
	_apply_group_hint(row)
	_apply_card_style()
	_cash.text = String(row.get("cash_text", ""))
	_demolish.visible = not _is_group() and int(row.get("existing_count", 0)) > 0 \
		and (row.has("demolition_owner") or (row.has("military_index") and bool(row.get("can_demolish", false))))
	_demolish.tooltip_text = _demolish_tooltip_text()
	_build.tooltip_text = String(row.get("reason_text", "")) if _blocked else _build_tooltip_text()
	if TouchUI.is_touch():
		_build.tooltip_text = ""
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _is_group() else Control.CURSOR_ARROW
	_apply_button_state()


func _apply_card_style() -> void:
	if _card_style == null:
		return
	if _is_group():
		var opened := bool(_fold_action.get("expanded", false))
		add_theme_stylebox_override("panel", _fold_open_style if opened else _fold_closed_style)
	elif _is_fold_child():
		add_theme_stylebox_override("panel", _fold_child_style)
	else:
		add_theme_stylebox_override("panel", _card_style)


func _apply_staff(row: Dictionary) -> void:
	if _is_group():
		_staff.get_parent().visible = false
		return
	var required := int(row.get("required", 0))
	var filled := int(row.get("filled", 0))
	_gauge.visible = required > 0
	_gauge.max_value = maxi(1, required)
	_gauge.value = filled
	var days := int(row.get("days", 0))
	_staff_icon.set_semantic(&"population.crowd" if required > 0 else &"system.calendar")
	_staff.text = "%s/%s" % [UITokens.format_compact_number_cn(filled, 0),
		UITokens.format_compact_number_cn(required, 0)] if required > 0 else "%d 天" % days
	_staff.get_parent().visible = required > 0 or days > 0


func _apply_output(row: Dictionary) -> void:
	if _is_group():
		var kind := String(_fold_action.get("kind", ""))
		var crop_count := int(_fold_action.get("crop_count", 0))
		var variant_count := int(_fold_action.get("variant_count", 0))
		_output_icon.set_semantic(&"economy.building")
		if kind == "toggle_rank":
			_output.text = "%d 种作物" % crop_count if crop_count > 1 else "%d 种做法" % variant_count
		elif kind == "toggle_crop" or kind == "toggle_chain":
			_output.text = "%d 种做法" % variant_count
		else:
			_output.text = ""
		_output.get_parent().visible = not _output.text.is_empty()
		return
	var outputs: Array = row.get("preview", {}).get("outputs", [])
	_output.text = ""
	if not outputs.is_empty():
		var output: Dictionary = outputs[0]
		_output_icon.set_semantic(output.get("icon", &"metric.goods"))
		if row.has("daily_output"):
			if outputs.size() > 1:
				_output_icon.set_semantic(&"metric.goods")
			_output.text = "+%s/日" % row.daily_output
		else:
			_output.text = String(output.get("text", "")).replace(" 单位", "")
			if outputs.size() > 1:
				_output.text += " …"
	elif row.has("role_label"):
		_output_icon.set_semantic(&"economy.building")
		_output.text = String(row.role_label)
	_output.get_parent().visible = not _output.text.is_empty()


func _apply_status(row: Dictionary) -> void:
	if _is_group():
		var fold: Dictionary = row.get("fold", {})
		var eligible_count := int(fold.get("eligible_count", 1 if bool(row.get("eligible", false)) else 0))
		var variant_count := int(fold.get("variant_count", int(_fold_action.get("variant_count", 0))))
		if variant_count > 0:
			_meta_icon.set_semantic(&"status.warning" if eligible_count <= 0 else &"metric.goods")
			_meta.text = "%d/%d 可建" % [eligible_count, variant_count] if eligible_count > 0 else "暂不可建"
			_meta.get_parent().visible = true
			_meta.add_theme_color_override("font_color",
				UITokens.DOSSIER_OXBLOOD if eligible_count <= 0 else UITokens.DOSSIER_VERDIGRIS)
		else:
			_meta.get_parent().visible = false
		return
	_meta.text = String(row.get("output_market_hint", ""))
	_meta_icon.set_semantic(&"metric.goods")
	if _blocked or row.has("alert"):
		_meta_icon.set_semantic(&"status.warning")
		_meta.text = String(row.get("alert", row.get("reason_text", "")))
	elif row.has("profit_text"):
		_meta_icon.set_semantic(&"metric.treasury")
		_meta.text = ("+" if int(row.profit) > 0 else "") + String(row.profit_text)
	elif _meta.text.is_empty():
		var materials: Array = row.get("material_status", [])
		if not materials.is_empty():
			_meta_icon.set_semantic(materials[0].get("icon", &"metric.goods"))
			_meta.text = String(materials[0].get("text", "")).replace(" 单位", "")
			if materials.size() > 1:
				_meta.text += " …"
	_meta.get_parent().visible = not _meta.text.is_empty()
	var risk := _blocked or row.has("alert") or int(row.get("profit", 0)) < 0
	_meta.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD if risk else UITokens.DOSSIER_VERDIGRIS)


func _apply_group_hint(row: Dictionary) -> void:
	if not _is_group():
		var target := String(row.get("upgrade_target_name", ""))
		if bool(row.get("obsolete", false)) and int(row.get("existing_count", 0)) > 0 \
				and not target.is_empty():
			_group_hint.text = "可升 %s" % target
			_group_hint.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS)
			_group_hint.visible = true
		else:
			_group_hint.visible = false
			_group_hint.text = ""
		return
	var opened := bool(_fold_action.get("expanded", false))
	if opened:
		_group_hint.text = "已展开"
		_group_hint.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	else:
		var fold: Dictionary = row.get("fold", {})
		var custom_hint := String(fold.get("hint_text", ""))
		if not custom_hint.is_empty():
			_group_hint.text = custom_hint
			var tone := String(fold.get("hint_tone", "muted"))
			var color := UITokens.DOSSIER_OXBLOOD if tone == "risk" else \
				(UITokens.DOSSIER_BRASS if tone == "warn" else UITokens.DOSSIER_INK_MUTED)
			_group_hint.add_theme_color_override("font_color", color)
		else:
			var labels: PackedStringArray = fold.get("crop_labels", PackedStringArray())
			_group_hint.text = " · ".join(labels) if not labels.is_empty() else "向右展开"
			_group_hint.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	_group_hint.visible = true


func set_pending(pending: bool) -> void:
	if _pending == pending:
		return
	_pending = pending
	_apply_button_state()


func is_pending() -> bool:
	return _pending


static func owned_badge_text(row: Dictionary) -> String:
	var total := int(row.get("existing_count", 0)) + int(row.get("pending_count", 0)) + int(row.get("ordered_count", 0))
	return "×%d" % total if total > 0 else ""


static func count_detail(row: Dictionary) -> String:
	var parts := PackedStringArray()
	for key in ["existing_count", "pending_count", "ordered_count"]:
		var count := int(row.get(key, 0))
		if count > 0:
			var label: String = {"existing_count": "已建", "pending_count": "在建", "ordered_count": "计划"}[key]
			parts.append("%s %d" % [label, count])
	return " · ".join(parts)


func _fold_tooltip_text() -> String:
	if _fold_action.is_empty():
		return ""
	var opened := bool(_fold_action.get("expanded", false))
	var kind := String(_fold_action.get("kind", ""))
	if opened:
		return "收起%s" % _name.text
	if kind == "toggle_rank":
		return "向右展开%s（%d 种作物）" % [_name.text, int(_fold_action.get("crop_count", 0))]
	if kind == "toggle_crop" or kind == "toggle_chain":
		return "向右展开%s（%d 种做法）" % [_name.text, int(_fold_action.get("variant_count", 1))]
	return "展开%s" % _name.text


func _build_tooltip_text() -> String:
	return "建造 %d 座%s" % [int(_row_data.get("build_count", 1)), _name.text]


func _is_military() -> bool:
	return _row_data.has("military_index")


func _demolish_count() -> int:
	var existing := int(_row_data.get("existing_count", 0))
	if existing <= 0:
		return 0
	return mini(maxi(1, int(_row_data.get("build_count", 1))), existing)


func _demolish_tooltip_text() -> String:
	if _is_military():
		var count := maxi(1, _demolish_count())
		return "拆除 %d 座%s（不返还建材）" % [count, _name.text] if count > 1 else "拆除一座%s（不返还建材）" % _name.text
	if int(_row_data.get("demolition_owner", -1)) < 0:
		return "请在建筑档案中选择业主后拆除"
	var count := maxi(1, _demolish_count())
	return "拆除 %d 座%s" % [count, _name.text] if count > 1 else "拆除一座%s" % _name.text


func _is_group() -> bool:
	return not _fold_action.is_empty() and not _fold_action.get("single_variant", false)


func _is_fold_child() -> bool:
	if _is_group():
		return false
	var fold: Dictionary = _row_data.get("fold", {}) if _row_data.has("fold") else {}
	if String(fold.get("kind", "")) == "crop_option":
		return true
	var member: Variant = _row_data.get("fold_member", {})
	return member is Dictionary and not (member as Dictionary).is_empty()


func _cancel_confirmation() -> void:
	_confirm.stop()
	_apply_button_state()


func _on_demolish_pressed() -> void:
	if _demolish.disabled or not _demolish.is_visible_in_tree():
		return
	if _confirm.is_stopped():
		_confirm.start()
		_apply_button_state()
		return
	_confirm.stop()
	set_pending(true)
	demolition_requested.emit(StringName(building_id), -1 if _is_military() else int(_row_data.demolition_owner))


func _on_fold_handle_pressed() -> void:
	if _is_group():
		fold_toggled.emit(_fold_action)


func _apply_button_state() -> void:
	if _build == null:
		return
	var is_group := _is_group()
	_actions.visible = not is_group
	_fold_handle.visible = is_group
	if is_group:
		var opened := bool(_fold_action.get("expanded", false))
		_fold_handle.text = "◀" if opened else "▶"
		_fold_handle.tooltip_text = _fold_tooltip_text()
		_fold_handle.accessibility_name = _fold_handle.tooltip_text
		return
	_build.text = ""
	var is_military := int(_row_data.get("military_index", -1)) >= 0
	var macro_pickable := _macro_pick_mode and not is_group and not is_military and not building_id.is_empty()
	_build.disabled = false if macro_pickable else (_blocked or _pending or _row_data.get("quote_stale", false))
	_cash_row.visible = not macro_pickable and int(_row_data.get("cash_required", 0)) > 0
	%BuildButton/Action.visible = true
	%BuildButton/Action.modulate = Color(1, 1, 1, 1.0 if macro_pickable else (0.72 if _blocked else 1.0))
	_build.accessibility_name = "选择「%s」在地图上连续建造" % String(_row_data.get("name", building_id)) if macro_pickable else _build_tooltip_text()
	_cash.add_theme_color_override("font_color", _build.get_theme_color("font_disabled_color" if (_blocked and not macro_pickable) else "font_color"))
	var ambiguous := (not _is_military()) and int(_row_data.get("demolition_owner", -1)) < 0
	_demolish.disabled = ambiguous or _pending or bool(_row_data.get("quote_stale", false))
	var confirming := not _confirm.is_stopped()
	var confirm_count := maxi(1, _demolish_count())
	var confirm_text := "确认拆×%d" % confirm_count if confirm_count > 1 else "确认拆除"
	_demolish.text = confirm_text if confirming else "−"
	_demolish.accessibility_name = confirm_text if confirming else _demolish.tooltip_text
	_build.visible = not confirming
	_demolish.size_flags_horizontal = Control.SIZE_EXPAND_FILL if confirming else Control.SIZE_FILL
	_demolish.add_theme_font_size_override("font_size", 14 if confirming else 20)
	_fit_price()


func _fit_price() -> void:
	var add := %BuildButton/Action/Add as Control
	if not _cash_row.visible or _build.size.x <= 0:
		add.show()
		return
	var font := _cash.get_theme_font("font")
	var width := font.get_string_size(_cash.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	var budget := _build.size.x - _cash_icon.custom_minimum_size.x - 10.0
	add.visible = width + 19.0 <= budget
	if add.visible:
		budget -= 19.0
	_cash.add_theme_font_size_override("font_size", clampi(floori(17.0 * budget / maxf(width, 1.0)), 11, 17))


func set_macro_pick_mode(enabled: bool) -> void:
	if _macro_pick_mode == enabled:
		return
	_macro_pick_mode = enabled
	_apply_button_state()


func _on_build_pressed() -> void:
	if _is_group():
		fold_toggled.emit(_fold_action)
		return
	if _macro_pick_mode and not building_id.is_empty() and int(_row_data.get("military_index", -1)) < 0:
		hover_ended.emit()
		macro_pick_requested.emit(StringName(building_id), String(_row_data.get("name", building_id)))
		return
	if _pending or not _confirm.is_stopped():
		return
	if _build.disabled or building_id.is_empty():
		return
	_confirm.stop()
	if TouchUI.is_touch():
		_touch_press = false
		hover_ended.emit()
	set_pending(true)
	build_requested.emit(StringName(building_id))


func _on_mouse_entered() -> void:
	if TouchUI.is_touch():
		# 触摸档没有真悬停：手指拖动经过列表也会触发 enter，卡片只由按下那一路驱动。
		return
	if not _row_data.is_empty():
		hover_started.emit(_row_data, self)


func _on_mouse_exited() -> void:
	if TouchUI.is_touch():
		# 触摸档抬手不发 exit，详情由轻点切换。
		return
	hover_ended.emit()


func _on_card_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if _macro_pick_mode and not mb.pressed and not _is_group() \
			and not building_id.is_empty() and int(_row_data.get("military_index", -1)) < 0:
		hover_ended.emit()
		macro_pick_requested.emit(StringName(building_id), String(_row_data.get("name", building_id)))
		return
	if TouchUI.is_touch():
		# 滚动区允许按钮事件向上冒泡，只有卡片内容的轻点才能打开报价。
		var point := get_global_transform() * mb.position
		if (_actions.visible and _actions.get_global_rect().has_point(point)) or \
				(_fold_handle.visible and _fold_handle.get_global_rect().has_point(point)):
			_touch_press = false
			return
		if mb.pressed:
			_touch_press = true
			_touch_press_pos = mb.position
			return
		if not _touch_press:
			return
		_touch_press = false
		if mb.position.distance_to(_touch_press_pos) <= TOUCH_TAP_SLOP and not _row_data.is_empty():
			hover_started.emit(_row_data, self)
		return
	if _is_group() and mb.pressed:
		accept_event()
		fold_toggled.emit(_fold_action)
