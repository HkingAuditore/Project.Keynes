extends SceneTree

# 内存长跑探针（2026-12-05）。
#
# 目的：验证 P0/P1/P2 内存优化的实际效果。
#   - 50 倍速：WorldClock.initial_speed = 50（UI 侧 clamp 到 10，这里绕过 UI）
#   - 关事件暂停：NarrativeEventService.update_event_pause_mask(0)
#   - 关年报暂停：AnnualReportFlow / NarrativeEventFlow.set_popups_suppressed(true)
#   - 采样：MEMORY_STATIC / 进程私有工作集 / 年报账本条数
#
# harness 照 tests/game/headless_ns_climate_probe.gd：WorldRuntimeHost +
# WorldClock 硬屏障，逐日驱动 `_admit_runtime_calendar` + `finish_daily_tick`，
# 不靠帧循环，因此 headless 下推进速度与渲染无关、结果确定。
#
# 用法：
#   godot --headless --path . -s tests/probes/mem_soak_probe.gd -- \
#       days=4000 speed=50 label=baseline
#
# 输出：<repo>/tmp/mem_soak_<label>.csv

const DEFAULT_DAYS := 4000
const DEFAULT_SPEED := 50.0
const DEFAULT_SEED := 20260718
const DEFAULT_MAP_WIDTH := 100
const DEFAULT_MAP_HEIGHT := 64
const SAMPLE_EVERY_DAYS := 100
## 与 headless_ns_climate_probe.gd 一致：单日最多 pulse 这么多次。
const MAX_BARRIER_PULSES_PER_DAY := 400

var _baseline_private_mb := -1.0
var _peak_private_mb := 0.0


func _init() -> void:
	var exit_code := await _run()
	quit(exit_code)


func _arguments() -> Dictionary:
	var out := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=", true, 1)
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out


func _run() -> int:
	var args := _arguments()
	var days := int(args.get("days", DEFAULT_DAYS))
	var speed := float(args.get("speed", DEFAULT_SPEED))
	var seed := int(args.get("seed", DEFAULT_SEED))
	var map_width := int(args.get("width", DEFAULT_MAP_WIDTH))
	var map_height := int(args.get("height", DEFAULT_MAP_HEIGHT))
	var label := str(args.get("label", "probe"))
	var sample_every := int(args.get("sample_every", SAMPLE_EVERY_DAYS))
	var pause_mask := int(args.get("pause_mask", 0))
	if days <= 0 or speed <= 0.0:
		push_error("[mem-soak] bad days/speed")
		return 2
	if not ClassDB.class_exists("DCWorldExt"):
		push_error("[mem-soak] DCWorldExt unavailable; rebuild and restart Godot")
		return 3

	var clock := WorldClock.new()
	clock.auto_start = false
	clock.initial_speed = speed
	clock.debug_step_log = false
	get_root().add_child(clock)
	clock.set_speed(speed)
	clock.pause(true)

	var host := WorldRuntimeHost.new()
	host.map_width = map_width
	host.map_height = map_height
	host.initial_seed = seed
	host.generate_test_economy_data = true
	host.test_economy_population_scale = 0
	get_root().add_child(host)
	# generate_world() 有 is_inside_tree() 守卫，必须等 child 进树再 configure。
	await process_frame
	host.configure(null, null, clock)
	print("[mem-soak] generating world %dx%d seed=%d ..." % [map_width, map_height, seed])

	var t_gen := Time.get_ticks_msec()
	await host.generate_world(seed)
	print("[mem-soak] world generated in %dms" % (Time.get_ticks_msec() - t_gen))
	var map: MapData = host.get_current_map()
	if map == null:
		push_error("[mem-soak] world generation failed")
		return 4

	# 事件暂停走 native 的 event_pause_mask；年报/叙事弹窗走各自的
	# set_popups_suppressed。这两个开关都不停表，正是长跑需要的。
	_apply_switches(host, map, pause_mask)

	var repo_tmp := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path().path_join("tmp")
	DirAccess.make_dir_recursive_absolute(repo_tmp)
	var out_path := repo_tmp.path_join("mem_soak_%s.csv" % label)
	var csv := FileAccess.open(out_path, FileAccess.WRITE)
	if csv == null:
		push_error("[mem-soak] cannot open output " + out_path)
		return 5
	csv.store_line("day,year,static_mb,private_mb,reports,annual_ok,paused,pause_src,econ_stage,objects,resources,nodes,orphan_nodes")

	var fatal := false
	var last_day := 0
	for day in range(1, days + 1):
		last_day = day
		clock.current_day = float(day)
		host._admit_runtime_calendar(day + 1)
		host.finish_daily_tick(0.0, {})
		var drained := _drain_hard_barrier(clock, day)
		if not bool(drained.get("ok", false)):
			push_error("[mem-soak] hard barrier did not drain at day %d" % day)
			fatal = true
			break
		if day % sample_every == 0 or day == 1 or day == days:
			var row := _sample(host, clock, day)
			csv.store_line(row)
			print("[mem-soak] day=%6d %s" % [day, row])
			# harness 自己在循环外 pause(true)（硬屏障要求时钟不走），
			# 所以 paused=true 是正常的；真正要防的是「被别的源悄悄改停」。
			# last_pause_source 会记下最后那个 pause 的调用栈，据此区分。
			var src := String(clock.get("last_pause_source"))
			if bool(clock.get("paused")) and not src.begins_with("generate_world") \
					and not src.begins_with("_run") and not src.is_empty():
				push_error("[mem-soak] clock paused by unexpected source at day %d src=%s" % [day, src])
				fatal = true
				break

	csv.flush()
	csv.close()
	print("[mem-soak/result] label=%s days=%d seed=%d fatal=%s baseline_private=%.1fMB peak_private=%.1fMB delta=%.1fMB path=%s" % [
		label, last_day, seed, str(fatal), _baseline_private_mb, _peak_private_mb,
		_peak_private_mb - _baseline_private_mb, out_path])
	host.free()
	clock.free()
	await process_frame
	return 7 if fatal else 0


