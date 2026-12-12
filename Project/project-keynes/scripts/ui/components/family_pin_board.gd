extends VBoxContainer
## One HUD instance per world. No commands, timers or economy state are stored on cards.
const Copy = preload("res://scripts/family/family_build_copy.gd")
const Crest = preload("res://scripts/ui/components/family_crest.gd")
signal founded(card: Dictionary, cell: int)
var waiting := {}
var pins := {}
signal capacity_reached
var history: Array[String] = []
var hud

func _ready() -> void:
	hud = get_parent()
	position = Vector2(16, 98)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)

func clear_session() -> void:
	for id in pins.keys(): unpin(id)
	history.clear()
	waiting.clear()

func unpin(id: int) -> void:
	if not pins.has(id): return
	var node: Control = pins[id].node
	remove_child(node)
	node.queue_free()
	pins.erase(id)
	reset_size()

func button(parent: Control, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func toggle(model: Dictionary) -> void:
	var data: Dictionary = model.actions
	var id := int(data.get("stable_id", 0))
	if id == 0: return
	if pins.has(id):
		unpin(id)
		return
	if pins.size() >= 3:
		capacity_reached.emit()
		return
	var paper := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("f5e5c9f6")
	style.border_color = Color("956836")
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(6)
	paper.add_theme_stylebox_override("panel", style)
	add_child(paper)
	var column := VBoxContainer.new()
	paper.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	var crest := Crest.new()
	crest.custom_minimum_size = Vector2(34,34)
	crest.configure({"stable_id":id, "prestige_level":model.header.prestige_level})
	top.add_child(crest)
	var summary := Label.new()
	summary.custom_minimum_size.x = 262
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", Color("492d20"))
	summary.add_theme_font_size_override("font_size", 14)
	column.add_child(summary)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	var title := button(top, String(model.header.name) + " · " + str(model.header.prestige_level), func():
		summary.visible = not summary.visible
		bar.visible = summary.visible
		call_deferred("reset_size"))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	button(top, "×", unpin.bind(id))
	var cell := int(data.cell)
	var family := int(data.family_handle)
	var row_id := String(model.row_id)
	button(bar, "定位", func(): hud._player_controller.focus_map_cell(cell))
	button(bar, "档案", func():
		if hud._map == null: return
		hud._player_controller.select_cell(hud._map.cell_at(cell))
		hud.call_deferred("_on_object_details_requested", {"kind":"family", "row_id":row_id}))
	button(bar, "布局", func(): hud._on_family_colonization_requested(family, cell))
	pins[id] = {"node":paper, "label":summary, "cell":cell, "family":family, "name":model.header.name, "previous":{}}
	show_effects(pins[id], data.effects)

# Accepting the command only seals a choice. Wait until the matching stable
# identity is published in the selected city before celebrating the founding.
func watch(sequence: int, offer: int, cell: int, card: Dictionary) -> void:
	if sequence < 0 or int(card.get("stable_id", 0)) == 0: return
	waiting[sequence] = {"offer":offer, "cell":cell, "card":card.duplicate(true), "accepted":false}

func settle(result: Dictionary) -> void:
	var seq := int(result.get("sequence", -1))
	if not waiting.has(seq): return
	if not result.get("ok", false):
		waiting.erase(seq)
		return
	waiting[seq].accepted = true
	check_founded()

func check_founded() -> void:
	for seq in waiting.keys():
		var pending: Dictionary = waiting[seq]
		if not pending.accepted or hud._player_controller == null: continue
		var page: Dictionary = hud._player_controller.get_family_dispatch_candidates(pending.cell, 0, 256)
		if not page.get("ok", false): continue
		if page.get("stable_ids", PackedInt64Array()).has(int(pending.card.stable_id)):
			waiting.erase(seq)
			founded.emit(pending.card, pending.cell)

func refresh() -> void:
	if hud._player_controller == null: return
	check_founded()
	for id in pins.keys():
		var pin: Dictionary = pins[id]
		var fx: Dictionary = hud._player_controller.family_pin_effects(pin.family, pin.cell)
		if fx.get("reason", "") in ["family_handle_invalid", "family_branch_missing", "territory_not_owned"]:
			unpin(id)
			continue
		if not fx.get("ok", false) or not fx.has("build"): continue
		if int(fx.build.stable_id) != id:
			unpin(id)
			continue
		show_effects(pin, fx)

func show_effects(pin: Dictionary, fx: Dictionary) -> void:
	var build: Dictionary = fx.get("build", {})
	var lines := Copy.build_lines(build)
	var names: PackedStringArray = fx.get("effect_display_names", [])
	lines.insert(0, " · ".join(names) if names.size() else "暂无分支效果")
	for row: Dictionary in build.get("rows", []):
		var linked := int(row.provider) != 0
		var full := row.has("stacks") and int(row.stacks) == int(row.cap)
		var before: Array = pin.previous.get(row.effect, [linked, full])
		var note := ""
		if before[0] != linked: note = "协作就绪" if linked else "协作中断"
		if not before[1] and full: note = "已满层"
		pin.previous[row.effect] = [linked, full]
		if not note.is_empty():
			var message := "%s · %s %s" % [pin.name, row.combo, note]
			history.push_front(message)
			if history.size() > 20: history.pop_back()
			pin.label.modulate = Color("db8037")
			pin.label.create_tween().tween_property(pin.label, "modulate", Color.WHITE, 1.4)
	pin.label.text = "\n".join(lines)
	pin.label.tooltip_text = "\n".join(fx.get("effect_current_descriptions", [])) + "\n" + "\n".join(history)
