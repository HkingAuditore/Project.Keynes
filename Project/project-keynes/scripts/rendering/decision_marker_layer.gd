class_name DecisionMarkerLayer
extends Control

## 地图上的待处理提示。事件与家族抉择都不再打断模拟：后台发布 offer 后，
## 这里在地块上浮出位图提示，玩家点击才展开原有面板。
## 本层只读已发布内容，不保存任何模拟状态。

signal event_marker_pressed(offer: Dictionary)
signal family_marker_pressed(offer: Dictionary)

const EVENT_TEXTURE := preload("res://assets/ui/decision_markers/narrative_event_marker.png")
const FAMILY_TEXTURE := preload("res://assets/ui/decision_markers/family_choice_marker.png")

## 图标按**面积**归一：两张图形状不同（卷轴横、盾徽竖），按同宽或同高缩放会
## 让它们一轻一重。此值是等效边长，只比地块提醒图标（36）大一圈。
const ICON_SIZE := 48.0
## 贴图四周留出的透明点击余量，气泡很小，按钮比看到的图略大一圈更好点。
const HIT_MARGIN := 7.0
const LIFT := 62.0
const SIDE_OFFSET := 30.0
const BOB_AMPLITUDE := 3.0
const BOB_SPEED := 2.2
const HOVER_SCALE := 1.12
const PRESS_SCALE := 0.88
const RING_PERIOD := 2.1
const URGENT_RING_PERIOD := 1.05
## 事件只剩这么多天时，提示环改成急促的朱红，提醒它快要消失。
const URGENT_DAYS := 10
## 家族抉择不会过期，所以改用持续的「待抽卡」闪烁吸引注意：冠冕金辉每
## SHIMMER_PERIOD 扫过一次，同时图标做小幅呼吸。事件提示没有这层闪烁。
const SHIMMER_PERIOD := 1.7
const SHIMMER_SPAN := 0.42
## 点击提示后的「翻牌爆开」：气泡先压扁、亮起，再放大淡出，同时迸出纸屑与金箔。
const BURST_TIME := 0.34
const BURST_PARTICLES := 18
const BURST_DURATION := 0.62

const BRASS := Color(0.86, 0.66, 0.33, 1.0)
const OXBLOOD := Color(0.80, 0.27, 0.19, 1.0)
const SHADOW := Color(0.06, 0.04, 0.02, 0.34)
const TETHER := Color(0.93, 0.82, 0.60, 0.55)
const GOLD_LEAF := Color(1.0, 0.90, 0.60, 1.0)
const PARCHMENT := Color(0.98, 0.93, 0.80, 1.0)

var _map: MapData
var _camera: Camera2D
var _hex_size := 22.0
var _wrap := 0.0
var _time := 0.0
var _day := -1

var _event_offer: Dictionary = {}
var _family_offer: Dictionary = {}
var _pin_board
var _pin_marks := {}
var _branch_marks := {}
var _distribution_layer: ColonizationRouteLayer
const HouseSeal := preload("res://scripts/ui/components/family_crest.gd")
var _event_marker: Marker
var _family_marker: Marker
var _reduces_motion := false
var _controller: Node
var _ui_manager: Node
var _host: Node
## 一次点击爆开的粒子（纸屑/金箔），画在本层，生命周期独立于气泡按钮。
var _bursts: Array[Dictionary] = []
## 点开事件或家族抉择面板时暂时暂停；收起、提交选择或关闭后恢复，
## 玩家自己按下的暂停不会被覆盖。
var _held_clock: WorldClock = null
var _held_was_paused := false
var _holding := false
var _family_dialog: FamilyFoundingDialog = null


class Marker:
	extends Button

	var offer: Dictionary = {}
	var shown: bool = false
	var phase: float = 0.0
	var urgent: bool = false
	var hovered: bool = false
	## 家族抉择才有的「待抽卡」闪烁。事件提示保持安静。
	var shimmer: bool = false
	## 已点击并爆开：面板展开期间气泡不再浮在地图上，直到 offer 变化。
	var opened: bool = false
	## 可见贴图的尺寸（本地坐标），比按钮小一圈点击余量。
	var art_size: Vector2 = Vector2.ONE
	## 提示所指的地面锚点（本地坐标），用于牵引线与落影。
	var anchor: Vector2 = Vector2.ZERO
	var appear_tween: Tween
	var press_tween: Tween
	var burst_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The layer never eats map clicks; only the marker buttons themselves do.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_reduces_motion = UIAnimation.reduced_motion()
	_event_marker = _make_marker(EVENT_TEXTURE, "待处理事件", 0.0)
	_family_marker = _make_marker(FAMILY_TEXTURE, "家族抉择", 1.7)
	_family_marker.shimmer = true


