extends SceneTree

const Industry = preload("res://scripts/ui/components/dossier/industry_page.gd")
const History = preload("res://scripts/game/save_modules/history_state.gd")
const Reader = preload("res://scripts/game/save_container_reader.gd")
const Contract = preload("res://scripts/game/save_archive_contract.gd")
const CouncilText = preload("res://scripts/ui/council/council_text.gd")
var failures := 0

class Economy:
	extends RefCounted
	var eligible := true
	var cash := 50000
	var waiting := false
	func building_display_name(id: int) -> String:
		return "采集营地" if id == 7 else "狩猎营地"
	func good_display_name(id: int) -> String:
		return "木材" if id == 4 else "食物"
	func construction_quotes(handle: int, cell: int, ids: PackedInt32Array) -> Dictionary:
		if handle != 5 or cell != 12 or ids != PackedInt32Array([7]): return {}
		if waiting: return {"ok":false, "reason":"economy_read_view_pending"}
		return {"items":[{"eligible":eligible, "cash_required":cash, "reason_code":"missing"}]}
	func building_type_ids() -> PackedStringArray:
		return PackedStringArray(["", "", "", "", "", "", "", "council_test"])
	func construction_map_quotes(handle: int, id: StringName) -> Dictionary:
		if handle != 5 or id != &"council_test": return {}
		return {"ok":true, "cells":PackedInt32Array([12, 13, 14]), "eligible":PackedByteArray([1, 1, 1]),
			"cash_required":PackedInt64Array([40000, 20000, 10000])}

class Player:
	extends RefCounted
	var orders := []
	var _economy_facade: Economy
	func request_command(command: StringName, args: Dictionary) -> Dictionary:
		orders.append([command, args])
		return {"ok": true}

func _init() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	print("[PASS] " if value else "[FAIL] ", label)
	if not value: failures += 1

func _year_reader(player: Player) -> void:
	var wrong_dates := PackedInt32Array()
	var month := 1
	var day := 0
	for count in [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]:
		for date in range(1, count + 1):
			if WorldClock.date_text_for_day(day, 365) != "1年%d月%d日" % [month, date]: wrong_dates.append(day)
			day += 1
		month += 1
	check(wrong_dates.is_empty(), "every ordinary date has a distinct history label, errors " + str(wrong_dates))
	check(WorldClock.date_text_for_day(10, 10) == "2年1月1日" and WorldClock.date_text_for_day(1, 10) == "1年2月6日", "short calendars keep proportional dates")
	var target := {"key":"era", "reason":"locked"}
	var frame := {"met":3, "required":3, "era_hint":{"key":"tech", "current":5, "target":24, "missing":19}}
	var note := CouncilText.advice(player, target, frame)
	check(note.contains("还差 19 项") and not note.contains("已满足"), "mandatory research outranks the numeric quota")
	frame.era_hint = {"key":"buildings", "label":"高时代建筑占比", "text":"32% / 50%"}
	frame.met = 2
	check(CouncilText.advice(player, target, frame).contains("高时代建筑占比（32% / 50%）"), "share-based requirement stays a share")
	target.reason = "paused"
	frame.era_hint = {"key":"goods", "label":"木材", "missing":5250}
	frame.era_progress = 40
	note = CouncilText.advice(player, target, frame)
	check(note.contains("木材还缺 5.25") and note.contains("暂停") and note.contains("40%"), "procurement reports exact missing stock and pause")
	frame.era_hint = {"key":"reward", "text":"先领取上次奖励"}
	frame.reward_pending = true
	check(CouncilText.advice(player, target, frame) == "先领取上次奖励", "prior reward cannot masquerade as completed promotion")
	var fiscal := {"year_length":365, "cash":500000, "fiscal_report":{"sample":3, "collected":20000, "paid":5000},
		"budget_report":{"limit":10000}, "shortage":{"good":4, "percent":31}}
	note = CouncilText.advice(player, {"key":"money"}, fiscal)
	check(note.contains("税收实收 2.0") and note.contains("支出 0.5") and note.contains("采购日限额 1.0") and note.contains("木材约有 31%"), "separate receipts, expenses, limit and shortage")
	var counters := CouncilText.year_lines({"totals":{"build/reviewed":1, "demolish/removed":1}, "built":10, "demolished":5})
	check("竣工 10 座" in counters and "拆除 5 座" in counters and counters.size() == 4, "unit counts are distinct from order totals")
	var summary := {"year":0, "totals":{"build/reviewed":11}, "spent":110000}
	var state := {"year_length":24, "years":[summary, {"year":1, "totals":{"tax/settled":1}}], "records":[]}
	for id in range(1, 13):
		state.records.append({"id":id, "date":24 if id == 12 else id, "open":id == 11, "kind":"build", "status":"reviewed",
			"speaker":{}, "subject":7, "cell":12, "paid":10000, "major":false, "pinned":id == 4})
	var snapshot := state.duplicate(true)
	var report := CouncilText.year_review(player, state, 0)
	check(report.entries.size() == 10 and report.entries[0].id == 10 and report.entries[9].id == 1,
		"annual history excludes open decisions and the first day of the next year")
	check(report.summary.size() == 2 and report.summary[1].contains("11 件") and state == snapshot,
		"summary uses published totals including archived decisions and does not mutate the frame")
	check(CouncilText.year_review(player, state, 2).is_empty() and CouncilText.year_review(player, {}, 0).is_empty(),
		"no invented report for a year without known decisions or from a legacy save")
	var fold := preload("res://scripts/ui/council/council_year_review.gd").new()
	fold.setup(report, 280)
	root.add_child(fold)
	fold._toggle.pressed.emit()
	check(fold._notes.visible and fold._more.visible and fold._notes.has_node("Decision4") and not fold._notes.has_node("Decision2"),
		"expand one page of old decisions in a narrow report")
	fold._more.pressed.emit()
	var count := fold._notes.get_child_count()
	fold._toggle.pressed.emit()
	fold._toggle.pressed.emit()
	check(fold._notes.has_node("Decision1") and not fold._more.visible and fold._notes.get_child_count() == count,
		"the rest of the year is reachable and reopening does not duplicate it")
	fold.free()
	state.records.clear()
	var old := CouncilText.year_review(player, state, 1)
	check(old.entries.is_empty() and old.summary.size() == 1, "fully archived year shows only its totals")

