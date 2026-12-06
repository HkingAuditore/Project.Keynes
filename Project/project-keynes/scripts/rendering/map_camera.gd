# map_camera.gd
# 地图浏览相机：统一处理 桌面（鼠标 + 键盘）与 移动端（触摸 + 捏合）交互。
#
# 桌面：
#   - 左键 / 右键 / 中键 拖拽平移（区分点按与拖拽：仅"点按"才发出 tile_tapped 选格）
#   - 滚轮平滑缩放（锚定鼠标位置）
#   - 键盘 +/- 缩放（锚定视口中心）
#   - 双击放大（锚定鼠标位置）
#   - 拖拽松手后带惯性滑动
#
# 移动端：
#   - 单指拖拽平移（经 emulate_mouse_from_touch 走鼠标路径，统一逻辑）
#   - 单指点按选格、双击放大
#   - 双指捏合缩放（锚定双指中心）+ 双指中心平移
#   - 多指手势期间屏蔽模拟鼠标，避免误平移 / 误选格
#
# 用法：作为主场景的 Camera2D，调用 set_world_bounds(rect) 限制可视范围；
#       连接 tile_tapped(world_pos) 信号做地块选择；
#       选中后用 ensure_point_visible(world_pos, safe_area) 在不重置缩放的前提下把地块移出 UI 遮挡。
#
# [pan-strict 2026-11-03] 可视范围是硬约束：视口永远完整落在世界矩形内，绝不推出边界。
# 越界露出的就是 Viewport 的 clear color（#4a4a4a 灰底）。低倍率"拖不动"由最小倍率地板
# 解决（fit_to_viewport(fill_safe_area=true) 抬到"铺满整块视口"），不靠放松夹取。

class_name MapCamera
extends Camera2D

const DrawnFrame = preload("res://scripts/rendering/map_drawn_frame.gd")
const ConvexBoundsScript = preload("res://scripts/rendering/map_camera_convex_bounds.gd")
var drawn_frame: DrawnFrame

# 当用户"点按"（而非拖拽/捏合）地图时发出，参数为世界坐标。由 main.gd 连接做选格。
signal tile_tapped(world_pos: Vector2)
# 右键短按（未拖拽平移）时发出，用于部队快捷行军/攻击。
signal tile_right_tapped(world_pos: Vector2)
signal zoom_changed(value: float)
signal view_changed(world_rect: Rect2, center: Vector2, zoom_value: float)

@export var zoom_min: float = 0.25
@export var zoom_max: float = 6.0
## [mobile-zoom-compensate 2026-11-03] 允许 set_view_scale_compensation() 收紧有效上限。
## 关掉它 = 回到「zoom_max 就是物理上限」的旧行为（QA / 排查用）。
@export var zoom_max_compensated: bool = true
@export var zoom_step: float = 1.15
@export var pan_button: MouseButton = MOUSE_BUTTON_RIGHT
# 缩放平滑速度（越大越快到位）。滚轮/键盘缩放走平滑插值，捏合走即时跟手。
@export var zoom_smooth_speed: float = 14.0
# 拖拽松手后的惯性
@export var pan_inertia_enabled: bool = true
@export var pan_friction: float = 7.0          # 惯性衰减系数（越大停得越快）
@export var pan_inertia_min_speed: float = 6.0 # 低于此速度（世界单位/秒）直接停下
# 点按判定：移动小于阈值且时间短，才算 tap（否则视为拖拽，不选格）
@export var tap_max_move_px: float = 10.0
@export var tap_max_time: float = 0.35
# 双击/双指轻点放大
@export var double_tap_time: float = 0.30
@export var double_tap_zoom_factor: float = 1.8
# 键盘缩放每次的倍率
@export var key_zoom_step: float = 1.25
@export_range(8.0, 512.0, 8.0) var view_change_world_threshold: float = 96.0
@export_range(0.001, 0.10, 0.001) var view_change_zoom_ratio: float = 0.01

var _world_bounds: Rect2 = Rect2()
var _pan_convex_bounds: ConvexBoundsScript = null
var _fit_floor_zoom: float = 0.0
var _horizontal_wrap_enabled: bool = false
var _horizontal_wrap_period_x: float = 0.0
# [mobile-zoom-compensate 2026-11-03] 1 world unit 被视口放大成多少个物理像素。
# 移动端 content_scale_mode=CANVAS_ITEMS（scripts/ui/mobile_ui_scaling.gd）之后实际是
# zoom × total_scale；桌面/Web 恒 1.0（除以 1.0 逐位不变，桌面行为保持原样）。
var _view_scale_compensation: float = 1.0

