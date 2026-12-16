extends Control

## 触摸档的「游戏内数字键盘」——代替系统输入法。
##
## 为什么要自己造（真机反馈）：
##   点税率那一格会弹出安卓软键盘。软键盘加候选栏在横屏下占掉接近半屏，
##   而税率一行只有 30 设计像素高（≈13dp），被顶到键盘边缘之后
##   既看不见自己正在改哪个数字，也看不见隔壁那条税率；手指还要在
##   「输入框—键盘—确认」之间来回换位置。
##
## 现在整件事留在这张纸片里：按键 112×86 设计像素（≈56×43dp，按 1 设计像素 = 0.5dp
## 的既有标定），数值、单位、步进、口径、确认同屏，弹窗不因键盘而位移。
##
## 交互约定：
##   · 点纸片外、按 ESC / 安卓返回 = 取消，不改任何值（非破坏性）；
##   · 只有「确定」才提交，提交仍走宿主原有的解析 + 次日生效链路；
##   · 口径（% / 定额）也在这张纸片上切，跟着「确定」一起提交 ——
##     取消不会给存档留下半个「归零」状态；
##   · 显示口径按钮时，可用键盘 % 切换。
##   · 小数点由 allow_decimal 控制（税率支持小数输入，纯人数/期数等场景默认关闭）。
##
## 不写 class_name：新脚本未进 global_script_class_cache 时裸类名编译会失败
## （同 mobile_ui_scaling.gd 的注释），统一由调用方 preload。

## 提交时把口径一起带出去：宿主据此换解析方式，不必先落一次「归零」命令。
signal submitted(text: String, mode: int)
signal dismissed()

const MODE_PERCENT := 0
const MODE_ABSOLUTE := 1
## 百分比和定额共用的输入长度。
const MAX_TEXT_LEN := 14

var _suffix := ""
var _hint := ""
var _allow_negative := true
var _allow_decimal := false
var _show_modes := false
var _mode := MODE_PERCENT
var _text := ""
var _open := false
@onready var _paper: PanelContainer = get_node_or_null("Center/Paper") as PanelContainer
@onready var _scroll: ScrollContainer = get_node_or_null("%PadScroll") as ScrollContainer
@onready var _value_label: Label = %Value
@onready var _unit_label: Label = %Unit
@onready var _hint_label: Label = %Hint
@onready var _mode_row: Control = %Modes
@onready var _money_icon: TextureRect = %MoneyIcon
@onready var _mode_keys: Dictionary = {int(MODE_PERCENT): %Percent, int(MODE_ABSOLUTE): %Absolute}
@onready var _subsidy_key: Button = get_node_or_null("%Subsidy") as Button
@onready var _decimal_key: Button = get_node_or_null("%Decimal") as Button
@onready var _confirm_key: Button = %Confirm


func _ready() -> void:
	var numeral := UITokens.dossier_font("numeral")
	_value_label.add_theme_font_override("font", numeral)
	_unit_label.add_theme_font_override("font", numeral)
	MoneyDisplay.apply_icon(_money_icon, 26)
	resized.connect(_fit_viewport)
	_fit_viewport()


## ---------------------------------------------------------------- 对外

## config: title / suffix / value / hint / mode / show_modes / allow_negative / allow_decimal
func open(config: Dictionary) -> void:
	%Title.text = String(config.get("title", "调整数值"))
	_suffix = String(config.get("suffix", ""))
	_hint = String(config.get("hint", ""))
	_mode = int(config.get("mode", MODE_PERCENT))
	_show_modes = bool(config.get("show_modes", _mode != MODE_PERCENT))
	_allow_negative = bool(config.get("allow_negative", true))
	_allow_decimal = bool(config.get("allow_decimal", false))
	_text = String(config.get("value", "")).strip_edges()
	_refresh()
	_open = true
	visible = true
	move_to_front()
	_fit_viewport()
	if _scroll != null:
		_scroll.scroll_vertical = 0
	if is_inside_tree():
		grab_focus()
	if UIAnimation.reduced_motion():
		modulate = Color.WHITE
	else:
		modulate = Color(1.0, 1.0, 1.0, 0.0)
		UIAnimation.tween_modulate(self, Color.WHITE, UITokens.ANIM_FAST)


func _fit_viewport() -> void:
	if _paper == null or _scroll == null:
		return
	var host_size := size if size.x > 1.0 and size.y > 1.0 else ViewportProfile.safe_size_for(self)
	var tight := host_size.x < 420.0
	var pad_margin := _paper.get_node_or_null("Margin") as MarginContainer
	var h_margin := 10 if tight else 18
	if pad_margin != null:
		pad_margin.add_theme_constant_override("margin_left", h_margin)
		pad_margin.add_theme_constant_override("margin_right", h_margin)
	var sep := 5 if tight else 8
	for box_path in ["Column/Steps", "Column/Body", "Column/Body/Digits/Bottom"]:
		var box := _scroll.get_node_or_null(box_path) as BoxContainer
		if box != null:
			box.add_theme_constant_override("separation", sep)
	var grid := _scroll.get_node_or_null("Column/Body/Digits/Grid") as GridContainer
	if grid != null:
		grid.add_theme_constant_override("h_separation", sep)
		grid.add_theme_constant_override("v_separation", sep)
	var max_w := clampf(host_size.x - 16.0, minf(260.0, host_size.x - 12.0), 520.0)
	var max_h := maxf(240.0, host_size.y - 24.0)
	var chrome := float(h_margin * 2) + 20.0
	_scroll.custom_minimum_size = Vector2(maxf(200.0, minf(464.0, max_w - chrome)), minf(520.0, max_h - 48.0))


