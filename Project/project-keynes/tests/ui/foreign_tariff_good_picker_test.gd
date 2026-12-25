extends SceneTree

const TradePageScene := preload("res://scenes/ui/economy_dossier/trade_page.tscn")
const PickerScript := preload("res://scripts/ui/components/dossier/foreign_tariff_good_picker.gd")

var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_picker_filtering_and_selection()
	await _test_trade_page_integration()
	print("foreign tariff good picker: %d failures" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _test_picker_filtering_and_selection() -> void:
	var picker := Button.new()
	picker.set_script(PickerScript)
	picker.position = Vector2(120, 420)
	picker.size = Vector2(160, 36)
	root.add_child(picker)
	await process_frame

	var categories: Array[Dictionary] = [
		{"id": "food", "name": "食物"},
		{"id": "raw_energy", "name": "原料能源"},
		{"id": "military", "name": "军备"},
	]
	var entries: Array[Dictionary] = [
		{"id": 10, "stable_id": "grain", "name": "粮食", "category_id": "food", "category_name": "食物",
			"unlocked": true, "traded": false, "has_tariff": false},
		{"id": 11, "stable_id": "meat", "name": "肉类", "category_id": "food", "category_name": "食物",
			"unlocked": true, "traded": true, "has_tariff": true},
		{"id": 20, "stable_id": "iron_ore", "name": "铁矿石", "category_id": "raw_energy", "category_name": "原料能源",
			"unlocked": true, "traded": false, "has_tariff": false},
		{"id": 21, "stable_id": "nuclear_fuel", "name": "核燃料", "category_id": "raw_energy", "category_name": "原料能源",
			"unlocked": false, "traded": false, "has_tariff": false},
		{"id": 30, "stable_id": "missile_launchers", "name": "导弹发射系统", "category_id": "military", "category_name": "军备",
			"unlocked": false, "traded": false, "has_tariff": false},
	]
	picker.set_goods(entries, categories, true)
	_expect("compatible item_count exposes all tradable entries", picker.item_count == 5)
	_expect("prefers traded good on initial selection", picker.get_selected_id() == 11 and picker.text == "肉类")

	picker.open_picker()
	await process_frame
	_expect("popup opens on request", picker.is_picker_open())
	var popup: PanelContainer = picker.get_popup_panel() as PanelContainer
	var desktop_rect: Rect2i = PickerScript.compute_popup_rect_for(Vector2(1600, 960), Rect2(120, 420, 160, 36))
	_expect("desktop popup stays bounded and inside viewport (%s)" % desktop_rect,
		desktop_rect.size.y <= int(960 * 0.65) and desktop_rect.size.y >= 260
		and desktop_rect.position.x >= 12 and desktop_rect.end.x <= 1600 - 12
		and desktop_rect.position.y >= 12 and desktop_rect.end.y <= 960 - 12)
	var phone_rect: Rect2i = PickerScript.compute_popup_rect_for(Vector2(420, 900), Rect2(140, 380, 150, 36))
	_expect("portrait phone popup stays bounded and inside viewport (%s)" % phone_rect,
		phone_rect.size.y <= int(900 * 0.60) and phone_rect.size.y >= 260
		and phone_rect.position.x >= 12 and phone_rect.end.x <= 420 - 12
		and phone_rect.position.y >= 12 and phone_rect.end.y <= 900 - 12)

	var visible_texts := _item_button_texts(popup)
	_expect("default view hides locked goods (no 核燃料 / 导弹发射系统)",
		not _has_text_prefix(visible_texts, "核燃料") and not _has_text_prefix(visible_texts, "导弹发射系统"))
	_expect("default view includes unlocked goods and tags tariffed good",
		_has_text_prefix(visible_texts, "肉类 · 已定税") and _has_text_prefix(visible_texts, "铁矿石"))

	# Search matches locked goods across all tradable items.
	var search := popup.get_node("%SearchInput") as LineEdit
	search.text = "核燃料"
	search.text_changed.emit("核燃料")
	await process_frame
	visible_texts = _item_button_texts(popup)
	_expect("search finds locked good and marks it as locked",
		visible_texts.size() == 1 and visible_texts[0].contains("核燃料") and visible_texts[0].contains("未解锁"))

	# Clearing search and toggling show_locked reveals locked goods too.
	search.text = ""
	search.text_changed.emit("")
	var toggle := popup.get_node("%ShowLockedToggle") as CheckBox
	toggle.button_pressed = true
	await process_frame
	visible_texts = _item_button_texts(popup)
	_expect("enabling show_locked reveals locked goods",
		_has_text_prefix(visible_texts, "核燃料") and _has_text_prefix(visible_texts, "导弹发射系统"))

	# Category filter narrows visible buttons to selected category.
	var cat_bar := popup.get_node("%CategoryBar") as HFlowContainer
	var food_chip: Button = null
	for child in cat_bar.get_children():
		if child is Button and (child as Button).text.begins_with("食物"):
			food_chip = child as Button
			break
	_expect("food category chip is rendered", food_chip != null)
	if food_chip != null:
		food_chip.pressed.emit()
		await process_frame
		visible_texts = _item_button_texts(popup)
		_expect("food filter shows only food items",
			visible_texts.size() == 2 and _has_text_prefix(visible_texts, "粮食")
			and _has_text_prefix(visible_texts, "肉类"))

	# Clicking an item selects it and closes the popup.
	var picked := []
	picker.item_selected.connect(func(idx: int) -> void: picked.append(idx))
	var grain_btn := _find_item_button(popup, "粮食")
	_expect("grain item button exists", grain_btn != null)
	if grain_btn != null:
		grain_btn.pressed.emit()
		await process_frame
		_expect("clicking item updates selection and closes popup",
			picker.get_selected_id() == 10 and picker.text == "粮食"
			and not picker.is_picker_open() and picked == [0])

	# OptionButton-compatible select(index) works without opening popup.
	picker.select(2)
	_expect("compatible select(index) updates id and text",
		picker.get_selected_id() == 20 and picker.get_item_text(2) == "铁矿石" and picker.text == "铁矿石")

	picker.queue_free()
	await process_frame


func _test_trade_page_integration() -> void:
	var page := TradePageScene.instantiate()
	root.add_child(page)
	await process_frame
	var section := page.get_node("%ForeignTariff")
	var good_btn := section.get_node("%TariffGood")
	_expect("TradePage uses ForeignTariffGoodPicker on TariffGood",
		good_btn is Button and good_btn.has_method("open_picker") and good_btn.has_method("set_goods"))
	var country_btn := section.get_node("%TariffCountry") as OptionButton
	var rate_btn := section.get_node("%TariffRate") as OptionButton
	_expect("TariffRate initializes with preset rates", rate_btn.item_count >= 5)
	_expect("TariffCountry starts empty before controller refresh", country_btn.item_count == 0)
	page.queue_free()
	await process_frame


func _item_button_texts(popup: PanelContainer) -> PackedStringArray:
	var out := PackedStringArray()
	var list := popup.get_node("%GroupList") as VBoxContainer
	for group in list.get_children():
		if not group.visible or group.is_queued_for_deletion():
			continue
		var grid := group.get_node_or_null("GroupGrid")
		if grid == null:
			continue
		for child in grid.get_children():
			if child is Button and child.visible and not child.is_queued_for_deletion():
				out.append((child as Button).text)
	return out


func _find_item_button(popup: PanelContainer, prefix: String) -> Button:
	var list := popup.get_node("%GroupList") as VBoxContainer
	for group in list.get_children():
		if not group.visible or group.is_queued_for_deletion():
			continue
		var grid := group.get_node_or_null("GroupGrid")
		if grid == null:
			continue
		for child in grid.get_children():
			if child is Button and child.visible and not child.is_queued_for_deletion() \
					and (child as Button).text.begins_with(prefix):
				return child as Button
	return null


static func _has_text_prefix(items: PackedStringArray, prefix: String) -> bool:
	for item in items:
		if item.begins_with(prefix):
			return true
	return false


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)