# ── 平滑缩放状态 ──
var _target_zoom: Vector2 = Vector2.ONE
var _zoom_anchor_screen: Vector2 = Vector2.ZERO
var _last_emitted_zoom: float = -1.0
var _last_emitted_view_center: Vector2 = Vector2(INF, INF)
var _last_emitted_view_size: Vector2 = Vector2.ZERO
var _last_emitted_view_zoom: float = -1.0

## [camera-zoom-qa] 截图用的强制倍率（pk_debug.cfg [camera] zoom），及保持到期的时刻。
var _qa_zoom: float = 0.0
var _qa_zoom_until_ms: int = 0

# ── 鼠标/单指平移与点按状态 ──
var _pan_active: bool = false          # 是否正在用鼠标按键拖拽平移
var _press_active: bool = false        # 左键/单指是否按下（用于 tap 判定）
var _press_screen: Vector2 = Vector2.ZERO
var _press_time_ms: int = 0
var _press_moved: float = 0.0          # 按下后累计移动像素
var _right_press_active: bool = false
var _right_press_screen: Vector2 = Vector2.ZERO
var _right_press_time_ms: int = 0
var _right_press_moved: float = 0.0
# ── 惯性 ──
var _pan_velocity: Vector2 = Vector2.ZERO   # 世界单位/秒
var _prev_position: Vector2 = Vector2.ZERO
var _measuring_pan: bool = false

# ── 平滑聚焦动画（ensure_point_visible 使用）──
var _pan_anim_active: bool = false
var _pan_anim_target: Vector2 = Vector2.ZERO

# ── 双击放大 ──
var _last_tap_time_ms: int = 0
var _last_tap_screen: Vector2 = Vector2.ZERO

# ── 触摸/捏合 ──
var _touches: Dictionary = {}          # finger index -> 屏幕坐标
var _pinching: bool = false
var _pinch_last_dist: float = 0.0
var _pinch_last_mid: Vector2 = Vector2.ZERO
# 多指手势守卫：本次按压周期内出现过多指时置位，松手 tap 时据此屏蔽误选格
var _multitouch_guard: bool = false
var _two_tap_ms := 0
var _two_tap_dist := 0.0
var _two_tap_mid := Vector2.ZERO

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		clear_touch_state()

func clear_touch_state() -> void:
	_touches.clear(); _pinching = false; _multitouch_guard = false
	_two_tap_ms = 0; _press_active = false; _end_pan()

func _ready() -> void:
	make_current()
	_target_zoom = zoom
	_prev_position = position
	set_process(true)
	_emit_zoom_changed_if_needed()
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_emit_view_changed_if_needed(true)
	# [camera-zoom-qa 2026-11-03] 截图/复现用：pk_debug.cfg 写 [camera] zoom=3.0 可让
	# 相机开局就停在指定倍率（桌面跑一次就能看到高倍率下的 dither/徽章细节）。
	var zoom_cfg := ConfigFile.new()
	if zoom_cfg.load("user://pk_debug.cfg") == OK:
		var z := float(zoom_cfg.get_value("camera", "zoom", 0.0))
		if z > 0.0:
			_qa_zoom = clampf(z, _minimum_zoom(), zoom_max)
			_qa_zoom_until_ms = Time.get_ticks_msec() + 8000
			print("[camera-zoom-qa] zoom=%.2f (held for 8s)" % _qa_zoom)

func set_world_bounds(bounds: Rect2) -> void:
	_world_bounds = bounds
	_clamp_position()

func set_pan_convex_bounds(bounds: ConvexBoundsScript) -> void:
	_pan_convex_bounds = bounds if (bounds != null and bounds.is_active()) else null
	_enforce_zoom_bounds()
	_clamp_position()

func clear_pan_convex_bounds() -> void:
	if _pan_convex_bounds == null:
		return
	_pan_convex_bounds = null
	_enforce_zoom_bounds()
	_clamp_position()

func pan_convex_bounds() -> ConvexBoundsScript:
	return _pan_convex_bounds

func set_horizontal_wrap(period_x: float, enabled: bool = true) -> void:
	_horizontal_wrap_period_x = maxf(0.0, period_x)
	_horizontal_wrap_enabled = enabled and _horizontal_wrap_period_x > 0.0001
	_clamp_position()

func center_on_bounds() -> void:
	if _world_bounds.size == Vector2.ZERO:
		return
	_stop_motion()
	position = _world_bounds.position + _world_bounds.size * 0.5
	_clamp_position()

