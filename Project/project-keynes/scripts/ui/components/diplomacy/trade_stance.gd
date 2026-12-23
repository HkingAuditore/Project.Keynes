extends VBoxContainer

## 贸易态度四档。数值不在四档内时显示“自定义”，不替玩家改动。

signal stance_requested(stance: String)

@onready var _buttons := {"favour": %StanceFavour, "normal": %StanceNormal,
	"restrict": %StanceRestrict, "embargo": %StanceEmbargo}
@onready var _effect: Label = %TradeEffect
@onready var _theirs: Label = %TradeTheirs
@onready var _custom: Label = %TradeCustom

var _data := {}


func _ready() -> void:
	for id in _buttons:
		var button := _buttons[id] as Button
		button.text = DiplomacyText.STANCE[id]
		button.pressed.connect(func() -> void:
			_sync()
			if String(_data.get("stance", "")) != id:
				stance_requested.emit(id))


func set_trade(data: Dictionary) -> void:
	_data = data
	_sync()
	_effect.text = "已递交，次日生效" if bool(data.pending) else String(data.effect)
	_theirs.text = String(data.theirs_text)
	_custom.text = String(data.goods_text)
	_custom.visible = not _custom.text.is_empty()


func button(id: String) -> Button:
	return _buttons[id]


## 选中态只反映后台已生效的档位；点击不会先行改变它。
func _sync() -> void:
	for id in _buttons:
		var control := _buttons[id] as Button
		control.set_pressed_no_signal(String(_data.get("stance", "")) == id)
		control.disabled = bool(_data.get("pending", false))
