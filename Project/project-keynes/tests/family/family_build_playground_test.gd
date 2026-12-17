extends "res://tests/family/family_build_playground.gd"
## Drive the same menu, player choice buttons and expedition confirmation as a user.
func _run_all() -> void:
	await super._run_all()
	await _ready_for_input()
	for route in [0, 1, 2, 1]:
		var alternate: bool = route == 1 and completed == 3
		_nav[route].pressed.emit()
		await _ready_for_input()
		for turn in 2:
			if turn == 0 and completed == 0:
				var frozen: Dictionary = _view.offer.duplicate(true)
				_request({"action":"pick", "id":frozen.offer_id, "generation":frozen.generation + 1, "slot":1})
				await _ready_for_input()
				_expect("stale choice does not change a sealed offer", not _view.error.is_empty() and _view.offer == frozen and _view.picks.is_empty())
			_expect("three real choices", _view.offer.get("candidates", []).size() == 3)
			if _view.offer.is_empty(): break
			_next.pressed.emit()
			await process_frame
			_dialog.reveal_all()
			for frame in 5: await process_frame
			if turn == 0:
				_dialog.set_collapsed(true, false)
				await process_frame
				_next.pressed.emit()
				await process_frame
				_expect("same offer survives collapse", not _dialog.is_collapsed() and _dialog.current_offer_id() == _view.offer.offer_id)
			var slot := 0 if alternate else (2 if route == 2 and turn == 0 else 1)
			var button: Button = _dialog._cards[slot].choose_button()
			_expect("choice enabled", button.is_visible_in_tree() and not button.disabled)
			if not OS.get_environment("PK_FAMILY_CAPTURE_DIR").is_empty() and DisplayServer.get_name() != "headless":
				for frame in 8: await process_frame
				await RenderingServer.frame_post_draw
				var path := OS.get_environment("PK_FAMILY_CAPTURE_DIR").path_join("offer_%d_%d.png" % [completed, turn])
				_expect("capture live offer", root.get_texture().get_image().save_png(path) == OK)
			button.pressed.emit()
			await _ready_for_input()
			_expect("one acknowledgement per choice", _view.picks.size() == turn + 1)
		if _view.picks.size() != 2 or _view.done: break
		for step in 16:
			if _view.done: break
			_expect("explicit forward action", not _next.disabled)
			if completed == 0 and step == 0:
				var before := int(_view.day)
				_request({"action":"advance", "target":_view.next_day + 1})
				await _ready_for_input()
				_expect("cannot bypass a milestone", _view.day == before and not _view.error.is_empty())
				_stage.get_node("%Day").pressed.emit()
				await _ready_for_input()
				_expect("one day only", _view.day == before + 1 and _view.error.is_empty())
			_next.pressed.emit()
			await _ready_for_input()
			var row: Dictionary = _view.row
			if not alternate and row.is_empty():
				_expect("selected combination has an actual rule", false)
				break
			if not alternate and row.get("provider", 0) != 0:
				var provider_index := 1 if route == 2 else 0
				var caption: String = _stage.get_node("%Rule" + str(provider_index)).text
				_expect("published provider shows whom it supports", caption.contains("协助") and caption.contains(row.combo))
				if route == 1: _expect("an actual applied effect is named", caption.contains("共用水利"))
			if route == 0 and _view.day == 83:
				_expect("new rate does not backdate a shipment", row.progress == 11 and row.delta == 2 and _view.arrivals == 26)
			if alternate:
				_expect("other choices never borrow a water bonus", row.get("water_bp", 0) == 0)
			elif route == 1:
				_expect("rain contribution visible in journal", _stage.get_node("%Entries").text.contains("+3%" if _view.day == 96 else "+0%"))
				_expect("rain only on source day", row.get("water_bp", -1) == (300 if _view.day == 96 else 0))
			elif route == 2 and _view.day < 193:
				_expect("no premature layer", row.stacks == 0)
			if not _view.error.is_empty(): break
		_expect("no rejected command: %s" % _view.error, _view.done and _view.error.is_empty())
		if _failures: break
		if route == 0: _expect("real loom", _view.arrivals == 54 and _view.row.stacks == 5 and _view.row.progress == 7)
		if route == 2: _expect("real settlement", _view.settlers == 1 and _view.row.expiry_day == 463 and _view.row.stacks == 1)
		completed += 1
	_expect("all three routes and alternate choice", completed == 4)
	print("family playable builds: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures != 0))

var completed := 0
func _ready_for_input() -> void:
	while _busy or _dialog.visible: await process_frame
	for frame in 3: await process_frame
	_expect("page fits viewport", root.get_visible_rect().encloses(_stage.get_node("%Forward").get_global_rect()))
	var path := OS.get_environment("PK_FAMILY_CAPTURE_DIR")
	if not path.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var file := "%d_%d_%d_%s_%d.png" % [completed, _view.get("picks", []).size(), _view.get("day", -2), _view.get("action", "start"), _view.get("revision", 0)]
		_expect("capture " + file, root.get_texture().get_image().save_png(path.path_join(file)) == OK)