func fit_to_viewport(
		margin: float = 1.05,
		safe_area: Rect2 = Rect2(),
		fill_safe_area: bool = false
) -> void:
	# 用户主动"适配/重置视图"时调用（Fit 按钮 / 首次生成）。会重置缩放与位置。
	if _world_bounds.size == Vector2.ZERO:
		return
	_stop_motion()
	var vp_size := get_viewport_rect().size
	var area: Rect2 = safe_area
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		area = Rect2(Vector2.ZERO, vp_size)
	var sx := area.size.x / (_world_bounds.size.x * margin)
	var sy := area.size.y / (_world_bounds.size.y * margin)
	var requested_zoom := maxf(sx, sy) if fill_safe_area else minf(sx, sy)
	var world_center := _world_bounds.position + _world_bounds.size * 0.5
	if fill_safe_area:
		# [pan-strict 2026-11-03] 铺满的对象是"整块视口"而不是 safe_area：safe_area 永远
		# 比视口小（顶栏 / 操作栏 / 右侧面板都被挖掉），只按它铺满会在这些栏后面露出
		# 引擎 clear color（#4a4a4a 灰底）。同时把这个倍率记成最小倍率地板：玩家再缩小
		# 也到不了"世界比视口小"的态，_clamped_position() 的严格约束就永远有解。
		# 注意：_fit_floor_zoom 仅记录世界级地板；已探索凸包的动态缩放下限由 _convex_min_zoom() 提供，
		# 以便随着探索扩张平滑放宽缩小下限。
		_fit_floor_zoom = clampf(_cover_zoom(), zoom_min, _maximum_zoom())
	else:
		_fit_floor_zoom = 0.0
	if _pan_convex_bounds != null and _pan_convex_bounds.is_active():
		var csz: Vector2 = _pan_convex_bounds.bounds_size()
		if csz.x > 0.001 and csz.y > 0.001:
			var csx := area.size.x / (csz.x * margin)
			var csy := area.size.y / (csz.y * margin)
			requested_zoom = minf(csx, csy)
		world_center = _pan_convex_bounds.center()
	var s := clampf(requested_zoom, _minimum_zoom(), _maximum_zoom())
	zoom = Vector2(s, s)
	_target_zoom = zoom
	# 让 safe_area 的中心对齐世界 bounds（或已探索凸包）的中心
	var vp_center := vp_size * 0.5
	var area_center := area.position + area.size * 0.5
	var screen_offset := area_center - vp_center
	position = world_center - screen_offset / s
	_clamp_position()
	_emit_zoom_changed_if_needed()

# 在不改变缩放的前提下，若目标点被 UI（safe_area 之外）遮挡，则平滑平移把它移到可见区中心。
# 已经可见时不动相机，避免每次选格都跳动。
func ensure_point_visible(world_pos: Vector2, safe_area: Rect2) -> void:
	if safe_area.size.x <= 0.0 or safe_area.size.y <= 0.0:
		return
	var screen := _world_to_screen(world_pos)
	# 留一点内边距，避免地块贴着面板边缘
	var inset := safe_area.grow(-32.0)
	if inset.size.x <= 0.0 or inset.size.y <= 0.0:
		inset = safe_area
	if inset.has_point(screen):
		return
	var vp_center := get_viewport_rect().size * 0.5
	var target_screen := safe_area.position + safe_area.size * 0.5
	# 求让 world_pos 落在 target_screen 处的相机位置
	var new_pos := world_pos - (target_screen - vp_center) / zoom
	_pan_anim_target = _clamped_position(new_pos)
	_pan_anim_active = true
	_pan_velocity = Vector2.ZERO

# ───────────────────────────── 每帧平滑 ─────────────────────────────

func _process(delta: float) -> void:
	# [camera-zoom-qa] 相机在地图装配后会被 fit_to_viewport 重新拉回整图，所以 QA
	# 倍率要在开局 8 秒内每帧重新压住，截图才有意义。
	if _qa_zoom > 0.0 and Time.get_ticks_msec() < _qa_zoom_until_ms:
		zoom = Vector2.ONE * _qa_zoom
		_target_zoom = zoom
	elif _qa_zoom > 0.0:
		_qa_zoom = 0.0
	_update_zoom(delta)
	_update_pan_anim(delta)
	_update_inertia(delta)
	_emit_view_changed_if_needed()


func _on_viewport_size_changed() -> void:
	# [pan-strict 2026-11-03] 窗口放大（窗口化 → 最大化 / 全屏）会让"刚好铺满"失效，
	# 地板必须跟着抬；否则玩家一改窗口尺寸就能缩小到看见灰底。
	_refresh_cover_floor()
	_enforce_zoom_bounds()
	_clamp_position()
	_emit_view_changed_if_needed(true)

