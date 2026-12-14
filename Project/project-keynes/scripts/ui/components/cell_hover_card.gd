extends Control
class_name CellHoverCard

## 地图格子的悬停信息卡：羊皮纸小档案，跟随鼠标。
## 回答「这是什么 / 归谁 / 有多少人 / 有什么」，并在生产效率偏离中性时补一行部门加成。
##
## 为什么不用 MapCamera 发信号：PlayerController 把 MouseMotion 整个交给相机并
## 立刻 set_input_as_handled()，业务层收不到；而指针移到右侧面板后 GUI 会吃掉
## motion，相机更收不到——恰恰是这时卡片最需要消失。所以这里用 _input 置脏 +
## _process 节流的轮询：隐藏时不跑 process，唤醒只靠 _input。
##
## 内容只在 cache_key（格 : 日 : 归属槽 : 因子版本）变化时重建；跟手只写 position。

signal payload_applied(cell_index: int)
## 当前悬停格变化（-1 = 指针不在任何可出信息的格子上）。
## 地图地名层与左侧展板都靠这条信号对齐同一格，避免三处各自解析指针。
signal hover_cell_changed(cell_index: int)

const Layout = preload("res://scripts/ui/components/cell_hover_layout.gd")
const CARD_SIZE := Layout.CARD_SIZE
const POINTER_OFFSET := Layout.POINTER_OFFSET
const EDGE_MARGIN := Layout.EDGE_MARGIN

## 最近一次指针移动后停稳多久才解析新格；扫图时不出卡。
const SETTLE_MSEC := 130
## 指针超过此速度视为"正在扫图"，卡片先退场。
const FAST_MOVE_PX_PER_SEC := 900.0
## 可见但指针静止时，仍定期复检脚下的格子（惯性滑动、缩放都会改变它）。
const REVALIDATE_MSEC := 250
const MOVE_EPSILON_PX := 2.0
const IDLE_SLEEP_MSEC := 1200
## 与 UITokens.MAP_ACTIVITY_MIN_ZOOM 同口径：再小就没有可读的单格了。
const MIN_ZOOM := 0.35

## ── 移动端触摸长按 ──
## 按住多久算长按。取 380ms：必须大于相机判 tap 的 tap_max_time（map_camera.gd:48 = 0.35s），
## 这样够格出卡的那一次按压在松手时必然已经超时，不会再被相机判成一次选格 tap；
## 又短于 Android 系统长按的 500ms，手感不发钝。
const TOUCH_LONG_PRESS_MSEC := 380
## 长按期间手指允许的抖动半径。取 12px：单指静止的真实抖动 3-8px，比鼠标的
## MOVE_EPSILON_PX(2px) 粗得多；而相机判 tap 的位移上限是 10px（移动端 ×1.8 = 18px）。
## 12px 正好夹在两者之间：轻微抖动照常出卡，真拖拽先让卡片退场。
const TOUCH_SLOP_PX := 12.0
## 卡片底边离按下点的高度：手指接触圆约 22px，留 56px 卡面才不会压住指尖。
const TOUCH_LIFT_PX := Layout.TOUCH_LIFT_PX

const FADE_IN_SEC := 0.14
const FADE_OUT_SEC := 0.09
const SETTLE_SCALE := 0.965
const FADE_OUT_SCALE := 0.985

const SHADOW_COLOR := Color(0.10, 0.07, 0.04, 0.18)
const MilitaryRowHelper = preload("res://scripts/ui/components/cell_hover_military_row.gd")

var _map: MapData
var _camera: MapCamera
var _hex_size: float = 22.0
var _view_model: CellHoverViewModel
var _blocked: Callable
var _safe_area: Callable

