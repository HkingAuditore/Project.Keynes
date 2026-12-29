extends Control

## 常驻近景告警。仅投影屏幕内可见格，批量读 committed economy；不推进模拟。
const TITLES := ["生活物资短缺", "工业品短缺", "消费品短缺", "阶层不满",
    "干旱", "洪泛", "失业率高", "建筑岗位空缺", "阶层组织度"]
const CLASS_NAMES := {"general": "一般居民", "farmer": "农民", "worker": "工人",
    "technology": "知识阶层", "merchant": "商人", "capitalist": "资本所有者",
    "landowner": "地主", "aristocrat": "贵族", "artisan": "工匠"}
const ICON_KEYS := [&"situation.food_shortage", &"situation.industry_shortage",
    &"situation.consumer_shortage", &"situation.discontent", &"situation.drought",
    &"situation.flood", &"situation.unemployment", &"situation.vacant_jobs",
    &"situation.discontent"]
const MOBILIZATION_STAGE_LABELS := ["平息", "不满", "抗议", "示威", "叛乱"]
const DISCONTENT_KIND := 3
const DISCONTENT_FLAG := 1 << DISCONTENT_KIND
const VACANT_JOBS_KIND := 7

var _map: MapData
var _camera: Camera2D
var _host
var _economy
var _adapter: DCViewAdapter
var _hex_size := 22.0
## [situation-anchor] QA：每格中心画十字准星，用于核对图标锚点
## （pk_debug.cfg 里写 [render] situation_anchor=true）。
var _debug_anchor := false
var _wrap := 0.0
var _near := false
var _dirty := true
var _query_due := 0.0
var _time := 0.0
var _cursor := 0
var _candidates := PackedInt32Array()
var _rows: Dictionary = {}
var _population_cell := -1
var _population_discontent: Dictionary = {}
var _icons: Array[Texture2D] = []
var _hits: Array[Dictionary] = []
var _last_transform := Transform2D()
var _last_size := Vector2.ZERO
var _last_fog := false
var _tooltip: PanelContainer
var _tooltip_label: Label
var _hover_key := ""
var _mouse_position := Vector2(-1, -1)
var _last_query_ms := 0.0
var _last_batch_size := 0
var _query_count := 0
var _scan_count := 0


func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    _make_icons()
    _tooltip = PanelContainer.new()
    _tooltip.theme_type_variation = &"PKPaperPopup"
    _tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _tooltip_label = Label.new()
    _tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _tooltip_label.add_theme_font_size_override("font_size", 14)
    _tooltip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
    _tooltip.add_child(_tooltip_label)
    add_child(_tooltip)
    _tooltip.hide()


func _make_icons() -> void:
    if not _icons.is_empty():
        return
    for key in ICON_KEYS:
        _icons.append(IconCatalog.texture_for_key(key))


func configure(map: MapData, camera: Camera2D, host, economy,
        adapter: DCViewAdapter) -> void:
    _disconnect_context()
    _map = map
    _camera = camera
    _host = host
    _economy = economy
    _adapter = adapter
    _hex_size = float(host.hex_size)
    _wrap = float(host.map_wrap_period_x())
    var anchor_cfg := ConfigFile.new()
    if anchor_cfg.load("user://pk_debug.cfg") == OK:
        _debug_anchor = bool(anchor_cfg.get_value("render", "situation_anchor", false))
    _rows.clear()
    set_population_discontent(-1, {})
    _hits.clear()
    _candidates.clear()
    _cursor = 0
    _near = false
    _dirty = true
    _query_due = 0.0
    _host.daily_tick_completed.connect(_on_daily_commit)
    _host.simulation_view_updated.connect(_on_worker_view)
    _hide_tooltip()
    queue_redraw()


func _disconnect_context() -> void:
    if not is_instance_valid(_host):
        return
    if _host.daily_tick_completed.is_connected(_on_daily_commit):
        _host.daily_tick_completed.disconnect(_on_daily_commit)
    if _host.simulation_view_updated.is_connected(_on_worker_view):
        _host.simulation_view_updated.disconnect(_on_worker_view)


