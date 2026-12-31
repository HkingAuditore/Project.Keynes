class_name GameSettingsForm
extends BoxContainer

## 主菜单与游戏内暂停菜单共用的设置表单。
## 统一维护显示、画质、声音、事件暂停与 AI 生成入口，避免两套设置界面分叉。

signal ai_settings_requested()

const DEFAULT_SETTINGS := {
	"window_mode": "borderless",
	"resolution_width": 1600,
	"resolution_height": 960,
	"vsync": true,
	"render_quality": "auto",
	"ui_scale_percent": 100,
	"ui_layout_mode": "fill",
	"ui_layout_scale": 100,
	"screen_orientation": "auto",
	"ui_shell_preference": "auto",
	"portrait_panel_default": "split",
	"reduce_motion": false,
	"master_volume": 0.8,
	"music_volume": 1.0,
	"sfx_volume": 1.0,
	"ambience_volume": 0.7,
	"autosave_enabled": true,
	"autosave_frequency": "year",
	"advisor_enabled": true,
	"event_pause_mask": 255,
}
const AUTOSAVE_LABELS := ["关闭", "每季", "每年", "每 2 年", "每 5 年", "每 10 年"]
const AUTOSAVE_VALUES := ["off", "season", "year", "year_2", "year_5", "year_10"]

var _touch_profile := false
var _initial_event_mask := 255
var _only_emit_changed_event_mask := false
var _signals_bound := false

@onready var _window_mode_label: Label = %WindowModeLabel
@onready var _window_mode: OptionButton = %WindowMode
@onready var _resolution_label: Label = %ResolutionLabel
@onready var _resolution: OptionButton = %Resolution
@onready var _ui_scale_label: Label = %UIScaleLabel
@onready var _ui_scale: OptionButton = %UIScale
@onready var _ui_layout_label: Label = %UILayoutLabel
@onready var _ui_layout: OptionButton = %UILayout
@onready var _screen_orientation_label: Label = %ScreenOrientationLabel
@onready var _screen_orientation: OptionButton = %ScreenOrientation
@onready var _ui_shell: OptionButton = %UIShell
@onready var _portrait_panel_default: OptionButton = %PortraitPanelDefault
@onready var _graphics = %GraphicsQualityOptions
@onready var _vsync: CheckBox = %Vsync
@onready var _reduce_motion: CheckBox = %ReduceMotion
@onready var _volume_value_label: Label = %VolumeValueLabel
@onready var _volume: HSlider = %Volume
@onready var _music_volume_value_label: Label = %MusicVolumeValueLabel
@onready var _music_volume: HSlider = %MusicVolume
@onready var _sfx_volume_value_label: Label = %SfxVolumeValueLabel
@onready var _sfx_volume: HSlider = %SfxVolume
@onready var _ambience_volume_value_label: Label = %AmbienceVolumeValueLabel
@onready var _ambience_volume: HSlider = %AmbienceVolume
@onready var _autosave_frequency: OptionButton = %AutosaveFrequency
@onready var _event_pause = %EventPauseOptions
@onready var _advisor_enabled: CheckBox = %AdvisorEnabled
@onready var _ai_settings_button: Button = %AiSettingsButton


func _ready() -> void:
	_bind_signals()


func _bind_signals() -> void:
	if _signals_bound:
		return
	_signals_bound = true
	if _vsync != null and _graphics != null and _graphics.has_method("set_vsync_enabled"):
		_vsync.toggled.connect(_graphics.set_vsync_enabled)
	if _volume != null:
		_volume.value_changed.connect(func(val: float) -> void:
			if _volume_value_label != null:
				_volume_value_label.text = "%d%%" % int(round(val * 100.0)))
	if _music_volume != null:
		_music_volume.value_changed.connect(func(val: float) -> void:
			if _music_volume_value_label != null:
				_music_volume_value_label.text = "%d%%" % int(round(val * 100.0)))
	if _sfx_volume != null:
		_sfx_volume.value_changed.connect(func(val: float) -> void:
			if _sfx_volume_value_label != null:
				_sfx_volume_value_label.text = "%d%%" % int(round(val * 100.0)))
	if _ambience_volume != null:
		_ambience_volume.value_changed.connect(func(val: float) -> void:
			if _ambience_volume_value_label != null:
				_ambience_volume_value_label.text = "%d%%" % int(round(val * 100.0)))
	if _ai_settings_button != null:
		_ai_settings_button.pressed.connect(func() -> void: ai_settings_requested.emit())


