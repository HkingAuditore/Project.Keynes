extends Control
class_name MilitaryWorkspace

## The military section: three pages over one published country frame. This node
## owns the frame, the tabs and the way out to the map; pages own their choices.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
const Read := preload("res://scripts/ui/military_situation_projection.gd")
const SituationPage := preload("res://scripts/ui/components/military/military_situation_page.gd")
const CorpsPage := preload("res://scripts/ui/components/military/military_corps_page.gd")
const ReadinessPage := preload("res://scripts/ui/components/military/military_readiness_page.gd")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const VIEW_MODEL_SCRIPT := preload("res://scripts/ui/military_view_model.gd")
const REFRESH_MSEC := 200
const CHAPTERS := {"situation": "战局", "corps": "军团", "readiness": "军备"}

signal dossier_requested(kind: String, id: int, cell: int)
signal peace_negotiation_requested(war_id: int)
signal locate_cell_requested(cell: int)
signal rally_pick_changed
signal target_cells_requested(cells: PackedInt32Array)

var rally_picking := false
var rally_prompt := ""
var _rally_choices := PackedInt32Array()
var _vm: MilitaryViewModel = VIEW_MODEL_SCRIPT.new()
var _model: Dictionary = {}
var _pending: Dictionary = {}
var _dirty := false
var _last_refresh := -REFRESH_MSEC
var _chapter := "situation"
var _compact := false
var _player_controller = null
var _timer := Timer.new()
var _tabs := {}
var _totals := PackedStringArray()
var _situation := SituationPage.new()
var _corps_page := CorpsPage.new()
var _readiness := ReadinessPage.new()
@onready var _bar: HBoxContainer = %Bar
@onready var _tab_row: HBoxContainer = %Tabs
@onready var _summary: Label = %Summary
@onready var _status: Label = %StatusLabel
@onready var _pages := {"situation": _situation, "corps": _corps_page, "readiness": _readiness}


func _ready() -> void:
	for id in CHAPTERS:
		var tab := Kit.button(CHAPTERS[id])
		Kit.illustrate(tab, {"situation":&"military.war.front", "corps":&"military.unit.legionary", "readiness":&"military.supply.equipment"}[id])
		tab.toggle_mode = true
		tab.custom_minimum_size = Vector2(96, maxf(42.0, TouchUI.units(40.0)))
		tab.theme_type_variation = &"PKChapterTab"
		tab.add_theme_font_size_override("font_size", 18)
		tab.pressed.connect(select_chapter.bind(id))
		_tab_row.add_child(tab)
		_tabs[id] = tab
		var page: Control = _pages[id]
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.submit = _request
		%Pages.add_child(page)
	Kit.say(_summary, "", Kit.INK)
	_summary.add_theme_font_size_override("font_size", Kit.BODY)
	Kit.say(_status, "", Kit.MUTED)
	_status.add_theme_font_size_override("font_size", Kit.BODY)
	_situation.peace_requested.connect(peace_negotiation_requested.emit)
	_situation.map_requested.connect(target_cells_requested.emit)
	_situation.corps_requested.connect(open_corps)
	_corps_page.map_requested.connect(func(id): dossier_requested.emit("field", id, -1))
	_corps_page.front_requested.connect(_show_corps_front)
	_corps_page._editor.rally_requested.connect(_begin_rally_pick)
	_corps_page.opening_requested.connect(func(id):
		if _situation.begin_opening(id): select_chapter("situation"))
	_readiness.cell_requested.connect(locate_cell_requested.emit)
	_timer.one_shot = true
	_timer.timeout.connect(_refresh_now)
	add_child(_timer)
	resized.connect(_apply_layout)
	_summary.resized.connect(_show_totals)
	_show_chapter()
	_apply_layout()


# ── shell API (CountryPanel) ─────────────────────────────────────────────

func set_model(model: Dictionary) -> void:
	_take(model)
	_refresh_now()


## Complete publications are coalesced; the visible widgets always belong to
## one frame until the next draw.
func refresh_model(model: Dictionary) -> void:
	_take(model)
	var elapsed := Time.get_ticks_msec() - _last_refresh
	if elapsed >= REFRESH_MSEC or not is_node_ready():
		_refresh_now()
	elif _timer.is_stopped():
		_timer.start(float(REFRESH_MSEC - elapsed) / 1000.0)