## 宿主切换口径之后回读：量纲变了，值会归零、单位会换（% ↔ 金币）。
func set_value(text: String, suffix: String, mode: int) -> void:
	_text = text.strip_edges()
	_suffix = suffix
	_mode = mode
	_refresh()


func close() -> void:
	_open = false
	visible = false
	_text = ""


func is_open() -> bool:
	return _open


## ---------------------------------------------------------------- 输入

func _gui_input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed("ui_cancel"):
		_dismiss()
		accept_event()
		return
	var key := event as InputEventKey
	if key != null and _handle_key(key):
		accept_event()


## 安卓返回键 / 手柄 B 走 player_cancel，不一定落在有焦点的控件上，所以补一道。
func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed("ui_cancel") \
			or (InputMap.has_action(&"player_cancel") \
				and event.is_action_pressed(&"player_cancel")):
		_dismiss()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key != null and _handle_key(key):
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _open:
		var stack_script := preload("res://scripts/ui/ui_screen_stack.gd")
		if stack_script.consume_go_back():
			_dismiss()


func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	if _show_modes and key.unicode == KEY_PERCENT:
		_request_mode(MODE_ABSOLUTE if _mode == MODE_PERCENT else MODE_PERCENT)
		return true
	match key.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_confirm()
		KEY_BACKSPACE:
			_backspace()
		KEY_MINUS, KEY_KP_SUBTRACT:
			_toggle_sign()
		KEY_PERIOD, KEY_KP_PERIOD:
			if _allow_decimal:
				_push_decimal()
			else:
				return false
		_:
			var typed := String.chr(key.unicode)
			if typed.length() != 1 or typed < "0" or typed > "9":
				return false
			_push_digit(typed)
	return true


func _on_dim_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
		_dismiss()


func _on_cancel_pressed() -> void:
	_dismiss()


## 换口径就是换量纲：12% 和 12 金币不是一回事，先把数量归零让玩家重新输。
func _request_mode(mode: int) -> void:
	if mode == _mode:
		return
	_mode = mode
	_text = "0"
	_refresh()


func _push_digit(digit: String) -> void:
	if _text.length() >= MAX_TEXT_LEN:
		return
	if _text == "0":
		_text = digit
	elif _text == "-0":
		_text = "-" + digit
	else:
		_text += digit
	_refresh()


func _push_decimal() -> void:
	if not _allow_decimal or _text.length() >= MAX_TEXT_LEN or _text.contains("."):
		return
	if _text.is_empty() or _text == "-":
		_text += "0."
	else:
		_text += "."
	_refresh()


func _toggle_sign() -> void:
	if not _allow_negative:
		return
	if _text.is_empty():
		_text = "0"
	if _text.begins_with("-"):
		_text = _text.substr(1)
	else:
		_text = "-" + _text
	_refresh()


func _backspace() -> void:
	if _text.is_empty():
		return
	_text = _text.substr(0, _text.length() - 1)
	_refresh()


func _clear() -> void:
	_text = ""
	_refresh()


func _step(delta: int) -> void:
	var current := _text.to_float() if _is_numeric(_text) else 0.0
	var next := current + float(delta)
	if not _allow_negative:
		next = maxf(next, 0.0)
	_text = _format_number(next)
	_refresh()


func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return "%d" % int(roundf(value))
	var shown := "%.2f" % value
	return shown.trim_suffix("0").trim_suffix(".")


func _is_numeric(text: String) -> bool:
	var trimmed := text.strip_edges()
	return trimmed.is_valid_int() or trimmed.is_valid_float()


func _refresh() -> void:
	if _value_label == null:
		return
	var absolute := _mode == MODE_ABSOLUTE
	_value_label.text = _text if not _text.is_empty() else "0"
	# 仅在百分比/定额切换模式下缺省显示 "%"；纯数量输入（人口/兵力/赔款）按传入 suffix 显示。
	var resolved_unit := "" if absolute else (_suffix if not _suffix.is_empty() else ("%" if _show_modes else ""))
	_unit_label.text = resolved_unit
	_unit_label.visible = not absolute and not resolved_unit.is_empty()
	_money_icon.visible = absolute
	_mode_row.visible = _show_modes
	if _subsidy_key != null:
		_subsidy_key.visible = _allow_negative
	if _decimal_key != null:
		_decimal_key.visible = _allow_decimal
	# 定额档不显示「国家默认 10%」：那是百分比口径的参照，和金币数量同屏会被读成一个量纲。
	_hint_label.text = "" if absolute else _hint
	_hint_label.visible = not absolute and not _hint.is_empty()
	for mode in _mode_keys.keys():
		var key := _mode_keys[mode] as Button
		var active := int(mode) == _mode
		key.theme_type_variation = &"PKPrimaryButton" if active else &"PKIconButton"
	if _confirm_key != null:
		_confirm_key.disabled = not _is_numeric(_text)


## ---------------------------------------------------------------- 提交

func _confirm() -> void:
	if not _is_numeric(_text):
		return
	var result := _text
	var mode := _mode
	_text = ""
	_open = false
	visible = false
	submitted.emit(result, mode)


func _dismiss() -> void:
	if not _open:
		return
	_text = ""
	_open = false
	visible = false
	dismissed.emit()