func configure(current: Dictionary, touch_profile: bool, initial_event_mask: int = -1) -> void:
	_bind_signals()
	_touch_profile = touch_profile
	var merged := DEFAULT_SETTINGS.duplicate(true)
	for key in current:
		merged[key] = current[key]
	_apply_platform_visibility(touch_profile)
	_configure_option(_window_mode,
		["窗口", "无边框", "全屏"], ["windowed", "borderless", "fullscreen"],
		String(merged.get("window_mode", "borderless")))
	_configure_option(_resolution,
		["1280 × 720", "1366 × 768", "1600 × 900", "1920 × 1080", "2560 × 1440"],
		[Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)],
		Vector2i(int(merged.get("resolution_width", 1600)), int(merged.get("resolution_height", 960))))
	if _graphics != null and _graphics.has_method("configure"):
		_graphics.configure(merged)
	if touch_profile:
		if _ui_scale_label != null:
			_ui_scale_label.text = "界面缩放"
		_configure_option(_ui_scale,
			["50%（更小）", "75%", "100%（原大）", "125%", "150%", "200%"],
			[50, 75, 100, 125, 150, 200],
			int(merged.get("ui_layout_scale", 100)))
		_configure_option(_ui_layout,
			["完整 · 桌面比例", "铺满 · 手机推荐", "紧凑 · 更多内容"],
			["fit", "fill", "dense"],
			String(merged.get("ui_layout_mode", "fill")))
		_configure_option(_screen_orientation,
			["自动旋转（推荐）", "锁定横屏", "锁定竖屏"],
			["auto", "landscape", "portrait"],
			String(merged.get("screen_orientation", "auto")))
	else:
		if _ui_scale_label != null:
			_ui_scale_label.text = "界面缩放"
		_configure_option(_ui_scale,
			["80%", "100%", "125%", "150%"], [80, 100, 125, 150],
			int(merged.get("ui_scale_percent", 100)))
	if _ui_shell != null:
		_configure_option(_ui_shell,
			["自动（小屏分级）", "分级目录", "桌面分栏"],
			["auto", "hierarchical", "split"],
			String(merged.get("ui_shell_preference", "auto")))
	if _portrait_panel_default != null:
		_configure_option(_portrait_panel_default,
			["国家全屏·地块半屏", "默认全屏", "默认半屏"],
			["split", "full", "half"],
			String(merged.get("portrait_panel_default", "split")))
	var vsync_enabled := bool(merged.get("vsync", true))
	if _vsync != null:
		_vsync.button_pressed = vsync_enabled
	if _graphics != null and _graphics.has_method("set_vsync_enabled"):
		_graphics.set_vsync_enabled(vsync_enabled and not touch_profile)
	var master_vol := float(merged.get("master_volume", 0.8))
	if _volume != null:
		_volume.value = master_vol
	if _volume_value_label != null:
		_volume_value_label.text = "%d%%" % int(round(master_vol * 100.0))
	var music_vol := float(merged.get("music_volume", 1.0))
	if _music_volume != null:
		_music_volume.value = music_vol
	if _music_volume_value_label != null:
		_music_volume_value_label.text = "%d%%" % int(round(music_vol * 100.0))
	var sfx_vol := float(merged.get("sfx_volume", 1.0))
	if _sfx_volume != null:
		_sfx_volume.value = sfx_vol
	if _sfx_volume_value_label != null:
		_sfx_volume_value_label.text = "%d%%" % int(round(sfx_vol * 100.0))
	var ambience_vol := float(merged.get("ambience_volume", 0.7))
	if _ambience_volume != null:
		_ambience_volume.value = ambience_vol
	if _ambience_volume_value_label != null:
		_ambience_volume_value_label.text = "%d%%" % int(round(ambience_vol * 100.0))
	if _reduce_motion != null:
		_reduce_motion.button_pressed = bool(merged.get("reduce_motion", false))
	if _advisor_enabled != null:
		_advisor_enabled.button_pressed = bool(merged.get("advisor_enabled", true))
	var autosave_selected := "off" if not bool(merged.get("autosave_enabled", true)) \
		else String(merged.get("autosave_frequency", "year"))
	if autosave_selected not in AUTOSAVE_VALUES:
		autosave_selected = "year"
	_configure_option(_autosave_frequency, AUTOSAVE_LABELS, AUTOSAVE_VALUES, autosave_selected)
	_only_emit_changed_event_mask = initial_event_mask >= 0
	_initial_event_mask = initial_event_mask if _only_emit_changed_event_mask \
		else int(merged.get("event_pause_mask", 255))
	if _event_pause != null and _event_pause.has_method("configure"):
		_event_pause.configure(_initial_event_mask)


