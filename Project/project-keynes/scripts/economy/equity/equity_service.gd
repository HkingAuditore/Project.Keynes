extends Node
## 家族商号凭证服务：唯一碰世界的一层。
##
## 读 family_snapshot 的 cash_claim/productive_asset_value/building_asset_value
## 作定价输入；认购/赎回走 POD opcode 1/9 在国库与家族 cohort 间转移现金；
## 分红走 opcode 1（国库→cohort），守恒、不造钱。
##
## 不 require 国债：rate_bp 默认 4%，有国债时可选注入读取器。
## 存档段 pkc1，与其它段隔离。删掉节点即关闭。

signal revalued(symbol_id: String, nav: int)
signal traded(symbol_id: String, holder: int, action: String, shares: int)
signal failed(code: String, detail: String)

const Book = preload("res://scripts/economy/equity/equity_book.gd")
const SaveProvider = preload("res://scripts/economy/equity/equity_save_provider.gd")

const SECTION_ID := "pkc1"
const OPCODE_TO_COHORT := 1
const OPCODE_FROM_COHORT := 9
const REQUEST_ID_BASE := 1 << 47

var _economy = null
var _country = null
var _controller = null
var _clock = null
var _bound := false
var _day := -1
var _sequence := 1
var _book: Dictionary = Book.empty_book()
## symbol_id -> family_handle（从家族列表自动注册）。
var _rate_reader: Callable = Callable()
var enabled := true
var last_report: Dictionary = {}


func bind(generator, player_controller, clock) -> void:
	if generator == null:
		return
	_economy = generator.get_economy_facade()
	_country = generator.get_country_facade()
	_controller = player_controller
	_clock = clock
	_bound = _economy != null and _country != null
	if not _bound:
		return
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null and _day < 0:
		_day = int(_clock.day_index())
	_register_families()
	print("[equity] 就绪 symbols=%d day=%d" % [( _book["symbols"] as Dictionary).size(), _day])


func is_ready() -> bool:
	return _bound


static func ensure_registered(save_service) -> Dictionary:
	return SaveProvider.ensure_registered(save_service)


func set_rate_reader(reader: Callable) -> void:
	_rate_reader = reader


func _register_families() -> void:
	var handle := 0
	if _controller != null and _controller.has_method("get_player_country_handle"):
		handle = int(_controller.get_player_country_handle())
	if handle == 0:
		return
	# 家族是按格查询的，首都格未必有家族；遍历前若干格收集，最多 6 个标的。
	var snap: Dictionary = _country.snapshot(handle)
	var cells: PackedInt32Array = snap.get("territory_cells", PackedInt32Array())
	if cells.is_empty():
		return
	var collected: Array = []
	var limit := mini(cells.size(), 24)
	for i in limit:
		var families: Dictionary = _economy.family_cell_snapshot(int(cells[i]), 0, 6)
		for h in families.get("family_handles", PackedInt64Array()):
			var handle_value := int(h)
			if handle_value != 0 and not collected.has(handle_value):
				collected.append(handle_value)
		if collected.size() >= Book.MAX_SYMBOLS:
			break
	for i in mini(collected.size(), Book.MAX_SYMBOLS):
		Book.register(_book, "fam%d" % i, int(collected[i]), maxi(0, _day))


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled:
		run_cycle(day_idx)


func _current_rate_bp() -> int:
	if _rate_reader.is_valid():
		return int(_rate_reader.call())
	return 0  # 0 → 定价规则用 BASE_RATE_BP


func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	var report := {"ok": is_ready(), "day": day, "revalued": [], "errors": []}
	if not enabled or not bool(report["ok"]):
		last_report = report
		return report
	# bind 时经济可能还没发布家族快照；此刻再试（零标的时）。
	if (_book["symbols"] as Dictionary).is_empty():
		_register_families()
	var rate := _current_rate_bp()
	for symbol_id in (_book["symbols"] as Dictionary).keys():
		var s: Dictionary = Book.symbol(_book, String(symbol_id))
		var fam: Dictionary = _economy.family_snapshot(int(s["family_handle"]))
		if not bool(fam.get("ok", false)):
			continue
		var asset := int(fam.get("cash_claim", 0)) + int(fam.get("productive_asset_value", 0)) \
			+ int(fam.get("building_asset_value", 0))
		var r: Dictionary = Book.revalue(_book, String(symbol_id), asset, day, rate, false)
		if String(r.get("code", "")) == "ok":
			report["revalued"].append({"symbol": symbol_id, "nav": int(r["nav"])})
			revalued.emit(String(symbol_id), int(r["nav"]))
	last_report = report
	return report


