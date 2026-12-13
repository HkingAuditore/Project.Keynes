extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## M1-A02：正式战争、非内联执行器。轮询期间只让出绘制帧，不放行模拟日。
const Campaign := preload("res://tests/runtime/military_postwar_scenario.gd")
const WHITE := [{"kind": "white"}]
const ANNEX := [{"kind": "annex"}]
const MONEY := [{"kind": "lump_sum", "amount": 100}]
const ZERO := [{"kind": "lump_sum", "amount": 0}]

var _bridge: DCWorldExt
var _observer: int
var _conflict: int


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var campaign := Campaign.new(host, _expect)
	if not await campaign.ready(MAX_SLICES_PER_DAY):
		return {}
	_bridge = campaign.ext
	_observer = campaign._player
	var worker := host._native_environment_active and not host._native_daily_inline_active
	_expect("正式 ACTIVE 执行器，不允许内联替代", worker)
	if not worker:
		return {}
	clock.set_speed(SPEED)
	for day in range(1, 14):
		campaign.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, campaign.economy, day):
			_expect("战役到达 D%d 读边界" % day, false)
			return {}
		# D12 通过玩家入口宣战。暂不提交夹具 D13 的两笔派遣，隔离同日重发。
		if day < 13:
			campaign.collect_day(day, MAX_SLICES_PER_DAY)
	clock.current_day = 14.0
	clock.pause(true)
	var first := _country_frame()
	var wars: Array = first.get("wars", [])
	_expect("D13 两场实际战争且后台完成日结", wars.size() == 2
		and _bridge.get_military_report().get("background_day") == 13
		and _bridge.get_runtime_thread_report().get("simulation_host_state") == "PAUSED")
	if wars.size() != 2 or not _valid_frame(first, 13):
		return {}
	_conflict = int(wars[0].war_id)
	var before := await _worker_save(930071301)
	if before.is_empty():
		return {}
	var original := _read_guard()
	# 先排队，逆序取回。后两项只差编码的 longs，不能只按战争或条款种类缓存。
	_start_quote(first, WHITE)
	_start_quote(first, ANNEX)
	_start_quote(first, MONEY)
	_start_quote(first, ZERO)
	var invalid := await _poll_quote(first, ZERO)
	_expect("零赔款必须由后台拒绝", invalid.get("ok") == false
		and invalid.get("reason") == "peace_bad_terms")
	var cash := await _poll_quote(first, MONEY)
	_expect("合法赔款不复用零额拒绝", _normal_quote(cash))
	var annex := await _poll_quote(first, ANNEX)
	_expect("吞并预览有正价，不要求实际签署", _normal_quote(annex) and annex.price_q16 > 0)
	await _finish_white(first)
	_check_guard(clock, first, original)
	var after := await _worker_save(930071302)
	_expect("暂停报价不改军事续跑段、事件进度、全局状态或命令数", not after.is_empty() and before == after)

	# 仅这笔真实命令允许改变续跑段。D13 重发后先前白和已完成，不能直接命中。
	var ticket := campaign.player.request_command(&"military.set_mobilization", {"tier": 2})
	_expect("暂停中受理 D14 动员", ticket.get("ok", false) and ticket.get("effective_day") == 14)
	var refreshed := await _wait_republication(first)
	if refreshed.is_empty():
		return {}
	_expect("D13 已封入新命令但未提前执行", _bridge.encode_military_state() != original.archive
		and refreshed.get("mobilization") == first.get("mobilization"))
	await _fresh_white(clock, refreshed)

	clock.pause(false)
	campaign.issue_for_day(14)
	_publish_day(host, clock, 14)
	if not await _wait_golden_read_boundary(host, campaign.economy, 14):
		_expect("D14 正常提交", false)
		return {}
	clock.pause(true)
	var next := _country_frame()
	if not _valid_frame(next, 14):
		return {}
	_expect("D14 按期生效，仍为另一发布帧", next.get("mobilization") == 2
		and next.publication_id != refreshed.publication_id)
	await _fresh_white(clock, next)
	print("MILITARY_PEACE_WORKER war=", _conflict, " publications=",
		[first.publication_id, refreshed.publication_id, next.publication_id])
	return {}


