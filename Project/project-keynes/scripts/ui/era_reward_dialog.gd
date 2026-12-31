extends Control
class_name EraRewardDialog

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const SFX_DRAW := "res://assets/audio/native/events/ideology_draw.ogg"
const SFX_CHOOSE := "res://assets/audio/native/events/ideology_choose.ogg"

signal choice_requested(offer_generation: int, choice_index: int)
signal dismiss_requested()

const ICON_MAP := {
	"wheat": "economy.crop",
	"industry": "economy.building",
	"flask": "economy.building.science",
	"route": "economy.building.transport",
	"landmark": "technology.milestone",
	"people": "family.house",
	"shield": "country.politics",
	"book": "country.technology",
	"gear": "economy.building.factory",
}
const CATEGORY_MAP := {
	"wheat": "粮食方案", "industry": "产业方案", "flask": "科研方案",
	"route": "交通方案", "landmark": "国家方案", "people": "社会方案",
	"shield": "组织方案", "book": "知识方案", "gear": "动员方案",
}

const OFFER_DISMISS_GUARD_MSEC := 350

@onready var _scrim: ColorRect = %Scrim
@onready var _motes: CPUParticles2D = %AmbientMotes
@onready var _popup: VBoxContainer = %Popup
@onready var _header: VBoxContainer = %StageHeader
@onready var _era_icon: IconBadge = %EraIcon
@onready var _kicker: Label = %Kicker
@onready var _stage_title: Label = %StageTitle
@onready var _grid: GridContainer = %CardGrid
@onready var _status: Label = %Status
@onready var _close: Button = %Close
@onready var _sfx: AudioStreamPlayer = %SfxPlayer

var _offer_generation := 0
var _offer_presented_msec := -1
var _choices: Array[EraRewardChoice] = []
var _offer_open := false
var _pending := false
var _opening: Tween
var _closing := false
var _selected_index := -1


func _ready() -> void:
	_era_icon.set_semantic(&"technology.milestone", Color(0.98, 0.82, 0.38, 1.0))
	for child in _grid.get_children():
		if child is EraRewardChoice:
			_choices.append(child as EraRewardChoice)
	for index in _choices.size():
		_choices[index].selected.connect(_on_choice_pressed.bind(index))
		_choices[index].hover_changed.connect(_on_card_hover_changed.bind(index))
	_close.pressed.connect(func() -> void: dismiss_requested.emit())
	get_viewport().size_changed.connect(_layout_popup)


func open_overview(model: Dictionary) -> void:
	refresh_overview(model)


func refresh_overview(_model: Dictionary) -> void:
	pass


func present_offer(offer: Dictionary) -> void:
	_offer_generation = int(offer.get("offer_generation", 0))
	_offer_open = true
	_offer_presented_msec = Time.get_ticks_msec()
	_pending = false
	_selected_index = -1
	_close.disabled = false
	_status.text = ""
	_status.visible = false
	var era_title := String(offer.get("era_title", "新时代"))
	_kicker.text = "时代遗产"
	_stage_title.text = "步入%s" % era_title if not era_title.is_empty() else "步入新时代"
	var alternatives: Array = offer.get("alternatives", [])
	for index in _choices.size():
		var option: Dictionary = alternatives[index] if index < alternatives.size() else {}
		_choices[index].set_option(_presentation_option(option))
	_show_stage()
	_play_sfx(SFX_DRAW)
	for index in _choices.size():
		if not _choices[index].option_empty():
			_choices[index].play_reveal(0.11 * index)
	_setup_focus_neighbors()
	for choice in _choices:
		if not choice.option_empty():
			choice.grab_focus()
			break


func _show_stage() -> void:
	var was_open := visible and not _closing
	_closing = false
	visible = true
	_layout_popup.call_deferred()
	if _motes != null and not UIAnimation.reduced_motion():
		_motes.emitting = true
	if not was_open:
		if _opening != null and _opening.is_valid():
			_opening.kill()
		if UIAnimation.reduced_motion():
			_scrim.modulate.a = 1.0
			_header.modulate.a = 1.0
			_popup.modulate.a = 1.0
			return
		_scrim.modulate.a = 0.0
		_header.modulate.a = 0.0
		_popup.modulate.a = 1.0
		_opening = create_tween().set_parallel(true)
		_opening.tween_property(_scrim, "modulate:a", 1.0, 0.22) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_opening.tween_property(_header, "modulate:a", 1.0, 0.26).set_delay(0.06) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _on_card_hover_changed(hovered: bool, index: int) -> void:
	if _pending:
		return
	for i in _choices.size():
		if i != index and not _choices[i].option_empty():
			_choices[i].set_sibling_dimmed(hovered)


func _presentation_option(option: Dictionary) -> Dictionary:
	if option.is_empty():
		return {}
	var raw_icon := String(option.get("icon_id", "system.unknown"))
	var presented := option.duplicate(true)
	presented["icon_key"] = String(ICON_MAP.get(raw_icon, raw_icon))
	presented["category"] = String(CATEGORY_MAP.get(raw_icon, "时代方案"))
	return presented


func _on_choice_pressed(index: int) -> void:
	if _pending or index < 0 or index >= _choices.size() or _choices[index].option_empty():
		return
	_selected_index = index
	show_pending()
	for choice in _choices.size():
		if not _choices[choice].option_empty():
			_choices[choice].mark_selected(choice == index)
	_play_sfx(SFX_CHOOSE)
	choice_requested.emit(_offer_generation, index)


