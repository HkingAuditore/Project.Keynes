extends PanelContainer
class_name BuildingOptionRow

## 产业卡展示本地经营数据，完整建材报价和配方由悬浮详情承载。
## 折叠卡行（档位卡 / 作物选项）额外带 fold_action：按钮变成展开/收起，
## 单变体的作物选项仍然直接建造。
##
## 触摸档（TouchUI.is_touch()）走单独一条路：引擎在抬手时不发 mouse_exited，
## 且同一行连点第二次也不重发 mouse_entered，所以悬停卡必须由「按下/抬手」自己成对驱动
## （见 _start_touch_card / _input）。桌面档下面新增的每个分支都被 is_touch() 挡掉。

signal build_requested(building_id: StringName)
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

@onready var _icon: IconBadge = $Row/Summary/Icon
@onready var _name: Label = $Row/Summary/Name
@onready var _owned_badge: Label = %OwnedBadge
@onready var _meta: Label = $Row/MetaLine/Meta
@onready var _meta_icon: IconBadge = $Row/MetaLine/Icon
@onready var _staff: Label = $Row/StaffLine/Staff
@onready var _staff_icon: IconBadge = $Row/StaffLine/Icon
@onready var _gauge: ProgressBar = $Row/StaffLine/Gauge
@onready var _output: Label = $Row/OutputLine/Output
@onready var _output_icon: IconBadge = $Row/OutputLine/Icon
@onready var _cash_row: Control = %BuildButton/Action/CashRow
@onready var _cash_icon: TextureRect = %BuildButton/Action/CashRow/CashIcon
@onready var _cash: Label = %BuildButton/Action/CashRow/Cash
@onready var _build: Button = %BuildButton
@onready var _demolish: Button = $Row/Actions/Demolish
@onready var _confirm: Timer = $Confirm


func _ready() -> void:
	if _build.pressed.is_connected(_on_build_pressed):
		return
	MoneyDisplay.apply_icon(_cash_icon, CASH_FONT_SIZE)
	%BuildButton/Action/Add.set_semantic(&"action.add")
	_build.pressed.connect(_on_build_pressed)
	_build.resized.connect(_fit_price)
	_demolish.pressed.connect(_on_demolish_pressed)
	_confirm.timeout.connect(_apply_button_state)
	visibility_changed.connect(_cancel_confirmation)
	_owned_badge.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	_output.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	set_process_input(false)
	if TouchUI.is_touch():
		_build.custom_minimum_size = Vector2(72, 44)
		_demolish.custom_minimum_size = Vector2(44, 44)
		gui_input.connect(_on_touch_gui_input)
		TouchInspectable.bind_disabled_reason(_build, "暂不可建造",
			func() -> String: return String(_row_data.get("reason_text", "")))
	_apply_button_state()


func set_row(row: Dictionary, pending: bool = false) -> void:
	if _build == null:
		_ready()
	if building_id != String(row.get("building_id", "")) or int(row.get("existing_count", 0)) <= 0 or \
			_row_data.get("demolition_owner", -1) != row.get("demolition_owner", -1) or \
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
	_cash.text = String(row.get("cash_text", ""))
	_demolish.visible = int(row.get("existing_count", 0)) > 0 and row.has("demolition_owner")
	_demolish.tooltip_text = _demolish_tooltip_text()
	_build.tooltip_text = String(row.get("reason_text", "")) if _blocked else _build_tooltip_text()
	_apply_button_state()


func _apply_staff(row: Dictionary) -> void:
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


## 折叠行用「展开/收起 N 项」，普通行仍是「建造」。单变体的作物选项
## 等同于直接建造，所以不显示展开。
func _button_label() -> String:
	if _fold_action.is_empty():
		return ""
	var kind := String(_fold_action.get("kind", ""))
	var opened := bool(_fold_action.get("expanded", false))
	if kind == "toggle_rank":
		if opened:
			return "收起 ▴"
		return "%d 种作物 ▾" % int(_fold_action.get("crop_count", 0))
	if kind == "toggle_crop":
		if bool(_fold_action.get("single_variant", false)):
			return ""
		if opened:
			return "收起 ▴"
		return "%d 种做法 ▾" % int(_fold_action.get("variant_count", 1))
	return ""


func _build_tooltip_text() -> String:
	if _fold_action.is_empty():
		return "建造 %d 座%s" % [int(_row_data.get("build_count", 1)), _name.text]
	var kind := String(_fold_action.get("kind", ""))
	if kind == "toggle_rank":
		return "展开这一档的作物选项"
	if kind == "toggle_crop" and not bool(_fold_action.get("single_variant", false)):
		return "展开这一作物的具体做法"
	return "建造 %d 座%s" % [int(_row_data.get("build_count", 1)), _name.text]


func _demolish_count() -> int:
	var existing := int(_row_data.get("existing_count", 0))
	return mini(maxi(1, int(_row_data.get("build_count", 1))), existing) if existing > 0 else 0


func _demolish_tooltip_text() -> String:
	if int(_row_data.get("demolition_owner", -1)) < 0:
		return "请在建筑档案中选择业主后拆除"
	var count := maxi(1, _demolish_count())
	return "拆除 %d 座%s" % [count, _name.text] if count > 1 else "拆除一座%s" % _name.text


func _is_group() -> bool:
	return not _fold_action.is_empty() and not _fold_action.get("single_variant", false)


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
	demolition_requested.emit(StringName(building_id), int(_row_data.demolition_owner))


func _apply_button_state() -> void:
	if _build == null:
		return
	_build.text = _button_label()
	_build.disabled = _blocked or _pending or (not _is_group() and _row_data.get("quote_stale", false))
	_cash_row.visible = int(_row_data.get("cash_required", 0)) > 0 and not _is_group()
	%BuildButton/Action.visible = _build.text.is_empty()
	%BuildButton/Action.modulate = Color(1, 1, 1, 0.72 if _blocked else 1.0)
	_build.accessibility_name = _build_tooltip_text()
	_cash.add_theme_color_override("font_color", _build.get_theme_color("font_disabled_color" if _blocked else "font_color"))
	var ambiguous := int(_row_data.get("demolition_owner", -1)) < 0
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


func _on_build_pressed() -> void:
	if _pending or not _confirm.is_stopped():
		return
	if _is_group():
		fold_toggled.emit(_fold_action)
		return
	if _build.disabled or building_id.is_empty():
		return
	_confirm.stop()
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
		# 触摸档抬手根本不发 exit，收卡在 _end_touch_card 那一路。
		return
	hover_ended.emit()


# ───────────────────────────── 触摸档 ─────────────────────────────
# 轻点本行常驻展开/收起旁侧报价详情卡（拖动列表不误触闪烁）。

func _on_touch_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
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