func _country_frame() -> Dictionary:
	return _bridge.get_military_country_snapshot(_observer)


func _valid_frame(frame: Dictionary, day: int) -> bool:
	var valid: bool = frame.get("published_day") == day and frame.has("published_revision") \
		and frame.get("publication_id") is int
	_expect("D%d 国家快照有发布身份" % day, valid)
	return valid


func _matches(row: Dictionary, frame: Dictionary) -> bool:
	return row.get("published_day") == frame.published_day \
		and row.get("published_revision") == frame.published_revision \
		and row.get("publication_id") == frame.publication_id


func _start_quote(frame: Dictionary, terms: Array) -> void:
	var row := _bridge.evaluate_military_peace(_conflict, _observer, terms)
	_expect("首次必须异步排队 %s %s" % [frame.publication_id, terms], _matches(row, frame)
		and row.get("ok") == false and row.get("pending") == true
		and row.get("reason") == "peace_evaluation_pending")


func _poll_quote(frame: Dictionary, terms: Array) -> Dictionary:
	for _slice in range(MAX_SLICES_PER_DAY):
		await process_frame
		var row := _bridge.evaluate_military_peace(_conflict, _observer, terms)
		if not _matches(row, frame) or _bridge.runtime_committed_day() != frame.published_day:
			_expect("拒绝串帧报价 %s" % [row], false)
			return {}
		if not row.get("pending", false):
			return row
		if row.get("ok") != false or row.get("reason") != "peace_evaluation_pending":
			_expect("等待状态不可冒充结果 %s" % [row], false)
			return {}
	_expect("暂停期间应完成报价 %s" % [terms], false)
	return {}


func _normal_quote(row: Dictionary) -> bool:
	return row.get("ok") == true and row.has("price_q16") and row.has("willing_q16") \
		and row.has("gap_q16") and row.get("band") in ["low", "mid", "high"]


func _finish_white(frame: Dictionary) -> void:
	var white := await _poll_quote(frame, WHITE)
	_expect("白和不串入吞并报价", _normal_quote(white) and white.price_q16 == 0 and white.band == "high")


func _fresh_white(clock: WorldClock, frame: Dictionary) -> void:
	var guard := _read_guard()
	_start_quote(frame, WHITE)
	await _finish_white(frame)
	_check_guard(clock, frame, guard)


func _wait_republication(first: Dictionary) -> Dictionary:
	for _slice in range(MAX_SLICES_PER_DAY):
		var frame := _country_frame()
		if frame.get("publication_id") != first.publication_id:
			if _valid_frame(frame, 13):
				return frame
			return {}
		await process_frame
	_expect("暂停中命令准入应生成同日新发布身份", false)
	return {}


func _read_guard() -> Dictionary:
	return {"archive": _bridge.encode_military_state(), "events": _bridge.capture_military_event_progress(),
		"hash": _bridge.get_military_report().state_hash}


func _check_guard(clock: WorldClock, frame: Dictionary, guard: Dictionary) -> void:
	_expect("只读请求不推进日期或重新发布", clock.paused and _bridge.runtime_committed_day() == frame.published_day
		and _matches(_country_frame(), frame))
	_expect("只读请求不改变 MILB、MDJ1 和军事哈希", not guard.archive.is_empty()
		and guard.events.size() == 3 and _read_guard() == guard)


func _worker_save(key: int) -> Dictionary:
	# 整包封套含请求号及校验和；比较执行器实际写出的完整军事段和全局续跑指标。
	if _bridge.request_runtime_save(key).get("ok", false):
		for _slice in range(MAX_SLICES_PER_DAY):
			var save := _bridge.poll_runtime_save(key)
			if save.get("ready", false) or not save.get("ok", false):
				if save.get("ok", false) and save.get("committed_day") == 13 \
						and not save.get("pkmi", PackedByteArray()).is_empty():
					return {"military": save.pkmi, "hash": save.state_hash,
						"generation": save.generation, "pending": save.pending_command_count}
				break
			await process_frame
	_expect("D13 暂停存档 %d" % key, false)
	return {}