func _apply_switches(host, map: MapData, pause_mask: int) -> void:
	# 事件暂停掩码在 NarrativeEventService 上（PlayerController 持有），
	# headless harness 里没有它；年报账本要 player_country_handle != 0 才 configure
	# （world_runtime_visual_adapter.gd:431），而 handle 来自 GameFlow session 的
	# start_cell——headless 下没有 GameFlow，会返回 0。
	# 这里直接从地图挑一个有主格子塞给 host，让年报账本真的跑起来，
	# 否则 P2 的 71KB/年 根本量不到。
	for node in get_root().find_children("*", "", true, false):
		if node.has_method("set_popups_suppressed"):
			node.call("set_popups_suppressed", true)
	_ensure_player_country(host, map)
	print("[mem-soak] popups suppressed on all flows (event_pause_mask=%d not "
		+ "reachable in headless harness)" % pause_mask)


## 给 host 一个非零的 _player_country_handle。
## 挑地图上第一个有主的格子；找不到就放弃（年报账本仍不配置，探针继续跑，
## 只是 reports 列保持 -1）。
func _ensure_player_country(host, map: MapData) -> void:
	if host == null or map == null:
		return
	var facade = host.get_generator().get_country_facade() if host.get_generator() != null else null
	if facade == null or not facade.has_method("cell_summary"):
		print("[mem-soak] no country facade; annual ledger will stay unconfigured")
		return
	var slots: PackedInt32Array = map.country_slot_arr
	var handle := 0
	var chosen := -1
	for cell in slots.size():
		if slots[cell] <= 0:
			continue
		handle = int(facade.cell_summary(cell).get("country_handle", 0))
		if handle != 0:
			chosen = cell
			break
	if handle == 0:
		print("[mem-soak] no owned cell found; annual ledger will stay unconfigured")
		return
	host.set("_player_country_handle", handle)
	# bind 阶段（generate_world 内）已经因为 handle==0 跳过 configure 了，
	# 这里补一次。年报账本按 country_handle + clock + days_per_year 配置，
	# 手动补调与正常路径等价。
	var reports = host.get("_annual_reports")
	if reports == null or not reports.has_method("configure"):
		print("[mem-soak] _annual_reports unavailable; cannot configure ledger")
		return
	var r: Dictionary = reports.call("configure", host.get_generator(), host.get("_world_clock"), handle)
	print("[mem-soak] player_country_handle=%d (cell=%d) annual configure ok=%s reason=%s" % [
		handle, chosen, str(r.get("ok", false)), String(r.get("reason", ""))])


