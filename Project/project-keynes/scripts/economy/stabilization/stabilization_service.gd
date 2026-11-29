extends Node
## 平准仓运行时服务：把纯规则接到真实市场的价格与国库物资上。
##
## 松耦合：只依赖 `economy_facade` 的市场读快照和 POD 命令入口，
## 不碰账本内部结构、不改价格公式、不碰国家/人口数据。
## 删掉本节点（或不在 player_game 里挂载），市场行为回到没有平准仓的状态。
##
## 分层：
##   `stabilization_rule.gd`  纯买卖规则
##   `stabilization_book.gd`  持仓/预算/腐烂账本
##   `stabilization_service.gd`（本文件）唯一碰世界：读价格、发 POD 命令
##   `stabilization_save_provider.gd` 只负责 pkb6 段

signal changed()
signal traded(cell: int, good_id: StringName, action: String, quantity: int)
signal failed(code: String, detail: String)

const Rule = preload("res://scripts/economy/stabilization/stabilization_rule.gd")
const Book = preload("res://scripts/economy/stabilization/stabilization_book.gd")

const SECTION_ID := "pkb6"
## POD opcode 12=国库→市场（卖出），13=市场→国库（买入）。
const OPCODE_COUNTRY_GOOD_TO_MARKET := 12
const OPCODE_MARKET_GOOD_TO_COUNTRY := 13
## POD 请求号独立号段，避免与其它生产者撞号。
const REQUEST_ID_BASE := 1 << 45
## 易腐商品默认每日损耗（基点）。只有配置了的商品才衰减。
const DEFAULT_DECAY_BP := 0

var _economy = null
var _country = null
var _controller = null
var _clock = null
var _bound := false

var _book: Dictionary = Book.empty_book()
var _day := -1
var _sequence := 1
## 监控点位：Array[{cell, good_id, capacity, budget, impact_cap, decay_bp}]
var _sites: Array = []
## good_id(String) -> good_idx，用于 POD 的 target_countries 字段。
var _good_index: Dictionary = {}

## 易腐配置：good_id -> 每日损耗基点。默认空（不腐烂）。
var decay_rates: Dictionary = {}


func bind(generator, player_controller, clock) -> void:
	if generator == null:
		return
	_economy = generator.get_economy_facade()
	_country = generator.get_country_facade()
	_controller = player_controller
	_clock = clock
	_bound = _economy != null and _country != null
	if not _bound:
		push_warning("[stabilization] 经济/国家门面不可用，平准仓休眠")
		return
	# 商品索引：POD 命令要用 good_idx 而不是字符串 id。
	var goods: PackedStringArray = _economy.good_ids()
	for i in goods.size():
		_good_index[String(goods[i])] = i
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null and _day < 0:
		_day = int(_clock.day_index())
	# 默认监控点位：玩家国的首都格 + 主粮。由 configure_sites 覆盖。
	if _sites.is_empty():
		_configure_default_sites()
	print("[stabilization] 就绪 sites=%d day=%d" % [_sites.size(), _day])


func is_ready() -> bool:
	return _bound and _sites.size() > 0


## 覆盖监控点位。每项 {cell, good_id, capacity?, budget?, impact_cap?}。
func configure_sites(sites: Array) -> void:
	_sites = sites.duplicate(true)


func _configure_default_sites() -> void:
	if _country == null or _controller == null:
		return
	var handle := 0
	if _controller.has_method("get_player_country_handle"):
		handle = int(_controller.get_player_country_handle())
	if handle == 0:
		return
	var snapshot: Dictionary = _country.snapshot(handle)
	var cells: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
	if cells.is_empty():
		return
	# 只盯本国首都格的主粮；其它点位由调用方按玩法显式配置。
	_sites.append({
		"cell": int(cells[0]), "good_id": "grain",
		"capacity": Book.DEFAULT_CAPACITY, "budget": Book.DEFAULT_BUDGET,
		"impact_cap": Book.DEFAULT_IMPACT_CAP,
	})
	_good_index["grain"] = 0 if not _good_index.has("grain") else int(_good_index["grain"])


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled:
		run_cycle(day_idx)


var enabled := true
var last_report: Dictionary = {}


