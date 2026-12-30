extends RefCounted

const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")
const RuntimeForensicsScript = preload("res://scripts/game/runtime_forensics.gd")
const SAVE_BOUNDARY_PROBE_FRAMES := 30

## The coordinator holds the capture and owns the session generation. Both
## waits recheck it on every frame before using this session's native world.
## The paused-clock watchdog cannot diagnose a stalled save, so the wait
## retains its own boundary probes and failure report.

static func wait_for_safe_boundary(owner, generation: int) -> Dictionary:
	const MAX_WAIT_FRAMES := 1800
	# 某些回执要到次日才会产生。时钟暂停后，避免持续重跑等待中的旧日系统。
	const MAX_STALL_FRAMES := 240
	const MAX_STALL_FRAMES_WEB := 90
	const MAX_WAIT_MSEC := 8000
	const MAX_WAIT_MSEC_WEB := 3000
	var is_web := OS.has_feature("web")
	var stall_cap := MAX_STALL_FRAMES_WEB if is_web else MAX_STALL_FRAMES
	var deadline_msec := Time.get_ticks_msec() + (MAX_WAIT_MSEC_WEB if is_web else MAX_WAIT_MSEC)
	var last_boundary := {}
	var last_code := ""
	var stall_frames := 0
	for frame in range(MAX_WAIT_FRAMES):
		if not owner._session_active(generation):
			return owner._session_cancelled()
		var boundary: Dictionary = owner._can_save()
		if bool(boundary.get("ok", false)):
			return boundary
		last_boundary = boundary
		var code := String(boundary.get("code", ""))
		if code not in ["save_requires_committed_boundary", "save_requires_idle_worker", "save_requires_idle_country", \
			"save_requires_idle_country_peer", \
			"save_requires_idle_effect", "save_requires_idle_ideology", \
			"save_requires_idle_effect_country", "save_requires_idle_effect_economy", \
			"save_requires_idle_effect_gameplay"]:
			return boundary
		if code == last_code:
			stall_frames += 1
		else:
			last_code = code
			stall_frames = 0
		if stall_frames >= stall_cap or Time.get_ticks_msec() >= deadline_msec:
			break
		# 暂停期间这个项目里没有别的活体探针：WorldClock._process 在 paused 时首行
		# 就 return（[clock/rate] / [clock/step] 全静音），
		# WorldRuntimeHost._poll_simulation_stall_watchdog 也直接 return，于是
		# "到底卡在哪一条边界"以前只有超时之后那一行 warning 才看得到。
		# 等待过程中按固定间隔留痕，超时之前就能判断方向。
		if frame % SAVE_BOUNDARY_PROBE_FRAMES == 0:
			# frame 0 只留一行短的：正常的存档经常就在这里等一两帧，不该每次都
			# 刷一坨 JSON。真正的现场按间隔展开，只有卡住时才会出现。
			if frame == 0:
				print("[save] boundary wait begin code=%s condition=%s" % [
					code, String(boundary.get("blocking_condition", ""))])
			else:
				print("[save] boundary wait frame=%d code=%s condition=%s detail=%s" % [
					frame, code, String(boundary.get("blocking_condition", "")),
					JSON.stringify(owner._boundary_diagnostics())])
		await owner.get_tree().process_frame
	if not owner._session_active(generation):
		return owner._session_cancelled()
	var blocking_code := String(last_boundary.get("code", ""))
	var blocking_condition := String(last_boundary.get("blocking_condition", ""))
	var diagnostics: Dictionary = owner._boundary_diagnostics()
	push_warning("[save] boundary timeout blocking=%s condition=%s stalled_frames=%d detail=%s" % [
		blocking_code, blocking_condition, stall_frames, JSON.stringify(diagnostics)])
	# 把这次失败的现场落盘，和 economy_fatal / stall 走同一条取证通道。
	# 只写文件、不改状态：恢复时钟与 _busy 复位仍由 _save() 的失败分支负责。
	RuntimeForensicsScript.capture_and_dump("save_boundary_timeout",
		owner._runtime_host.generator() if owner._runtime_host != null else null,
		owner._world_clock, "save_boundary_timeout", {
			"blocking_code": blocking_code,
			"blocking_condition": blocking_condition,
			"stalled_frames": stall_frames,
			"is_web": is_web,
			"boundary_detail": diagnostics,
		})
	# 让玩家贴出来的那一行截图自带方向：code 之外再带 condition。
	var blocking_text := blocking_code if blocking_condition.is_empty() \
		else "%s / %s" % [blocking_code, blocking_condition]
	var timeout := ArchiveContract.result(false, "save_boundary_timeout",
		"等待国家与经济提交边界超时（阻塞：%s）。" % blocking_text)
	timeout["blocking_code"] = blocking_code
	timeout["blocking_condition"] = blocking_condition
	return timeout