func _sample(host, clock, day: int) -> String:
	var static_mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var private_mb := _process_private_mb()
	if _baseline_private_mb < 0.0:
		_baseline_private_mb = private_mb
	_peak_private_mb = maxf(_peak_private_mb, private_mb)
	var reports := _annual_report_count(host)
	var annual_ok := false
	if host != null and host.has_method("annual_report_status"):
		annual_ok = bool(host.call("annual_report_status").get("ok", false))
	var econ_stage := ""
	var gen = host.get_generator()
	if gen != null and gen.has_method("get_runtime_thread_report"):
		var rep: Dictionary = gen.call("get_runtime_thread_report")
		econ_stage = String(rep.get("economy_stage_name", ""))
	var obj_count := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var res_count := int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	var node_count := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphan := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	# pause_src 形如 "func:line"，不含逗号；万一以后带逗号，CSV 列会错位，
	# 所以这里统一把逗号换成 ';' 再落盘。
	var src := String(clock.get("last_pause_source")).replace(",", ";")
	return "%d,%d,%.2f,%.2f,%d,%s,%s,%s,%s,%d,%d,%d,%d" % [
		day, day / 365, static_mb, private_mb, reports, str(annual_ok),
		str(bool(clock.get("paused"))), src, econ_stage,
		obj_count, res_count, node_count, orphan]


## 年报账本条数——P2 的核心指标。
## 走 ext.get_annual_report_status()，它直接给 report_count，
## 比翻 history 干净（history 的 limit 被 clamp 到 64）。
func _annual_report_count(host) -> int:
	if host == null or not host.has_method("annual_report_status"):
		return -1
	var st: Dictionary = host.call("annual_report_status")
	if not bool(st.get("ok", false)):
		return -1
	return int(st.get("report_count", -1))


## 进程私有工作集（MB）。OS.get_memory_info 给的是整机数据，
## 长跑里看不出本进程涨落。
## 注意：必须把**本进程** PID 传给 powershell——`$PID` 在那边是
## powershell 自己的 PID，不传就一直在量一个恒定 57MB 的无关进程。
func _process_private_mb() -> float:
	var out := []
	var code := OS.execute("powershell", PackedStringArray([
		"-NoProfile", "-Command",
		"(Get-Process -Id %d).PrivateMemorySize64" % OS.get_process_id(),
	]), out, false)
	if code == 0 and not out.is_empty():
		var text := String(out[0]).strip_edges()
		if text.is_valid_float():
			return float(text) / 1048576.0
	return -1.0


## 照 headless_ns_climate_probe.gd：同步 pulse 到两个 day_barrier 都撤掉。
## 不需要 await——pulse 是同步把 worker 的活干完。
func _drain_hard_barrier(clock: WorldClock, day: int) -> Dictionary:
	var pulses := 0
	while _has_hard_barrier(clock) and pulses < MAX_BARRIER_PULSES_PER_DAY:
		clock.simulation_backpressure_pulse.emit(day)
		pulses += 1
	return {"ok": not _has_hard_barrier(clock), "pulses": pulses}


func _has_hard_barrier(clock: WorldClock) -> bool:
	return clock._simulation_backpressure_sources.has(&"country_day_barrier") \
		or clock._simulation_backpressure_sources.has(&"economy_day_barrier")
