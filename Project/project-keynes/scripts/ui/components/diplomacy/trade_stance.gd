extends VBoxContainer

## 整国双边贸易政策：分别调整对该国的进口税档位、出口税档位，以及是否禁运。

signal stance_requested(stance: String)
signal tariff_default_requested(direction: int, mult_bp: int, source: Button)
signal embargo_toggled(enable: bool, source: Button)

const DIR_IMPORT := 1
const DIR_EXPORT := 2
const TIER_BP := {"favour": 5000, "normal": 10000, "restrict": 20000}

@onready var _import_buttons := {"favour": %StanceFavour, "normal": %StanceNormal, "restrict": %StanceRestrict}
@onready var _export_buttons := {"favour": %ExportFavour, "normal": %ExportNormal, "restrict": %ExportRestrict}
@onready var _embargo_button: Button = %StanceEmbargo
@onready var _effect: Label = %TradeEffect
@onready var _theirs: Label = %TradeTheirs
@onready var _custom: Label = %TradeCustom

var _data := {}


func _ready() -> void:
	for id in _import_buttons:
		var btn := _import_buttons[id] as Button
		btn.text = DiplomacyText.STANCE[id]
		btn.pressed.connect(func() -> void:
			_sync()
			if String(_data.get("stance", "")) != id:
				if bool(_data.get("embargo", false)):
					stance_requested.emit(id)
				else:
					tariff_default_requested.emit(DIR_IMPORT, int(TIER_BP[id]), btn))
	for id in _export_buttons:
		var btn := _export_buttons[id] as Button
		btn.text = DiplomacyText.STANCE[id]
		btn.pressed.connect(func() -> void:
			_sync()
			if String(_data.get("export_stance", "")) != id:
				tariff_default_requested.emit(DIR_EXPORT, int(TIER_BP[id]), btn))
	_embargo_button.text = DiplomacyText.STANCE["embargo"]
	_embargo_button.pressed.connect(func() -> void:
		_sync()
		if bool(_data.get("embargo", false)):
			embargo_toggled.emit(false, _embargo_button)
		else:
			stance_requested.emit("embargo"))


func set_trade(data: Dictionary) -> void:
	_data = data
	_sync()
	_effect.text = String(data.effect)
	_theirs.text = String(data.theirs_text)
	_custom.text = String(data.goods_text)
	_custom.visible = not _custom.text.is_empty()


func button(id: String) -> Button:
	if id == "embargo":
		return _embargo_button
	if _import_buttons.has(id):
		return _import_buttons[id]
	return null


func export_button(id: String) -> Button:
	return _export_buttons.get(id, null) as Button


func _sync() -> void:
	var pending := bool(_data.get("pending", false))
	var embargoed := bool(_data.get("embargo", false))
	var imp := String(_data.get("stance", ""))
	var exp := String(_data.get("export_stance", imp))
	for id in _import_buttons:
		var control := _import_buttons[id] as Button
		control.set_pressed_no_signal(not embargoed and imp == id)
		control.disabled = pending
	for id in _export_buttons:
		var control := _export_buttons[id] as Button
		control.set_pressed_no_signal(not embargoed and exp == id)
		control.disabled = pending or embargoed
	_embargo_button.set_pressed_no_signal(embargoed)
	_embargo_button.disabled = pending
	_embargo_button.text = "解除禁运" if embargoed else DiplomacyText.STANCE["embargo"]