func selected_card_control() -> Control:
	if _selected_index >= 0 and _selected_index < _choices.size():
		return _choices[_selected_index]
	return null


func _play_sfx(path: String) -> void:
	var cue: StringName = &"ideology_draw" if path == SFX_DRAW else (&"ideology_choose" if path == SFX_CHOOSE else &"")
	var audio := get_node_or_null("/root/GameAudio")
	if not cue.is_empty() and audio != null and audio.has_method("play_event_cue"):
		if audio.play_event_cue(cue):
			return
	if _sfx == null or not ResourceLoader.exists(path):
		return
	var stream := ResourceLoader.load(path) as AudioStream
	if stream != null:
		_sfx.stream = stream
		_sfx.play()


func _setup_focus_neighbors() -> void:
	for index in _choices.size():
		var card := _choices[index]
		card.focus_neighbor_left = card.get_path_to(
			_choices[(index + _choices.size() - 1) % _choices.size()])
		card.focus_neighbor_right = card.get_path_to(
			_choices[(index + 1) % _choices.size()])
		card.focus_neighbor_bottom = card.get_path_to(_close)
	_close.focus_neighbor_top = _close.get_path_to(_choices[0])


func _layout_popup() -> void:
	if not is_node_ready():
		return
	var parent_ctrl := get_parent() as Control
	var host_size := parent_ctrl.size if parent_ctrl != null and parent_ctrl.size.x > 1.0 and parent_ctrl.size.y > 1.0 else get_viewport_rect().size
	if _motes != null:
		_motes.position = host_size * 0.5
		_motes.emission_rect_extents = host_size * 0.45
	var wide := not ViewportProfile.is_portrait_size(host_size) and host_size.x >= 860.0
	_grid.columns = 3 if wide else 1
	var margin_x := 36.0 if wide else 16.0
	var width := minf(980.0, maxf(260.0, host_size.x - margin_x * 2.0))
	var gold_rule := get_node_or_null("%GoldRule") as Control
	if gold_rule != null:
		gold_rule.custom_minimum_size.x = minf(360.0, maxf(160.0, width - 24.0))
	var card_w := clampf((width - 40.0) / 3.0, 220.0, 300.0) if wide else minf(width - 20.0, 340.0)
	var frame_h := card_w * (538.0 / 421.0)
	var card_h := clampf(frame_h, 300.0, maxf(300.0, host_size.y - 188.0)) if wide \
		else clampf(frame_h, 280.0, maxf(280.0, host_size.y - 150.0))
	for choice in _choices:
		choice.custom_minimum_size = Vector2(card_w, card_h)
	var max_height := maxf(260.0, host_size.y - 48.0)
	var desired_h := minf(max_height, card_h + 148.0 if wide else maxf(roundf(host_size.y * 0.52), 360.0))
	_popup.size = Vector2(width, desired_h)
	_popup.position = Vector2(
		(host_size.x - width) * 0.5,
		clampf((host_size.y - desired_h) * 0.5, 24.0, maxf(24.0, host_size.y - desired_h - 24.0)))


func show_error(message: String) -> void:
	_pending = false
	_close.disabled = false
	for choice in _choices:
		choice.set_pending(false)
	_status.text = "未能颁布：%s" % message
	_status.visible = true
	UIAnimation.reject_shake(_popup)
	preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"close")


func show_pending() -> void:
	_pending = true
	_close.disabled = true
	for choice in _choices:
		choice.set_pending(true)
	_status.text = ""
	_status.visible = false


func close_offer() -> void:
	_offer_open = false
	_pending = false
	_offer_generation = 0
	_offer_presented_msec = -1
	_status.visible = false
	_close.disabled = false
	if _motes != null:
		_motes.emitting = false
	close_overview(true)


func close_overview(immediate: bool = false) -> void:
	if _pending:
		return
	if _motes != null:
		_motes.emitting = false
	if immediate:
		if _opening != null and _opening.is_valid():
			_opening.kill()
		visible = false
		_closing = false
		return
	if _closing:
		return
	if UIAnimation.reduced_motion() or not visible:
		visible = false
		return
	_closing = true
	if _opening != null and _opening.is_valid():
		_opening.kill()
	_opening = create_tween()
	_opening.tween_property(self, "modulate:a", 0.0, 0.14)
	_opening.tween_callback(func() -> void:
		modulate.a = 1.0
		visible = false
		_closing = false)


func is_offer_open() -> bool:
	return visible and _offer_open


func _in_offer_dismiss_guard() -> bool:
	return _offer_open and _offer_presented_msec >= 0 \
		and (Time.get_ticks_msec() - _offer_presented_msec) < OFFER_DISMISS_GUARD_MSEC


func _input(event: InputEvent) -> void:
	if not visible or _closing:
		return
	if event.is_action_pressed("player_cancel") or event.is_action_pressed("ui_cancel"):
		if not _pending and not _in_offer_dismiss_guard():
			dismiss_requested.emit()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and not _pending:
		var key := (event as InputEventKey).keycode
		if key == KEY_1 or key == KEY_KP_1:
			_on_choice_pressed(0)
			get_viewport().set_input_as_handled()
		elif key == KEY_2 or key == KEY_KP_2:
			_on_choice_pressed(1)
			get_viewport().set_input_as_handled()
		elif key == KEY_3 or key == KEY_KP_3:
			_on_choice_pressed(2)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _popup.get_global_rect().has_point(event.position):
			if not _pending and not _in_offer_dismiss_guard():
				dismiss_requested.emit()
			get_viewport().set_input_as_handled()