func _exit_tree() -> void:
    _disconnect_context()


func _on_daily_commit(_report: Dictionary) -> void:
    _dirty = true
    queue_redraw()


func _on_worker_view(_from: int, _to: int, _generation: int) -> void:
    _dirty = true
    queue_redraw()


var _touch_active := false


func _input(event: InputEvent) -> void:
    if event is InputEventMouseMotion:
        _mouse_position = event.position
    elif event is InputEventScreenTouch:
        var touch := event as InputEventScreenTouch
        _touch_active = touch.pressed
        if touch.pressed:
            _mouse_position = touch.position
            _update_tooltip()
        else:
            _hide_tooltip()
    elif event is InputEventMouseButton:
        var button := event as InputEventMouseButton
        if button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
            _mouse_position = button.position
            _update_tooltip()


func _process(delta: float) -> void:
    _time += delta
    if _map == null or _camera == null or not is_visible_in_tree():
        _hide_tooltip()
        return
    var width := sqrt(3.0) * _hex_size * _map_transform().get_scale().x
    var near_now := width >= (UITokens.MAP_SITUATION_HIDE_WIDTH if _near
        else UITokens.MAP_SITUATION_SHOW_WIDTH)
    if not near_now:
        if _near:
            _near = false
            _hits.clear()
            _rows.clear()
            _candidates.clear()
            _hide_tooltip()
            queue_redraw()
        return
    var transform := _map_transform()
    var fog := bool(_host.is_fog_of_war_enabled())
    # 撤销视野立即清掉已绘制命令，不等待下一轮经济批次。
    if fog or MapDrawnFrame.for_map(_map) != null:
        for cell in _rows.keys():
            if not _can_show(int(cell)):
                _rows.erase(cell)
                _dirty = true
                queue_redraw()
    if not _near or transform != _last_transform or size != _last_size \
            or fog != _last_fog:
        _near = true
        _last_transform = transform
        _last_size = size
        _last_fog = fog
        _dirty = true
        queue_redraw()
    # Privacy is enforced again at drawing/tooltip time, even while a read is pending.
    if _time >= _query_due and VisionSolver.displayed_fields_current(_map):
        _query_due = _time + UITokens.MAP_SITUATION_REFRESH_SECONDS
        if _dirty:
            _rebuild_candidates()
        if _dirty or not _candidates.is_empty():
            _query_batch()
    _update_tooltip()


func _rebuild_candidates() -> void:
    var previous := _candidates.duplicate()
    _candidates.clear()
    _scan_count = 0
    var view := Rect2(Vector2.ZERO, get_viewport_rect().size).grow(40.0)
    var inverse := _map_transform().affine_inverse()
    var start := inverse * view.position
    var end := inverse * view.end
    var first_row := maxi(0, floori(start.y / (_hex_size * 1.5)) - 1)
    var last_row := mini(_map.height - 1, ceili(end.y / (_hex_size * 1.5)) + 1)
    var column_step := sqrt(3.0) * _hex_size
    var seen := {}
    for row in range(first_row, last_row + 1):
        var shift := 0.5 * float(row & 1)
        var first_col := floori(start.x / column_step - shift) - 1
        var last_col := ceili(end.x / column_step - shift) + 1
        for col in range(first_col, last_col + 1):
            _scan_count += 1
            var cube := HexUtils.offset_to_cube(posmod(col, _map.width), row)
            var cell := _map.get_cell_by_cube(cube)
            if cell == null or seen.has(cell.index) or not _can_show(cell.index):
                continue
            seen[cell.index] = true
            _candidates.append(cell.index)
    # Center-first makes the bound predictable on very large displays.
    var sorted: Array = Array(_candidates)
    var distances := {}
    for cell in _candidates:
        distances[cell] = _screen_center(cell).distance_squared_to(view.get_center())
    sorted.sort_custom(func(a, b):
        return distances[a] < distances[b] if distances[a] != distances[b] else a < b)
    _candidates = PackedInt32Array(sorted.slice(0, UITokens.MAP_SITUATION_VISIBLE_CAP))
    if _candidates != previous:
        _cursor = 0
    var retained := {}
    for cell in _candidates:
        retained[cell] = true
    for cell in _rows.keys():
        if not retained.has(cell) or not _can_show(int(cell)):
            _rows.erase(cell)