var _suppressed := false
var _dispatch_mode := false
var _saw_touch := false
## 触摸长按态。_saw_touch 只回答"刚才那次是触摸还是真鼠标"，用来压制悬停路径；
## 下面这组变量承担长按本身的状态机，只由真实 InputEventScreenTouch 驱动。
var _touch_ids: Dictionary = {}
var _touch_press := false
var _touch_hold := false
var _touch_down_index := -1
var _touch_down_at := Vector2.ZERO
var _touch_down_ms := 0
var _dirty := true
var _dismissing := false
var _shown_key := ""
var _shown_cell := -1
var _emitted_cell := -1
var _payload: Dictionary = {}
## 需要避让的矩形（左侧悬停展板）：卡片不许压在它上面，否则两块浮层互相遮挡。
var _avoid_rect := Rect2()
var _pins: Control
var _layout := Layout.new()

var _last_motion_ms := 0
var _last_input_ms := 0
var _last_resolve_ms := 0
var _pointer_speed := 0.0
var _last_pointer := Vector2(-1, -1)

var _tween: Tween

@onready var _shadow: PanelContainer = $Shadow
@onready var _paper: PanelContainer = $Paper
@onready var _title: Label = $Paper/Body/Header/Text/Title
@onready var _country_icon: IconBadge = $Paper/Body/Header/Text/CountryRow/Icon
@onready var _country_name: Label = $Paper/Body/Header/Text/CountryRow/Name
@onready var _region: Label = $Paper/Body/Header/Region
@onready var _tags: Array[Label] = [
	$Paper/Body/TagRow/Tag1, $Paper/Body/TagRow/Tag2, $Paper/Body/TagRow/Tag3]
@onready var _pop_label: Label = $Paper/Body/PopRow/PopLabel
@onready var _pop_value: Label = $Paper/Body/PopRow/Value
@onready var _pop_unit: Label = $Paper/Body/PopRow/Unit
@onready var _tier_badge: PanelContainer = $Paper/Body/PopRow/TierBadge
@onready var _tier_text: Label = $Paper/Body/PopRow/TierBadge/Text
@onready var _chips: Array[PanelContainer] = [
	$Paper/Body/ResourceRow/Chip1, $Paper/Body/ResourceRow/Chip2,
	$Paper/Body/ResourceRow/Chip3]
@onready var _species_row: HFlowContainer = $Paper/Body/SpeciesRow
@onready var _efficiency_row: HBoxContainer = $Paper/Body/EfficiencyRow
@onready var _efficiency_indent: Control = $Paper/Body/EfficiencyRow/Indent
@onready var _efficiency_items: HFlowContainer = $Paper/Body/EfficiencyRow/Items

@onready var _resource_note: Label = $Paper/Body/ResourceRow/Note


func _ready() -> void:
	# DossierChart 等基类会把 mouse_filter 设成 PASS；卡片必须永久穿透，
	# 否则 320×176 会吃掉整块地图的点击与拖拽。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 暂停菜单打开时也要能自己隐藏，否则会冻结在画面上。
	process_mode = PROCESS_MODE_ALWAYS
	visible = false
	modulate.a = 1.0
	scale = Vector2.ONE
	size = CARD_SIZE
	_apply_shadow_style()
	set_process(false)


func _apply_shadow_style() -> void:
	if _paper == null or _shadow == null:
		return
	var paper_style := _paper.get_theme_stylebox("panel")
	if paper_style == null:
		return
	# StyleBox 是主题共享资源：不 duplicate 会把所有 PKPaperPopup 一起调暗。
	var shadow_style := paper_style.duplicate()
	if shadow_style is StyleBoxTexture:
		(shadow_style as StyleBoxTexture).modulate_color = SHADOW_COLOR
	_shadow.add_theme_stylebox_override("panel", shadow_style)


func configure(map: MapData, camera: MapCamera, hex_size: float,
		view_model: CellHoverViewModel, blocked: Callable, safe_area: Callable) -> void:
	_map = map
	_camera = camera
	_hex_size = hex_size
	_view_model = view_model
	_blocked = blocked
	_safe_area = safe_area
	reset_for_world()


func reset_for_world() -> void:
	dismiss(true)
	_payload.clear()
	_shown_key = ""
	_shown_cell = -1
	_dirty = true
	_saw_touch = false
	_touch_ids.clear()
	_abort_touch(false)
	_pointer_speed = 0.0
	_last_pointer = Vector2(-1, -1)