## 认购：国库现金 → 家族对应 cohort（opcode 1），账本记份额。
func subscribe(symbol_id: String, shares: int) -> Dictionary:
	if not is_ready():
		return _fail("not_ready", "凭证模块未就绪")
	var s: Dictionary = Book.symbol(_book, symbol_id)
	if s.is_empty():
		return _fail("symbol_missing", "没有这个标的")
	var r: Dictionary = Book.subscribe(_book, symbol_id, _player_handle(), shares)
	if not bool(r.get("ok", false)):
		return _fail(String(r.get("code", "")), "认购被账本拒绝")
	var pod: Dictionary = _submit(OPCODE_TO_COHORT, int(r["cost"]), int(s["family_handle"]))
	if not bool(pod.get("ok", false)):
		# 回滚账本。
		Book.redeem(_book, symbol_id, _player_handle(), shares, 10000)
		return _fail("pod_rejected", "认购转账被拒绝")
	traded.emit(symbol_id, _player_handle(), "subscribe", shares)
	return {"ok": true, "code": "ok", "cost": int(r["cost"])}


## 赎回：家族 cohort → 国库（opcode 9），折价由账本算。
func redeem(symbol_id: String, shares: int) -> Dictionary:
	if not is_ready():
		return _fail("not_ready", "凭证模块未就绪")
	var s: Dictionary = Book.symbol(_book, symbol_id)
	if s.is_empty():
		return _fail("symbol_missing", "没有这个标的")
	var r: Dictionary = Book.redeem(_book, symbol_id, _player_handle(), shares)
	if not bool(r.get("ok", false)):
		return _fail(String(r.get("code", "")), "赎回被账本拒绝")
	var pod: Dictionary = _submit(OPCODE_FROM_COHORT, int(r["value"]), int(s["family_handle"]))
	if not bool(pod.get("ok", false)):
		return _fail("pod_rejected", "赎回转账被拒绝")
	traded.emit(symbol_id, _player_handle(), "redeem", shares)
	return {"ok": true, "code": "ok", "value": int(r["value"])}


## 年度分红：按份额把现金从国库转给家族 cohort，守恒。
func pay_dividend(symbol_id: String, per_share: int) -> Dictionary:
	if not is_ready():
		return _fail("not_ready", "凭证模块未就绪")
	var s: Dictionary = Book.symbol(_book, symbol_id)
	if s.is_empty():
		return _fail("symbol_missing", "没有这个标的")
	var r: Dictionary = Book.dividend(_book, symbol_id, per_share, maxi(0, _day))
	var total := int(r["total"])
	if total > 0:
		var pod: Dictionary = _submit(OPCODE_TO_COHORT, total, int(s["family_handle"]))
		if not bool(pod.get("ok", false)):
			return _fail("pod_rejected", "分红转账被拒绝")
	return {"ok": true, "code": "ok", "total": total}


func _player_handle() -> int:
	if _controller != null and _controller.has_method("get_player_country_handle"):
		return int(_controller.get_player_country_handle())
	return 0


func _submit(opcode: int, amount: int, cohort_handle: int) -> Dictionary:
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null or not world_ext.has_method("submit_economy_pod_commands"):
		return {"ok": false, "code": "pod_unavailable"}
	if amount <= 0:
		return {"ok": true, "skipped": true}
	var request_id := REQUEST_ID_BASE + _sequence
	_sequence += 1
	var batch := {
		"request_ids": PackedInt64Array([request_id]),
		"opcodes": PackedInt32Array([opcode]),
		"payload0s": PackedInt64Array([amount]),
		"target_cohorts": PackedInt64Array([cohort_handle]),
		"payload1s": PackedInt64Array([_player_handle()]),
	}
	var result: Dictionary = world_ext.submit_economy_pod_commands(batch)
	if bool(result.get("ok", false)):
		result["request_id"] = request_id
	return result


func status() -> Dictionary:
	var symbols: Array = []
	for id in (_book["symbols"] as Dictionary).keys():
		var s: Dictionary = Book.symbol(_book, String(id)).duplicate(true)
		s["shares_held"] = Book.shares_of(_book, String(id), _player_handle())
		symbols.append(s)
	return {"ok": is_ready(), "day": _day, "sequence": _sequence,
		"symbols": symbols, "total_dividends": int(_book["total_dividends"]),
		"last_report": last_report.duplicate(true)}


func book_state() -> Dictionary:
	return Book.to_dict(_book)


func export_save() -> Dictionary:
	return {"schema": 1, "book": Book.to_dict(_book), "day": _day}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return _fail("pkc1_schema", "凭证存档版本不受支持")
	var result: Dictionary = Book.from_dict(payload.get("book", {}))
	if not bool(result.get("ok", false)):
		return _fail("pkc1_book", "凭证账本无法恢复")
	_book = result["book"]
	_day = int(payload.get("day", -1))
	return {"ok": true, "code": "ok"}


func _fail(code: String, detail: String) -> Dictionary:
	failed.emit(code, detail)
	return {"ok": false, "code": code, "message": detail}
