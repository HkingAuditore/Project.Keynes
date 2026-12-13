extends RefCounted
## Isolated scenario runner for the playable test. All native objects live on
## this worker. Only a deep copy of a completed observation crosses to the UI.
const STEPS := [[55, 71, 95, 183, 189], [95, 96, 97], [103, 189, 193, 194]]
const RULES := ["loom", "canals", "diaspora"]
var _thread := Thread.new()
var _gate := Semaphore.new()
var _lock := Mutex.new()
var _queue: Array[Dictionary] = []
var _world: Object
var _fixture: Object
var _state := {}
var _token := 0
var _country := 0
var _house := 0
var _rain := -1
var _dispatched := false
var _revision := 0

func start(fixture: Object) -> Error:
	_fixture = fixture
	return _thread.start(_run)

func send(command: Dictionary) -> void:
	_lock.lock()
	_queue.append(command.duplicate(true))
	_lock.unlock()
	_gate.post()

func stop() -> void:
	if _thread.is_started():
		send({"action":"quit"})
		_thread.wait_to_finish()

func _run() -> void:
	while true:
		_gate.wait()
		_lock.lock()
		var request: Dictionary = _queue.pop_front()
		_lock.unlock()
		if request.action == "quit": break
		if request.action == "open" and request.get("route", -1) in range(STEPS.size()):
			_open(request.route)
		elif _state.is_empty():
			continue
		elif request.revision != _revision or request.action != _state.action:
			_state.error = "步骤已失效，请重新核对。"
		else:
			_state.error = ""
			match request.action:
				"pick": _choose(request)
				"advance": _advance_to(request.target)
				"dispatch": _dispatch()
		_revision += 1
		_state.revision = _revision
		_fixture.call_deferred("_receive", _state.duplicate(true))
	_world = null
	_fixture._map_stubs.clear()
	_fixture = null

func _open(route: int) -> void:
	_world = null
	_fixture._map_stubs.clear()
	_dispatched = false
	_token = 0
	_house = 0
	_state = {"route":route, "day":-1, "action":"pick", "offer":{}, "picks":[], "row":{},
		"done":false, "error":"", "arrivals":0, "settlers":0, "next_day":-1, "branches":[], "history":[]}
	match route:
		0: _world = _fixture._boot_loom()
		1:
			_world = _fixture._boot_canals()
			_rain = _world.register_component(&"cell_weather_precip", 0, 1, false)
		2:
			_world = _fixture._boot_diaspora()
			_country = _world.get_country_cell_summary(0).country_handle
	_offer()

func _offer() -> void:
	var cell: int = 1 if _state.route == 0 else (_state.picks.size() if _state.route == 1 else 0)
	for offer in _world.get_family_founding_offers(0, 16).get("offers", []):
		if offer.cell == cell and offer.candidates.size() == 3 and offer.starter == (_state.route == 1 or _state.picks.is_empty()):
			_state.offer = offer
			_state.action = "pick"
			return
	_fail("没有下一组可选家族。可重新开局比较其他选择。")

func _fail(message: String) -> void:
	_state.error = message
	_state.action = "stop"
	_state.done = true

func _choose(request: Dictionary) -> void:
	var o: Dictionary = _state.offer
	if request.id != o.offer_id or request.generation != o.generation or request.slot < 0 or request.slot >= o.candidates.size():
		_state.error = "名帖已过期或选择无效。"
		return
	var ack: Dictionary = _world.submit_family_founding_choice(request.id, request.generation,
		request.slot, _state.day + 1, _state.picks.size() + 1)
	if not ack.get("ok", false):
		_state.error = str(ack.get("reason", ack.get("code", "未接受选择")))
		return
	_state.picks.append({"cell":o.cell, "card":o.candidates[request.slot]})
	_state.offer = {}
	if _state.picks.size() == 1:
		# Both starter choices are sealed on day zero before either is settled.
		if _state.route != 1:
			if not _until(1): return
			if not _formed(_state.picks[0]):
				_fail("尚未确认首家成立，请重开此局。")
				return
		_offer()
		return
	if not _until(_state.day + 1): return
	for pick in _state.picks:
		if not _formed(pick):
			_fail("未确认候选身份，请重开此局。")
			return
	_snapshot()

func _formed(pick: Dictionary) -> bool:
	var page: Dictionary = _world.get_family_cell_snapshot(pick.cell, 0, 16)
	return page.get("stable_ids", PackedInt64Array()).has(pick.card.stable_id)

func _until(target: int) -> bool:
	for day in range(_state.day + 1, target + 1):
		if _state.route == 1:
			_world.write_f32_range(_rain, 0, PackedFloat32Array([int(day == 96), 0]))
		var report: Dictionary = _fixture._step_day(_world, day)
		if not report.done or report.get("fatal", false) or report.population_error or report.goods_error or report.money_error:
			_fail("第 %d 日结算未完成或账本不平，已停止。" % day)
			return false
		if _dispatched and day <= _state.arrival_day: _fixture._claim_step(_world, day)
		_state.day = day
	return true

func _advance_to(target: int) -> void:
	if target <= _state.day or target > _state.next_day:
		_state.error = "不能越过下一次观察。"
		return
	if _until(target): _snapshot()

func _snapshot() -> void:
	_state.branches = []
	_state.row = {}
	_house = 0
	for pick in _state.picks:
		var actual := {}
		for handle in _world.get_family_cell_snapshot(pick.cell, 0, 16).family_handles:
			var data: Dictionary = _world.get_family_branch_effects(handle, pick.cell)
			if data.build.stable_id != pick.card.stable_id: continue
			actual = {"build":data.build, "rank":data.prestige_level}
			if _house == 0: _house = handle
			for row in data.build.rows:
				if row.rule_id == RULES[_state.route] and not row.projected:
					_state.row = row
					_house = handle
			break
		_state.branches.append(actual)
	if _state.route == 0:
		var events: Dictionary = _world.poll_gameplay_events({"consumer_id":&"pool", "after_event_id":0, "max_events":512, "type":7})
		_state.arrivals = events.get("cell_idx", PackedInt32Array()).count(1)
	if _state.route == 2: _state.settlers = _world.get_population_cell_snapshot(2).get("population", 0)
	_state.history.append({"day":_state.day, "row":_state.row.duplicate(true), "arrivals":_state.arrivals, "settlers":_state.settlers})
	if _state.history.size() > 24: _state.history.pop_front()
	_state.next_day = -1
	for day in STEPS[_state.route]:
		if day > _state.day:
			_state.next_day = day
			break
	_state.done = _state.next_day < 0
	_state.action = "stop" if _state.done else "advance"
	if _state.route == 2 and _state.day == 189 and not _dispatched:
		var quote: Dictionary = _world.get_family_colonization_quotes(_country, 2, _house, 0, 0, 64)
		if _house == 0 or quote.get("total") != 1 or quote.kind != "colonize" or quote.maximum_populations[0] < 1:
			_fail("本次选择没有可用的新城派遣报价。")
			return
		_state.action = "dispatch"
		_state.travel = quote.travel_days[0]
		_token = quote.quote_tokens[0]

func _dispatch() -> void:
	var start: Dictionary = _world.start_family_colonization(_country, _house, 0, 2, 1, _token, _state.day, 3)
	if not start.get("ok", false):
		_state.error = str(start.get("message", start.get("code", "报价失效")))
		return
	_dispatched = true
	_state.arrival_day = start.arrival_day
	_state.action = "advance"
