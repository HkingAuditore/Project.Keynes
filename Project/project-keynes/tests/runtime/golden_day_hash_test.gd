extends "res://tests/game/starter_settlement_soak_test.gd"

# 计划 §2.2：跑业务前先比「世界指纹」（共用 tests/world/world_fingerprint.gd）。
const WORLD_FINGERPRINT := preload("res://tests/world/world_fingerprint.gd")

# Formal ACTIVE world with an explicit same-day read boundary. Ledger and
# whole economy chains are separate; neither claims all twelve domain states.
const GOLDEN_DAYS := 8
# Preserve the seven-domain chain; Country is a separate v4 addition.
const EXCLUDED_DOMAINS := []
const DOMAINS := ["CLIMATE", "TRIGGER_INPUT", "IDEOLOGY",
	"EFFECT", "MODIFIER", "ECONOMY", "EVENTS"]


func _install_observation_cadence(ext: Object) -> void:
	_expect("replay cadence is fixed", preload("res://tests/runtime/replay_cadence.gd").install(ext))


func _observation_days() -> int:
	return GOLDEN_DAYS


func _create_host() -> WorldRuntimeHost:
	return WorldRuntimeHost.new()


func _run() -> void:
	# 计划 §2.2：世界指纹不一致时立刻停 —— 继续跑只会得出一组无法比对的经济 hash。
	if not _world_fingerprint_precheck():
		_finish()
		return
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var config := NewGameConfig.create_default()
	config.country.name = "Golden Nation"
	config.country.foreign_count = 0
	config.base.map_width = 40
	config.base.map_height = 28
	config.base.initial_seed = 20260727
	config.base.num_continents = 2
	config.base.continent_size = 0.9
	config.base.sea_level = 0.42
	config.base.river_count = 8
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	var host := _create_host()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)

	_expect("golden configures", bool(host.configure_session({
		"kind": "new_game", "config": config.to_dictionary()}).get("ok", false)))
	await host.generate_world()
	var generator := host.get_generator()
	var start: Dictionary = generator.gameplay_start_report()
	var cell := int(start.get("cell", -1))
	var economy = generator.get_economy_facade()
	_install_observation_cadence(economy.world_ext())
	_expect("golden has a populated starter", bool(start.get("ok", false)) and cell >= 0)
	if OS.get_environment("PK_GOLDEN_DIAGNOSTICS") == "1":
		var map := host.get_current_map()
		# Keep initialization evidence separate from the daily ledger chain.
		var resources: Dictionary = {}
		var reserves: Dictionary = {}
		for profile in ResourceProfileRegistry.ordered():
			var field := ResourceProfileRegistry.reserve_map_field(profile)
			var column: PackedFloat32Array = map.get(field)
			resources[String(profile.id)] = column.to_byte_array().hex_encode().sha256_text()
			reserves[String(profile.id)] = Array(column)
		print("GOLDEN_BOOTSTRAP=" + JSON.stringify({
			"resource_columns": resources, "resource_reserves": reserves,
			"country_signals": economy.world_ext().get_country_research_signal_snapshot(
				int(economy.world_ext().get_country_cell_summary(cell).get("country_handle", 0))),
			"flint_reserves": Array(map.res_flint_reserve_arr),
			"research_signal_offsets": Array(map.cell_research_signal_offsets),
			"research_signal_ids": Array(map.cell_research_signal_ids),
			"research_signal_values": Array(map.cell_research_signal_values)}))
	var rows: Array = []
	var days := _observation_days()
	var country_chain := "keynes-country-v4:seed=20260727:days1-%d" % days
	var domain_chain := "keynes-domains-v3:seed=20260727:days1-%d" % days
	var whole_chain := "keynes-whole-economy-v2:seed=20260727:days1-%d" % days
	var chain := "keynes-economy-golden-v1:seed=20260727:commands=bootstrap,days1-%d" % days
	if cell >= 0 and economy != null and economy.is_configured():
		clock.pause(false)
		# Startup can finish day 1 before this observer enters the loop. A live
		# snapshot read before _run_day is therefore not necessarily a prior-day
		# opinion. Retain each exact completed day's snapshot for the next day.
		var opinion_before: Dictionary = {}
		for day in range(1, days + 1):
			var report := await _run_day(host, economy, clock, day)
			if day == 1 or day == 2:
				_expect("starter answer sealed at day 2, never during observation", _family_invites == day - 1)
			if bool(report.get("done", false)):
				var settled := await _wait_golden_read_boundary(host, economy, day)
				_expect("golden same-day writeback %d" % day, settled)
				if not settled:
					break
			_expect("golden day %d committed" % day, bool(report.get("done", false)))
			if not bool(report.get("done", false)):
				break
			var runtime: Dictionary = generator.get_runtime_thread_report()
			if day > 1:
				_expect("previous completed day has an opinion on day %d" % day,
					int(opinion_before.get("revision", 0)) > 0 and
					int(opinion_before.get("commit_day", -1)) == day - 1)
				_expect("Ideology commits after a prior opinion exists on day %d" % day,
					int(runtime.get("ideology_pod_committed_day", -1)) == day)
			if int(runtime.get("ideology_pod_committed_day", -1)) == day:
				_expect("Ideology consumes the latest committed opinion on day %d" % day,
					int(runtime.get("ideology_parity_worker_opinion_committed_day", -2)) ==
					int(opinion_before.get("commit_day", -3)))
			var opinion_after := await _published_economy(
				economy.world_ext().get_country_class_opinion_snapshot, day)
			_expect("Economy publishes the completed day's opinion on day %d" % day,
				int(opinion_after.get("revision", 0)) > 0 and
				int(opinion_after.get("commit_day", -1)) == day)
			opinion_before = opinion_after
			var domains := await _read_domains(economy.world_ext(), day)
			var whole_hash := _whole_economy_hash
			var repeated := await _read_domains(economy.world_ext(), day)
			_expect("golden diagnostic read is repeatable", domains == repeated)
			_expect("golden diagnostic does not change economy", whole_hash == _whole_economy_hash)
			if OS.get_environment("PK_GOLDEN_DIAGNOSTICS") == "1":
				# These live compatibility hashes diagnose E1; they are not yet a
				# complete per-domain state contract. In particular Country's
				# public getter still reads the retained synchronous store.
				print("GOLDEN_DIAGNOSTIC=" + JSON.stringify({"day": day,
					"whole_economy_hash": whole_hash,
					"country_hash": str(economy.world_ext().get_country_state_hash()),
					"runtime": runtime, "report": report}))
			_expect("golden full ACTIVE grant", int(runtime.get("authoritative_domain_mask", 0)) == 0xFFF)
			_expect("golden keeps shadow disabled", not bool(runtime.get("economy_shadow_probe_enabled", true)))
			var population := await _published_economy(economy.population_cell_snapshot.bind(cell), day)
			# Canonical ordered values; exclude timings, retries, instance IDs and
			# report-only generations. Never hash an arbitrary Dictionary ordering.
			var values: Array = [day, cell, int(population.get("population", -1))]
			for field in ["population_error", "money_error", "goods_error"]:
				_expect("golden ledger field " + field, report.has(field))
				values.append(int(report.get(field, -1)))
			for field in ["funds", "epoch_income", "epoch_expense", "cohort_count", "satisfaction_q16"]:
				_expect("golden population field " + field, population.has(field))
				values.append(int(population.get(field, -1)))
			var market := await _published_economy(economy.market_cell_snapshot.bind(cell), day)
			for field in ["stock", "price"]:
				_expect("golden market field " + field, market.has(field))
				values.append(Array(market.get(field, PackedInt64Array())))
			_expect("golden market contains goods", not (values[-1] as Array).is_empty())
			_expect("golden nonempty population", int(values[2]) > 0)
			var digest := JSON.stringify(values).sha256_text()
			chain = (chain + ":" + digest).sha256_text()
			whole_chain = (whole_chain + ":" + whole_hash).sha256_text()
			var row := {"day": day, "values": values, "economy_hash": digest, "chain": chain,
				"whole_economy_hash": whole_hash, "whole_economy_chain": whole_chain}
			_expect("golden all available domain summaries", domains.size() == DOMAINS.size() + 1)
			var ordered: Array = []
			for domain in DOMAINS:
				var summary: Dictionary = domains.get(domain, {})
				ordered.append([domain, summary.get("state_day", -2),
					summary.get("scope", ""), summary.get("hash", "")])
			domain_chain = (domain_chain + ":" + JSON.stringify(ordered)).sha256_text()
			var country: Dictionary = domains.get("COUNTRY", {})
			country_chain = (country_chain + ":" + JSON.stringify([
				"COUNTRY", country.get("state_day", -2), country.get("scope", ""),
				country.get("hash", "")])).sha256_text()
			row["country_chain"] = country_chain
			row["domain_hashes"] = domains
			row["domain_chain"] = domain_chain
			rows.append(row)
	_expect("golden sampled every day", rows.size() == days)
	var result := {"version": 2, "seed": 20260727, "scope": "starter_ledger_and_whole_economy_at_same_day_writeback",
		"commands": "formal bootstrap; run_daily_tick/finish_daily_tick days 1..%d; choose first open house at the next committed boundary" % days,
		"days": rows}
	result["version"] = 4
	result["excluded_domains"] = EXCLUDED_DOMAINS
	result["scope"] += ";worker_domain_projections"
	print("GOLDEN_RESULT=" + JSON.stringify(result))
	_expect("golden closes", bool((await host.close_world()).get("ok", false)))
	host.free()
	clock.free()
	_finish()