func _take(model: Dictionary) -> void:
	_pending = model if model != null else {}
	_dirty = true


func set_compact(compact: bool) -> void:
	_compact = compact or TouchUI.is_short_viewport() or ViewportProfile.is_portrait(self)
	_apply_layout()


func set_player_controller(controller) -> void:
	_player_controller = controller
	_vm.set_player_controller(controller)


func player_controller():
	return _player_controller


func current_chapter() -> String:
	return _chapter


func chapter_ids() -> PackedStringArray:
	return PackedStringArray(CHAPTERS.keys())


func view_model() -> MilitaryViewModel:
	return _vm


## The tabs live in the shell's header when it shows one, otherwise here.
func header_bar() -> Control:
	return _bar


func take_header_back() -> void:
	if _bar.get_parent() != %Root:
		_bar.reparent(%Root, false)
		%Root.move_child(_bar, 0)


func select_chapter(id: String) -> void:
	if not CHAPTERS.has(id):
		return
	if id != "corps":
		cancel_rally_pick()
	var moved := id != _chapter
	_chapter = id
	_show_chapter()
	_refresh_now()
	if moved: UIAnimation.crossfade(_pages[id], UITokens.ANIM_FAST)


# ── ways in ──────────────────────────────────────────────────────────────

## A front that vanished is never silently replaced by another one.
func open_front_command(war: int, front: int, details := false) -> bool:
	_refresh_now()
	if not _vm.available() or war <= 0 or front <= 0:
		return false
	for line in _vm.snapshot().get("fronts", []):
		if int(line.war_id) == war and int(line.front_id) == front:
			_situation.select_front(war, front, details)
			select_chapter("situation")
			return true
	return false


## The supply map leads to what this front lacks.
func open_logistics(front: int) -> bool:
	_refresh_now()
	if not _vm.available():
		return false
	if front == 0:
		select_chapter("readiness")
		return true
	for line in _vm.snapshot().get("fronts", []):
		if int(line.front_id) == front:
			return open_front_command(int(line.war_id), front, true)
	return false


func open_corps(id: int) -> bool:
	_refresh_now()
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) == id and not row.closing:
			_corps_page.select(id)
			select_chapter("corps")
			return true
	return false


func open_new_front(corps: int) -> bool:
	_refresh_now()
	if not _vm.available() or not _situation.begin_opening(corps):
		return false
	select_chapter("situation")
	return true


## From the map file of a corps: its front, or a new one when it is idle.
func open_deployment(corps: int) -> void:
	_refresh_now()
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) == corps and int(row.front_id) == 0 and open_new_front(corps):
			return
	_show_corps_front(corps)


func open_peace_for(war_id: int) -> void:
	_situation.show_war(war_id)
	select_chapter("situation")


func _show_corps_front(id: int) -> void:
	for row in _vm.snapshot().get("corps", []):
		if int(row.id) != id: continue
		for line in _vm.snapshot().get("fronts", []):
			if int(line.front_id) == int(row.front_id):
				open_front_command(int(line.war_id), int(line.front_id))
				return
	select_chapter("situation")


## Keep the establishment alive while the shell exposes the map.
func _begin_rally_pick() -> void:
	if _dirty:
		_refresh_now()
	if _chapter != "corps" or not _vm.available() or not _corps_page.is_editing():
		return
	var editor := _corps_page._editor
	_rally_choices = editor.rally_cells()
	if _rally_choices.is_empty():
		return
	rally_picking = true
	rally_prompt = "选择集结地　·　点选高亮聚落"
	rally_pick_changed.emit()
	# Frame the current rally point first without reordering the publication.
	var cells := _rally_choices.duplicate()
	var focus := editor.rally_focus()
	var index := cells.find(focus)
	if index > 0:
		cells[index] = cells[0]
		cells[0] = focus
	target_cells_requested.emit(cells)
	_mark_rally()


func _mark_rally() -> void:
	var focus := _corps_page._editor.rally_focus()
	if focus in _rally_choices and _player_controller != null and _player_controller.has_method("mark_highlight_choice"):
		_player_controller.mark_highlight_choice(focus)


func cancel_rally_pick() -> void:
	if not rally_picking:
		return
	rally_picking = false
	_rally_choices = PackedInt32Array()
	rally_pick_changed.emit()