func _update_zoom(delta: float) -> void:
	if zoom.is_equal_approx(_target_zoom):
		return
	var t := clampf(zoom_smooth_speed * delta, 0.0, 1.0)
	var nz := lerpf(zoom.x, _target_zoom.x, t)
	if absf(nz - _target_zoom.x) < 0.0008:
		nz = _target_zoom.x
	_apply_zoom_anchored(nz, _zoom_anchor_screen)

func _update_pan_anim(delta: float) -> void:
	if not _pan_anim_active:
		return
	var t := clampf(zoom_smooth_speed * delta, 0.0, 1.0)
	position = position.lerp(_pan_anim_target, t)
	if position.distance_to(_pan_anim_target) < 0.5:
		position = _pan_anim_target
		_pan_anim_active = false
	_clamp_position()

func _update_inertia(delta: float) -> void:
	# 拖拽中：测量速度供松手后惯性使用
	if _measuring_pan:
		if delta > 0.0:
			var v := (position - _prev_position) / delta
			# 平滑速度，避免单帧抖动
			_pan_velocity = _pan_velocity.lerp(v, 0.5)
		_prev_position = position
		return
	if not pan_inertia_enabled:
		return
	if _pan_velocity.length() <= pan_inertia_min_speed:
		_pan_velocity = Vector2.ZERO
		return
	var before := position
	var desired := before + _pan_velocity * delta
	var convex_pos := desired
	if _pan_convex_bounds != null and _pan_convex_bounds.is_active():
		convex_pos = _pan_convex_bounds.clamp_point(desired)
		if _pan_convex_bounds.last_clamped:
			# 撞到凸包斜边时仅消去外法线方向的速度分量，保留切向滑行手感
			var n := _pan_convex_bounds.last_outward_normal
			var vn := _pan_velocity.dot(n)
			if vn > 0.0:
				_pan_velocity -= n * vn
	position = _clamp_world_bounds_only(convex_pos)
	# 撞到世界矩形边界时清除对应方向速度，避免在边界处"粘滞"
	if not is_equal_approx(position.x, convex_pos.x):
		if not _horizontal_wrap_enabled:
			_pan_velocity.x = 0.0
	if not is_equal_approx(position.y, convex_pos.y):
		_pan_velocity.y = 0.0
	# 指数衰减
	_pan_velocity *= exp(-pan_friction * delta)

# ───────────────────────────── 输入分发 ─────────────────────────────

## Called by PlayerController after UI focus gating. Keeping input dispatch out
## of the camera prevents it from bypassing the formal player-session boundary.
func is_animating_view() -> bool:
	return _pan_anim_active or not zoom.is_equal_approx(_target_zoom) \
		or (pan_inertia_enabled and not _measuring_pan and _pan_velocity.length() > pan_inertia_min_speed)


func handle_player_input(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
		return true
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)
		return true
	elif event is InputEventMagnifyGesture:
		# 触控板/部分平台的捏合手势
		var mg := event as InputEventMagnifyGesture
		_set_target_zoom(_target_zoom.x * mg.factor, mg.position)
		return true
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		_stop_inertia()
		position += pg.delta * 12.0 / zoom
		_clamp_position()
		return true
	elif event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
		return true
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
		return true
	elif event is InputEventKey:
		return _handle_key(event as InputEventKey)
	return false

# 键盘 +/- 缩放（锚定视口中心）。与 main.gd 的功能热键不冲突。
func _handle_key(k: InputEventKey) -> bool:
	if not k.pressed or k.echo:
		return false
	var center := get_viewport_rect().size * 0.5
	if k.is_action_pressed(&"player_zoom_in"):
		_set_target_zoom(_target_zoom.x * key_zoom_step, center)
		return true
	if k.is_action_pressed(&"player_zoom_out"):
		_set_target_zoom(_target_zoom.x / key_zoom_step, center)
		return true
	return false

# ── 鼠标（含移动端单指模拟）──

