extends SceneTree
const BoardScript = preload("res://scripts/ui/components/family_pin_board.gd")
const Board = preload("res://scenes/ui/family_pin_board.tscn")
var _player_controller
var _economy_runtime_facade
var view := {"ok":true,"country_handle":11,"day":1,"branches":[]}
var failures := 0
var dispatched := []

func _initialize() -> void: call_deferred("run")
func get_player_country_handle() -> int: return 11
func family_pin_effects(_handle: int, _cell: int) -> Dictionary: return {}
func is_player_owned_cell(_cell: int) -> bool: return true
func country_family_registry(_country: int) -> Dictionary: return view
func _on_family_colonization_requested(handle: int, cell: int) -> void: dispatched = [handle,cell]
func check(condition: bool, message: String) -> void:
	if condition: print("[PASS] ", message)
	else:
		failures += 1
		push_error(message)

func run() -> void:
	var monitor := preload("res://scripts/ui/components/family_registry_monitor.gd").new()
	var tribute := {"rule_id":"diaspora", "combo":"同乡远拓", "provider":0, "stacks":0, "cap":3}
	var snapshot := {"country_handle":1, "day":1, "ok":true, "branches":[{
		"stable_id":1, "branch_id":2, "name":"李氏", "city":"长安", "build":{"rows":[tribute]}}]}
	monitor.observe(snapshot, {})
	tribute.stacks = 1
	snapshot.day = 2
	var news := monitor.observe(snapshot, {})
	check(news.size() == 1 and news[0].contains("拓荒反哺") and not news[0].contains("同乡远拓"),
		"a stack alone cannot establish a cooperative departure")
	snapshot.day = 3
	snapshot.read_view_serial = 12
	monitor.observe(snapshot, {1:true})
	var status: Dictionary = snapshot.branches[0].build
	status.applied_keys = PackedStringArray(["family.effect.shared_water"])
	status.applied_names = PackedStringArray(["共用水利"])
	snapshot.read_view_serial = 13
	var activations := {}
	news = monitor.observe(snapshot, {1:true}, activations)
	check(news.size() == 1 and activations.get(0) == snapshot.branches[0] and "长安" in news[0], "acknowledgement identifies the exact branch")
	check(news.size() == 1 and news[0].contains("共用水利"), "new same-day acknowledgement notifies pinned family")
	check(monitor.observe(snapshot, {1:true}).is_empty(), "duplicate publication stays quiet")
	snapshot.day = 4
	status.applied_keys = []
	monitor.observe(snapshot, {1:true})
	snapshot.day = 5
	status.applied_keys = ["family.effect.shared_water"]
	check(monitor.observe(snapshot, {1:true}).is_empty(), "rain cycles do not spam the HUD")
	monitor.clear()
	check(monitor.observe(snapshot, {1:true}).is_empty(), "restored acknowledgement is a baseline")
	var board: BoardScript = Board.instantiate()
	root.add_child(board)
	board.hud = self
	_player_controller = self
	_economy_runtime_facade = self
	board.bind_registry()
	for i in 14:
		var rule := {"combo":"商路织造", "effect":"family.effect.trade_sparks_industry", "rule_id":"loom", "provider":0, "delta":1, "progress":12, "threshold":15, "cap":5, "stacks":0}
		var house := ["洛阳孟氏", "长安李氏", "成都王氏", "临淄邓氏"][i % 4] as String
		view.branches.append({"name":house,"city":"河内" if i == 0 else "成都", "origin":i,"home":i, "stable_id":i * 17377 + 1, "cell":i,
			"family_handle":100+i, "branch_id":i+10, "branch_count":1, "prestige":i%5+1, "dispatchable":i,
			"effect_keys":PackedStringArray([rule.effect]),"names":PackedStringArray(["以贸促工"]),
			"trait_names":PackedStringArray(["制造世家"]), "descriptions":PackedStringArray(["每15次跨地区贸易到货，制造产量提高3%。"]),
			"build":{"rows":[rule], "day":1}})
	view.branches[2].prestige = 0
	view.branches[2].preview = PackedStringArray(["威望Ⅰ：每15次到货，制造产量提高3%。"])
	view.branches[2].descriptions = PackedStringArray(["当前未达威望Ⅰ。"])
	view.branches[1].build.assists = [{"combo":"联渠共耕","name":"长安陈氏","city":"石城"}]
	view.branches[4].build.applied_names = PackedStringArray(["以贸促工"])
	var book = board.registry
	board.open_registry()
	await process_frame
	check(book.get_theme_stylebox("panel") is StyleBoxTexture and book.controls[0].sheet.get_theme_stylebox("panel") is StyleBoxTexture, "bound volume and torn branch slips use paper textures")
	check(book.query.get_theme_stylebox("normal") is StyleBoxTexture and book.controls[0].buttons["档案"].get_theme_stylebox("normal") is StyleBoxTexture, "search and branch controls use physical stock")
	var captures := OS.get_environment("PK_FAMILY_CAPTURE_DIR")
	if not captures.is_empty() and DisplayServer.get_name() != "headless":
		await create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(captures.path_join("register_dense.png")) == OK, "capture full registry")
		check(book.entries.get_parent().get_h_scroll_bar().max_value <= book.entries.get_parent().size.x, "actions fit without horizontal scrolling")
	check(book.footer.get_parent().visible and book.footer.text == "1 / 2", "pager contains only numbers")
	var active_row: Dictionary = book.controls[4]
	check(active_row.abilities.text.contains("已生效 · 以贸促工") and (active_row.abilities.text + active_row.progress.text).count("以贸促工") == 1, "state and effect share a single label")
	check(not active_row.place.text.contains("1 支"), "no redundant single-branch counter")
	check(book.filtered.size() == 14 and board.history.is_empty(), "first observation silent and complete")
	check(book.controls[0].abilities.text.contains("15次") and book.controls[0].abilities.text.contains("3%"), "register compares active terms inline")
	check(book.controls[2].abilities.text.contains("威望Ⅰ解锁") and book.controls[2].abilities.text.contains("3%"), "register keeps prospective terms distinct")
	check(book.controls[0].buttons["钉选"].icon_alignment == HORIZONTAL_ALIGNMENT_LEFT, "pin art sits beside its label, not over it")
	check(book.controls[1].progress.text.contains("协助长安陈氏"), "show support on provider row")
	check(book.state.item_count > 6 and book.state.get_item_text(6) == "协助其他家族", "distinct provider filter")
	if book.state.item_count > 6:
		book.state.select(6)
		check(book.accepts(view.branches[1], "石城 联渠共耕 陈氏") and not book.accepts(view.branches[0], ""), "filter source by recipient, place and rule")
		book.state.select(0)
		book.choose(1,"钉选")
		check(board.pins[17378].body.contains("协助长安陈氏"), "provider pin identifies the beneficiary")
		board.unpin(17378)
	var acknowledged: Dictionary = view.branches[3].duplicate(true)
	acknowledged.effect_keys = PackedStringArray(["family.effect.hedonism", "family.effect.shared_water"])
	acknowledged.names = PackedStringArray(["享乐主义", "共用水利"])
	acknowledged.build = {"rows":[], "applied_keys":PackedStringArray(["family.effect.hedonism"])}
	book.state.select(3)
	check(book.accepts(acknowledged, "增益生效中") and not book.accepts(view.branches[3], ""),
		"active search uses acknowledged modifiers, not ownership or displayed magnitudes")
	book.state.select(0)
	var original_rows: Array = book.rows
	var first: Dictionary = view.branches[4].duplicate(true)
	first.build.rows = []
	first.build.applied_keys = first.effect_keys.duplicate()
	var second := first.duplicate(true)
	second.city = "洛阳"
	second.cell = 95
	second.branch_id = 95
	var next_house := second.duplicate(true)
	next_house.stable_id = 96
	var dual := next_house.duplicate(true)
	dual.stable_id = 97
	dual.names.append("共用水利")
	dual.effect_keys.append("family.effect.shared_water")
	dual.descriptions.append("邻接农业产量提高7%。")
	book.rows = [first, second, next_house, dual]
	book.state.select(3)
	book.reset_filter(0)
	check(book.filtered.size() == 4 and book.controls[0].abilities.text.begins_with("以贸促工") and book.controls[0].abilities.text.contains("3%"), "single active rule doesn't repeat the active filter")
	check(book.controls[3].abilities.text.count("已生效 · ") == 1 and book.controls[3].abilities.text.contains("共用水利"), "dual rules still identify the active effect")
	check(book.controls[0].progress.text == "制造世家" and book.controls[2].progress.text == "制造世家"
		and not book.controls[1].progress.visible and book.controls[1].abilities.tooltip_text == "制造世家", "repeat traits once per house, keep them available on each branch")
	book.query.text = "洛阳"
	book.reset_filter(0)
	check(book.controls[0].progress.visible and book.controls[0].progress.text == "制造世家", "first matching branch restores traits")
	book.rows = original_rows
	book.state.select(0)
	book.query.text = "不存在的家族"
	book.reset_filter(0)
	check(book.filtered.is_empty() and book.has_node("Book/Empty") and book.get_node("Book/Empty").visible, "no matches explains how to recover")
	check(not book.footer.get_parent().visible and book.count.text.is_empty(), "empty result has no zero totals or pagination")
	book.query.clear()
	book.reset_filter(0)
	book.next.pressed.emit()
	check(book.footer.text == "2 / 2", "second page has no explanatory text")
	check(book.page == 1, "paged without rebuilding entire country")
	book.query.text = "孟氏 河内 商路织造 制造世家 到货 工业 转化"
	book.reset_filter(0)
	check(book.filtered.size() == 1 and book.page == 0, "cross-field search")
	check(not book.footer.get_parent().visible and book.footer.text.is_empty(), "one page removes the entire pager")
	book.choose(0, "钉选")
	check(board.pins.has(1), "pin from national registry")
	check(board.pins[1].label.text.contains("15次") and board.pins[1].label.text.contains("3%"), "pin keeps the condition and reward visible")
	var pinned: Dictionary = board.pins[1]
	board.preview_branch(1, pinned.cell + 1, pinned.family)
	check(pinned.label.visible, "another city never folds the pinned branch")
	board.preview_branch(1, pinned.cell, pinned.family + 1)
	check(pinned.label.visible, "another family never folds the pin")
	board.preview_branch(1, pinned.cell, pinned.family)
	check(not pinned.label.text.contains("15次") and pinned.label.text.contains("12/15"), "retain live progress without repeating the rule")
	board.preview_branch(0, -1, 0)
	check(pinned.label.text.contains("15次"), "leaving preview restores the rule")
	pinned.title.pressed.emit()
	board.preview_branch(1, pinned.cell, pinned.family)
	board.preview_branch(0, -1, 0)
	check(not pinned.label.visible, "manual fold survives a planning round trip")
	pinned.title.pressed.emit()
	var city := preload("res://scenes/ui/family_list.tscn").instantiate() as FamilyList
	root.add_child(city)
	var home: Dictionary = view.branches[0].duplicate()
	home.merge({"id":"family_100", "source_cell":0, "effects":{"build":home.build}})
	city.set_rows([home])
	city.set_pinned_cells({1: 1})
	var item: Dictionary = city._row_refs[home.id]
	check(item.pin.text == "改钉", "city branch can transfer an existing pin")
	city.set_pinned_cells({1: 0})
	check(item.pin.text == "取消", "city branch can release its own pin")
	check(item.icon.get("shield") == board.pins[1].crest.shield and item.icon.get("charge") == board.pins[1].crest.charge,
		"city list has the same stable crest as the HUD")
	var layer_marks := DecisionMarkerLayer.new()
	root.add_child(layer_marks)
	layer_marks._map = MapData.new(1, 1)
	var hex := HexCell.new(0, 0)
	layer_marks._map.set_cell(hex)
	layer_marks._map._cell_array.append(hex)
	layer_marks._pin_board = board
	layer_marks._place_house_seals()
	check(layer_marks._pin_marks[1].prestige == 1, "map crest starts at the pinned rank")
	book.query.clear()
	book.state.select(1)
	book.reset_filter(0)
	check(book.filtered.size() == 13, "authoritative dispatch population filter")
	view.branches[0].prestige = 3
	view.day = 2
	var active: Dictionary = view.branches[1].build.rows[0]
	active.provider = 5
	active.delta = 2
	active.provider_surname = "王"
	board.read_registry()
	board.read_registry()
	check(board.history.size() == 1 and board.history[0].contains("王氏"), "unselected provider creates one national notice")
	check(board.pins[1].get("level", 0) == 3, "registry updates pin prestige on the same committed day")
	layer_marks._place_house_seals()
	check(layer_marks._pin_marks[1].prestige == 3, "existing map crest follows a promotion")
	_check_distribution(layer_marks, board, view.branches[0])
	layer_marks._pin_board = null
	layer_marks._place_house_seals()
	check(layer_marks._pin_marks.is_empty(), "detached board cannot leave marks in a different session")
	layer_marks.queue_free()
	city.queue_free()
	book.state.select(2)
	book.reset_filter(0)
	check(book.filtered.size() == 1 and book.filtered[0].stable_id == 17378, "synergy opportunity filter")
	book.state.select(0)
	book.reset_filter(0)
	await process_frame
	check(book.controls[0].abilities.size.y >= book.controls[0].abilities.get_line_height(), "ability label actually occupies a rendered line")
	if OS.get_environment("PK_BOOK_CAPTURE") != "":
		await RenderingServer.frame_post_draw
		book.get_texture().get_image().save_png(OS.get_environment("PK_BOOK_CAPTURE"))
	book.direction.select(1)
	book.reset_filter(0)
	check(book.filtered.is_empty(), "theme excludes unrelated families")
	book.direction.select(2)
	book.reset_filter(0)
	check(book.filtered.size() == 14, "theme recognizes effect key")
	book.choose(1, "布局")
	check(dispatched == [101,1], "dispatch shortcut preserves source and family")
	view.day = 3
	active.provider = 0
	board.read_registry()
	check(board.history.size() == 2 and board.history[0].contains("中断"), "lost collaboration reported once")
	var layer := ColonizationRouteLayer.new()
	layer.set_family_overlay({"layer":1, "family":101, "target_cell":99})
	check(layer.has_method("publish_registry"), "map accepts day changes without switching layer")
	if layer.has_method("publish_registry"):
		layer.call("publish_registry", view)
		check(layer._locations.size() == 1 and layer._locations.has(1), "only selected domestic family visible")
		var later := view.duplicate(true)
		later.read_view_serial = 14
		later.day = 4
		later.branches.remove_at(1)
		layer.call("publish_registry", later)
		layer.call("publish_registry", view)
		check(layer._locations.is_empty(), "lost branch removed and older view rejected")
		var old := view.duplicate(true)
		old.day = 4
		old.read_view_serial = 13
		layer.publish_registry(old)
		check(layer._locations.is_empty(), "late same-day map cannot resurrect a retired branch")
	layer.free()
	board.refresh(4)
	check(board.is_processing(), "registry waits for the actual committed day")
	view.day = 4
	board.refresh()
	check(not board.is_processing(), "registry stops polling on a current frame")
	view.read_view_serial = 14
	var fresh := view.duplicate(true)
	board.read_registry()
	book.present(fresh, board.pins, board.history)
	check(book.day == 4 and book.rows[0].prestige == 3, "reopened registry consumes current view before delayed response")
	view = fresh.duplicate(true)
	view.read_view_serial = 13
	view.branches[0].prestige = 1
	board.read_registry()
	book.present(view, board.pins, board.history)
	check(board.last_view.read_view_serial == 14 and board.pins[1].level == 3, "delayed same-day registry cannot replace pin or map input")
	check(book.rows[0].prestige == 3, "delayed same-day registry cannot replace visible rows")
	view = fresh
	active = view.branches[1].build.rows[0]
	var stale: Dictionary = view.branches[1].duplicate(true)
	stale.stable_id += 1
	dispatched.clear()
	board._registry_action("布局", stale)
	check(dispatched.is_empty(), "recycled handle cannot dispatch a stale stable identity")
	active.stacks = 5
	active.provider = 9
	view.day = 5
	board.read_registry()
	var count: int = board.history.size()
	view.day = 6
	board.read_registry()
	check(board.history.size() == count, "first observed full stack does not retrigger next day")
	view.day = 7
	view.branches.remove_at(1)
	board.read_registry()
	check(board.history.size() == count + 1 and board.history[0].contains("中断"), "removed beneficiary ends cooperation once")
	view.day = 8
	view.branches.remove_at(0)
	board.read_registry()
	check(not board.pins.has(1), "retired branch removed from pinned HUD")
	board.clear_session()
	check(book.rows.is_empty() and board.history.is_empty() and board.pins.is_empty(), "world switch clears national and local context")
	# One family can have multiple live branches. Pin capacity counts houses,
	# not cells, but location, effects and dispatch must follow the chosen row.
	var source: Dictionary = view.branches[0].duplicate(true)
	var other := source.duplicate(true)
	other.cell = 301
	other.branch_id = 901
	other.city = "新港"
	other.build.rows[0].progress = 8
	view.branches = [source,other,view.branches[1],view.branches[2]]
	view.day = 9
	board.open_registry()
	book.choose(0, "钉选")
	book.choose(2, "钉选")
	book.choose(3, "钉选")
	var id := int(source.stable_id)
	var old_node: Control = board.pins[id].node
	old_node.get_node("Column/Top/Title").pressed.emit()
	board.place(id,source.cell,source.family_handle,"旧目标")
	check(book.controls[1].buttons["钉选"].text == "改钉" and not book.controls[1].buttons["钉选"].disabled,
		"a second branch can replace the pin at capacity")
	book.choose(1, "钉选")
	check(board.pins.size() == 3 and board.pins.get(id,{}).get("cell") == 301,
		"one click transfers the pin instead of unpinning the family")
	check(book.controls[0].buttons["钉选"].text == "改钉" and book.controls[1].buttons["钉选"].text == "取消",
		"same-publication switch updates both pin actions")
	if board.pins.has(id):
		var pin: Dictionary = board.pins[id]
		check(not board._activation_on_card({"stable_id":id,"family_handle":pin.family,"cell":pin.cell}), "collapsed card never swallows a banner")
		check(pin.node == old_node and not pin.label.visible, "switch preserves card position and collapsed state")
		check(pin.label.text.contains("8/15") and not pin.label.text.contains("旧目标") and pin.title.text.contains("新港"),
			"branch label, progress and old target are refreshed together")
		pin.node.get_node("Column/Top/Title").pressed.emit()
		check(board._activation_on_card({"stable_id":id,"family_handle":pin.family,"cell":pin.cell})
			and not board._activation_on_card(source), "expanded pin replaces banners only for its exact branch")
		pin.node.get_node("Column/Bar/Plan").pressed.emit()
		check(dispatched == [source.family_handle,301], "plan button no longer targets the former branch")
	book.state.select(5)
	book.reset_filter(0)
	check(book.filtered.size() == 3 and book.filtered[0].cell == 301, "pinned-only filter selects specific branches")
	board.clear_session()
	var single := other.duplicate(true)
	single.build = {"rows":[]}
	view.branches = [single]
	view.day = 10
	board.open_registry()
	book.choose(0, "钉选")
	board.preview_branch(id, single.cell, single.family_handle)
	check(not board.pins[id].label.visible, "resting slip has no status before first application")
	view.day = 11
	single.build.applied_keys = single.effect_keys
	single.build.applied_names = single.names
	board.read_registry()
	check(board.pins[id].label.is_visible_in_tree() and "已生效" in board.pins[id].label.text
		and not board.notice.visible and board.history.size() == 1, "new status replaces the banner even on the first visible frame")
	board.clear_session()
	book.queue_free()
	board.queue_free()
	await process_frame
	print("family registry: %d failures" % failures)
	quit(int(failures > 0))

