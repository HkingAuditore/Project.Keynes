extends VBoxContainer
## One HUD instance per world. No commands, timers or economy state are stored on cards.
const Copy = preload("res://scripts/family/family_build_copy.gd")
const PinCard = preload("res://scenes/ui/family_pin_card.tscn")
signal registry_updated(view: Dictionary)
signal founded(card: Dictionary, cell: int)
var waiting := {}
var pins := {}
const PinAction = preload("res://scripts/ui/components/family_pin_action.gd")
signal pins_changed(cells: Dictionary)
signal capacity_reached
var history: Array[String] = []
var hud
var registry
var monitor := preload("res://scripts/ui/components/family_registry_monitor.gd").new()
var notice: Label
var notice_tween: Tween
var last_view := {}
var pending_elapsed := 0.0
var expected_day := -1

func _ready() -> void:
	hud = get_parent()
	$Notice.hide()
	set_process(false)
	position = Vector2(16, 98)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)

func clear_session() -> void:
	for id in pins.keys(): unpin(id)
	expected_day = -1
	monitor.clear()
	last_view = {}
	registry_updated.emit({})
	set_process(false)
	if is_instance_valid(registry): registry.reset_world()
	if is_instance_valid(notice): notice.hide()
	history.clear()
	waiting.clear()

func unpin(id: int) -> void:
	if not pins.has(id): return
	var node: Control = pins[id].node
	remove_child(node)
	node.queue_free()
	pins.erase(id)
	pins_changed.emit(PinAction.cells(pins))
	reset_size()

func button(b: Button, text: String, callback: Callable) -> Button:
	b.text = text
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(callback)
	return b

func toggle(model: Dictionary) -> void:
	var data: Dictionary = model.actions
	var id := int(data.get("stable_id", 0))
	if id == 0 or data.get("cell", -1) < 0 or data.get("family_handle", 0) == 0: return
	if pins.has(id):
		var pin: Dictionary = pins[id]
		if pin.family != data.family_handle: return
		if pin.cell == data.cell:
			unpin(id)
			return
		pin.compact = false
		pin.peek = false
		pin.cell = data.cell
		pin.placement = ""
		pin.previous = {}
		pin.level = model.header.prestige_level
		pin.crest.configure({"stable_id":id, "prestige_level":pin.level})
		pin.title.text = "%s · 地块 %d" % [pin.name, pin.cell]
		show_effects(pin, data.effects)
		sync_pins(last_view, false)
		pins_changed.emit(PinAction.cells(pins))
		return
	if pins.size() >= 3:
		capacity_reached.emit()
		return
	var paper := PinCard.instantiate() as PanelContainer
	var style := StyleBoxTexture.new()
	style.texture = preload("res://assets/ui/family_folio/pin_slip.webp")
	style.texture_margin_left = 23
	style.texture_margin_right = 42
	style.texture_margin_top = 14
	style.texture_margin_bottom = 28
	style.content_margin_left = 22
	style.content_margin_right = 27
	style.content_margin_top = 10
	style.content_margin_bottom = 14
	paper.custom_minimum_size.x = 311
	paper.add_theme_stylebox_override("panel", style)
	add_child(paper)
	var top := paper.get_node("Column/Top")
	var crest = top.get_node("Seal")
	crest.custom_minimum_size = Vector2(34,34)
	crest.configure({"stable_id":id, "prestige_level":model.header.prestige_level})
	var summary := paper.get_node("Column/Summary") as Label
	summary.custom_minimum_size.x = 262
	summary.max_lines_visible = 4
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", Color("492d20"))
	summary.add_theme_font_size_override("font_size", 14)
	var bar := paper.get_node("Column/Bar") as HBoxContainer
	var title := button(top.get_node("Title"), String(model.header.name) + " · " + str(model.header.prestige_level), func():
		var pin: Dictionary = pins[id]
		if pin.compact: pin.peek = not pin.peek
		else: pin.folded = not pin.folded
		_render_pin(pin)
		call_deferred("reset_size"))
	title.flat = true
	title.add_theme_font_override("font", preload("res://assets/fonts/muyao/display_handwritten.tres"))
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.clip_text = true
	button(top.get_node("Remove"), "×", unpin.bind(id)).flat = true
	var cell := int(data.cell)
	var family := int(data.family_handle)
	var row_id := String(model.row_id)
	button(bar.get_node("Locate"), "定位", func(): hud._player_controller.focus_map_cell(pins[id].cell))
	button(bar.get_node("Archive"), "档案", func():
		if hud._map == null: return
		hud._player_controller.select_cell(hud._map.cell_at(pins[id].cell))
		hud.call_deferred("_on_object_details_requested", {"kind":"family", "row_id":row_id}))
	button(bar.get_node("Plan"), "布局", func(): hud._on_family_colonization_requested(family, pins[id].cell))
	pins[id] = {"compact":false, "peek":false, "folded":false, "bar":bar,
		"title":title, "crest":crest, "level":int(model.header.prestige_level), "node":paper, "label":summary, "cell":cell, "family":family, "name":model.header.name, "previous":{}}
	pins_changed.emit(PinAction.cells(pins))
	show_effects(pins[id], data.effects)
	if registry != null: sync_pins(last_view, false)

