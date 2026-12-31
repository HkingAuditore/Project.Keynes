extends PanelContainer

## 有代价的操作统一在这里确认：写清后果，再由玩家落印。

signal confirmed

@onready var _title: Label = %ConfirmTitle
@onready var _body: Label = %ConfirmBody
@onready var _accept: Button = %ConfirmAccept
@onready var _cancel: Button = %ConfirmCancel
@onready var _choices: VBoxContainer = %ConfirmChoices
@onready var _margin: MarginContainer = $ConfirmMargin

var _return_focus: Control
var _action := Callable()
var _resize_host: Control = null


func _ready() -> void:
	visible = false
	_bind_resize_host()
	_accept.pressed.connect(func() -> void:
		var action := _action
		close()
		confirmed.emit()
		if action.is_valid():
			action.call())
	_cancel.pressed.connect(close)
	for index in _choices.get_child_count():
		var button := _choices.get_child(index) as Button
		UIAnimation.bind_tactile_button(button)
		button.pressed.connect(func() -> void:
			var action := _action
			close()
			confirmed.emit()
			if action.is_valid():
				action.call(index))
	UIAnimation.bind_tactile_button(_accept)


func _exit_tree() -> void:
	if _resize_host != null and is_instance_valid(_resize_host) and _resize_host.resized.is_connected(_on_host_resized):
		_resize_host.resized.disconnect(_on_host_resized)
	_resize_host = null


func _bind_resize_host() -> void:
	var host := get_parent() as Control
	if host == _resize_host:
		return
	if _resize_host != null and is_instance_valid(_resize_host) and _resize_host.resized.is_connected(_on_host_resized):
		_resize_host.resized.disconnect(_on_host_resized)
	_resize_host = host
	if _resize_host != null and not _resize_host.resized.is_connected(_on_host_resized):
		_resize_host.resized.connect(_on_host_resized)


func _on_host_resized() -> void:
	if visible:
		_fit_popup()


func ask(title: String, lines: PackedStringArray, accept: String, danger: bool, source: Control, action: Callable) -> void:
	_title.text = title
	_body.text = "\n".join(lines)
	_body.visible = not lines.is_empty()
	_choices.visible = false
	_accept.visible = true
	_accept.text = accept
	_accept.theme_type_variation = &"PKSealPrimaryButton" if danger else &"PKPrimaryButton"
	_open(source, action)


## 每项一行：标签在前，代价和收益在后；付不起的不能选。
func choose(title: String, rows: Array, source: Control, action: Callable) -> void:
	_title.text = title
	_body.visible = false
	_accept.visible = false
	_choices.visible = true
	for index in _choices.get_child_count():
		var button := _choices.get_child(index) as Button
		button.visible = index < rows.size()
		if button.visible:
			button.text = "%s　%s" % [rows[index].label, rows[index].note]
			button.disabled = not bool(rows[index].enabled)
			var reason := String(rows[index].get("reason", ""))
			button.tooltip_text = reason if not reason.is_empty() else ("国库不足" if button.disabled else "")
	_open(source, action)


func _open(source: Control, action: Callable) -> void:
	_bind_resize_host()
	_action = action
	_return_focus = source
	visible = true
	%Shade.visible = true
	_fit_popup()
	call_deferred("_fit_popup")
	UIAnimation.crossfade(self)
	_cancel.grab_focus()


func _fit_popup() -> void:
	if not visible:
		return
	var host := get_parent() as Control
	var vp_size := get_viewport_rect().size
	var avail_w := host.size.x if (host != null and host.size.x > 1.0) else vp_size.x
	var avail_h := host.size.y if (host != null and host.size.y > 1.0) else vp_size.y
	var w := clampf(380.0, minf(240.0, avail_w - 16.0), maxf(240.0, avail_w - 16.0))
	var mx := 12 if w < 340.0 else 18
	var my := 12 if w < 340.0 else 14
	if _margin != null:
		_margin.add_theme_constant_override("margin_left", mx)
		_margin.add_theme_constant_override("margin_right", mx)
		_margin.add_theme_constant_override("margin_top", my)
		_margin.add_theme_constant_override("margin_bottom", my)
	var inner_sb := get_theme_stylebox("panel")
	var sb_x := (inner_sb.get_margin(SIDE_LEFT) + inner_sb.get_margin(SIDE_RIGHT)) if inner_sb != null else 0.0
	var inner_w := maxf(180.0, w - float(mx * 2) - sb_x)
	_body.custom_minimum_size = Vector2(inner_w, 0)
	if _body.visible and _body.size.x < inner_w - 0.5:
		_body.size = Vector2(inner_w, _body.size.y)
		_body.update_minimum_size()
	for child in _choices.get_children():
		var button := child as Button
		if button != null:
			button.custom_minimum_size = Vector2(inner_w, 44)
			button.clip_text = true
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	custom_minimum_size = Vector2.ZERO
	var min_sz := get_combined_minimum_size()
	var max_h := maxf(120.0, avail_h - 16.0)
	size = Vector2(w, minf(maxf(min_sz.y, 0.0), max_h))
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)


func close() -> void:
	if not visible:
		return
	visible = false
	%Shade.visible = false
	_action = Callable()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