func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	# Do not submit another date while sampling. Consume the existing protected
	# writeback, then require the worker and its compatibility view to agree.
	var started := Time.get_ticks_usec()
	for _slice in range(MAX_SLICES_PER_DAY):
		host._process(0.0)
		var runtime: Dictionary = host.get_generator().get_runtime_thread_report()
		var modifier: Dictionary = economy.world_ext().get_modifier_report()
		var at_read_boundary: bool = (not host._native_environment_active
			or host._native_daily_inline_active
			or runtime.get("simulation_host_state") == "PAUSED")
		if host._runtime_commit_day == day \
				and int(runtime.get("simulation_committed_day", -1)) == day \
				and int(runtime.get("worker_day_inflight", -1)) == 0 \
				and at_read_boundary \
				and int(host._modifier_worker_snapshot_generation) == int(runtime.get(
					"modifier_pod_snapshot_generation", -1)) \
				and int(modifier.get("current_day", -1)) == day:
			if OS.get_environment("PK_GOLDEN_DIAGNOSTICS") == "1":
				print("READ_BOUNDARY day=", day, " slices=", _slice, " us=", Time.get_ticks_usec() - started)
			return true
		if _slice == MAX_SLICES_PER_DAY - 1:
			print("READ_BOUNDARY_BLOCKED day=", day, " us=", Time.get_ticks_usec() - started,
				" host=", host._runtime_commit_day, " worker=", runtime.get("simulation_committed_day"),
				" state=", runtime.get("simulation_host_state"), " inflight=", runtime.get("worker_day_inflight"),
				" blocker=", runtime.get("simulation_worker_blocker"), " faults=", runtime.get("worker_fault_count"),
				" modifier=", modifier.get("current_day"), " generation=", host._modifier_worker_snapshot_generation,
				" published=", runtime.get("modifier_pod_snapshot_generation"))
		await process_frame
	return false