func sync_pins(view: Dictionary, retire: bool) -> void:
	if pins.is_empty() or not view.get("ok", false): return
	var missing := pins.keys()
	for row: Dictionary in view.branches:
		if not pins.has(row.stable_id): continue
		var pin: Dictionary = pins[row.stable_id]
		if pin.cell != row.cell or pin.family != row.family_handle: continue
		missing.erase(row.stable_id)
		pin.name = row.name
		if pin.level != row.prestige:
			pin.level = row.prestige
			pin.crest.configure({"stable_id":row.stable_id, "prestige_level":row.prestige})
		pin.title.text = "%s · %s" % [row.name, Copy.ROMAN[row.prestige-1] if row.prestige in range(1,6) else "未晋升"]
		if row.cell != row.get("origin", -1): pin.title.text += " · " + String(row.city)
		pin.title.tooltip_text = pin.title.text
		show_effects(pin, _branch_effects(row))
		if missing.is_empty(): break
	if retire:
		for id in missing: unpin(id)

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

func refresh_drawn(map: MapData) -> void:
	# Calendar time can point at the next requested day while paused.
	# Only wait for data corresponding to the visible map.
	var frame := MapDrawnFrame.for_map(map)
	refresh(frame.day if frame != null and frame.valid else -1)

func refresh(day: int = -1) -> void:
	expected_day = maxi(expected_day, day)
	if hud._player_controller == null:
		set_process(false)
		return
	check_founded()
	if registry != null:
		read_registry()
		return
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

static func _branch_effects(row: Dictionary) -> Dictionary:
	return {"effect_display_names":row.names, "effect_definition_keys":row.get("effect_keys", []),
		"effect_current_descriptions":row.descriptions, "preview":row.get("preview", []), "build":row.build}

func show_effects(pin: Dictionary, fx: Dictionary) -> void:
	var build: Dictionary = fx.get("build", {})
	var names: PackedStringArray = fx.get("effect_display_names", [])
	var copy: PackedStringArray = fx.get("effect_current_descriptions", [])
	var preview: PackedStringArray = fx.get("preview", [])
	var summary := Copy.compact_branch(names, copy, preview, pin.level, build, fx.get("effect_definition_keys", []))
	var lines: PackedStringArray = summary.rules
	lines.append_array(summary.status)
	if lines.is_empty(): lines.append("暂无分支效果")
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
			if registry == null: history.push_front(message)
			if history.size() > 20: history.pop_back()
			pin.label.modulate = Color("db8037")
			pin.label.create_tween().tween_property(pin.label, "modulate", Color.WHITE, 1.4)
	pin.live = "\n".join(Copy.build_lines(build))
	pin.body = "\n".join(lines)
	_render_pin(pin)

func place(stable: int, source: int, handle: int, caption: String) -> void:
	var changed := false
	for id in pins:
		var pin: Dictionary = pins[id]
		var next := caption if id == stable and pin.cell == source and pin.family == handle else ""
		if pin.get("placement", "") == next: continue
		pin.placement = next
		changed = true
		_render_pin(pin)
	if changed: call_deferred("reset_size")

# A preview temporarily takes over the rule text, not the user's fold preference.
func preview_branch(stable: int, source: int, handle: int) -> void:
	for id in pins:
		var pin: Dictionary = pins[id]
		var same: bool = id == stable and pin.cell == source and pin.family == handle
		if pin.compact == same: continue
		pin.compact = same
		pin.peek = false
		_render_pin(pin)
		call_deferred("reset_size")

func _render_pin(pin: Dictionary) -> void:
	var prefix := String(pin.get("placement", ""))
	var resting: bool = pin.compact and not pin.peek
	var body := String(pin.live if resting else pin.body)
	if not resting and not prefix.is_empty(): body = prefix if body.is_empty() else prefix + "\n" + body
	pin.label.text = body
	pin.label.tooltip_text = body + "\n" + "\n".join(history)
	var expanded: bool = pin.peek if pin.compact else not pin.folded
	pin.label.visible = not body.is_empty() and (expanded or (resting and not pin.folded))
	pin.bar.visible = expanded
	pin.bar.get_node("Plan").visible = not pin.compact

