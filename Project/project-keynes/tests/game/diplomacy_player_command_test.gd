extends SceneTree

## 真实对局：外交命令从玩家入口提交，由后台执行，并把拒绝原因带回界面。
##   godot --headless --path Project/project-keynes -s res://tests/game/diplomacy_player_command_test.gd

const DAY_TIMEOUT_MSEC := 90000

var _failures := 0
var _settled: Array = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	while not root.has_node("GameFlow"):
		await root.child_entered_tree
	var game := (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	var runtime: WorldRuntimeHost = game.get_node("RuntimeHost")
	root.add_child(game)
	await runtime.world_ready
	await process_frame
	var player: PlayerController = game.get_node("PlayerController")
	var clock: WorldClock = game.get_node("WorldClock")
	player.command_settled.connect(func(id: StringName, result: Dictionary) -> void:
		if String(id).contains("diplomacy."):
			_settled.append({"id": String(id), "result": result}))
	var military = player._military_facade()
	var country := int(player._player_country_handle)
	clock.pause(false)
	await _wait(func() -> bool: return not _relations(military, country).is_empty())
	var relations := _relations(military, country)
	_expect("live session publishes relations", not relations.is_empty())
	if relations.is_empty():
		_finish()
		return
	var slot: int = relations.keys()[0]
	var target := int(relations[slot].handle)

	var tariff := player.request_command(&"diplomacy.tariff_default", {"target": target, "mult_bp": 12500})
	_expect("tariff is accepted: %s" % tariff.get("code"), bool(tariff.ok))
	var embargo := player.request_command(&"diplomacy.embargo", {"target": target, "enabled": true})
	_expect("embargo is accepted: %s" % embargo.get("code"), bool(embargo.ok))
	await _wait(func() -> bool: return bool(_relations(military, country)[slot].embargo_by_us))
	_expect("embargo takes effect", bool(_relations(military, country)[slot].embargo_by_us))
	await _wait(func() -> bool: return _receipt(tariff).size() > 0 and _receipt(embargo).size() > 0)
	_expect("orders that took effect answer with the player's own sequence",
		bool(_receipt(tariff).get("ok", false)) and bool(_receipt(embargo).get("ok", false)))
	var peace: Dictionary = military.submit([{"op": "peace.respond", "country": country, "other": 1,
		"count": 1, "caller_sequence": 999, "terms": [{"kind": "white"}]}])
	_expect("a player cannot accept a peace nobody offered: %s" % [peace],
		str(peace).contains("peace_offer_missing"))
	_expect("tariff takes effect", int(_relations(military, country)[slot].tariff_default_bp) == 12500)

	# 禁运期间提结盟必然被拒，且不依赖双方好感。
	_settled.clear()
	var alliance := player.request_command(&"diplomacy.alliance", {"target": target, "enabled": true})
	_expect("alliance proposal is accepted for review: %s" % alliance.get("code"), bool(alliance.ok))
	await _wait(func() -> bool: return not _settled.is_empty())
	_expect("refusal reaches the player under the player command name",
		_settled.size() == 1 and _settled[0].id == "diplomacy.alliance"
			and int(_settled[0].result.get("sequence", -1)) == int(alliance.get("sequence", -2)))
	if not _settled.is_empty():
		print("  receipt: %s" % [_settled[0]])
		_expect("refusal explains the embargo",
			String(_settled[0].result.get("message", "")).contains("禁运"))
	_expect("refused alliance is not signed", not bool(_relations(military, country)[slot].alliance))
	_finish()


func _receipt(ticket: Dictionary) -> Dictionary:
	for row in _settled:
		if int(row.result.get("sequence", -1)) == int(ticket.get("sequence", -2)):
			return row.result
	return {}


func _relations(military, country: int) -> Dictionary:
	if military == null:
		return {}
	var value = military.country_snapshot(country).get("diplomacy", {})
	return value if value is Dictionary else {}


func _wait(done: Callable) -> void:
	var limit := Time.get_ticks_msec() + DAY_TIMEOUT_MSEC
	while Time.get_ticks_msec() < limit and not done.call():
		await process_frame


func _expect(label: String, ok: bool) -> void:
	print("  [%s] %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_failures += 1


func _finish() -> void:
	print("diplomacy player command: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)