func set_suppressed(suppressed: bool) -> void:
	_suppressed = suppressed
	if suppressed:
		_abort_touch(false)
		dismiss(true)


func set_dispatch_mode(enabled: bool) -> void:
	if _dispatch_mode == enabled: return
	_dispatch_mode = enabled
	_dirty = true
	if visible and _shown_cell >= 0:
		if is_cell_available(_shown_cell): apply_payload(_payload, false)
		else: _abort_touch(true)


## 由左侧展板在显隐时推送：空矩形表示当前没有需要避让的浮层。
func set_avoid_rect(rect: Rect2) -> void:
	if rect != _avoid_rect:
		_avoid_rect = rect
		_dirty = true


func current_cell_index() -> int:
	return _shown_cell


## 只在真的换格时发信号：dismiss() 会被每帧的抑制路径重复调用，
## 每次都广播会让下游展板与地名层跟着空转。
func _sync_hover_cell_signal() -> void:
	if _shown_cell == _emitted_cell:
		return
	_emitted_cell = _shown_cell
	hover_cell_changed.emit(_shown_cell)


func payload() -> Dictionary:
	return _payload


# ───────────────────────────── 输入 ─────────────────────────────

func _input(event: InputEvent) -> void:
	if _suppressed:
		return
	if event is InputEventScreenTouch:
		_on_screen_touch(event as InputEventScreenTouch)
		return
	if event is InputEventScreenDrag:
		_on_screen_drag(event as InputEventScreenDrag)
		return
	if event is InputEventMagnifyGesture or event is InputEventPanGesture:
		# 触控板捏合 / 双指拖移：等同"视野在动"。真鼠标不会发这两类事件，
		# 所以只在触摸态下动作，桌面轨迹一行不改。
		if _touch_press or _touch_hold:
			_abort_touch(true)
		return
	if event is not InputEventMouseMotion:
		return
	if _touch_press or _touch_hold:
		var probe := event as InputEventMouseMotion
		# 真鼠标接手：桌面上用 emulate_touch_from_mouse 自测完长按，鼠标一动就交回悬停路径。
		if probe.device != -1:
			_abort_touch(true)
	var motion := event as InputEventMouseMotion
	# device == -1 是触摸被 emulate_mouse_from_touch 合成的鼠标事件。
	if motion.device == -1:
		_saw_touch = true
		_on_touch_moved(motion.position)
		return
	_saw_touch = false
	var now := Time.get_ticks_msec()
	var delta_ms := maxf(float(now - _last_motion_ms), 8.0)
	var moved := motion.position.distance_to(_last_pointer)
	_pointer_speed = motion.relative.length() / (delta_ms / 1000.0)
	_last_motion_ms = now
	_last_input_ms = now
	if moved >= MOVE_EPSILON_PX or _last_pointer.x < 0.0:
		_dirty = true
		_last_pointer = motion.position
	if not is_processing():
		set_process(true)


# ───────────────────────────── 触摸长按 ─────────────────────────────
#
# 口径：移动端长按出卡，tap 仍归相机（player_controller._unhandled_input 的选格逻辑），
# 本文件只旁观事件、绝不 set_input_as_handled / accept_event，卡片本身 MOUSE_FILTER_IGNORE。

func _on_screen_touch(t: InputEventScreenTouch) -> void:
	_saw_touch = true
	_last_input_ms = Time.get_ticks_msec()
	if t.pressed:
		_touch_ids[t.index] = true
		if _touch_ids.size() > 1:
			# 第二根手指落下：让给相机做捏合，卡片不上场。
			_abort_touch(true)
			return
		if visible or _touch_hold:
			# 新一轮触摸按下：上一张钉住的卡先收掉。
			_touch_hold = false
			dismiss(true)
		_touch_press = true
		_touch_down_index = t.index
		_touch_down_at = t.position
		_touch_down_ms = _last_input_ms
		if not is_processing():
			set_process(true)
		return
	_touch_ids.erase(t.index)
	if t.index != _touch_down_index:
		return
	# 松手：长按已出卡就留着（手指一抬卡就没了等于没做）；没出卡就作废本次按压，
	# 事件原样留给相机做 tap 判定。
	_touch_down_index = -1
	_touch_press = false


