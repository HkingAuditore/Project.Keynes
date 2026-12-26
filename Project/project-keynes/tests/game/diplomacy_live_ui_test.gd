extends SceneTree

## 真实对局的界面验收：经济页对外税率的显示与提交、键盘操作、减少动态效果。
## 按键经 Input 投递，与玩家敲键走同一条路。
##   godot --headless --path Project/project-keynes -s res://tests/game/diplomacy_live_ui_test.gd

var _failures := 0
var _finished := false
var _map: MapData
var _country := 0
var _player: PlayerController


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	while not root.has_node("GameFlow"):
		await root.child_entered_tree
	root.size = Vector2i(1280, 720)
	var game := (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	root.add_child(game)
	await runtime.world_ready
	await process_frame
	var player: PlayerController = game.get_node("PlayerController")
	var clock: WorldClock = game.get_node("WorldClock")
	var ui = player._ui_manager
	var military = player._military_facade()
	var country := int(player._player_country_handle)
	clock.pause(false)
	await _until(func() -> bool: return not _relations(military, country).is_empty())
	_map = runtime.current_map()
	_country = country
	_player = player
	# 经济、外交章开局锁着；解锁条件另有 country_panel_access_test 覆盖。
	for section in ["economy", "military", "diplomacy"]:
		player.panel_access._opened[section] = true
	await _tariff(ui, player, military, country)
	clock.pause(true)
	await _keyboard(ui)
	await _reduced_motion(ui)
	_finished = true
	print("diplomacy live ui: %d failures" % _failures)
	quit(0 if _failures == 0 and _finished else 1)


func _tariff(ui, player, military, country: int) -> void:
	_discover()
	ui.open_country_section("economy", "market")
	await _frames(20)
	var section: Node = null
	print("  panel=%s section=%s" % [ui._country_panel.is_panel_open(), ui._country_panel.current_section()])
	for node in root.find_children("ForeignTariff", "", true, false):
		if (node as Control).is_visible_in_tree():
			section = node
	_expect("the economy page shows foreign tariffs in a live game", section != null)
	if section == null:
		return
	_expect("known countries and real goods are offered: %d, %d" % [section._country.item_count, section._good.item_count],
		section._country.item_count >= 1 and section._good.item_count > 10 and not section._good.get_item_text(0).is_empty())
	section._country.select(0)
	section._good.select(3)
	section._rate.select(section._rate.get_item_index(20000))
	var target := int(section._country.get_selected_metadata())
	var good: int = section._good.get_selected_id()
	section._apply.pressed.emit()
	_expect("submitting says when it takes effect: %s" % section._status.text, section._status.text.contains("次日生效"))
	var slot := target & 0xffffffff
	await _until(func() -> bool: return _relations(military, country)[slot].tariff_goods.has(good))
	_expect("the rate reaches the simulation", int(_relations(military, country)[slot].tariff_goods.get(good, 0)) == 20000)
	await _until(func() -> bool: return section._rows.has("%d:%d" % [slot, good]))
	_expect("the page lists it", section._table.visible and section._rows.has("%d:%d" % [slot, good]))
	section._on_row_action("%d:%d" % [slot, good], "clear")
	await _until(func() -> bool: return not _relations(military, country)[slot].tariff_goods.has(good))
	_expect("clearing removes it", not _relations(military, country)[slot].tariff_goods.has(good))


func _keyboard(ui) -> void:
	_discover()
	ui.open_country_section("diplomacy")
	await _frames(20)
	var panel = ui._country_panel
	var ws: DiplomacyWorkspace = panel._diplomacy_workspace
	var ids := ws.visible_country_ids()
	_expect("the roster has countries to walk: %d" % ids.size(), ids.size() >= 2)
	if ids.size() < 2:
		return
	ws.select_country(ids[0])
	(ws._rows_by_id[ids[0]] as Control).grab_focus()
	await _key(KEY_DOWN)
	_expect("down picks the next country", ws.selected_country() == ids[1] and root.gui_get_focus_owner() == ws._rows_by_id[ids[1]])
	await _key(KEY_UP)
	_expect("up picks the previous one", ws.selected_country() == ids[0])
	await _key(KEY_RIGHT)
	var focus := root.gui_get_focus_owner()
	_expect("right enters the dossier: %s" % focus, focus != null and ws.get_node("%SheetCard").is_ancestor_of(focus))
	await _key(KEY_LEFT)
	focus = root.gui_get_focus_owner()
	_expect("left returns to the roster: %s" % focus, focus != null and ws.get_node("%RosterCard").is_ancestor_of(focus))
	ui.open_country_section("economy", "market")
	await _frames(20)
	focus = root.gui_get_focus_owner()
	_expect("leaving the page hands the focus back", focus == null or not ws.is_ancestor_of(focus))
	_discover()
	ui.open_country_section("diplomacy")
	await _frames(20)
	ws.select_tab("market")
	var embargo: Button = ws._trade.button("embargo")
	embargo.grab_focus()
	await _key(KEY_ENTER)
	_expect("enter opens the confirmation", ws._confirm.visible)
	await _key(KEY_ESCAPE)
	_expect("escape closes only the confirmation", not ws._confirm.visible and panel.is_panel_open())
	_expect("focus returns to where it was", root.gui_get_focus_owner() == embargo)
	await _key(KEY_ESCAPE)
	await _frames(20)
	_expect("escape then leaves the page", not panel.is_panel_open())


func _reduced_motion(ui) -> void:
	var settings := root.get_node("GameSettings")
	var before: Dictionary = settings.values()
	settings._settings["reduce_motion"] = true
	_expect("the setting is read", UIAnimation.reduced_motion())
	_discover()
	ui.open_country_section("diplomacy")
	await _frames(20)
	var ws: DiplomacyWorkspace = ui._country_panel._diplomacy_workspace
	ws._trade.button("embargo").pressed.emit()
	_expect("the confirmation appears at once", ws._confirm.visible and is_equal_approx(ws._confirm.modulate.a, 1.0))
	ws._confirm.close()
	var row: Control = ws._treaty_rows.get_child(1)
	row.action_button().pressed.emit()
	await process_frame
	_expect("nothing keeps moving after a press", row.action_button().scale.is_equal_approx(Vector2.ONE)
		and is_zero_approx(row.action_button().rotation))
	settings._settings["reduce_motion"] = before.get("reduce_motion", false)


## 开局见不到别国：给三国各记一格已探明。视野每日重写，因此在打开页面前补记。
func _discover() -> void:
	var slots := {}
	for cell in _map.cell_count():
		var slot := int(_map.country_slot_arr[cell])
		if slot >= 0 and slot != (_country & 0xffffffff) and slots.size() < 3 and not slots.has(slot):
			slots[slot] = true
			_map.explored_arr[cell] = 1
	for section in ["economy", "military", "diplomacy"]:
		_player.panel_access._opened[section] = true
	var ui = _player._ui_manager
	if ui._country_panel != null:
		ui._country_panel.section_locks.clear()


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(3)


func _relations(military, country: int) -> Dictionary:
	var value = military.country_snapshot(country).get("diplomacy", {})
	return value if value is Dictionary else {}


func _frames(count: int) -> void:
	for _index in count:
		await process_frame


func _until(done: Callable) -> void:
	var limit := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < limit and not done.call():
		await process_frame


func _expect(label: String, ok: bool) -> void:
	print("  [%s] %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failures += 1
