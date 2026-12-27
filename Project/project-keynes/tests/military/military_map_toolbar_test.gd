extends SceneTree

const SCENE := preload("res://scenes/ui/military_map_toolbar.tscn")

var _failures := PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var toolbar := SCENE.instantiate() as Control
	root.add_child(toolbar)
	await process_frame
	var column := toolbar.get_node("Panel/Margin/Column") as VBoxContainer
	_expect(column != null, "military map toolbar keeps a fixed button column")
	_expect(column.get_child_count() == 8 and toolbar.layer_visibility().has_all(
		["armies", "front", "battle", "occupation", "area", "convoy", "route"]),
		"seven military layer toggles remain alongside an independent logistics mode")
	_expect(toolbar.layer_visibility().get("logistics", true) == false, "logistics starts off")
	toolbar.set_layer_visibility(&"logistics", true)
	_expect(toolbar.layer_visibility().get("logistics", false) and not toolbar.layer_visibility().convoy,
		"logistics is independent from the focused convoy overlay")
	for child in column.get_children():
		var button := child as Button
		_expect(button != null and button.focus_mode == Control.FOCUS_NONE,
			"map layer toggles stay outside the keyboard focus chain")
		_expect(button != null and button.icon != null and not button.tooltip_text.is_empty(),
			"every map layer toggle has an icon and a readable tooltip")
	var overlay := preload("res://scenes/ui/map_overlay_toolbar.tscn").instantiate() as MapOverlayToolbar
	var hud := Control.new()
	hud.size = Vector2(1600, 900)
	root.add_child(hud)
	hud.add_child(overlay)
	overlay.set_military_toolbar(toolbar)
	var menu := overlay.get_node("PrimaryPanel/Margin/PrimaryBox/MilitaryMode") as Button
	_expect(not menu.visible and not menu is MenuButton, "military uses the shared category button")
	toolbar.set_available(true)
	menu.pressed.emit()
	var grid := overlay.get_node("SecondaryPanel/Margin/Root/ResourceScroll/SecondaryBox")
	_expect(overlay.is_submenu_open() and menu.button_pressed and grid.get_child_count() == 4,
		"military opens four presets in the shared secondary panel")
	_expect(menu.visible and grid.get_child(0).button_pressed and not column.is_visible_in_tree(), "default map hides the side palette")
	for i in 4:
		var item := grid.get_child(i) as Button
		_expect(item.icon != null and item.text == MilitaryMapToolbar.MODES[i] and item.theme_type_variation == &"PKDossierChip", "preset uses a standard icon and text button")
	grid.get_child(1).pressed.emit()
	_expect(grid.get_child(1).button_pressed and menu.button_pressed, "selected preset stays highlighted")
	_expect(toolbar.layer_visibility().detailed and not toolbar.layer_visibility().logistics and not column.is_visible_in_tree(), "combat preset enables detailed layers without popping 8 side buttons")
	grid.get_child(3).pressed.emit()
	_expect(grid.get_child(3).button_pressed and menu.button_pressed, "selected preset stays highlighted")
	_expect(toolbar.layer_visibility().logistics and toolbar.layer_visibility().convoy and not column.is_visible_in_tree(), "logistics preset enables logistics and convoys directly")
	grid.get_child(2).pressed.emit()
	_expect(grid.get_child(2).button_pressed and menu.button_pressed, "selected preset stays highlighted")
	_expect(toolbar.layer_visibility().hidden and menu.visible and not column.is_visible_in_tree(), "hidden mode retains a way back")
	grid.get_child(0).pressed.emit()
	_expect(grid.get_child(0).button_pressed and menu.button_pressed, "selected preset stays highlighted")
	_expect(not toolbar.layer_visibility().hidden and not toolbar.layer_visibility().detailed and not toolbar.layer_visibility().logistics, "return to standard map")
	overlay.get_node("PrimaryPanel/Margin/PrimaryBox/Tax").pressed.emit()
	_expect(not menu.button_pressed and grid.get_child_count() == 6, "switching categories replaces military items")
	grid.get_child(0).pressed.emit()
	var regular := overlay.capture_overlay()
	menu.pressed.emit()
	grid.get_child(3).pressed.emit()
	_expect(not regular.is_empty() and overlay.capture_overlay() == regular, "military keeps regular overlay")
	_expect(overlay.dismiss_submenu() and not overlay.is_submenu_open() and not menu.button_pressed, "Esc collapses military submenu")
	menu.pressed.emit()
	_expect(grid.get_child(3).button_pressed, "reopening retains logistics selection")
	var items := MapOverlayToolbar.PortraitDock.build_drawer_items(overlay, MapOverlayToolbar.Category.MILITARY)
	var active_modes := items.filter(func(item): return item.has("military_mode_index") and item.active)
	_expect(active_modes.size() == 1 and active_modes[0].military_mode_index == 3,
		"mobile drawer highlights only the active logistics preset")
	toolbar.set_available(false)
	_expect(not menu.visible and not overlay.is_submenu_open(), "unavailable military menu closes")
	toolbar.set_available(true)
	hud.queue_free()
	_expect(toolbar.visible, "toolbar becomes visible when military layers are available")
	toolbar.set_layer_visibility(&"front", false)
	_expect(not toolbar.layer_visibility().get("front", true),
		"front visibility is stored as presentation state")
	toolbar.queue_free()
	await process_frame
	_finish()


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)
	push_error(message)


func _finish() -> void:
	print("military map toolbar: %d failures" % _failures.size())
	quit(0 if _failures.is_empty() else 1)