func _run() -> void:
	var economy := Economy.new()
	var vm := EconomyDossierViewModel.new()
	vm.configure({"economy_facade":economy, "country_handle":5})
	vm.scope_cell = 12
	var quote := DossierInlinePolicy.evaluate_construction_sites(vm, 7)
	check(quote.get("ok", false) and quote.best_cell == 12 and quote.cash_cost == 5.0, "read items at the quoted cell")
	var page := Industry.new()
	var player := Player.new()
	player._economy_facade = economy
	_year_reader(player)
	var opportunity := {"kind":"expedition", "cell":14, "status":"available", "subject":-1, "open":false, "source_cell":7, "estimate":6}
	check(CouncilText.headline(opportunity).contains("地块 14 可询价") and CouncilText.headline(opportunity).contains("6 天")
		and CouncilText.details(player, opportunity).contains("从地块 7 出发"), "a new site has an origin, destination and quoted journey")
	check(not CouncilText.headline({"kind":"expedition", "cell":-1, "status":"available"}).contains("地块"),
		"a legacy opportunity without a site never invents a location")
	var removal := {"kind":"demolish", "subject":7, "status":"removed", "ordered_units":10, "accepted_units":5}
	check(CouncilText.details(player, removal).contains("计划拆除 10 座，实际拆除 5 座"), "show the actual partial demolition")
	var job := {"kind":"build", "subject":7, "status":"started", "ordered_units":10, "accepted_units":10, "due":27}
	var receipt := CouncilText.details(player, job)
	check(receipt.contains("开工 10 座") and receipt.contains("预计") and not receipt.contains("竣工 10 座"),
		"a dated estimate is not a completion")
	job.merge({"status":"operating", "completed_units":10, "first_output_day":28}, true)
	receipt = CouncilText.details(player, job)
	check(receipt.contains("竣工 10 座") and not receipt.contains("预计"), "only show delivery after confirmation")
	receipt = CouncilText.details(player, {"kind":"build", "subject":7, "status":"reviewed", "legacy_order":true, "first_output_day":28})
	check(receipt.contains("当地同业新增产能") and not receipt.contains("竣工"), "a legacy observation cannot prove delivery")
	receipt = CouncilText.details(player, {"kind":"build", "subject":7, "status":"rejected", "ordered_units":10, "accepted_units":0})
	check(receipt.contains("申请建造 10 座，未开工") and not receipt.contains("竣工"), "rejected order has no delivered units")
	var plans := {"speaker":{},
		"employment_plan":{"type":7, "seats":8, "quote":70000, "materials":0, "speaker":{}},
		"finance_plan":{"type":8, "seats":3, "quote":30000, "materials":0, "speaker":{}}}
	var advice := CouncilText.proposals(player, plans)
	check(advice.contains("按可增加的岗位比较，优先看采集营地") and advice.contains("按国库现金支出比较，优先看狩猎营地")
		and not advice.contains("顾问"), "vacant offices keep both reasons without inventing a speaker")
	plans.finance_plan = plans.employment_plan.duplicate(true)
	advice = CouncilText.proposals(player, plans)
	check(advice.contains("按可增加的岗位比较") and advice.contains("现金支出也最低") and advice.count("采集营地") == 1,
		"the same pick can meet both objectives without comparing prices twice")
	page._last_vm = vm
	page._player_controller = player
	page._selected_row = {"id":7, "stable_id":"council_test"}
	page._on_ignite_build_pressed()
	check(player.orders.is_empty() and page._armed_build_cell == 12, "a quote alone issues no command")
	economy.cash = 70000
	page._on_ignite_build_pressed()
	check(player.orders.is_empty() and page._armed_build_cost == 7.0, "a price change requires fresh confirmation")
	page._on_ignite_build_pressed()
	check(player.orders == [[PlayerController.COMMAND_CONSTRUCTION_BUILD, {"cell_idx":12,
		"building_id":&"council_test", "ownership_policy":&"treasury_sponsored_private"}]], "confirm passes cell and ownership")
	economy.eligible = false
	page._on_ignite_build_pressed()
	check(page._armed_build_cell == -1 and player.orders.size() == 1, "ineligible site cannot be armed")
	page.free()
	economy.waiting = true
	check(DossierInlinePolicy.evaluate_construction_sites(vm, 7).get("pending", false), "unpublished quote is distinct from ineligibility")
	vm.configure({"economy_facade":economy, "country_handle":5, "districts":{"ok":true,
		"districts":[{"district_id":3, "covered_cells":PackedInt32Array([12, 13])}]}})
	vm.scope_district = 3
	var sites := DossierInlinePolicy.evaluate_construction_sites(vm, 7)
	check(sites.get("best_cell") == 13 and sites.get("cash_cost") == 2.0 and sites.eligible_cells == PackedInt32Array([12, 13]),
		"batch quote from a cheaper outside cell does not override district selection")
	vm.scope_district = 99
	check(not DossierInlinePolicy.evaluate_construction_sites(vm, 7).ok, "vanished district cannot expand to the whole country")
	var history := History.new()
	check(history._decode_council({}).ok, "legacy missing section accepted")
	for version in [2, 3, 4]:
		check(history._decode_council({"pkad":var_to_bytes({"version":version, "birth_rule":1, "records":[]})}).ok,
			"known council version %d decoded" % version)
	for version in [3.0, 5, "3"]:
		check(not history._decode_council({"pkad":var_to_bytes({"version":version, "birth_rule":1, "records":[]})}).ok,
			"unknown or untyped council version refused")
	for invalid in [PackedByteArray(), var_to_bytes({}), var_to_bytes({"version":2, "records":[]}), var_to_bytes({"version":1, "records":2})]:
		check(not history._decode_council({"pkad":invalid}).ok, "present malformed section refused")
	var header := {"magic":"PKSV", "format_version":3, "provider_manifest":[], "sections":[{
		"id":"pkcn", "offset":0, "length":2, "uncompressed_length":2, "sha256":"a".repeat(64)}]}
	check(Reader.validate_header(header, 2).ok, "old table valid before adding provider")
	header.provider_manifest = [{"provider_id":"pkad", "schema_version":1, "sections":["pkad"]}]
	check(not Reader.validate_header(header, 2).ok, "declared provider with lost section refused")
	header.sections[0].id = "pkad"
	check(Reader.validate_header(header, 2).ok, "matching table and provider")
	header.provider_manifest[0].sections = ["pkcn"]
	check(not Reader.validate_header(header, 2).ok, "declared council must own exactly its section")
	header.provider_manifest = []
	check(not Reader.validate_header(header, 2).ok, "orphan section refused")
	var sections := {"pkad":{"version":2, "day":4, "serial":3}, "world_clock":{"current_day":5.2}, "simulation_runtime":{"committed_day":4},
		"player_view":{"country_panel_access":{"council_seen":2}}}
	var manifest := [{"provider_id":"pkad", "schema_version":2}]
	check(Contract.council_matches(manifest, sections), "same committed day despite fractional time")
	check(not Contract.council_matches([], sections), "new history cannot be a legacy save")
	sections.pkad.version = 1
	check(not Contract.council_matches(manifest, sections), "manifest and section version must agree")
	sections.pkad.version = 3
	check(not Contract.council_matches(manifest, sections), "v2 manifest cannot silently carry v3 receipts")
	manifest[0].schema_version = 3
	check(Contract.council_matches(manifest, sections), "v3 manifest matches construction receipt version")
	sections.pkad.version = 4
	check(not Contract.council_matches(manifest, sections), "v4 budget evidence does not fit a v3 manifest")
	manifest[0].schema_version = 4
	check(Contract.council_matches(manifest, sections), "v4 manifest matches budget evidence")
	sections.simulation_runtime.committed_day = 3
	check(not Contract.council_matches(manifest, sections), "future record refused")
	sections.simulation_runtime.committed_day = 5
	check(not Contract.council_matches(manifest, sections), "stale record refused")
	sections.simulation_runtime.committed_day = 4
	for seen in [-1, 1.25, "1", 4]:
		sections.player_view.country_panel_access.council_seen = seen
		check(not Contract.council_matches(manifest, sections), "invalid read position refused")
	sections.player_view.country_panel_access.clear()
	check(not Contract.council_matches(manifest, sections), "missing read position in a new player view refused")
	check(Contract.council_matches([], {"player_view":sections.player_view}), "old save has no read position")
	print("council routes: %d failures" % failures)
	quit(int(failures != 0))