func _make_marker(texture: Texture2D, caption: String, phase: float) -> Marker:
	var marker := Marker.new()
	marker.name = caption
	marker.phase = phase
	var tex_size := texture.get_size()
	marker.art_size = tex_size * (ICON_SIZE / sqrt(maxf(tex_size.x * tex_size.y, 1.0)))
	var hit_size := marker.art_size + Vector2.ONE * (HIT_MARGIN * 2.0)
	marker.size = hit_size
	marker.custom_minimum_size = hit_size
	marker.pivot_offset = hit_size * 0.5
	marker.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# A map hint must never hold keyboard focus: a focused Control makes the
	# player controller treat direct input as blocked by UI.
	marker.focus_mode = Control.FOCUS_NONE
	marker.add_theme_stylebox_override("normal", _marker_style(false))
	marker.add_theme_stylebox_override("hover", _marker_style(true))
	marker.add_theme_stylebox_override("pressed", _marker_style(true))
	marker.add_theme_stylebox_override("focus", _marker_style(true))
	marker.tooltip_text = caption
	marker.modulate.a = 0.0
	marker.visible = false
	marker.mouse_entered.connect(func() -> void: marker.hovered = true)
	marker.mouse_exited.connect(func() -> void: marker.hovered = false)
	marker.button_down.connect(func() -> void: _play_press(marker))
	marker.pressed.connect(func() -> void: _on_marker_pressed(marker))
	var art := TextureRect.new()
	art.texture = texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.offset_left = HIT_MARGIN
	art.offset_top = HIT_MARGIN
	art.offset_right = -HIT_MARGIN
	art.offset_bottom = -HIT_MARGIN
	marker.add_child(art)
	marker.set_meta(&"art", art)
	add_child(marker)
	return marker


## The artwork already carries the seal, so the button itself stays transparent:
## hover and press read through scale and halo instead of a second plate.
func _marker_style(_unused: bool) -> StyleBoxEmpty:
	return StyleBoxEmpty.new()


## Wires the layer to one player session: published offers come from the
## controller, the committed day from the host, and a click opens the panel
## the offer belongs to. Nothing here reads or writes simulation state.
func bind_session(map: MapData, camera: Camera2D, host: Node, controller: Node,
		ui_manager: Node) -> void:
	_clear_house_seals()
	bind_family_distribution(ui_manager._colonization_route if ui_manager is GameUIManager else null)
	if is_instance_valid(_pin_board) and _pin_board.founded.is_connected(_celebrate_house):
		_pin_board.founded.disconnect(_celebrate_house)
	_pin_board = ui_manager.family_board() if ui_manager != null and ui_manager.has_method("family_board") else null
	if _pin_board != null: _pin_board.founded.connect(_celebrate_house)
	if is_instance_valid(_family_dialog) and _family_dialog.collapsed_changed.is_connected(_on_family_dialog_collapsed_changed):
		_family_dialog.collapsed_changed.disconnect(_on_family_dialog_collapsed_changed)
	_family_dialog = ui_manager.get("_family_founding_dialog") as FamilyFoundingDialog if ui_manager != null else null
	if _family_dialog != null and not _family_dialog.collapsed_changed.is_connected(_on_family_dialog_collapsed_changed):
		_family_dialog.collapsed_changed.connect(_on_family_dialog_collapsed_changed)
	_map = map
	_camera = camera
	_host = host
	_controller = controller
	_ui_manager = ui_manager
	_hex_size = float(host.hex_size)
	_wrap = float(host.map_wrap_period_x())
	if controller != null and not controller.narrative_event_offer_changed.is_connected(
			set_event_offer):
		controller.narrative_event_offer_changed.connect(set_event_offer)
	if controller != null and not controller.family_founding_offer_changed.is_connected(
			set_family_offer):
		controller.family_founding_offer_changed.connect(set_family_offer)
	if host != null and host.has_signal("simulation_committed") \
			and not host.simulation_committed.is_connected(_on_simulation_committed):
		host.simulation_committed.connect(_on_simulation_committed)
	# A session may already be waiting when the layer binds (load game, or a
	# new session on the same scene). Read what is already published.
	if controller != null and controller.has_method("narrative_service"):
		var service = controller.narrative_service()
		if service != null and service.has_method("active_offer"):
			set_event_offer(service.active_offer())
	if controller != null and controller.has_method("_sync_family_founding_offer"):
		controller._sync_family_founding_offer()
		# Cold load can publish and decorate before this layer is bound. Catch
		# up this subscriber only; do not replay a confirmation to all listeners.
		if controller.has_method("published_family_marker"):
			var published: Dictionary = controller.published_family_marker()
			if published != _family_offer: set_family_offer(published)
	_refresh_tooltips()