static func capture_native_runtime_bundle(owner, generation: int) -> Dictionary:
	if not owner._session_active(generation):
		return owner._session_cancelled()
	if owner._runtime_host == null or owner._runtime_host.generator() == null:
		return {"ok": true, "bytes": PackedByteArray(),
			"country_pkcn": PackedByteArray()}
	var generator: RefCounted = owner._runtime_host.generator()
	if not generator.has_method("get_runtime_thread_report") \
			or not generator.has_method("request_runtime_save") \
			or not generator.has_method("poll_runtime_save"):
		return {"ok": true, "bytes": PackedByteArray(),
			"country_pkcn": PackedByteArray()}
	var report: Dictionary = generator.get_runtime_thread_report()
	var mode := String(report.get("requested_simulation_thread_mode", "OFF"))
	if mode == "OFF":
		return {"ok": true, "bytes": PackedByteArray(),
			"country_pkcn": PackedByteArray()}
	var request_id: int = owner._next_runtime_save_request_id
	owner._next_runtime_save_request_id += 1
	if owner._next_runtime_save_request_id <= 0:
		owner._next_runtime_save_request_id = 1
	var requested: Dictionary = generator.request_runtime_save(request_id)
	if not bool(requested.get("ok", false)):
		return ArchiveContract.result(false, String(requested.get("code", "runtime_save_request_failed")),
			"后台 runtime 保存请求失败。")
	const MAX_POLL_FRAMES := 1800
	for _frame in MAX_POLL_FRAMES:
		if not owner._session_active(generation):
			return owner._session_cancelled()
		var polled: Dictionary = generator.poll_runtime_save(request_id)
		if not bool(polled.get("ok", true)) and not bool(polled.get("pending", false)):
			var failed := ArchiveContract.result(false, String(polled.get("code", "runtime_save_failed")),
				"后台 runtime 保存失败：%s" % String(polled.get("reason", "")))
			failed["reason"] = String(polled.get("reason", ""))
			push_warning("[save] runtime bundle failed: %s" % JSON.stringify(polled))
			return failed
		if bool(polled.get("ready", false)):
			var bytes: PackedByteArray = polled.get("bytes", PackedByteArray())
			if not owner._valid_native_runtime_bundle(bytes, polled):
				return ArchiveContract.result(false, "simulation_runtime_checksum_failed",
					"后台 runtime bundle 校验失败。")
			return {"ok": true, "bytes": bytes,
				"country_pkcn": polled.get("country_pkcn", PackedByteArray()),
				"economy_ecp2": polled.get("economy_ecp2", PackedByteArray()),
				"pkmi": polled.get("pkmi", PackedByteArray()),
				"pknr": polled.get("pknr", PackedByteArray())}
		var state := String(generator.get_runtime_thread_report().get(
			"simulation_host_state", ""))
		if state == "FAULTED":
			return ArchiveContract.result(false, "worker_faulted", "后台模拟线程发生故障，无法保存。")
		await owner.get_tree().process_frame
	# 超时时 worker 停在哪一步只有 thread report 知道；不带上它，这条失败在日志里
	# 只剩一行 code，无法区分"准入条件不满足"和"worker 卡在某个 stage"。
	if not owner._session_active(generation):
		return owner._session_cancelled()
	var timeout := ArchiveContract.result(false, "runtime_save_timeout", "等待后台 runtime 保存超时。")
	timeout["runtime_thread"] = generator.get_runtime_thread_report()
	push_warning("[save] runtime_save_timeout thread=%s" % JSON.stringify(
		timeout["runtime_thread"]))
	return timeout