func build_payload() -> Dictionary:
	var payload: Dictionary = _graphics.settings_payload() if _graphics != null and _graphics.has_method("settings_payload") else {}
	if not _touch_profile:
		if _window_mode != null and _window_mode.selected >= 0:
			payload["window_mode"] = _window_mode.get_selected_metadata()
		if _resolution != null and _resolution.selected >= 0:
			var resolution: Vector2i = _resolution.get_selected_metadata()
			payload["resolution_width"] = resolution.x
			payload["resolution_height"] = resolution.y
		if _vsync != null:
			payload["vsync"] = _vsync.button_pressed
		if _ui_scale != null and _ui_scale.selected >= 0:
			payload["ui_scale_percent"] = _ui_scale.get_selected_metadata()
	else:
		if _ui_scale != null and _ui_scale.selected >= 0:
			payload["ui_layout_scale"] = _ui_scale.get_selected_metadata()
		if _ui_layout != null and _ui_layout.selected >= 0:
			payload["ui_layout_mode"] = _ui_layout.get_selected_metadata()
		if _screen_orientation != null and _screen_orientation.selected >= 0:
			payload["screen_orientation"] = String(_screen_orientation.get_selected_metadata())
	if _ui_shell != null and _ui_shell.selected >= 0:
		payload["ui_shell_preference"] = String(_ui_shell.get_selected_metadata())
	if _portrait_panel_default != null and _portrait_panel_default.selected >= 0:
		payload["portrait_panel_default"] = String(_portrait_panel_default.get_selected_metadata())
	if _volume != null:
		payload["master_volume"] = _volume.value
	if _music_volume != null:
		payload["music_volume"] = _music_volume.value
	if _sfx_volume != null:
		payload["sfx_volume"] = _sfx_volume.value
	if _ambience_volume != null:
		payload["ambience_volume"] = _ambience_volume.value
	if _reduce_motion != null:
		payload["reduce_motion"] = _reduce_motion.button_pressed
	if _advisor_enabled != null:
		payload["advisor_enabled"] = _advisor_enabled.button_pressed
	if _autosave_frequency != null and _autosave_frequency.selected >= 0:
		var autosave_value := String(_autosave_frequency.get_selected_metadata())
		if autosave_value == "off":
			payload["autosave_enabled"] = false
		else:
			payload["autosave_enabled"] = true
			payload["autosave_frequency"] = autosave_value
	if _event_pause != null and _event_pause.has_method("value"):
		var mask := int(_event_pause.value())
		if not _only_emit_changed_event_mask or mask != _initial_event_mask:
			payload["event_pause_mask"] = mask
	return payload


func set_stacked(stacked: bool) -> void:
	vertical = stacked


func focus_default() -> void:
	if _graphics != null and _graphics.has_method("focus_preset"):
		_graphics.focus_preset()


func set_ai_button_visible(show_button: bool) -> void:
	var sep := get_node_or_null("AudioCard/AudioCol/AiSeparator") as Control
	if sep != null:
		sep.visible = show_button
	if _ai_settings_button != null:
		_ai_settings_button.visible = show_button


func _apply_platform_visibility(touch: bool) -> void:
	for node in [_window_mode_label, _window_mode, _resolution_label, _resolution, _vsync]:
		if node != null:
			node.visible = not touch
	for node in [_ui_layout_label, _ui_layout, _screen_orientation_label, _screen_orientation]:
		if node != null:
			node.visible = touch


func _configure_option(option: OptionButton, labels: Array, values: Array, selected) -> void:
	if option == null:
		return
	option.clear()
	for index in range(labels.size()):
		option.add_item(String(labels[index]))
		option.set_item_metadata(index, values[index])
		if values[index] == selected:
			option.select(index)