func _on_screen_drag(d: InputEventScreenDrag) -> void:
	_saw_touch = true
	_last_input_ms = Time.get_ticks_msec()
	if d.index == _touch_down_index:
		_on_touch_moved(d.position)
	elif _touch_press or _touch_hold:
		# 不属于当前按压的那根手指（捏合的另一指）在动：视野在动，卡片退场。
		_abort_touch(true)


## 手指位移判定：超过 TOUCH_SLOP_PX 就是拖拽平移，不是长按。
func _on_touch_moved(pos: Vector2) -> void:
	if _touch_down_index < 0 or not (_touch_press or _touch_hold):
		# 没有进行中的按压：触摸在移，悬停路径没有任何可指向的东西。
		dismiss(true)
		return
	if pos.distance_to(_touch_down_at) > TOUCH_SLOP_PX:
		_abort_touch(true)


func _abort_touch(dismiss_card: bool) -> void:
	_touch_press = false
	_touch_hold = false
	_touch_down_index = -1
	if dismiss_card:
		dismiss(true)


## 由 _process 在触摸态下调用。单指按住时相机的 _pan_active 恒为真（模拟鼠标按下就会
## _begin_pan，见 map_camera.gd:331），所以这里不能用 is_panning() 判"手在动"，
## 只能靠 _on_touch_moved 的位移容差。
func _process_touch(now: int) -> void:
	if get_tree().paused or (_blocked.is_valid() and bool(_blocked.call())):
		_abort_touch(true)
		return
	if _map == null or _camera == null or _view_model == null:
		_abort_touch(true)
		return
	if _touch_press:
		# 按住未到时长：只等计时，不解析、不出卡。
		if not _safe_rect().has_point(_touch_down_at) or _camera.zoom.x < MIN_ZOOM:
			_abort_touch(false)
			return
		if now - _touch_down_ms < TOUCH_LONG_PRESS_MSEC:
			return
		_show_touch_card(now)
		return
	_move_to(_touch_down_at, _safe_rect(), true)
	if _touch_down_index >= 0:
		# 手指按住出卡期间由 _on_touch_moved 的 TOUCH_SLOP_PX 盯住位移。
		return
	if _camera.is_zooming() or _camera.zoom.x < MIN_ZOOM:
		_abort_touch(true)