static func _boundary_diagnostics(owner) -> Dictionary:
	var out := {"day": owner._world_clock.day_index() if owner._world_clock != null else -1}
	var generator = owner._runtime_host.generator() if owner._runtime_host != null else null
	if generator == null:
		return out
	var economy = generator.get_economy_facade()
	if economy != null:
		var report: Dictionary = economy.report()
		out["economy"] = {"busy": report.get("busy", null),
			"epoch_active": report.get("epoch_active", null),
			"committed": report.get("committed", null),
			"last_committed_day": report.get("last_committed_day", null)}
	var country = generator.get_country_facade()
	# 存档边界最常卡的就是 country：把「谁在拥有 country」和「country_should_run
	# 为什么还是 true」一起记下来，否则只有一句 save_requires_idle_country
	# 根本定位不了（web 的 pause 期间没有任何日推进者）。
	if country != null:
		var country_report: Dictionary = country.report()
		out["country_busy"] = bool(country_report.get("busy", false))
		out["country_stage"] = String(country_report.get("stage", ""))
	if generator.has_method("runtime_graph_active"):
		out["runtime_graph_active"] = bool(generator.runtime_graph_active())
	if country != null and country.world_ext() != null:
		out["country_peer"] = country.peer_protocol_status()
		out["country_should_run"] = country.should_run(int(out["day"]))
	if generator.has_method("get_runtime_thread_report"):
		var thread: Dictionary = generator.get_runtime_thread_report()
		for key in ["simulation_host_state", "simulation_committed_day", "environment_ring_pending",
				"worker_day_inflight", "day_stall_reason_mask", "fault_code",
				"country_worker_plan_active", "country_worker_waiting_for_peer"]:
			out[key] = thread.get(key, null)
	var effect = generator.get_effect_facade()
	if effect != null and effect.world_ext() != null:
		out["effect_adapters"] = effect.native_adapter_report()
	return out