func _exit_tree() -> void:
	_release_clock()
	if is_instance_valid(_family_dialog) and _family_dialog.collapsed_changed.is_connected(_on_family_dialog_collapsed_changed):
		_family_dialog.collapsed_changed.disconnect(_on_family_dialog_collapsed_changed)
	_family_dialog = null
	if is_instance_valid(_controller):
		if _controller.narrative_event_offer_changed.is_connected(set_event_offer):
			_controller.narrative_event_offer_changed.disconnect(set_event_offer)
		if _controller.family_founding_offer_changed.is_connected(set_family_offer):
			_controller.family_founding_offer_changed.disconnect(set_family_offer)
	if is_instance_valid(_host) and _host.has_signal("simulation_committed") \
			and _host.simulation_committed.is_connected(_on_simulation_committed):
		_host.simulation_committed.disconnect(_on_simulation_committed)


func _on_simulation_committed(_from_day: int, to_day: int, _generation: int) -> void:
	set_committed_day(to_day)


## 每日提交后刷新当前游戏日，用于显示事件剩余响应期限。
func set_committed_day(day: int) -> void:
	_day = day
	_refresh_tooltips()


func set_event_offer(offer: Dictionary) -> void:
	if NarrativeEventFlow.is_mandatory_offer(offer):
		_event_offer = {}
		_retire(_event_marker)
		return
	_event_offer = offer.duplicate(true)
	_apply_offer(_event_marker, _event_offer)


func set_family_offer(offer: Dictionary) -> void:
	_family_offer = offer.duplicate(true)
	_apply_offer(_family_marker, _family_offer)


func _apply_offer(marker: Marker, offer: Dictionary) -> void:
	if marker == null:
		return
	marker.offer = offer
	if offer.is_empty() or _offer_cell(offer) < 0:
		_retire(marker)
		return
	if marker.shown:
		_refresh_tooltips()
		return
	marker.shown = true
	marker.visible = _position_marker(marker, offer, 0.0)
	_refresh_tooltips()
	if marker.visible:
		_play_appear(marker)
	queue_redraw()


func _retire(marker: Marker) -> void:
	if marker == null:
		return
	marker.shown = false
	marker.opened = false
	marker.offer = {}
	marker.urgent = false
	marker.hovered = false
	if marker.appear_tween != null:
		marker.appear_tween.kill()
		marker.appear_tween = null
	if marker.press_tween != null:
		marker.press_tween.kill()
		marker.press_tween = null
	if marker.burst_tween != null:
		marker.burst_tween.kill()
		marker.burst_tween = null
	marker.visible = false
	marker.modulate.a = 0.0
	marker.scale = Vector2.ONE
	if _holding and not _any_clock_holding_panel_open():
		_release_clock()
	queue_redraw()


## 玩家点开面板：暂停模拟并记住暂停前的状态。
func _hold_clock() -> void:
	if _holding:
		return
	var clock := _clock()
	if clock == null:
		return
	_holding = true
	_held_clock = clock
	_held_was_paused = clock.paused
	if not clock.paused:
		clock.pause(true)
		_sync_worker_clock()


## 面板全部关闭：只有暂停是我们发起的才恢复播放。
func _release_clock() -> void:
	if not _holding:
		return
	_holding = false
	var clock := _held_clock
	var resume := not _held_was_paused
	_held_clock = null
	_held_was_paused = false
	# `resume` already encodes "the pause was ours": a player who had paused
	# before opening the panel keeps their own pause.
	if not is_instance_valid(clock) or not resume:
		return
	clock.pause(false)
	_sync_worker_clock()


func _clock() -> WorldClock:
	if _controller != null and is_instance_valid(_controller):
		return _controller.get("_world_clock") as WorldClock
	return null