func _query_batch() -> void:
    _dirty = false
    if _candidates.is_empty():
        _rows.clear()
        queue_redraw()
        return
    var batch := PackedInt32Array()
    var end := mini(_cursor + UITokens.MAP_SITUATION_BATCH_CELLS, _candidates.size())
    for index in range(_cursor, end):
        var cell := _candidates[index]
        if _can_show(cell):
            batch.append(cell)
    batch.sort()
    _cursor = end if end < _candidates.size() else 0
    _last_batch_size = batch.size()
    var started := Time.get_ticks_usec()
    var packet: Dictionary = _economy.cell_situation_snapshot(batch) \
        if _economy != null else {}
    _last_query_ms = (Time.get_ticks_usec() - started) / 1000.0
    _query_count += 1
    apply_snapshot(packet)
    # Weather alerts do not depend on economy availability or settlement population.
    for cell in batch:
        _update_weather(cell)
    queue_redraw()


func apply_snapshot(packet: Dictionary) -> void:
    if not bool(packet.get("ok", false)) or not bool(packet.get("committed", false)):
        return
    var cells: PackedInt32Array = packet.get("cell_indices", PackedInt32Array())
    var flags: PackedByteArray = packet.get("flags", PackedByteArray())
    var severity: PackedInt32Array = packet.get("severity_q16", PackedInt32Array())
    var causes: PackedInt32Array = packet.get("cause_good_ids", PackedInt32Array())
    var classes: PackedInt32Array = packet.get("worst_class_ids", PackedInt32Array())
    var class_ids: PackedStringArray = packet.get("class_ids", PackedStringArray())
    var days: PackedInt64Array = packet.get("state_days", PackedInt64Array())
    var generation := int(packet.get("economy_generation", -1))
    var mobilization: PackedInt32Array = packet.get(
        "mobilization_stage", PackedInt32Array())
    if cells.size() != flags.size() or severity.size() != cells.size() * 8 \
            or causes.size() != cells.size() * 3 or classes.size() != cells.size() \
            or days.size() != cells.size():
        return
    for index in range(cells.size()):
        var cell := int(cells[index])
        if not _can_show(cell):
            _rows.erase(cell)
            continue
        var previous: Dictionary = _rows.get(cell, {})
        if generation < int(previous.get("economy_generation", -1)):
            continue
        var class_id := int(classes[index])
        var row := {"flags": int(flags[index]),
            "severity": severity.slice(index * 8, index * 8 + 8),
            "causes": causes.slice(index * 3, index * 3 + 3),
            "class_id": String(class_ids[class_id]) if class_id >= 0 \
                and class_id < class_ids.size() else "",
            "mobilization": int(mobilization[index]) if index < mobilization.size() else 0,
            "economy_generation": generation,
            "day": int(days[index])}
        var population: Dictionary = previous.get("population_discontent", {})
        if cell == _population_cell and not _population_discontent.is_empty():
            if int(_population_discontent.get("economy_generation", -1)) >= int(population.get("economy_generation", -1)):
                population = _population_discontent
        if int(population.get("economy_generation", -1)) >= generation and not population.is_empty():
            row["population_discontent"] = population
        _rows[cell] = row
    queue_redraw()