static func _can_save(owner) -> Dictionary:
	if owner._runtime_host == null or owner._world_clock == null \
			or not owner._session_active(owner._runtime_generation) \
			or owner._runtime_host.generator() == null:
		return ArchiveContract.result(false, "save_runtime_missing", "游戏尚未就绪，请稍后再试。")
	var generator: RefCounted = owner._runtime_host.generator()
	var country_has_checkpoint := false
	if generator.has_method("get_runtime_thread_report"):
		var thread: Dictionary = generator.get_runtime_thread_report()
		country_has_checkpoint = bool(thread.get("country_worker_authoritative", false))
		if owner._runtime_host.is_runtime_fault_paused() or String(thread.get("simulation_host_state", "")) == "FAULTED":
			return ArchiveContract.blocked_result("worker_faulted", "后台模拟线程发生故障（%s），无法保存。" %
				String(owner._runtime_host.get_runtime_fault_diagnostics().get("fault_code", thread.get("fault_code", "unknown"))), "worker_faulted")
		var idle_blocker: String = owner._worker_idle_blocker(thread)
		if not idle_blocker.is_empty():
			return ArchiveContract.blocked_result("save_requires_idle_worker",
				"等待后台 worker 排空已接收的模拟输入。", idle_blocker)
	var country = generator.get_country_facade()
	var economy = generator.get_economy_facade()
	if country == null or economy == null:
		return ArchiveContract.result(false, "save_provider_missing", "国家或经济 provider 未注册。")
	var country_report: Dictionary = country.report()
	var economy_report: Dictionary = economy.report()
	var effect = generator.get_effect_facade()
	# The Effect owner is persisted independently from the domain owners.  Do
	# not capture PKEF/PKCN/PKEC/journal while a native POD request has crossed
	# Effect preflight but has not received the owning domain's durable ACK.
	if effect != null and effect.world_ext() != null:
		var adapters: Dictionary = effect.native_adapter_report()
		# The host checkpoint carries pending Country packets and their Effect
		# receipt bindings. Future-day commands cannot drain with the clock paused.
		if not country_has_checkpoint and bool(adapters.get("country_pending", false)):
			return ArchiveContract.blocked_result("save_requires_idle_effect_country",
				"等待理念/Effect Country 命令提交", "effect_country_pending")
		if bool(adapters.get("economy_pending", false)):
			return ArchiveContract.blocked_result("save_requires_idle_effect_economy",
				"等待理念/Effect Economy 命令提交", "effect_economy_pending")
		if bool(adapters.get("gameplay_pending", false)):
			return ArchiveContract.blocked_result("save_requires_idle_effect_gameplay",
				"等待理念/Effect Gameplay 事件写入 journal", "effect_gameplay_pending")
	# 已提交账本契约（写档和读档都一样）要求经济至少结算过一次；开局到首次结算
	# 之间没有可恢复的状态。这里不进重试列表：时钟为存档暂停，等下去也不会到。
	if int(economy_report.get("last_committed_day", -1)) < 0:
		return ArchiveContract.result(false, "save_requires_first_settlement",
			"经济尚未完成第一次结算，暂时无法存档。请让游戏运行几天后再保存。")
	var economy_busy := bool(economy_report.get("busy",
		economy_report.get("epoch_active", false)))
	if economy_busy or not bool(economy_report.get("committed", true)):
		return ArchiveContract.blocked_result("save_requires_committed_boundary",
			"经济尚未到达联合提交边界。",
			"economy_busy" if economy_busy else "economy_not_committed")
	var country_busy := bool(country_report.get("busy", false))
	var country_ext_available := country.world_ext() != null
	if country_ext_available:
		var peer_status: Dictionary = country.peer_protocol_status()
		if int(peer_status.get("pending_intents", 0)) > 0 \
			or int(peer_status.get("queued_intents", 0)) > 0 \
			or int(peer_status.get("rejected_intents", 0)) > 0:
			return ArchiveContract.blocked_result("save_requires_idle_country_peer",
				"Country peer continuation 尚未到达可保存边界。", "country_peer_intents")
	# The checkpoint includes future commands. The calendar is one day ahead
	# of the committed state and must not drive the synchronous Country store.
	if not country_has_checkpoint:
		if country_ext_available:
			country_busy = country_busy or country.should_run(owner._world_clock.day_index())
		else:
			country_busy = country_busy or String(country_report.get("stage", "idle")) == "command_preflight"
	if country_busy:
		# 三个来源：report.busy / country_should_run(day) / 无扩展时的
		# command_preflight。日志里必须能分开，否则又是一句"国家没空闲"。
		var country_condition := "country_busy"
		if not bool(country_report.get("busy", false)):
			if country_ext_available:
				country_condition = "country_should_run"
			else:
				country_condition = "country_command_preflight"
		return ArchiveContract.blocked_result("save_requires_idle_country", "国家命令图尚未空闲。",
			country_condition)
	if effect != null and effect.world_ext() != null \
			and effect.should_run(owner._world_clock.day_index()):
		return ArchiveContract.blocked_result("save_requires_idle_effect",
			"Effect transaction has not reached a safe commit boundary",
			"effect_should_run")
	var ideology = generator.get_ideology_facade() if generator.has_method("get_ideology_facade") else null
	var ideology_ext_available := ideology != null and ideology.world_ext() != null
	if ideology_ext_available \
			and ideology.should_run(owner._world_clock.day_index()):
		return ArchiveContract.blocked_result("save_requires_idle_ideology",
			"Ideology commands have not reached their safe boundary",
			"ideology_should_run")
	return ArchiveContract.result(true, "ok", "")


## 返回阻塞原因或空串。inline 没有后台循环更新 RUNNING，按真实日边界判断；
## 尚未消费的未来环境帧交给 native 保存服务清空。
static func _worker_idle_blocker(thread: Dictionary) -> String:
	var host_state := String(thread.get("simulation_host_state", "STOPPED"))
	if bool(thread.get("native_daily_inline", false)) and host_state in ["RUNNING", "PAUSED"]:
		if int(thread.get("worker_day_inflight", 0)) > 0:
			return "worker_day_inflight"
		return "inline_day_pending" if bool(thread.get("inline_day_pending", false)) else ""
	if host_state in ["STARTING", "RUNNING", "SAVE_PENDING"]:
		return "state_%s" % host_state.to_lower()
	if int(thread.get("worker_day_inflight", 0)) > 0:
		return "worker_day_inflight"
	return ""