func _published_economy(query: Callable, day: int = -1) -> Dictionary:
	for _slice in range(MAX_SLICES_PER_DAY):
		var row: Dictionary = query.call()
		if bool(row.get("ok", false)) and (day < 0 or int(row.get("read_view_day", -1)) == day):
			return row
		await process_frame
	return {}


## Whole economy hash from the same boundary snapshot as the last _read_domains.
var _whole_economy_hash := ""


func _read_domains(world, day: int) -> Dictionary:
	var last_report := {}
	for _slice in range(MAX_SLICES_PER_DAY):
		last_report = world.get_runtime_perf_snapshot(3)
		var report: Dictionary = last_report.get("golden_domains", {})
		if bool(report.get("ready", false)) and int(report.get("day", -1)) == day:
			_whole_economy_hash = String(report.get("whole_economy_hash", ""))
			var all_domains: Dictionary = report.get("domains", {})
			_expect("golden domain inventory", all_domains.size() == DOMAINS.size() + 1)
			for excluded in EXCLUDED_DOMAINS:
				_expect("golden excluded domain remains observable", all_domains.has(excluded))
				if OS.get_environment("PK_GOLDEN_DIAGNOSTICS") == "1":
					print("GOLDEN_DOMAIN_EXCLUDED=" + JSON.stringify({"day": day,
						"domain": excluded, "summary": all_domains.get(excluded, {})}))
				all_domains.erase(excluded)
			return all_domains
		await process_frame
	if OS.get_environment("PK_GOLDEN_DIAGNOSTICS") == "1":
		print("GOLDEN_DOMAINS_NOT_READY=" + JSON.stringify({
			"day": day, "report": last_report.get("golden_domains", {}),
			"worker": last_report.get("runtime_graph_worker", {}),
		}))
	return {}


# 计划 §2.2：golden 跑业务前的「世界指纹」前置校验（共用 tests/world/world_fingerprint.gd）。
# 拿 ext 的优先级在 WorldFingerprint.resolve_ext 里：host.world_ext()（host 有该方法时）→
# ClassDB.instantiate("DCWorldExt")；调用方已经手上有 ext 时（如 equivalence 测试）可直接传。
# 返回 true = 继续跑原来的流程（**原有断言与流程一行不改**）：
#   · 一致 → 计 1 次 PASS 后继续
#   · 拿不到 ext / 基线文件缺失 → 打印 SKIP reason=...，**不计失败**，继续跑业务
# 返回 false = 调用方应 _finish() 并立刻退出：
#   · 世界漂移 → 打印 DRIFT + 差异明细，并用本测试自己的 _expect 计一次 FAIL
#   · 指纹生成失败（rc != 0 / fallback）→ 同样计 FAIL（合法输入不该失败，不伪装成 SKIP）
func _world_fingerprint_precheck(host = null) -> bool:
	var result: Dictionary = WORLD_FINGERPRINT.precheck(host)
	var status := str(result.get("status", "skip"))
	if status == "ok":
		_expect("world fingerprint matches baseline", true)
		return true
	if status == "skip":
		print("[world-fingerprint] SKIP reason=%s" % str(result.get("reason", "?")))
		return true
	if status == "drift":
		print("[world-fingerprint] DRIFT seed=%d %dx%d（继续跑只会得到无法比对的经济 hash）"
				% [int(result.get("seed", -1)), int(result.get("w", -1)),
				int(result.get("h", -1))])
		print(WORLD_FINGERPRINT.format_report(result))
	else:
		print("[world-fingerprint] ERROR reason=%s" % str(result.get("reason", "?")))
	_expect("world fingerprint matches baseline", false)
	return false
