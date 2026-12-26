extends VBoxContainer

## 整国双边贸易政策：用滑动条分别调整对该国的进口税与出口税（-200% 补贴至 +500% 关税），以及是否禁运。

signal stance_requested(stance: String)
signal tariff_default_requested(direction: int, mult_bp: int, source: Control)
signal embargo_toggled(enable: bool, source: Button)

const DIR_IMPORT := 1
const DIR_EXPORT := 2

@onready var _import_slider: HSlider = %ImportSlider
@onready var _import_value: Label = %ImportValue
@onready var _import_reset: Button = %ImportReset
@onready var _export_slider: HSlider = %ExportSlider
@onready var _export_value: Label = %ExportValue
@onready var _export_reset: Button = %ExportReset
@onready var _embargo_button: Button = %StanceEmbargo
@onready var _effect: Label = %TradeEffect
@onready var _theirs: Label = %TradeTheirs
@onready var _custom: Label = %TradeCustom

var _data := {}
var _syncing := false


func _ready() -> void:
	_import_slider.value_changed.connect(_on_slider_changed.bind(DIR_IMPORT))
	_import_slider.drag_ended.connect(_on_slider_drag_ended.bind(DIR_IMPORT, _import_slider))
	_import_reset.pressed.connect(func() -> void:
		tariff_default_requested.emit(DIR_IMPORT, 10000, _import_reset))
	_export_slider.value_changed.connect(_on_slider_changed.bind(DIR_EXPORT))
	_export_slider.drag_ended.connect(_on_slider_drag_ended.bind(DIR_EXPORT, _export_slider))
	_export_reset.pressed.connect(func() -> void:
		tariff_default_requested.emit(DIR_EXPORT, 10000, _export_reset))
	_embargo_button.text = DiplomacyText.STANCE["embargo"]
	_embargo_button.pressed.connect(func() -> void:
		_sync()
		if bool(_data.get("embargo", false)):
			embargo_toggled.emit(false, _embargo_button)
		else:
			stance_requested.emit("embargo"))
	for btn in [_import_reset, _export_reset]:
		UIAnimation.bind_tactile_button(btn)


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
	return null


func slider(direction: int) -> HSlider:
	return _import_slider if direction == DIR_IMPORT else _export_slider


func reset_button(direction: int) -> Button:
	return _import_reset if direction == DIR_IMPORT else _export_reset


func _on_slider_changed(value: float, direction: int) -> void:
	if _syncing:
		return
	_update_value_label(direction, roundi(value) * 100)


func _on_slider_drag_ended(_changed: bool, direction: int, ctrl: HSlider) -> void:
	if _syncing:
		return
	var bp := roundi(ctrl.value) * 100
	_update_value_label(direction, bp)
	tariff_default_requested.emit(direction, bp, ctrl)


func _sync() -> void:
	var pending := bool(_data.get("pending", false))
	var embargoed := bool(_data.get("embargo", false))
	var imp_bp := int(_data.get("import_mult_bp", 10000))
	var exp_bp := int(_data.get("export_mult_bp", imp_bp))
	_syncing = true
	_import_slider.value = float(imp_bp) / 100.0
	_export_slider.value = float(exp_bp) / 100.0
	_syncing = false
	var disabled := pending or embargoed
	_import_slider.editable = not disabled
	_export_slider.editable = not disabled
	_import_reset.disabled = disabled or imp_bp == 10000
	_export_reset.disabled = disabled or exp_bp == 10000
	_update_value_label(DIR_IMPORT, imp_bp)
	_update_value_label(DIR_EXPORT, exp_bp)
	_embargo_button.set_pressed_no_signal(embargoed)
	_embargo_button.disabled = pending
	_embargo_button.text = "解除禁运" if embargoed else DiplomacyText.STANCE["embargo"]


func _update_value_label(direction: int, bp: int) -> void:
	var lbl := _import_value if direction == DIR_IMPORT else _export_value
	var pct := bp / 100
	if bp < 0:
		lbl.text = "补贴 %d%%" % absi(pct)
		lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	elif bp == 0:
		lbl.text = "免税 0%"
		lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	elif bp <= 5000:
		lbl.text = "优惠 %d%%" % pct
		lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	elif bp >= 20000:
		lbl.text = "%d%%" % pct
		lbl.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	else:
		lbl.text = "%d%%" % pct
		lbl.remove_theme_color_override("font_color")