func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	# 多指捏合期间，屏蔽模拟鼠标，避免误平移/误选格
	if _pinching:
		return
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if mb.pressed:
				_set_target_zoom(_target_zoom.x * zoom_step, mb.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				_set_target_zoom(_target_zoom.x / zoom_step, mb.position)
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_press(mb.position)
				_begin_pan()
			else:
				_end_pan()
				_end_press(mb.position)
		_:
			# 右键/中键（pan_button 及中键）：拖拽平移；右键短按（移动 < 6px）发出 tile_right_tapped
			if mb.button_index == pan_button or mb.button_index == MOUSE_BUTTON_MIDDLE:
				if mb.pressed:
					_begin_pan()
					if mb.button_index == MOUSE_BUTTON_RIGHT:
						_right_press_active = true
						_right_press_screen = mb.position
						_right_press_time_ms = Time.get_ticks_msec()
						_right_press_moved = 0.0
				else:
					_end_pan()
					if mb.button_index == MOUSE_BUTTON_RIGHT and _right_press_active:
						_right_press_active = false
						var dt_ms := Time.get_ticks_msec() - _right_press_time_ms
						var moved := maxf(_right_press_moved, mb.position.distance_to(_right_press_screen))
						if moved <= 6.0 and dt_ms <= int(tap_max_time * 1000.0):
							tile_right_tapped.emit(safe_screen_to_world(mb.position))

func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	if _pinching or _multitouch_guard or not _pan_active:
		return
	if _press_active:
		_press_moved += mm.relative.length()
		if _press_moved < tap_max_move_px * 0.55:
			return
	position -= mm.relative / zoom
	_clamp_position()
	if _right_press_active:
		_right_press_moved += mm.relative.length()

# ── 触摸：仅用于多指捏合 + 守卫，单指交给模拟鼠标 ──

func _handle_screen_touch(t: InputEventScreenTouch) -> void:
	if t.pressed:
		_touches[t.index] = t.position
	else:
		_touches.erase(t.index)
	var count := _touches.size()
	if count >= 2:
		if not _pinching and count == 2:
			_two_tap_ms = Time.get_ticks_msec(); _two_tap_dist = _touch_distance(); _two_tap_mid = _touch_midpoint()
		elif count > 2:
			_two_tap_ms = 0
		_pinching = true
		_multitouch_guard = true
		_end_pan()
		_press_active = false
		_stop_inertia()
		_pan_anim_active = false
		_pinch_last_dist = _touch_distance()
		_pinch_last_mid = _touch_midpoint()
	else:
		if count == 0 and _two_tap_ms > 0:
			var dt := Time.get_ticks_msec() - _two_tap_ms
			var ok := dt <= 280 and absf(_pinch_last_dist - _two_tap_dist) <= 20.0 and _pinch_last_mid.distance_to(_two_tap_mid) <= 24.0
			_two_tap_ms = 0
			if ok:
				_set_target_zoom(_target_zoom.x / double_tap_zoom_factor, _two_tap_mid)
		_pinching = false
		_prev_position = position
		_pan_velocity = Vector2.ZERO
	# 注意：_multitouch_guard 不在这里随 count==0 复位。
	# 因为松手时模拟鼠标的 release 与 ScreenTouch release 在同一输入批次，
	# 顺序不定；若此处提前清零，捏合结束后可能误触发一次 tap。
	# 守卫改为在下一次"全新单指/单键按下"时复位（见 _begin_press）。

func _handle_screen_drag(d: InputEventScreenDrag) -> void:
	if _touches.has(d.index):
		_touches[d.index] = d.position
	if _touches.size() < 2:
		return  # 单指拖拽交给模拟鼠标路径处理
	var dist := _touch_distance()
	var mid := _touch_midpoint()
	if _pinch_last_dist > 1.0:
		var factor := dist / _pinch_last_dist
		# [mobile-zoom-compensate 2026-11-03] 捏合是移动端最容易越过上限的路径（即时跟手、
		# 不经过 _set_target_zoom），必须同样用补偿后的上限。
		var target := clampf(zoom.x * factor, _minimum_zoom(), _maximum_zoom())
		# 捏合即时跟手（不走平滑），并锚定双指中心
		_apply_zoom_anchored(target, mid)
		_target_zoom = zoom
		# 双指中心移动 → 平移
		position -= (mid - _pinch_last_mid) / zoom
		_clamp_position()
	_pinch_last_dist = dist
	_pinch_last_mid = mid

# ───────────────────────────── 平移 / 点按辅助 ─────────────────────────────

func _begin_pan() -> void:
	_pan_active = true
	_pan_anim_active = false
	_stop_inertia()
	_measuring_pan = true
	_prev_position = position
	_pan_velocity = Vector2.ZERO

func _end_pan() -> void:
	_pan_active = false
	_measuring_pan = false
	# _pan_velocity 已在 _update_inertia 测得，松手后自然进入惯性

func _begin_press(screen_pos: Vector2) -> void:
	_press_active = true
	_press_screen = screen_pos
	_press_time_ms = Time.get_ticks_msec()
	_press_moved = 0.0
	# 全新的单指/单键按下：复位多指守卫（此刻最多 1 个触点）
	if _touches.size() <= 1:
		_multitouch_guard = false

func _end_press(screen_pos: Vector2) -> void:
	if not _press_active:
		return
	_press_active = false
	var dt_ms := Time.get_ticks_msec() - _press_time_ms
	var moved := maxf(_press_moved, screen_pos.distance_to(_press_screen))
	# 多指手势期间松手不算点按
	if _multitouch_guard:
		return
	var max_move := tap_max_move_px * 1.8 if (_touches.size() > 0 or OS.has_feature("mobile")) else tap_max_move_px
	# 拖拽（移动过大或耗时过长）不算点按
	if moved > max_move or dt_ms > int(tap_max_time * 1000.0):
		return
	# 双击 / 双指轻点 → 放大；否则发出点按选格
	var now := Time.get_ticks_msec()
	if now - _last_tap_time_ms <= int(double_tap_time * 1000.0) \
			and screen_pos.distance_to(_last_tap_screen) <= max_move * 2.0:
		_set_target_zoom(_target_zoom.x * double_tap_zoom_factor, screen_pos)
		_last_tap_time_ms = 0  # 消费掉，避免三击连放
		return
	_last_tap_time_ms = now
	_last_tap_screen = screen_pos
	tile_tapped.emit(safe_screen_to_world(screen_pos))

# ───────────────────────────── 缩放数学 ─────────────────────────────

func _set_target_zoom(target_scalar: float, screen_anchor: Vector2) -> void:
	var t := clampf(target_scalar, _minimum_zoom(), _maximum_zoom())
	if is_equal_approx(t, _target_zoom.x):
		return
	_target_zoom = Vector2(t, t)
	_zoom_anchor_screen = screen_anchor
	_pan_anim_active = false  # 缩放时取消聚焦动画，避免互相打架

func _minimum_zoom() -> float:
	var floor_z := maxf(maxf(zoom_min, _fit_floor_zoom), _convex_min_zoom())
	return minf(floor_z, _maximum_zoom())


## 已探索外拓凸包对应的动态最小缩放下限：保证视口不会缩小到远大于已探索外拓范围，
## 导致整屏被大片未探索云海占据；随探索扩张平滑下降，最终回到世界级地板。
func _convex_min_zoom() -> float:
	if _pan_convex_bounds == null or not _pan_convex_bounds.is_active():
		return 0.0
	var sz: Vector2 = _pan_convex_bounds.bounds_size()
	if sz.x <= 0.001 or sz.y <= 0.001:
		return 0.0
	var vp_size := get_viewport_rect().size
	if vp_size.x <= 0.001 or vp_size.y <= 0.001:
		return 0.0
	return clampf(minf(vp_size.x / sz.x, vp_size.y / sz.y), zoom_min, _maximum_zoom())


func _enforce_zoom_bounds() -> void:
	var lo := _minimum_zoom()
	var hi := _maximum_zoom()
	var clamped_target := clampf(_target_zoom.x, lo, hi)
	_target_zoom = Vector2(clamped_target, clamped_target)
	var clamped_now := clampf(zoom.x, lo, hi)
	if not is_equal_approx(clamped_now, zoom.x):
		zoom = Vector2(clamped_now, clamped_now)
		_emit_zoom_changed_if_needed()


## [pan-strict 2026-11-03] 让世界在当前视口下"刚好铺满"的最小倍率：任一轴铺满，
## 另一轴溢出（可拖动）。低于它必然有某个轴的世界比视口小 → 无论怎么平移都会露灰底。
## 只对 fill_safe_area 的"铺满"装配生效，debug 的整图 fit（要看到图外留白）不受影响。
func _cover_zoom() -> float:
	if _world_bounds.size.x <= 0.001 or _world_bounds.size.y <= 0.001:
		return 0.0
	var vp_size := get_viewport_rect().size
	return maxf(vp_size.x / _world_bounds.size.x, vp_size.y / _world_bounds.size.y)


## 视口尺寸变化后重算"铺满地板"，并把已经低于地板的倍率立刻收回来。
## 只在 _fit_floor_zoom > 0（即走过 fill_safe_area 铺满）时生效。
func _refresh_cover_floor() -> void:
	if _fit_floor_zoom <= 0.0 or _world_bounds.size == Vector2.ZERO:
		return
	var floor_zoom := clampf(_cover_zoom(), zoom_min, _maximum_zoom())
	if floor_zoom <= _fit_floor_zoom + 0.0001:
		return
	_fit_floor_zoom = floor_zoom
	if zoom.x >= floor_zoom:
		return
	zoom = Vector2(floor_zoom, floor_zoom)
	_target_zoom = zoom
	_emit_zoom_changed_if_needed()


## [mobile-zoom-compensate 2026-11-03] 有效缩放上限 = zoom_max / 视口补偿系数。
## 所有上限判定（fit_to_viewport / 捏合 / _set_target_zoom / restore_view_state /
## _apply_zoom_anchored）都必须走这里，只堵一处的话其它路径仍然能突破。
func _maximum_zoom() -> float:
	if not zoom_max_compensated:
		return zoom_max
	if _view_scale_compensation <= 0.01:
		return zoom_max
	return zoom_max / _view_scale_compensation


## [mobile-zoom-compensate 2026-11-03] 由会话装配方（PlayerController.configure）注入：
## 移动端传 mobile_ui_scaling.total_scale()，桌面/Web 不调用（保持 1.0 = 原行为）。
## 变小后当前 zoom 可能已越界，这里立即收敛，避免"已经看得比允许的更近"，
## 也避免下一次捏合从越界值继续往上抬。
func set_view_scale_compensation(scale_value: float) -> void:
	_view_scale_compensation = scale_value
	var limit := _maximum_zoom()
	if zoom.x <= limit:
		return
	zoom = Vector2(limit, limit)
	_target_zoom = zoom
	_clamp_position()
	_emit_zoom_changed_if_needed()


## Applies a persisted player view without leaving the smoothing target at its
## pre-load value. All interactive zoom paths already use the same bounds; save
## restore must not be an unchecked back door around them.
func restore_view_state(world_position: Vector2, saved_zoom) -> void:
	_stop_motion()
	global_position = world_position
	var scalar := zoom.x
	if saved_zoom is Vector2:
		scalar = float((saved_zoom as Vector2).x)
	elif saved_zoom is float or saved_zoom is int:
		scalar = float(saved_zoom)
	if not is_finite(scalar):
		scalar = 1.0
	scalar = clampf(scalar, _minimum_zoom(), _maximum_zoom())
	zoom = Vector2(scalar, scalar)
	_target_zoom = zoom
	_zoom_anchor_screen = get_viewport_rect().size * 0.5
	_clamp_position()
	_emit_zoom_changed_if_needed()
	_emit_view_changed_if_needed(true)


func _apply_zoom_anchored(new_scalar: float, screen_anchor: Vector2) -> void:
	# [mobile-zoom-compensate 2026-11-03] 这里是所有缩放写入的最后一道闸：四个调用点
	# 已经各自 clamp 过，再在这里兜一次上下限，任何将来新增的调用方都无法越过有效区间
	# （桌面 _maximum_zoom() 恒等于 zoom_max）。
	new_scalar = clampf(new_scalar, _minimum_zoom(), _maximum_zoom())
	var old := zoom.x
	if is_equal_approx(new_scalar, old):
		return
	var vp_center := get_viewport_rect().size * 0.5
	var world_before := position + (screen_anchor - vp_center) / old
	zoom = Vector2(new_scalar, new_scalar)
	var world_after := position + (screen_anchor - vp_center) / new_scalar
	position += world_before - world_after
	_clamp_position()
	_emit_zoom_changed_if_needed()


func _emit_zoom_changed_if_needed() -> void:
	var value := zoom.x
	if _last_emitted_zoom >= 0.0 and absf(value - _last_emitted_zoom) < 0.001:
		return
	_last_emitted_zoom = value
	zoom_changed.emit(value)


func current_world_view_rect() -> Rect2:
	var safe_zoom := maxf(zoom.x, 0.0001)
	var world_size := get_viewport_rect().size / safe_zoom
	return Rect2(position - world_size * 0.5, world_size)


func _emit_view_changed_if_needed(force: bool = false) -> void:
	var rect := current_world_view_rect()
	var zoom_value := zoom.x
	var center_changed := _last_emitted_view_center.x == INF \
		or position.distance_to(_last_emitted_view_center) >= view_change_world_threshold
	var size_changed := _last_emitted_view_size == Vector2.ZERO \
		or not rect.size.is_equal_approx(_last_emitted_view_size)
	var zoom_changed_enough := _last_emitted_view_zoom < 0.0 \
		or absf(zoom_value - _last_emitted_view_zoom) \
			>= maxf(_last_emitted_view_zoom, 0.01) * view_change_zoom_ratio
	if not force and not center_changed and not size_changed and not zoom_changed_enough:
		return
	_last_emitted_view_center = position
	_last_emitted_view_size = rect.size
	_last_emitted_view_zoom = zoom_value
	view_changed.emit(rect, position, zoom_value)

# ───────────────────────────── 坐标 / 工具 ─────────────────────────────

static func for_layer(layer: CanvasItem) -> Camera2D:
	if not layer.is_inside_tree():
		return null
	var local := layer.get_viewport().get_camera_2d()
	return local if local != null else layer.get_window().get_camera_2d()


func _screen_to_world(screen: Vector2, z: float) -> Vector2:
	var vp_center := get_viewport_rect().size * 0.5
	return position + (screen - vp_center) / z

func _world_to_screen(world: Vector2) -> Vector2:
	var vp_center := get_viewport_rect().size * 0.5
	return vp_center + (world - position) * zoom.x

## 屏幕 → 世界的公开入口。悬停取格必须走这里，不能在 UI 侧复制公式：
## 坐标系一旦改锚点模式，复制的副本会静默偏移。
func safe_screen_to_world(screen: Vector2) -> Vector2:
	if drawn_frame != null and drawn_frame.valid:
		return drawn_frame.screen_transform(get_viewport_rect().size).affine_inverse() * screen
	return _screen_to_world(screen, zoom.x)


## 世界 → 屏幕的公开入口，与 safe_screen_to_world 严格互逆（同一套锚点公式）。
func safe_world_to_screen(world: Vector2) -> Vector2:
	if drawn_frame != null and drawn_frame.valid:
		return drawn_frame.screen_transform(get_viewport_rect().size) * world
	return _world_to_screen(world)


## 视野是否正在移动（拖拽 / 捏合 / 聚焦动画 / 惯性滑动）。
## 悬停卡据此在视野运动中退场，避免"卡片指向的格子已经不是脚下这格"。
func is_panning() -> bool:
	if _pan_active or _pinching or _pan_anim_active:
		return true
	return _pan_velocity.length() > pan_inertia_min_speed


## 是否正在向目标缩放插值（滚轮 / 键盘 / 双击）。
func is_zooming() -> bool:
	return not zoom.is_equal_approx(_target_zoom)


func _touch_distance() -> float:
	var pts := _touches.values()
	if pts.size() < 2:
		return 0.0
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2)