func _sync_worker_clock() -> void:
	if _host != null and is_instance_valid(_host) \
			and _host.has_method("_sync_runtime_worker_clock"):
		_host._sync_runtime_worker_clock()


func _on_family_dialog_collapsed_changed(collapsed: bool) -> void:
	if collapsed:
		if _holding and not _any_clock_holding_panel_open():
			_release_clock()
	elif _family_panel_holding_clock():
		_hold_clock()


func _any_clock_holding_panel_open() -> bool:
	return _panel_open(_event_marker) or _family_panel_holding_clock()


func _family_panel_holding_clock() -> bool:
	if _ui_manager == null:
		return false
	if _ui_manager.has_method("is_family_founding_holding_clock"):
		return bool(_ui_manager.is_family_founding_holding_clock())
	return _panel_open(_family_marker)


func _play_appear(marker: Marker) -> void:
	if marker.appear_tween != null:
		marker.appear_tween.kill()
	if _reduces_motion:
		marker.modulate.a = 1.0
		marker.scale = Vector2.ONE
		return
	marker.modulate.a = 0.0
	marker.scale = Vector2(0.55, 0.55)
	var tween := marker.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	marker.appear_tween = tween
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(marker, "scale", Vector2.ONE, UITokens.ANIM_SLOW)
	tween.parallel().tween_property(marker, "modulate:a", 1.0, UITokens.ANIM_MED)
	tween.tween_callback(func() -> void:
		if is_instance_valid(marker):
			marker.appear_tween = null)


func _play_press(marker: Marker) -> void:
	if marker.press_tween != null:
		marker.press_tween.kill()
	if _reduces_motion:
		return
	var tween := marker.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	marker.press_tween = tween
	tween.tween_property(marker, "scale", Vector2(PRESS_SCALE, PRESS_SCALE),
		UITokens.ANIM_FAST).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void:
		if is_instance_valid(marker):
			marker.press_tween = null)


## 点击后先在本层播「翻牌爆开」，再展开面板：气泡压扁、亮起、放大淡出，
## 同时从点击处迸出纸屑与金箔。家族提示会多播一次抽卡音效。
func _play_burst(marker: Marker) -> void:
	marker.opened = true
	if _reduces_motion:
		return
	if marker.burst_tween != null:
		marker.burst_tween.kill()
	var center := marker.position + marker.size * 0.5
	_spawn_burst(center, GOLD_LEAF if marker.shimmer else PARCHMENT)
	var tween := marker.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	marker.burst_tween = tween
	tween.tween_property(marker, "scale", Vector2(1.22, 0.16), 0.09) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(marker, "modulate", Color(1.5, 1.42, 1.15, 1.0), 0.09)
	tween.tween_property(marker, "scale", Vector2(1.55, 1.55), BURST_TIME - 0.09) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(marker, "modulate:a", 0.0, BURST_TIME - 0.09)
	tween.tween_callback(func() -> void:
		if is_instance_valid(marker):
			marker.burst_tween = null)
	queue_redraw()


func _spawn_burst(origin: Vector2, accent: Color) -> void:
	var palette := [accent, PARCHMENT, Color(0.68, 0.20, 0.13), BRASS]
	for index in range(BURST_PARTICLES):
		var angle := TAU * float(index) / float(BURST_PARTICLES) + randf_range(-0.22, 0.22)
		var speed := randf_range(70.0, 210.0)
		_bursts.append({
			"pos": origin,
			"vel": Vector2(cos(angle), sin(angle)) * speed + Vector2(0.0, -40.0),
			"rot": randf_range(0.0, TAU),
			"spin": randf_range(-10.0, 10.0),
			"w": randf_range(4.0, 8.0),
			"h": randf_range(2.5, 5.0),
			"color": palette[index % palette.size()],
			"age": 0.0,
			"life": randf_range(0.36, BURST_DURATION),
		})


## 家族提示每次出现都响一次抽卡音，提示它「有卡可抽」；事件提示沿用普通点击音。
func _play_cue(cue: StringName) -> void:
	var audio := get_node_or_null("/root/GameAudio")
	if audio == null:
		return
	if audio.has_method("play_event_cue") and cue != &"click":
		audio.play_event_cue(cue)
	elif audio.has_method("play_ui"):
		audio.play_ui(cue)


