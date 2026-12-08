extends Node
## 事件调度服务：按 30 日判定、从标签服务读标签、按难度门控、发事件信号。
##
## 松耦合：只读 country_tag_service 的标签（可选，缺失则用空标签走兜底分支），
## 只发事件信号 + 后果 ID 列表；真正的 effect / 命令由消费者订阅处理。
## 事件不直接扣国库、不改模拟状态。删掉节点即无事件。
##
## 存档段 pkd1：难度档 + RNG 状态 + 事件日志；纯状态，零原生改动。

signal event_fired(event: Dictionary)
signal difficulty_changed(difficulty: String)

const Rules = preload("res://scripts/economy/events/event_rules.gd")
const SaveProvider = preload("res://scripts/economy/events/event_save_provider.gd")

const SECTION_ID := "pkd1"
static var VALID_DIFFICULTIES := PackedStringArray(["ease", "normal", "hard"])

var _clock = null
var _tag_service = null
var _bound := false
var _day := -1
var _difficulty := "normal"
var _rng_state := 20261129
var _history: Array = []
var enabled := true


func bind(clock, tags_service = null) -> void:
	_clock = clock
	_tag_service = tags_service
	_bound = true
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null:
		_day = int(_clock.day_index())


func is_ready() -> bool:
	return _bound


static func ensure_registered(save_service) -> Dictionary:
	return SaveProvider.ensure_registered(save_service)


func set_difficulty(value: String) -> Dictionary:
	if not VALID_DIFFICULTIES.has(value):
		return {"ok": false, "code": "invalid_difficulty"}
	if value == _difficulty:
		return {"ok": true, "code": "ok"}
	_difficulty = value
	difficulty_changed.emit(value)
	return {"ok": true, "code": "ok"}


func difficulty() -> String:
	return _difficulty


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled and day_idx > 0 and day_idx % Rules.CHECK_DAYS == 0:
		run_cycle(day_idx)


## 跑一次事件判定。返回事件字典或空（未触发）。
func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	if not enabled:
		return {}
	_rng_state = Rules.next_random(_rng_state)
	if not Rules.should_trigger(_rng_state, _difficulty):
		return {}
	var root := Rules.pick_root(_rng_state)
	# 从标签服务读第一国的标签（事件按国家触发；此处取首个有标签的国家）。
	var tags := PackedStringArray()
	var handle := 0
	if _tag_service != null and _tag_service.is_ready():
		for h in _tag_service.handles():
			var t: PackedStringArray = _tag_service.country_tags(int(h))
			if not t.is_empty():
				handle = int(h)
				tags = t
				break
	var effects: Array = Rules.resolve_branch(root, tags)
	var event := {
		"id": String(root.get("id", "")), "name": String(root.get("name", "")),
		"handle": handle, "day": day,
		"effects": effects, "severity": Rules.severity(_difficulty),
		"difficulty": _difficulty,
	}
	_history.append(event)
	if _history.size() > 64:
		_history.pop_front()
	event_fired.emit(event)
	return event


func history() -> Array:
	return _history.duplicate(true)


func status() -> Dictionary:
	return {"ok": is_ready(), "day": _day, "difficulty": _difficulty,
		"rng_state": _rng_state, "events": _history.size(), "enabled": enabled}


func export_save() -> Dictionary:
	return {"schema": 1, "difficulty": _difficulty, "rng_state": _rng_state,
		"history": _history.duplicate(true)}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return {"ok": false, "code": "pkd1_schema"}
	var difficulty := String(payload.get("difficulty", "normal"))
	if not VALID_DIFFICULTIES.has(difficulty):
		return {"ok": false, "code": "pkd1_difficulty"}
	_difficulty = difficulty
	_rng_state = int(payload.get("rng_state", 20261129))
	_history = (payload.get("history", []) as Array).duplicate(true)
	return {"ok": true, "code": "ok"}