## Read-only projection for presentation systems. The audio aggregator uses this
## cache when the HUD is active, avoiding a second native situation query.
func music_situation_snapshot(player_country_slot: int) -> Dictionary:
    if _map == null or _rows.is_empty():
        return {}
    var cells := PackedInt32Array()
    var severity := PackedInt32Array()
    for raw_cell in _rows.keys():
        var cell := int(raw_cell)
        if cell < 0 or cell >= _map.country_slot_arr.size():
            continue
        if int(_map.country_slot_arr[cell]) != player_country_slot:
            continue
        if not _can_show(cell):
            continue
        var row: Dictionary = _rows[cell]
        var row_severity: PackedInt32Array = row.get("severity", PackedInt32Array())
        if row_severity.size() != 8:
            continue
        cells.append(cell)
        severity.append_array(row_severity)
    return {
        "ok": true,
        "committed": true,
        "cell_indices": cells,
        "severity_q16": severity,
        "cache_age_seconds": maxf(0.0, _time - (_query_due - UITokens.MAP_SITUATION_REFRESH_SECONDS)),
        "source": "cell_situation_layer",
    }


func _update_weather(cell: int) -> void:
    if not _can_show(cell) or _adapter == null:
        _rows.erase(cell)
        return
    var row: Dictionary = _rows.get(cell, {"flags": 0,
        "severity": PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0]),
        "causes": PackedInt32Array([-1, -1, -1]), "class_id": "", "day": -1})
    var mask := int(row.flags) & ~((1 << 4) | (1 << 5))
    if not _adapter.get_is_water(cell) and _adapter.get_weather_field_init(cell) \
            and _adapter.get_weather_type(cell) == WeatherType.WT.DROUGHT:
        mask |= 1 << 4
        row.severity[4] = roundi(clampf(_adapter.get_weather_intensity(cell), 0.0, 1.0) * 65535)
    if _adapter.get_cover(cell) == CoverType.CV.FLOODING:
        mask |= 1 << 5
        row.severity[5] = 65535
    row.flags = mask
    _rows[cell] = row


func _map_transform() -> Transform2D:
    var frame := MapDrawnFrame.for_map(_map)
    if frame != null and frame.valid:
        return frame.screen_transform(get_viewport_rect().size)
    return get_viewport().get_canvas_transform()


func _can_show(cell: int) -> bool:
    if _map != null and MapDrawnFrame.for_map(_map) != null:
        return VisionSolver.displayed_fog_state(_map, cell) == VisionSolver.FOG_VISIBLE
    return _map != null and cell >= 0 and cell < _map.cell_count() and \
        (not _host.is_fog_of_war_enabled() or (cell < _map.visible_arr.size() \
        and _map.visible_arr[cell] != 0))


func set_population_discontent(cell: int, discontent: Dictionary) -> void:
    if cell == _population_cell and discontent == _population_discontent:
        return
    _population_cell = cell
    _population_discontent = discontent
    if _rows.has(cell) and not discontent.is_empty():
        var row: Dictionary = _rows[cell]
        var cached: Dictionary = row.get("population_discontent", {})
        var latest := maxi(int(row.get("economy_generation", -1)),
            int(cached.get("economy_generation", -1)))
        if int(discontent.get("economy_generation", -1)) >= latest:
            row["population_discontent"] = discontent
    queue_redraw()


func _displayed_population_discontent(cell: int, row: Dictionary) -> Dictionary:
    if cell == _population_cell:
        return _population_discontent
    return row.get("population_discontent", {})


func _visible_flags(cell: int, row: Dictionary) -> int:
    var flags := int(row.get("flags", 0))
    var discontent := _displayed_population_discontent(cell, row)
    if not discontent.is_empty():
        flags &= ~DISCONTENT_FLAG
        if bool(discontent.get("active", false)):
            flags |= DISCONTENT_FLAG
    return flags