## 跑一个周期：对每个点位读价格、决策、发命令、记腐烂。
func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	var report := {"ok": is_ready(), "day": day, "actions": [], "errors": []}
	if not enabled:
		last_report = report
		return report
	if not bool(report["ok"]):
		last_report = report
		return report
	for site_cfg in _sites:
		var cell := int(site_cfg.get("cell", -1))
		var good_id := StringName(site_cfg.get("good_id", ""))
		if cell < 0 or String(good_id).is_empty():
			continue
		var snap: Dictionary = _economy.market_cell_snapshot(cell)
		if not bool(snap.get("ok", false)):
			report["errors"].append({"cell": cell, "code": "snapshot"})
			continue
		var gi := int(_good_index.get(String(good_id), -1))
		if gi < 0:
			report["errors"].append({"cell": cell, "code": "good_missing"})
			continue
		# 易腐：先把上次持仓按配置衰减。
		var rate_bp := int(site_cfg.get("decay_bp", DEFAULT_DECAY_BP))
		if rate_bp > 0:
			Book.decay(_book, cell, good_id, 1, rate_bp)
		var prices: Array = snap.get("price", [])
		var ceilings: Array = snap.get("price_effective_ceiling", [])
		var stocks: Array = snap.get("stock", [])
		var modes: Array = snap.get("good_storage_modes", [])
		if gi >= prices.size() or gi >= ceilings.size() or gi >= stocks.size():
			report["errors"].append({"cell": cell, "code": "snapshot_short"})
			continue
		var entry := Book.site(_book, cell, good_id)
		Book.reset_budget(_book, cell, good_id, day, int(site_cfg.get("budget", Book.DEFAULT_BUDGET)))
		entry = Book.site(_book, cell, good_id)
		var view := {
			"price": int(prices[gi]), "ceiling": int(ceilings[gi]),
			"stock": int(stocks[gi]), "held": int(entry["held"]),
			"capacity": int(site_cfg.get("capacity", Book.DEFAULT_CAPACITY)),
			"budget_left": int(entry["budget"]) - int(entry["spent"]),
			"impact_cap": int(site_cfg.get("impact_cap", Book.DEFAULT_IMPACT_CAP)),
			# storage_mode 0=stock（可存），1=cycle_flow（不可存）。
			"storable": gi < modes.size() and int(modes[gi]) == 0,
		}
		var decision: Dictionary = Rule.decide(view)
		var action := String(decision.get("action", "none"))
		if action == "none":
			continue
		var qty := int(decision.get("quantity", 0))
		var unit := int(decision.get("unit_price", 0))
		var opcode := OPCODE_MARKET_GOOD_TO_COUNTRY if action == "buy" \
			else OPCODE_COUNTRY_GOOD_TO_MARKET
		var submitted := _submit(opcode, cell, gi, qty, day)
		if not bool(submitted.get("ok", false)):
			report["errors"].append({"cell": cell, "code": "pod_rejected"})
			failed.emit("pod_rejected", String(submitted.get("code", "")))
			continue
		var booked: Dictionary
		if action == "buy":
			booked = Book.buy(_book, cell, good_id, qty, unit, day)
		else:
			booked = Book.sell(_book, cell, good_id, qty, unit, day)
		if not bool(booked.get("ok", false)):
			report["errors"].append({"cell": cell, "code": str(booked.get("code", ""))})
			continue
		report["actions"].append({
			"cell": cell, "good_id": String(good_id), "action": action,
			"quantity": qty, "unit_price": unit,
		})
		traded.emit(cell, good_id, action, qty)
		changed.emit()
	last_report = report
	return report


## POD 命令：opcode 12/13 的字段映射见 economy_runtime_owned_bridge.cpp::command_from_pod。
##   target_cohorts -> target_handle（国家句柄）
##   target_cells   -> i32_0（市场格）
##   target_countries -> i32_1（商品索引）
##   payload0s      -> i64_0（数量）
func _submit(opcode: int, cell: int, good_idx: int, quantity: int, day: int) -> Dictionary:
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null or not world_ext.has_method("submit_economy_pod_commands"):
		return {"ok": false, "code": "pod_unavailable"}
	var handle := _player_handle()
	if handle == 0:
		return {"ok": false, "code": "player_handle_missing"}
	var request_id := REQUEST_ID_BASE + _sequence
	_sequence += 1
	var batch := {
		"request_ids": PackedInt64Array([request_id]),
		"opcodes": PackedInt32Array([opcode]),
		"payload0s": PackedInt64Array([quantity]),
		"target_cells": PackedInt32Array([cell]),
		"target_countries": PackedInt64Array([good_idx]),
		"target_cohorts": PackedInt64Array([handle]),
	}
	var result: Dictionary = world_ext.submit_economy_pod_commands(batch)
	if bool(result.get("ok", false)):
		result["request_id"] = request_id
	return result


func _player_handle() -> int:
	if _controller != null and _controller.has_method("get_player_country_handle"):
		return int(_controller.get_player_country_handle())
	return 0


## 只读快照。sites 显示监控点位（含持仓），not just账本里有记录的。
func status() -> Dictionary:
	var sites: Array = []
	for cfg in _sites:
		var cell := int(cfg.get("cell", -1))
		var good_id := StringName(cfg.get("good_id", ""))
		var entry := Book.site(_book, cell, good_id).duplicate(true)
		entry["capacity"] = int(cfg.get("capacity", Book.DEFAULT_CAPACITY))
		sites.append(entry)
	return {
		"ok": is_ready(), "day": _day, "sequence": _sequence,
		"sites": sites, "totals": (_book["totals"] as Dictionary).duplicate(true),
		"last_report": last_report.duplicate(true),
	}


func book_state() -> Dictionary:
	return Book.to_dict(_book)


func export_save() -> Dictionary:
	return {"schema": 1, "book": Book.to_dict(_book), "day": _day}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return _fail("pkb6_schema", "平准仓存档版本不受支持")
	var result: Dictionary = Book.from_dict(payload.get("book", {}))
	if not bool(result.get("ok", false)):
		return _fail("pkb6_book", "平准仓账本无法恢复")
	_book = result["book"]
	_day = int(payload.get("day", -1))
	changed.emit()
	return {"ok": true, "code": "ok"}


func _fail(code: String, detail: String) -> Dictionary:
	failed.emit(code, detail)
	return {"ok": false, "code": code, "message": detail}