func pick_map_cell(cell: int) -> bool:
	if rally_picking:
		if _dirty:
			_refresh_now()
		if not rally_picking:
			return true
		if cell not in _rally_choices:
			rally_prompt = "此处不可集结　·　点选高亮聚落"
			rally_pick_changed.emit()
			return true
		_corps_page._editor.set_rally(cell)
		cancel_rally_pick()
		return true
	return _chapter == "situation" and _vm.available() and _situation.pick_map_cell(cell)


func has_mobile_subview() -> bool:
	return _chapter != "situation" or _situation.can_go_back()


func pop_mobile_subview() -> bool:
	if _pages[_chapter].back():
		return true
	if _chapter == "situation":
		return false
	select_chapter("situation")
	return true


# ── refresh ──────────────────────────────────────────────────────────────

func _refresh_now() -> void:
	if _dirty:
		_dirty = false
		_timer.stop()
		_last_refresh = Time.get_ticks_msec()
		_model = _pending
		_pending = {}
		_vm.configure(_model)
	if not is_node_ready():
		return
	var ready := _vm.available()
	%Pages.visible = ready
	_status.visible = not ready
	if not ready:
		cancel_rally_pick()
		_status.text = _vm.reason() if not _vm.reason().is_empty() else "还没有军队"
		_summary.text = ""
		return
	var snap := _vm.snapshot()
	_totals = ["兵力 %s" % Kit.heads(snap.get("soldiers_total", 0)),
		"日军费 %s" % MilitaryViewModel._money_text(_vm.spend_breakdown().total_raw)]
	_show_totals()
	_pages[_chapter].refresh(_vm)
	if rally_picking:
		var choices := _corps_page._editor.rally_cells()
		if not _corps_page.is_editing() or choices.is_empty():
			cancel_rally_pick()
		elif choices != _rally_choices:
			_rally_choices = choices
			if _player_controller != null and _player_controller.has_method("highlight_cells"):
				_player_controller.highlight_cells(choices, false)
				_mark_rally()


## Both totals when they fit, else the first; never half a number.
func _show_totals() -> void:
	var both := " · ".join(_totals)
	var width := _summary.get_theme_font("font").get_string_size(both, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.BODY).x
	_summary.text = both if width <= _summary.size.x or _totals.is_empty() else _totals[0]


func _show_chapter() -> void:
	for id in _pages:
		_pages[id].visible = id == _chapter
		_tabs[id].set_pressed_no_signal(id == _chapter)


func _apply_layout() -> void:
	if not is_node_ready():
		return
	var narrow := _compact and size.x < 900.0
	# On phones the binding hinges reach over the page edge.
	%Root.offset_left = 18.0 if TouchUI.is_touch() and not narrow else 0.0
	_situation.set_narrow(narrow)
	_corps_page.set_narrow(narrow)
	_summary.visible = size.x >= 620.0


func _request(id: StringName, args: Dictionary) -> Dictionary:
	# A new publication may have arrived between picking and saving the draft.
	if _dirty and id in [&"military.corps.create", &"military.corps.edit"]:
		_refresh_now()
		if not _vm.available() or not _corps_page.is_editing():
			return {"ok": false, "message": "军团编制已不可用。"}
		if not _corps_page._editor.rally_valid():
			return {"ok": false, "message": _corps_page._editor.RALLY_LOST}
	if _player_controller == null or not _player_controller.has_method("request_command"):
		return {"ok": false, "message": "暂时无法下令，请稍后重试。"}
	var result: Dictionary = _player_controller.request_command(id, args)
	preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"confirm" if result.get("ok", false) else &"close")
	return result


## The executor refused an order it had accepted for the day.
func command_settled(id: StringName, result: Dictionary) -> void:
	if result.get("ok", false) or not is_node_ready():
		return
	var text := String(result.get("message", ""))
	if id in [&"military.corps.create", &"military.corps.edit", &"military.corps.remove", &"military.corps.template"]:
		_corps_page.rejected(text)
	elif id in [&"military.set_mobilization", &"military.policy.set_reserve", &"military.barracks.pause"] \
			or String(id).begins_with("military.config.") or String(id).begins_with("military.force."):
		_readiness.rejected(text)
	else:
		_situation.rejected(id, text)
