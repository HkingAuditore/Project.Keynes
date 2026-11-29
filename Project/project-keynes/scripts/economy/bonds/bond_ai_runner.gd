extends Node
## 国债 AI 调度层：让外国国家也参与发债，把国债从玩家工具变成世界机制。
##
## 松耦合：本节点只调用 `country_bonds` 的公开接口（ai_view / issue_for /
## settle_for / roll_matured_for / status_for）和 `bond_ai.decide()`，
## 不接触账本、不碰 POD、不读人口快照。删掉本文件、或不在 player_game 里
## 实例化它，玩家国债照常运行，存档里的 AI 债留在账本里只是不再有新动作。
##
## 触发频率：`_on_day_changed` 每天做 O(国家数) 的只读决策；真正付息交给
## `settle_for`（内部按到期日 O(1) 早退），发行按 `bond_ai` 的冷却期约束。

signal cycle_finished(report: Dictionary)

const Ai = preload("res://scripts/economy/bonds/bond_ai.gd")

var _service = null
var _country = null
var _clock = null
var _player_handle := 0
var _bound := false
## 显式注入的句柄；为空时从 generator 的国家起始点自动解析。
var _handles: Array = []
var enabled := true

## 最近一次周期的明细，给自检/调试用。
var last_report: Dictionary = {}


## service 是 country_bonds 实例；generator 用来解析国家句柄与门面。
## generator 为 null 时进入「注入模式」：句柄靠 set_handles 提供，供自检用。
func bind(service, generator, clock) -> void:
	if service == null:
		return
	_service = service
	_clock = clock
	if generator != null:
		_country = generator.get_country_facade()
		if _country == null:
			return
	if service.has_method("player_handle"):
		_player_handle = int(service.player_handle())
	if generator != null:
		_handles = _resolve_handles(generator)
	_bound = true
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null:
		_day = int(_clock.day_index())
	print("[bond-ai] 调度层就绪 外国=%d 玩家句柄=%d" % [_handles.size(), _player_handle])


var _day := -1


func is_ready() -> bool:
	return _bound and _service != null and _service.is_ready()


## 覆盖自动解析的句柄（自检里注入替身用）。
func set_handles(handles: Array) -> void:
	_handles = handles.duplicate(true)


func handles() -> Array:
	return _handles.duplicate(true)


func _resolve_handles(generator) -> Array:
	var out: Array = []
	# 用生成上下文里的国家起始格反查句柄：这是项目里唯一稳定的全量国家列表
	# （country report 只给数量，不给句柄）。
	var starts: Array = []
	if generator.has_method("get_gameplay_start_context"):
		starts = generator.get_gameplay_start_context().get("country_starts", [])
	elif generator.get("_gameplay_start_context") is Dictionary:
		starts = generator.get("_gameplay_start_context").get("country_starts", [])
	for start_value in starts:
		if not (start_value is Dictionary):
			continue
		var cell := int(start_value.get("cell", -1))
		if cell < 0:
			continue
		var handle := int(_country.cell_summary(cell).get("country_handle", 0))
		if handle == 0 or handle == _player_handle or out.has(handle):
			continue
		out.append(handle)
	return out


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled:
		run_cycle(day_idx)


## 跑一个完整周期。返回 {ok, day, issued[], settled[], rolled[], skipped[]}。
func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	var report := {
		"ok": is_ready(), "enabled": enabled, "day": day, "issued": [],
		"settled": [], "rolled": [], "skipped": [],
	}
	if not enabled:
		last_report = report
		cycle_finished.emit(report)
		return report
	if not bool(report["ok"]):
		last_report = report
		cycle_finished.emit(report)
		return report
	for handle in _handles:
		var h := int(handle)
		if h == 0 or h == _player_handle:
			continue
		# 付息与展期是账本按到期日早退的，每天都调没有额外成本。
		var settled: Dictionary = _service.settle_for(h, day)
		for event in settled.get("events", []):
			report["settled"].append({"handle": h, "event": event})
		var rolled: Dictionary = _service.roll_matured_for(h, day)
		for tranche_id in rolled.get("rolled", []):
			report["rolled"].append({"handle": h, "tranche": tranche_id})

		var view: Dictionary = _service.ai_view(h)
		if view.is_empty():
			report["skipped"].append({"handle": h, "reason": "no_view"})
			continue
		var decision: Dictionary = Ai.decide(view)
		var reason := String(decision.get("reason", ""))
		if String(decision.get("action", "")) != "issue":
			report["skipped"].append({"handle": h, "reason": reason})
			continue
		var principal := int(decision.get("principal", 0))
		var issued: Dictionary = _service.issue_for(h, principal)
		if bool(issued.get("ok", false)):
			report["issued"].append({
				"handle": h, "principal": int(issued.get("actual", 0)),
				"requested": principal, "reason": reason,
			})
		else:
			report["skipped"].append({
				"handle": h, "reason": String(issued.get("code", "issue_failed")),
			})
	last_report = report
	cycle_finished.emit(report)
	return report
