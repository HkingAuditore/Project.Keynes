extends VBoxContainer

## 国家面板标题下的「改名」。只提交请求：改名走后台命令，下一个结算日生效。

const COMMAND_ID := &"country.rename"
## 与 player_command_validation 一致：64 字节以内；20 个汉字 = 60 字节。
const MAX_CHARACTERS := 20

var _controller = null
var _current_name := ""
var _button: Button
@onready var _row: HBoxContainer = $CountryRenameRow
@onready var _input: LineEdit = $CountryRenameRow/CountryRenameInput
@onready var _status: Label = $CountryRenameStatus


func _ready() -> void:
	_input.max_length = MAX_CHARACTERS
	_input.text_submitted.connect(_submit)
	$CountryRenameRow/CountryRenameOk.pressed.connect(func() -> void: _submit(_input.text))
	$CountryRenameRow/CountryRenameCancel.pressed.connect(close)


## 标题旁的图标按钮由场景提供；控件只负责点击后展开输入框。
func bind_button(button: Button) -> void:
	_button = button
	_button.visible = false
	_button.pressed.connect(_open)


func set_player_controller(controller) -> void:
	_controller = controller


func set_current_name(value: String) -> void:
	_current_name = value
	_button.visible = not _current_name.strip_edges().is_empty()
	if not _button.visible:
		close()


## 关闭输入框并收起上一次的提示（面板关闭或换页时调用）。
func close() -> void:
	if _row == null:
		return
	_row.visible = false
	_status.visible = false


func _open() -> void:
	if _controller == null:
		return
	_status.visible = false
	_input.text = _current_name
	_row.visible = true
	_input.grab_focus()
	_input.select_all()


func _submit(new_text: String) -> void:
	if _controller == null:
		return
	var result: Dictionary = _controller.request_command(
		COMMAND_ID, {"display_name": new_text.strip_edges()})
	_status.visible = true
	if bool(result.get("ok", false)):
		_row.visible = false
		_status.text = ""
		_status.hide()
	else:
		_status.text = "改名失败：%s" % String(result.get("message", result.get("reason", "未知原因")))