func _hit_at_screen(screen: Vector2) -> Dictionary:
    if not _near or not is_visible_in_tree():
        return {}
    var local := get_global_transform_with_canvas().affine_inverse() * screen
    # The last drawn icon is on top if two icon rectangles overlap.
    for index in range(_hits.size() - 1, -1, -1):
        var hit: Dictionary = _hits[index]
        var cell := int(hit.cell)
        if hit.rect.has_point(local) and _can_show(cell) \
                and (int(hit.kind) != DISCONTENT_KIND \
                    or (_visible_flags(cell, _rows.get(cell, {})) & DISCONTENT_FLAG) != 0):
            return hit
    return {}


func pick_cell_at_screen(screen: Vector2) -> int:
    return int(_hit_at_screen(screen).get("cell", -1))


func _screen_center(cell: int) -> Vector2:
    var hex := _map.cell_at(cell)
    var world := HexUtils.cube_to_world(hex.q, hex.r, _hex_size)
    var center := _map_transform().affine_inverse() * get_viewport_rect().get_center()
    world = HexUtils.nearest_display_world(world, center.x, _wrap)
    var screen := _map_transform() * world
    # [control-space 2026-11-03] 本层是 UI CanvasLayer 下的 Control，draw_* 用的是
    # **本控件的本地空间**（= CanvasLayer 变换 ∘ 控件变换），而不是裸屏幕像素。
    # 之前直接把 world→screen 的结果当本地坐标用，只要 CanvasLayer/控件带一点平移
    # （安全区、content_scale、UI 根节点偏移）整个图标阵列就整体漂移 —— 真机反馈
    # "定位十字本身是错位的"就是这样。这里用控件自己的 canvas 变换做逆变换，
    # 把屏幕点换算回本地空间，绘制和命中测试都用同一套坐标。
    return get_global_transform_with_canvas().affine_inverse() * screen


func _draw() -> void:
    _hits.clear()
    if not _near or _map == null or _icons.size() != 9:
        return
    # [situation-icon-space 2026-11-03] 本层是 UI/CanvasLayer 下的 Control —— 绘制空间
    # 本来就是**屏幕空间**，_screen_center() 也已经乘过 canvas_transform，所以这里不能
    # 再去抵消 canvas 变换（那会把图标整体推飞）。上一版加的 draw_set_transform 已撤销。
    # 若需要定位锚点，用 [render] situation_anchor=true 打开十字准星。
    if _debug_anchor:
        for cell in _rows:
            var anchor := _screen_center(int(cell))
            draw_circle(anchor, 4.0, Color(1.0, 0.0, 1.0, 0.9))
            draw_line(anchor - Vector2(14, 0), anchor + Vector2(14, 0), Color(1, 0, 1, 0.9), 1.5)
            draw_line(anchor - Vector2(0, 14), anchor + Vector2(0, 14), Color(1, 0, 1, 0.9), 1.5)
    var side := UITokens.MAP_SITUATION_ICON_SIZE
    var cells := _rows.keys()
    if _population_cell >= 0 and not _rows.has(_population_cell):
        cells.append(_population_cell)
    for cell in cells:
        if not _can_show(int(cell)):
            continue
        var row: Dictionary = _rows.get(cell, {})
        var flags := _visible_flags(int(cell), row)
        var kinds: Array[int] = []
        for kind in range(9):
            if kind == VACANT_JOBS_KIND:
                continue
            if kind == 8:
                if int(row.get("mobilization", 0)) <= 0:
                    continue
            elif not (flags & (1 << kind)):
                continue
            kinds.append(kind)
        if kinds.is_empty():
            continue
        var center := _screen_center(int(cell))
        if not get_viewport_rect().grow(50).has_point(center):
            continue
        var columns := mini(3, kinds.size())
        var row_count := ceili(kinds.size() / 3.0)
        # [situation-icon-offset 2026-11-03] 抬升量必须用**屏幕**半高：世界半径 _hex_size
        # 换算到屏幕要乘 canvas 变换的缩放（相机 zoom × content_scale，移动端
        # CANVAS_ITEMS ≈1.375）。旧写法只乘 camera.zoom，在手机上少算 37%，
        # 图标会压到格子上沿而不是浮在格子上方。
        var canvas_scale := _map_transform().get_scale().x
        var hex_screen_r := _hex_size * maxf(canvas_scale, 0.0001)
        var top := center + Vector2(-columns * side * 0.5,
            -hex_screen_r * 0.5 - row_count * side)
        for index in range(kinds.size()):
            var kind := kinds[index]
            var rect := Rect2(top + Vector2(index % 3, index / 3) * side, Vector2.ONE * side)
            draw_texture_rect(_icons[kind], rect, false)
            _hits.append({"rect": rect, "cell": cell, "kind": kind})
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _update_tooltip() -> void:
    if _tooltip == null:
        return
    var hovered := get_viewport().gui_get_hovered_control()
    if hovered != null and hovered != self:
        _hide_tooltip()
        return
    var hit := _hit_at_screen(_mouse_position)
    if hit.is_empty():
        _hide_tooltip()
        return
    _hover_key = "%d:%d" % [int(hit.cell), int(hit.kind)]
    _tooltip_label.text = tooltip_for(int(hit.cell), int(hit.kind))
    _tooltip.reset_size()
    var local := get_global_transform_with_canvas().affine_inverse() * _mouse_position
    var offset := Vector2(-_tooltip.size.x * 0.5, -_tooltip.size.y - 44.0) if _touch_active else Vector2(16, 16)
    _tooltip.position = (local + offset).clamp(
        Vector2(4, 4), (size - _tooltip.size - Vector2(4, 4)).max(Vector2(4, 4)))
    _tooltip.show()