func _show_touch_card(now: int) -> void:
	var anchor := _touch_down_at
	var safe := _safe_rect()
	var world := _camera.safe_screen_to_world(anchor)
	var cell: HexCell = HexUtils.world_to_wrapped_cell(_map, world, _hex_size)
	if cell == null or int(cell.index) < 0 or not is_cell_available(int(cell.index)):
		_abort_touch(true)
		return
	var built := _view_model.build(cell)
	if not bool(built.get("ok", false)):
		_abort_touch(true)
		return
	_touch_press = false
	_touch_hold = true
	_dirty = false
	_last_resolve_ms = now
	apply_payload(built)
	_move_to(anchor, safe, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch_ids.clear()
		_abort_touch(false)
		dismiss(true)


# ───────────────────────────── 轮询 ─────────────────────────────

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	_update_hover(now)
	if _map == null or VisionSolver.displayed_fields_available(_map): _sleep_if_idle(now)


func _update_hover(now: int) -> void:
	if _shown_cell >= 0 and _map != null:
		if not is_cell_available(_shown_cell):
			_payload = {}
			_abort_touch(true)
			_dirty = true
			return
		var limited := not VisionSolver.displayed_cell_visible(_map, _shown_cell)
		if limited != bool(_payload.get("geography_only", false)):
			if _view_model == null:
				_abort_touch(true)
				return
			apply_payload(_view_model.build(_map.cell_at(_shown_cell)), false)
	if get_tree().paused or _suppressed or (_blocked.is_valid() and bool(_blocked.call())):
		dismiss(true)
		return
	# 触摸长按态必须排在下一行的 is_panning / _saw_touch 之前分流：单指按住不动时
	# 相机的 _pan_active 一直为真，走下面那条会把刚出的卡立刻打掉。
	if _touch_press or _touch_hold:
		_process_touch(now)
		return
	if _saw_touch or _camera == null or _map == null or _view_model == null:
		dismiss(false)
		return
	if _camera.is_panning() or _camera.is_zooming():
		dismiss(false)
		return
	if _camera.zoom.x < MIN_ZOOM:
		dismiss(false)
		return

	var screen := get_viewport().get_mouse_position()
	var safe := _safe_rect()
	if not safe.has_point(screen) or _is_ui_hit(get_viewport().gui_get_hovered_control()) \
			or (_view_model != null and _view_model.has_military_command_at(screen)):
		dismiss(false)
		return

	# 「快速移动」只在这一段静止时间内有约束力：指针已经停稳 130ms 后，
	# 上一次记录的瞬时速度就是过期数据了。否则「甩一下鼠标再停住」会因为
	# 速度值再也不会被刷新，把卡片永久锁死。
	if _pointer_speed > FAST_MOVE_PX_PER_SEC and now - _last_motion_ms < SETTLE_MSEC:
		dismiss(false)
		return
	if now - _last_motion_ms < SETTLE_MSEC:
		return

	var world := _camera.safe_screen_to_world(screen)
	var cell: HexCell = HexUtils.world_to_wrapped_cell(_map, world, _hex_size)
	if cell == null or int(cell.index) < 0:
		dismiss(false)
		return

	# 高倍速（>=4x）下地图贴图节流到 ~5Hz，displayed_fields_current() 会长期为假；
	# 悬停卡只需已发布的有效绘制帧（迷雾数组可读），不必等贴图追上最新提交，否则
	# 会连带阻塞 hover_cell_changed 与左上角展板的预取和弹出。
	if not VisionSolver.displayed_fields_available(_map):
		dismiss(true)
		return
	if not is_cell_available(int(cell.index)):
		dismiss(false)
		return
	if not _dirty and now - _last_resolve_ms < REVALIDATE_MSEC:
		_move_to(screen, safe)
		return

	_dirty = false
	_last_resolve_ms = now
	var payload := _view_model.build(cell)
	if not bool(payload.get("ok", false)):
		dismiss(false)
		return
	if visible and _shown_key == String(payload.get("cache_key", "")):
		_move_to(screen, safe)
		return
	apply_payload(payload)
	_move_to(screen, safe)


func _sleep_if_idle(now: int) -> void:
	# 可见时绝不休眠：面板/弹窗/暂停可能在指针完全静止的情况下打开，
	# 一旦停掉轮询卡片就会赖在屏幕上不走。
	if visible:
		return
	if now - _last_input_ms < IDLE_SLEEP_MSEC:
		return
	set_process(false)


func _is_ui_hit(control: Control) -> bool:
	if control == null:
		return false
	var node: Node = control
	while node != null:
		if node == self:
			return false
		if node is Control:
			var c := node as Control
			if c.is_visible_in_tree() and c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				return true
		node = node.get_parent()
	return false


func is_cell_available(idx: int) -> bool:
	var fog := CellHoverViewModel.map_knowledge(_map, idx)
	return (fog == VisionSolver.FOG_VISIBLE and VisionSolver.displayed_cell_visible(_map, idx)) or (_dispatch_mode and fog == VisionSolver.FOG_EXPLORED)


func _safe_rect() -> Rect2:
	if _safe_area.is_valid():
		var rect = _safe_area.call()
		if rect is Rect2 and (rect as Rect2).size.x > 0.0:
			return rect as Rect2
	return get_viewport_rect()


func bind_pin_board(board: Control) -> void:
	_pins = board


func _placement(screen: Vector2, safe: Rect2, touch: bool) -> Rect2:
	var pins := _pins.get_global_rect() if is_instance_valid(_pins) and _pins.is_visible_in_tree() else Rect2()
	return _layout.resolve(screen, get_viewport_rect().size, safe, size, touch, _avoid_rect, pins)


func _move_to(screen: Vector2, safe: Rect2, touch := false) -> void:
	var rect := _placement(screen, safe, touch)
	# Keep the hovered hex for the planner even when there is no room for the paper.
	_paper.visible = rect.has_area()
	_shadow.visible = _paper.visible
	if _paper.visible: _set_screen_position(rect.position)


func _set_screen_position(global_pos: Vector2) -> void:
	var parent := get_parent() as Control
	position = global_pos - parent.global_position if parent != null else global_pos


static func avoid_overlap(origin: Vector2, size: Vector2, avoid: Rect2, safe: Rect2) -> Vector2:
	return Layout.avoid_overlap(origin, size, avoid, safe)


static func fits_right_of(edge: float, safe: Rect2, card_width: float = CARD_SIZE.x) -> bool:
	return Layout.fits_right_of(edge, safe, card_width)


static func placement_rect(pointer: Vector2, viewport: Vector2, safe: Rect2, card_size: Vector2 = CARD_SIZE) -> Rect2:
	return Layout.placement_rect(pointer, viewport, safe, card_size)


static func placement_rect_for_touch(pointer: Vector2, viewport: Vector2, safe: Rect2, card_size: Vector2 = CARD_SIZE) -> Rect2:
	return Layout.placement_rect_for_touch(pointer, viewport, safe, card_size)


# ───────────────────────────── 渲染 ─────────────────────────────

func apply_payload(new_payload: Dictionary, animate: bool = true) -> void:
	if not bool(new_payload.get("ok", false)):
		dismiss(true)
		return
	var key := String(new_payload.get("cache_key", ""))
	var same_key := key == _shown_key
	_payload = new_payload
	_shown_key = key
	_shown_cell = int(new_payload.get("cell_index", -1))

	_title.text = String(new_payload.get("title", ""))
	_region.text = String(new_payload.get("region", ""))
	var cname := String(new_payload.get("country_name", ""))
	var dname := String(new_payload.get("district_name", ""))
	_country_name.text = ("%s · %s" % [cname, dname]) if not dname.is_empty() and not cname.is_empty() else cname
	_country_icon.set_semantic(&"metric.territory",
		UITokens.DOSSIER_UMBER if bool(new_payload.get("country_owned", false)) else UITokens.DOSSIER_INK_MUTED)

	for line in [$Paper/Body/Rule1, $Paper/Body/TagRow, $Paper/Body/PopRow, $Paper/Body/Rule2, $Paper/Body/ResourceRow]:
		line.visible = not new_payload.get("geography_only", false)
	_apply_tags(new_payload.get("tags", []))
	_apply_population(new_payload)
	_apply_resources(new_payload)
	_apply_species_and_military(new_payload.get("species", []), new_payload.get("military", {}),
		new_payload.get("efficiency", []))

	_sync_hover_cell_signal()
	payload_applied.emit(_shown_cell)
	if not visible:
		_show(animate)
	elif same_key:
		_pulse_header()


func _apply_tags(tags: Array) -> void:
	for i in _tags.size():
		var label := _tags[i]
		if i >= tags.size():
			label.visible = false
			continue
		var tag: Dictionary = tags[i]
		label.text = String(tag.get("name", ""))
		label.visible = not label.text.is_empty()
		var tick := label.get_node_or_null("Tick") as ColorRect
		if tick != null:
			tick.color = tag.get("color", UITokens.DOSSIER_UMBER)
			tick.visible = label.visible


func _apply_population(new_payload: Dictionary) -> void:
	var row := CellHoverViewModel.format_population_row(new_payload, _dispatch_mode)
	_pop_label.text = String(row["label"])
	_pop_value.text = String(row["value"])
	_pop_value.add_theme_font_size_override("font_size", int(row["size"]))
	_pop_value.add_theme_color_override("font_color", row["color"])
	_pop_unit.visible = bool(row["unit_visible"])
	_pop_unit.text = String(row["unit"])
	var tier := String(row["tier"])
	_tier_badge.visible = not tier.is_empty()
	_tier_text.text = tier
	_tier_text.modulate.a = float(row["tier_alpha"])


func _apply_resources(new_payload: Dictionary) -> void:
	var rows: Array = new_payload.get("resources", [])
	for i in _chips.size():
		var chip := _chips[i]
		if i >= rows.size():
			chip.visible = false
			continue
		_apply_chip(chip, rows[i])
		chip.visible = true
	_resource_note.visible = rows.is_empty()
	_resource_note.text = String(new_payload.get("resource_note", ""))


## 保留图标槽；跨日刷新只改内容，避免快进时销毁节点。
func _apply_species_and_military(rows: Array, military: Dictionary, efficiency: Array = []) -> void:
	while _species_row.get_child_count() < rows.size():
		var entry := UIControlParts.h_box_container()
		entry.custom_minimum_size = Vector2(0, 20)
		entry.add_theme_constant_override("separation", 2)
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := IconBadge.new()
		icon.custom_minimum_size = Vector2(20, 20)
		entry.add_child(icon)
		var label := UIControlParts.label()
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.add_child(label)
		_species_row.add_child(entry)
	for i in _species_row.get_child_count():
		var entry := _species_row.get_child(i) as HBoxContainer
		entry.visible = i < rows.size()
		if not entry.visible:
			continue
		var row: Dictionary = rows[i]
		(entry.get_child(0) as IconBadge).set_semantic(StringName(row.get("id", "")), UITokens.ECO)
		(entry.get_child(1) as Label).text = String(row.get("text", ""))
	_species_row.visible = not rows.is_empty()
	# 按内容宽度紧接排列，行数计算与 FlowContainer 的换行一致。
	var available_width := _paper.size.x - _paper.get_theme_stylebox("panel").get_minimum_size().x
	var extra_height := Layout.flow_height(_species_row, available_width)
	extra_height += _apply_efficiency(efficiency)
	extra_height += MilitaryRowHelper.apply($Paper/Body as VBoxContainer, military)
	if _payload.get("geography_only", false): extra_height = 84.0 - CARD_SIZE.y
	custom_minimum_size = CARD_SIZE + Vector2(0, extra_height)
	size = custom_minimum_size
	_paper.offset_bottom = CARD_SIZE.y - 10.0 + extra_height
	_shadow.offset_bottom = CARD_SIZE.y - 7.0 + extra_height


func _apply_efficiency(rows: Array) -> float:
	if _efficiency_row == null or _efficiency_items == null:
		return 0.0
	while _efficiency_items.get_child_count() < rows.size():
		var pair := UIControlParts.h_box_container()
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_theme_constant_override("separation", 3)
		pair.alignment = BoxContainer.ALIGNMENT_END
		var name_label := UIControlParts.label()
		name_label.name = "Name"
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_child(name_label)
		var value_label := UIControlParts.label()
		value_label.name = "Value"
		value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		value_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_child(value_label)
		_efficiency_items.add_child(pair)
	for i in _efficiency_items.get_child_count():
		var pair := _efficiency_items.get_child(i) as HBoxContainer
		pair.visible = i < rows.size()
		if not pair.visible:
			continue
		var row: Dictionary = rows[i]
		var lead := bool(row.get("lead", i == 0))
		var name_label := pair.get_node("Name") as Label
		var value_label := pair.get_node("Value") as Label
		name_label.text = String(row.get("label", ""))
		value_label.text = String(row.get("percent", ""))
		name_label.add_theme_font_size_override("font_size", 12)
		name_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		value_label.add_theme_font_size_override("font_size", 17 if lead else 12)
		value_label.add_theme_color_override("font_color",
			UITokens.DOSSIER_VERDIGRIS if bool(row.get("positive", false)) else UITokens.DOSSIER_OXBLOOD)
	_efficiency_row.visible = not rows.is_empty()
	if rows.is_empty():
		return 0.0
	if _efficiency_indent != null and _pop_label != null:
		_efficiency_indent.custom_minimum_size.x = _pop_label.get_combined_minimum_size().x \
			+ _pop_label.get_parent().get_theme_constant("separation")
	var available_width := _efficiency_items.size.x
	if available_width < 40.0:
		var paper_style := _paper.get_theme_stylebox("panel")
		var inset := 0.0 if paper_style == null else paper_style.get_minimum_size().x
		available_width = _paper.size.x - inset - 36.0
	return Layout.flow_height(_efficiency_items, available_width, 72.0)


func _apply_chip(chip: PanelContainer, row: Dictionary) -> void:
	var icon := chip.get_node("Line/Icon") as IconBadge
	if icon != null:
		icon.set_semantic(StringName(row.get("icon", &"economy.resource")),
			UITokens.DOSSIER_INK_SOFT)
	var name_label := chip.get_node("Line/Info/Name") as Label
	if name_label != null:
		name_label.text = String(row.get("name", ""))
	var density_label := chip.get_node("Line/Info/DensityRow/Density") as Label
	if density_label != null:
		density_label.text = String(row.get("density_name", ""))
	var pips := chip.get_node("Line/Info/DensityRow/Pips") as HBoxContainer
	if pips != null:
		var level := int(row.get("density_level", 0))
		for i in pips.get_child_count():
			var pip := pips.get_child(i) as ColorRect
			if pip != null:
				pip.color = UITokens.DOSSIER_BRASS if i < level else UITokens.DOSSIER_TRACK


# ───────────────────────────── 动画 ─────────────────────────────

func _show(animate: bool) -> void:
	_kill_tween()
	_dismissing = false
	visible = true
	if not animate or UIAnimation.reduced_motion():
		modulate.a = 1.0
		scale = Vector2.ONE
		return
	modulate.a = 0.0
	scale = Vector2.ONE * SETTLE_SCALE
	# 缩放锚点放在背离指针的那一角，视觉上"从指针旁展开"。
	pivot_offset = size - Vector2(8.0, 8.0)
	_tween = create_tween().set_parallel(true)
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, FADE_IN_SEC)
	_tween.tween_property(self, "scale", Vector2.ONE, FADE_IN_SEC)