func _touch_midpoint() -> Vector2:
	var pts := _touches.values()
	if pts.size() < 2:
		return Vector2.ZERO
	return ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5

func _stop_inertia() -> void:
	_pan_velocity = Vector2.ZERO

func _stop_motion() -> void:
	_pan_velocity = Vector2.ZERO
	_pan_anim_active = false
	_measuring_pan = false

func _clamped_position(p: Vector2) -> Vector2:
	var out := p
	if _pan_convex_bounds != null and _pan_convex_bounds.is_active():
		out = _pan_convex_bounds.clamp_point(out)
	return _clamp_world_bounds_only(out)

func _clamp_world_bounds_only(p: Vector2) -> Vector2:
	if _world_bounds.size == Vector2.ZERO:
		return p
	var view_size := get_viewport_rect().size / zoom
	var half_view := view_size * 0.5
	# [pan-strict 2026-11-03] 视口必须完整落在世界矩形内。上一版为了让低倍率"能拖动"
	# 留了 0.6 × 半视口的 slack，结果玩家把地图推出边界后看到的是 Viewport 的 clear
	# color 灰底（顶栏 / 面板背后一整条），观感极差。约束回归严格，但配套改了两处，
	# 所以不会再回到"相机被钉死"：
	#   1) fit_to_viewport(fill_safe_area=true) 把最小倍率抬到"铺满整块视口"，
	#      正常游戏态下世界至少和视口一样大，另一个轴仍然可以随意拖；
	#   2) 世界比视口还小的异常态（未 fit / 极端窗口尺寸）该轴居中，不会一边露灰。
	var min_p := _world_bounds.position + half_view
	var max_p := _world_bounds.position + _world_bounds.size - half_view
	var out := p
	if _horizontal_wrap_enabled:
		out.x = _wrap_camera_x(p.x)
	elif min_p.x > max_p.x:
		out.x = _world_bounds.position.x + _world_bounds.size.x * 0.5
	else:
		out.x = clampf(p.x, min_p.x, max_p.x)
	if min_p.y > max_p.y:
		out.y = _world_bounds.position.y + _world_bounds.size.y * 0.5
	else:
		out.y = clampf(p.y, min_p.y, max_p.y)
	return out

func _clamp_position() -> void:
	if _world_bounds.size == Vector2.ZERO and (_pan_convex_bounds == null or not _pan_convex_bounds.is_active()):
		return
	position = _clamped_position(position)

func _wrap_camera_x(x: float) -> float:
	if not _horizontal_wrap_enabled:
		return x
	var center_x := _world_bounds.position.x + _world_bounds.size.x * 0.5
	return center_x + fposmod(x - center_x + _horizontal_wrap_period_x * 0.5, _horizontal_wrap_period_x) - _horizontal_wrap_period_x * 0.5