func _check_distribution(markers: DecisionMarkerLayer, board, home: Dictionary) -> void:
	if not markers.has_method("bind_family_distribution"):
		check(false, "distribution shows every visible branch crest even when unpinned")
		return
	var route := ColonizationRouteLayer.new()
	root.add_child(route)
	var map := markers._map
	var cell := HexCell.new(1, 0)
	map.set_cell(cell)
	map._cell_array.append(cell)
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	board.last_view = board.last_view.duplicate(true)
	board.last_view.day = 4
	frame.valid = true
	frame.day = 4
	frame.logical_size = root.get_visible_rect().size
	frame.explored = PackedByteArray([1,1])
	frame.visible = PackedByteArray([1,1])
	route.set_context(map, null, 22, 0)
	route.set_planning_context(PackedInt32Array([0]), 0, -1)
	markers.call("bind_family_distribution", route)
	var outpost := home.duplicate(true)
	outpost.cell = 1
	outpost.branch_id = 512
	outpost.prestige = 5
	var sample := {"country_handle":11,"day":4,"ok":true,"branches":[home,outpost]}
	route.publish_registry(sample)
	route.set_family_overlay({"layer":1,"family":home.family_handle})
	frame.visible[1] = 0
	markers._place_house_seals()
	check(markers._branch_marks.is_empty(), "unseen branches must not allocate crest controls")
	frame.visible[1] = 1
	frame.transform.origin.y = -3000
	markers._place_house_seals()
	check(markers._branch_marks.is_empty(), "offscreen branches must not allocate crest controls")
	frame.transform = Transform2D.IDENTITY
	markers._place_house_seals()
	var marks: Dictionary = markers.get("_branch_marks")
	check(marks.size() == 1 and marks.has(1) and markers._pin_marks[1].visible, "existing pin replaces the duplicate home seal only")
	if marks.has(1):
		var seal = marks[1]
		check(seal.visible and seal.prestige == 5 and seal.charge == board.pins[1].crest.charge and seal.shield == board.pins[1].crest.shield, "unpinned branch uses the house identity and local prestige")
		markers._place_house_seals()
		check(marks[1] == seal, "steady frames reuse the same marker")
		frame.transform.origin.y = -3000
		markers._place_house_seals()
		check(not seal.visible and marks.is_empty(), "leaving the viewport retires a temporary branch crest")
		frame.transform = Transform2D.IDENTITY
		markers._place_house_seals()
		check(marks.has(1) and marks[1].visible, "panning back restores the branch crest")
		seal = marks.get(1)
		frame.visible[1] = 0
		markers._place_house_seals()
		check(not seal.visible, "explored fog hides branch identity immediately")
		frame.visible[1] = 1
		frame.day = 5
		markers._place_house_seals()
		check(not seal.visible, "a newer drawn map cannot reuse yesterday's distribution")
		check(not markers._pin_marks[1].visible, "map pins wait for the same drawn day as the map overlay")
		frame.day = 4
		var replacement := outpost.duplicate(true)
		replacement.stable_id = 76543
		replacement.family_handle = 999
		replacement.branch_id = 513
		route.publish_registry({"country_handle":11,"day":4,"ok":true,"read_view_serial":1,"branches":[home,outpost,replacement]})
		route.set_family_overlay({"layer":1,"family":999})
		markers._place_house_seals()
		check(marks.has(1) and marks[1]._identity == 76543, "same cell and rank but another family must change crest")
		route.set_family_overlay({"layer":1,"family":998})
		markers._place_house_seals()
		check(marks.is_empty(), "changing family clears the former branch seals")
		route.set_family_overlay({"layer":1,"family":home.family_handle})
		markers._place_house_seals()
		check(marks.has(1), "return to distribution restores the branch")
		route.clear_planning_context()
		markers._place_house_seals()
		check(marks.is_empty() and markers._pin_marks[1].visible, "exit distribution keeps the HUD pin only")
	board.last_view = view
	frame.detach(map)
	route.queue_free()