func tooltip_for(cell: int, kind: int) -> String:
    var row: Dictionary = _rows.get(cell, {})
    if kind == DISCONTENT_KIND:
        if (_visible_flags(cell, row) & DISCONTENT_FLAG) == 0:
            return ""
        var population := _displayed_population_discontent(cell, row)
        var detail := population if not population.is_empty() else row
        var cls := String(detail.get("class_id", ""))
        var severity := int(row.severity[DISCONTENT_KIND]) if population.is_empty() \
            else int(population["severity_q16"])
        var day := int(detail.get("state_day", detail.get("day", -1)))
        var text := "%s\n%s阶层 · 综合满意度 %.0f%%" % [TITLES[kind],
            String(CLASS_NAMES.get(cls, cls)).trim_suffix("阶层"), 100.0 - severity * 100.0 / 65536.0]
        if day >= 0:
            text += "\n截至：%s" % WorldClock.date_text_for_day(day)
        return text
    if row.is_empty():
        return ""
    var text := String(TITLES[kind])
    if kind in [4, 5]:
        return text
    if kind == 8:
        var stage := clampi(int(row.get("mobilization", 0)), 0, 4)
        return "%s\n最高阶段：%s" % [
            text, MOBILIZATION_STAGE_LABELS[stage]]
    var score := float(row.severity[kind]) * 100.0 / 65536.0
    if kind < 3:
        var good := int(row.causes[kind])
        var name := String(_economy.good_display_name(good)) if _economy != null and good >= 0 else ""
        text += "\n%s缺口 %.0f%%" % [name + "：" if not name.is_empty() else "", score]
    elif kind == 6:
        text += "\n失业人口占比 %.0f%%" % score
    elif kind == 7:
        text += "\n岗位空缺 %.0f%%" % score
    if kind not in [4, 5] and int(row.day) >= 0:
        text += "\n截至：%s" % WorldClock.date_text_for_day(int(row.day))
    return text


func _hide_tooltip() -> void:
    _hover_key = ""
    if _tooltip != null:
        _tooltip.hide()


func is_icon_hovered() -> bool:
    return _near and not _hover_key.is_empty()


func diagnostics() -> Dictionary:
    return {"near": _near, "candidate_cells": _candidates.size(),
        "cached_cells": _rows.size(), "icons": _hits.size(),
        "last_batch_size": _last_batch_size, "query_count": _query_count,
        "last_query_ms": _last_query_ms, "viewport_scan_cells": _scan_count}