## The markers are ordinary Buttons, so their own `pressed` signal is the only
## click path. A layer-level hit test would never see them: the layer ignores
## the mouse and each button consumes its own click.
func _on_marker_pressed(marker: Marker) -> void:
	if marker == null or not marker.shown or marker.offer.is_empty() or marker.opened:
		return
	var offer := marker.offer.duplicate(true)
	_play_burst(marker)
	_play_cue(&"ideology_draw" if marker.shimmer else &"click")
	_hold_clock()
	if marker == _event_marker:
		event_marker_pressed.emit(offer)
		if _controller != null and _controller.has_method("narrative_flow"):
			var flow = _controller.narrative_flow()
			if flow != null and flow.has_method("open_from_marker"):
				flow.open_from_marker(offer)
	else:
		family_marker_pressed.emit(offer)
		if _ui_manager != null and _ui_manager.has_method("show_family_founding_offer"):
			_ui_manager.show_family_founding_offer(offer)


func bind_family_distribution(layer: ColonizationRouteLayer) -> void:
	_distribution_layer = layer
	_retire_seals(_branch_marks, {})

func _retire_seals(marks: Dictionary, keep: Dictionary) -> void:
	for key in marks.keys():
		if keep.has(key): continue
		marks[key].hide()
		marks[key].queue_free()
		marks.erase(key)

func _clear_house_seals() -> void:
	_retire_seals(_pin_marks, {})
	_retire_seals(_branch_marks, {})

func _place_house_seals() -> void:
	if not is_instance_valid(_pin_board) or _map == null:
		_clear_house_seals()
		return
	var pins: Dictionary = _pin_board.pins
	var branches := _distribution_layer.distribution_for(_map) if is_instance_valid(_distribution_layer) else {}
	if pins.is_empty() and branches.is_empty() and _pin_marks.is_empty() and _branch_marks.is_empty(): return
	_retire_seals(_pin_marks, pins)
	var counts := {}
	var frame := MapDrawnFrame.for_map(_map)
	var current: bool = frame == null or (frame.valid and frame.day == _pin_board.last_view.get("day", -2))
	var screen_to_layer := get_global_transform_with_canvas().affine_inverse()
	for id in pins:
		var cell: int = pins[id].cell if current else -1
		var shown := cell >= 0 and cell < _map.cell_count() and _can_show(cell)
		var center := screen_to_layer * _screen_center(cell) if shown else Vector2.ZERO
		var mark := _seal(_pin_marks, id, id, pins[id].level)
		mark.visible = shown
		if shown:
			mark.position = _seal_corner(center, cell, counts)
			counts[cell] = int(counts.get(cell, 0)) + 1
	if branches.is_empty():
		if not _branch_marks.is_empty(): _retire_seals(_branch_marks, {})
		return
	# At most three persistent pins; the distribution layer may span the world.
	# Reject hidden cells before projection and offscreen cells before allocation.
	var visible_branches := {}
	var screen := get_viewport_rect()
	var local_bounds := screen_to_layer * screen
	var projection := _map_transform()
	var center_x := (projection.affine_inverse() * screen.get_center()).x
	for cell in branches:
		var row: Dictionary = branches[cell]
		if current and pins.has(row.stable_id) and pins[row.stable_id].cell == cell: continue
		if cell < 0 or cell >= _map.cell_count() or not _can_show(cell): continue
		var point := screen_to_layer * _project_cell(cell, projection, center_x)
		var corner := _seal_corner(point, cell, counts)
		if not local_bounds.intersects(Rect2(corner, SEAL_SIZE)): continue
		visible_branches[cell] = true
		var mark := _seal(_branch_marks, cell, row.stable_id, row.prestige)
		mark.position = corner
	_retire_seals(_branch_marks, visible_branches)

const SEAL_SIZE := Vector2(28, 28)

func _seal(marks: Dictionary, key: int, id: int, rank: int) -> HouseSeal:
	if not marks.has(key):
		var seal := HouseSeal.new()
		seal.custom_minimum_size = SEAL_SIZE
		seal.size = seal.custom_minimum_size
		add_child(seal)
		marks[key] = seal
	var mark: HouseSeal = marks[key]
	if mark.prestige != rank or mark._identity != absi(id):
		mark.configure({"stable_id":id, "prestige_level":rank})
	return mark

func _seal_corner(center: Vector2, cell: int, counts: Dictionary) -> Vector2:
	return center + Vector2(-14 + int(counts.get(cell, 0)) * 24, 5)