func _pulse_header() -> void:
	if UIAnimation.reduced_motion():
		return
	var lead := $Paper/Body/Rule1/Lead as ColorRect
	if lead == null:
		return
	lead.modulate.a = 0.35
	var tween := create_tween()
	tween.tween_property(lead, "modulate:a", 1.0, 0.08)
	tween.tween_property(lead, "modulate:a", 0.75, 0.08)


func dismiss(immediate: bool = true) -> void:
	if not visible or (_dismissing and not immediate):
		_sync_hover_cell_signal()
		return
	_shown_key = ""
	_shown_cell = -1
	_sync_hover_cell_signal()
	if immediate or UIAnimation.reduced_motion():
		_kill_tween()
		visible = false
		_dismissing = false
		modulate.a = 1.0
		scale = Vector2.ONE
		return
	_dismissing = true
	_kill_tween()
	_tween = create_tween().set_parallel(true)
	_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_OUT_SEC)
	_tween.tween_property(self, "scale", Vector2.ONE * FADE_OUT_SCALE, FADE_OUT_SEC)
	_tween.chain().tween_callback(_finish_dismiss)


func _finish_dismiss() -> void:
	_dismissing = false
	visible = false
	modulate.a = 1.0
	scale = Vector2.ONE

func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null

## 截图 QA / 单测专用：绕过指针状态机，直接在指定屏幕位置显示某格。
func debug_show_cell(cell_index: int, screen_pos: Vector2) -> bool:
	if _map == null or _view_model == null or not is_cell_available(cell_index):
		return false
	var cell := _map.cell_at(cell_index)
	if cell == null:
		return false
	var built := _view_model.build(cell)
	if not bool(built.get("ok", false)):
		return false
	apply_payload(built, false)
	modulate.a = 1.0
	scale = Vector2.ONE
	_move_to(screen_pos, _safe_rect())
	return visible and _paper.visible