func bind_registry() -> void:
	registry = preload("res://scenes/ui/family_registry.tscn").instantiate()
	get_parent().add_child(registry)
	theme = registry.pin_theme()
	registry.action.connect(_registry_action)
	notice = $Notice
	notice.hide()
	notice.mouse_filter = MOUSE_FILTER_IGNORE
	notice.custom_minimum_size.x = 282
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_color_override("font_color", Color("ffedbf"))
	notice.add_theme_stylebox_override("normal", registry.paper(Color("36251aed"), Color("d1ae68"), 9))

func open_registry(initial_query: String = "") -> void:
	read_registry()
	var clean_query := initial_query.strip_edges()
	if not clean_query.is_empty():
		registry.query.text = clean_query
		registry.direction.select(0)
		registry.state.select(0)
		registry.page = 0
	registry.present(last_view, pins, history)
	registry.show_book()

func _process(delta: float) -> void:
	if registry == null or (not registry.visible and not is_visible_in_tree()):
		set_process(false)
		return
	pending_elapsed += delta
	if pending_elapsed >= 0.18:
		pending_elapsed = 0.0
		refresh()

func read_registry() -> void:
	if hud._player_controller == null or hud._economy_runtime_facade == null:
		set_process(false)
		return
	var country := int(hud._player_controller.get_player_country_handle())
	if country != monitor.country and monitor.country != 0: clear_session()
	if country == 0:
		set_process(false)
		return
	var view: Dictionary = hud._economy_runtime_facade.country_family_registry(country)
	if not view.get("ok", false):
		set_process(view.get("read_view_pending", false) or view.get("busy", false))
		return
	set_process(int(view.get("read_view_day", view.day)) < expected_day)
	if view.country_handle != country or view.day < monitor.day: return
	if view.day == monitor.day and int(view.get("read_view_serial", 0)) < monitor.serial: return
	if view.day != last_view.get("day", -2) or view.get("read_view_serial") != last_view.get("read_view_serial"):
		registry_updated.emit(view)
	last_view = view
	var activations := {}
	var records := monitor.observe(view, pins, activations)
	for record in records:
		history.push_front(record)
		if history.size() > 20: history.pop_back()
	# First application can unfold a previously empty status line in this same frame.
	sync_pins(view, not is_processing())
	var news: Array[String] = []
	for i in records.size():
		if not activations.has(i) or not _activation_on_card(activations[i]): news.append(records[i])
	if not news.is_empty():
		notice.text = news[0] + ("\n另有 %d 条" % (news.size() - 1) if news.size() > 1 else "")
		notice.modulate.a = 1
		notice.show()
		if notice_tween != null: notice_tween.kill()
		notice_tween = create_tween()
		notice_tween.tween_interval(4)
		if not UIAnimation.reduced_motion(): notice_tween.tween_property(notice, "modulate:a", 0, 0.3)
		notice_tween.tween_callback(notice.hide)
	if registry.visible: registry.present(last_view, pins, history)

# Only suppress the duplicate banner for this visible branch. Milestones,
# distant branches and collapsed cards still use the notification channel.
func _activation_on_card(branch: Dictionary) -> bool:
	var pin: Dictionary = pins.get(branch.stable_id, {})
	return not pin.is_empty() and pin.family == branch.family_handle and pin.cell == branch.cell \
		and pin.label.is_visible_in_tree()

func _registry_action(kind: String, row: Dictionary) -> void:
	if hud._player_controller == null or last_view.get("country_handle") != hud._player_controller.get_player_country_handle(): return
	if not hud._player_controller.is_player_owned_cell(row.cell): return
	var found := false
	for current: Dictionary in last_view.get("branches", []):
		if current.stable_id == row.stable_id and current.family_handle == row.family_handle \
				and current.cell == row.cell and current.branch_id == row.branch_id:
			row = current
			found = true
			break
	if not found: return
	match kind:
		"钉选":
			var fx := _branch_effects(row)
			toggle({"actions":{"stable_id":row.stable_id,"family_handle":row.family_handle,"cell":row.cell,"effects":fx},
				"header":{"name":row.name,"prestige_level":row.prestige},"row_id":"family_%d" % row.family_handle})
			registry.present(last_view, pins, history)
		"定位": hud._player_controller.focus_map_cell(row.cell)
		"布局":
			var from_book: bool = hud is GameUIManager and not hud._dispatch_ui_suppressed
			hud._on_family_colonization_requested(row.family_handle, row.cell)
			if from_book and hud._dispatch_ui_suppressed: hud._dispatch_return.registry = true
		"档案":
			if hud._map == null: return
			hud._player_controller.select_cell(hud._map.cell_at(row.cell))
			hud.call_deferred("_on_object_details_requested", {"kind":"family", "row_id":"family_%d" % row.family_handle})