func _celebrate_house(card: Dictionary, cell: int) -> void:
	if _map == null or cell < 0 or cell >= _map.cell_count() or not _can_show(cell): return
	var target := get_global_transform_with_canvas().affine_inverse() * _screen_center(cell)
	if not get_viewport_rect().has_point(target): return
	var seal := HouseSeal.new()
	add_child(seal)
	seal.size = Vector2(72, 72)
	seal.configure(card)
	seal.position = get_viewport_rect().get_center() - seal.size * 0.5
	var tween := seal.create_tween()
	if not _reduces_motion:
		tween.tween_property(seal, "position", target - seal.size * 0.5, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else: seal.position = target - seal.size * 0.5
	tween.tween_callback(func():
		if not _reduces_motion: _spawn_burst(target, GOLD_LEAF))
	tween.tween_property(seal, "modulate:a", 0.0, 0.42)
	tween.tween_callback(seal.queue_free)

func _process(delta: float) -> void:
	# Particles age even while no map is bound (session teardown), otherwise a
	# burst would stay frozen on screen forever.
	_step_bursts(delta)
	if _map == null and (not _pin_marks.is_empty() or not _branch_marks.is_empty()): _clear_house_seals()
	if _map == null or _camera == null:
		if not _bursts.is_empty():
			queue_redraw()
		return
	_place_house_seals()
	_time += delta
	_reopen_if_dismissed()
	_place(_event_marker, _event_offer, -SIDE_OFFSET, delta)
	_place(_family_marker, _family_offer, SIDE_OFFSET, delta)
	if (_event_marker != null and _event_marker.shown) \
			or (_family_marker != null and _family_marker.shown) \
			or not _bursts.is_empty():
		queue_redraw()


## 面板被玩家关掉但 offer 还在时，把提示重新浮出：家族抉择不会过期，
## 事件则在期限内继续等待。已作答的 offer 由后台清空后走 _retire。
func _reopen_if_dismissed() -> void:
	if _holding and not _any_clock_holding_panel_open():
		_release_clock()
	for marker: Marker in [_event_marker, _family_marker]:
		if marker == null or not marker.shown or not marker.opened:
			continue
		if marker.burst_tween != null:
			continue
		if _panel_open(marker):
			continue
		marker.opened = false
		marker.scale = Vector2.ONE
		marker.modulate = Color.WHITE
		if _position_marker(marker, marker.offer, 0.0):
			_play_appear(marker)


func _panel_open(marker: Marker) -> bool:
	if marker == _event_marker:
		return _ui_manager != null and _ui_manager.has_method("is_narrative_event_modal_open") \
			and bool(_ui_manager.is_narrative_event_modal_open())
	if is_instance_valid(_family_dialog):
		return _family_dialog.is_offer_open() and not _family_dialog.is_collapsed()
	return _ui_manager != null and _ui_manager.has_method("is_family_founding_modal_open") \
		and bool(_ui_manager.is_family_founding_modal_open())


func _step_bursts(delta: float) -> void:
	if _bursts.is_empty():
		return
	for particle in _bursts:
		particle["age"] = float(particle["age"]) + delta
		var vel: Vector2 = particle["vel"]
		particle["vel"] = vel * exp(-delta * 3.2) + Vector2(0.0, 230.0 * delta)
		particle["pos"] = (particle["pos"] as Vector2) + (particle["vel"] as Vector2) * delta
		particle["rot"] = float(particle["rot"]) + float(particle["spin"]) * delta
	_bursts = _bursts.filter(func(particle: Dictionary) -> bool:
		return float(particle["age"]) < float(particle["life"]))


func _place(marker: Marker, offer: Dictionary, x_offset: float, delta: float) -> void:
	if marker == null or not marker.shown:
		return
	if not _position_marker(marker, offer, x_offset):
		marker.visible = false
		return
	if marker.opened:
		# 爆开动画自己淡出；结束后保持隐藏，等 offer 变化再重新浮出。
		marker.visible = marker.burst_tween != null
		return
	marker.visible = true
	# 首次进入视野/屏幕时（如 bind_session 先于相机定位），补播入场动画避免停留在 alpha=0。
	if marker.appear_tween == null and marker.burst_tween == null and marker.modulate.a <= 0.01:
		_play_appear(marker)
	# 悬浮呼吸只在落定后播放，避免和入场/按压缩放叠在一起。
	if marker.appear_tween == null and marker.press_tween == null \
			and marker.burst_tween == null and not _reduces_motion:
		# 家族提示的呼吸幅度更大，和冠冕金辉一起构成「待抽卡」的闪烁。
		var pulse := 1.0 + sin(_time * 1.6 + marker.phase) * (0.045 if marker.shimmer else 0.025)
		var target := Vector2(pulse, pulse) * (HOVER_SCALE if marker.hovered else 1.0)
		marker.scale = marker.scale.lerp(target, minf(delta * 9.0, 1.0))
	if marker.burst_tween != null:
		return
	marker.modulate = _marker_tint(marker)


## 悬停提亮；家族提示叠加一层随时间起伏的金辉，让它在地图上持续闪烁。
func _marker_tint(marker: Marker) -> Color:
	var tint := Color(1.08, 1.06, 1.0, marker.modulate.a) if marker.hovered \
		else Color(1.0, 1.0, 1.0, marker.modulate.a)
	if not marker.shimmer or _reduces_motion:
		return tint
	var sweep := fposmod(_time / SHIMMER_PERIOD + marker.phase * 0.3, 1.0)
	var flash := 0.0
	if sweep < SHIMMER_SPAN:
		flash = sin(sweep / SHIMMER_SPAN * PI)
	var boost := 0.06 + flash * 0.30
	return Color(tint.r + boost, tint.g + boost * 0.92, tint.b + boost * 0.55, tint.a)


func _position_marker(marker: Marker, offer: Dictionary, x_offset: float) -> bool:
	var cell := _offer_cell(offer)
	if cell < 0 or cell >= _map.cell_count() or not _can_show(cell):
		return false
	var center := _screen_center(cell)
	if not get_viewport_rect().grow(marker.size.x).has_point(center):
		return false
	var hex_screen_radius := _hex_size * maxf(_map_transform().get_scale().x, 0.0001)
	var local := get_global_transform_with_canvas().affine_inverse() * center
	var bob := sin(_time * BOB_SPEED + marker.phase) * BOB_AMPLITUDE
	marker.anchor = local
	marker.position = (local + Vector2(x_offset - marker.size.x * 0.5,
		-hex_screen_radius - LIFT + bob)).round()
	return true


func _offer_cell(offer: Dictionary) -> int:
	return int(offer.get("cell_idx", offer.get("cell", -1)))


func _can_show(cell: int) -> bool:
	if _map == null:
		return false
	if MapDrawnFrame.for_map(_map) != null:
		return VisionSolver.displayed_fog_state(_map, cell) == VisionSolver.FOG_VISIBLE
	return cell >= 0 and cell < _map.cell_count()


func _refresh_tooltips() -> void:
	if _event_marker != null and _event_marker.shown:
		_event_marker.urgent = _remaining_days(_event_offer) <= URGENT_DAYS
		_event_marker.tooltip_text = _event_caption(_event_offer)
	if _family_marker != null and _family_marker.shown:
		_family_marker.tooltip_text = "家族抉择\n点击展开候选家族"


## 距离事件消失还有几天；期限未知（老存档）时按"还很充裕"处理。
func _remaining_days(offer: Dictionary) -> int:
	var deadline := int(offer.get("response_deadline_day", -1))
	if deadline < 0 or _day < 0:
		return URGENT_DAYS + 1
	return maxi(0, deadline - _day)


func _event_caption(offer: Dictionary) -> String:
	var title := String(offer.get("title", "")).strip_edges()
	var text := "待处理事件" if title.is_empty() else title
	var deadline := int(offer.get("response_deadline_day", -1))
	if deadline >= 0 and _day >= 0:
		text += "\n剩余 %d 天后消失" % _remaining_days(offer)
	return text


## 牵引线、落影与提示环全部画在本层：按钮是自己的子节点，自然叠在光晕之上。
func _draw() -> void:
	for marker: Marker in [_event_marker, _family_marker]:
		if marker == null or not marker.shown or not marker.visible:
			continue
		var alpha := marker.modulate.a
		if alpha <= 0.01:
			continue
		var center := marker.position + marker.size * 0.5
		var radius := maxf(marker.art_size.x, marker.art_size.y) * 0.5
		var tint := OXBLOOD if marker.urgent else BRASS
		# 落影：把提示"钉"在它所属的地块上。
		draw_set_transform(marker.anchor, 0.0, Vector2(1.0, 0.42))
		draw_circle(Vector2.ZERO, radius * 0.8, Color(SHADOW.r, SHADOW.g, SHADOW.b,
			SHADOW.a * alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_line(marker.anchor, center, Color(TETHER.r, TETHER.g, TETHER.b, TETHER.a * alpha), 2.0)
		draw_circle(marker.anchor, 3.5, Color(tint.r, tint.g, tint.b, 0.85 * alpha))
		if _reduces_motion:
			draw_arc(center, radius * 1.05, 0.0, TAU, 48,
				Color(tint.r, tint.g, tint.b, 0.55 * alpha), 2.5)
			continue
		# 提示环：每轮从图标边缘向外扩散并淡出，剩余天数越少越急。
		var period := URGENT_RING_PERIOD if marker.urgent else RING_PERIOD
		for ring in range(2):
			var t := fposmod(_time / period + marker.phase * 0.25 + ring * 0.5, 1.0)
			draw_arc(center, radius * (1.0 + t * 0.5), 0.0, TAU, 48,
				Color(tint.r, tint.g, tint.b, (1.0 - t) * (0.62 if marker.hovered else 0.45) * alpha),
				lerpf(2.8, 1.1, t))
	_draw_shimmer(_family_marker)
	_draw_bursts()


## 家族提示的冠冕金辉：一条斜向高光每 SHIMMER_PERIOD 扫过图标一次。
func _draw_shimmer(marker: Marker) -> void:
	if marker == null or not marker.shown or not marker.visible or _reduces_motion:
		return
	var alpha := marker.modulate.a
	if alpha <= 0.01:
		return
	var sweep := fposmod(_time / SHIMMER_PERIOD + marker.phase * 0.3, 1.0)
	if sweep >= SHIMMER_SPAN:
		return
	var progress := sweep / SHIMMER_SPAN
	var half := marker.art_size * 0.5
	var center := marker.position + marker.size * 0.5
	var band := maxf(half.x, half.y) * 0.34
	var travel := (half.x + band) * 2.0
	var x := center.x - half.x - band + travel * progress
	var strength := sin(progress * PI) * alpha
	# 斜向高光带：窄而亮的一条 + 两侧较淡的拖影。
	for offset: float in [-band * 0.5, 0.0, band * 0.5]:
		var width := band * (0.28 if is_zero_approx(offset) else 0.55)
		var top := Vector2(x + offset - width * 0.5 + half.y * 0.35, center.y - half.y)
		var poly := PackedVector2Array([
			top,
			top + Vector2(width, 0.0),
			top + Vector2(width - half.y * 0.7, half.y * 2.0),
			top + Vector2(-half.y * 0.7, half.y * 2.0),
		])
		draw_colored_polygon(poly, Color(GOLD_LEAF.r, GOLD_LEAF.g, GOLD_LEAF.b,
			strength * (0.34 if is_zero_approx(offset) else 0.14)))


## 点击提示时迸出的纸屑与金箔；落地后淡出，不留在地图上。
func _draw_bursts() -> void:
	for particle in _bursts:
		var t := float(particle["age"]) / float(particle["life"])
		if t >= 1.0:
			continue
		var color: Color = particle["color"]
		var width := float(particle["w"])
		var height := float(particle["h"])
		draw_set_transform(particle["pos"] as Vector2, float(particle["rot"]), Vector2.ONE)
		draw_rect(Rect2(Vector2(-width * 0.5, -height * 0.5), Vector2(width, height)),
			Color(color.r, color.g, color.b, clampf(1.0 - t * t, 0.0, 1.0)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _map_transform() -> Transform2D:
	var frame := MapDrawnFrame.for_map(_map)
	if frame != null and frame.valid:
		return frame.screen_transform(get_viewport_rect().size)
	return get_viewport().get_canvas_transform()


func _screen_center(cell: int) -> Vector2:
	var projection := _map_transform()
	var center := projection.affine_inverse() * get_viewport_rect().get_center()
	return _project_cell(cell, projection, center.x)


func _project_cell(cell: int, transform: Transform2D, center_x: float) -> Vector2:
	var hex := _map.cell_at(cell)
	var world := HexUtils.cube_to_world(hex.q, hex.r, _hex_size)
	world = HexUtils.nearest_display_world(world, center_x, _wrap)
	return transform * world


