extends VBoxContainer

## 地块检查器标题下的「改名」：玩家只提交请求，名字、归属和重名由经济后台在生效日判定，
## 面板之后从已结算的结果里读到有没有成功。

const COMMAND_ID := &"economy.settlement.rename"
## 与 player_command_validation 一致：63 字节以内；20 个汉字 = 60 字节。
const MAX_CHARACTERS := 20
const REJECTION_TEXT := {
	"settlement_rename_duplicate": "改名失败：已有同名城市。",
	"settlement_rename_not_owner": "改名失败：该城市已不属于本国。",
	"settlement_rename_no_settlement": "改名失败：该地块已不再是有名字的城市。",
}

var _controller = null
var _cell := -1
var _current_name := ""
var _pending_sequence := -1
var _button: Button
@onready var _row: HBoxContainer = $RenameRow
@onready var _input: LineEdit = $RenameRow/RenameInput
@onready var _status: Label = $RenameStatus


func _ready() -> void:
	_input.max_length = MAX_CHARACTERS
	_input.text_submitted.connect(_submit)
	$RenameRow/RenameOk.pressed.connect(func() -> void: _submit(_input.text))
	$RenameRow/RenameCancel.pressed.connect(_close)


## 标题旁的图标按钮由场景提供；控件按归属决定它是否显示，点击后展开输入框。
func bind_button(button: Button) -> void:
	_button = button
	_button.visible = false
	_button.pressed.connect(_open)


func set_player_controller(controller) -> void:
	_controller = controller


## `rename` 来自检查器标题模型的 `settlement_rename`：空表示这块地没有可改的城市名。
func apply_header(rename: Dictionary) -> void:
	var cell := int(rename.get("cell", -1))
	var owned: bool = _controller != null and not rename.is_empty() \
		and int(rename.get("owner_handle", -2)) == int(_controller.get_player_country_handle())
	if not owned:
		_cell = -1
		_close()
		_status.visible = false
		_pending_sequence = -1
		_set_button_visible(false)
		return
	if cell != _cell:
		# 换了地块：上一块的输入框和提示都作废。
		_close()
		_status.visible = false
		_pending_sequence = -1
	_cell = cell
	_current_name = String(rename.get("name", ""))
	_set_button_visible(true)
	_poll_result()


func _set_button_visible(value: bool) -> void:
	if _button != null:
		_button.visible = value


func _open() -> void:
	if _cell < 0:
		return
	_status.visible = false
	_input.text = _current_name
	_row.visible = true
	_input.grab_focus()
	_input.select_all()


func _close() -> void:
	if _row != null:
		_row.visible = false


func _submit(new_text: String) -> void:
	if _controller == null or _cell < 0:
		return
	var result: Dictionary = _controller.request_command(COMMAND_ID,
		{"cell": _cell, "display_name": new_text.strip_edges()})
	_status.visible = true
	if bool(result.get("ok", false)):
		_close()
		_pending_sequence = int(result.get("sequence", -1))
		_status.text = ""
		_status.hide()
	else:
		_pending_sequence = -1
		_status.text = "改名失败：%s" % String(result.get("message", result.get("reason", "未知原因")))


## 后台在生效日写下结果后，检查器下一次刷新时在这里读到：被拒绝就说明原因。
func _poll_result() -> void:
	if _pending_sequence < 0 or _controller == null:
		return
	var settled: Dictionary = _controller.settlement_rename_result(_pending_sequence)
	if settled.is_empty():
		return
	var code := String(settled.get("code", ""))
	_pending_sequence = -1
	if code == "settlement_renamed" or code == "settlement_rename_unchanged":
		_status.visible = false
	else:
		_status.visible = true
		_status.text = String(REJECTION_TEXT.get(code, "改名失败：%s" % code))
