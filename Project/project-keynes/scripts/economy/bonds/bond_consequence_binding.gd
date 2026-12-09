extends Node

## 国债违约的真实后果：把账本 default 事件接进游戏原生 ModifierFacade。
##
## 设计约束：
## - 不新增存档段。modifier 行由原生 PKCM 承载，读档后仍在；本节点只做
##   幂等施加、还清后撤销、以及面向 UI / 探针的只读 status()。
## - 不碰账本和 POD 命令路径，纯观察者。facade 不可用时优雅退化。
## - 惩罚定义来自原生 modifier 目录 country.sovereign_default_penalty：
##   产出 ×0.9、贸易容量 ×0.85、全民满意度 -1000bp（-10 点），360 天。

const PENALTY_KEY := &"country.sovereign_default_penalty"
const SOURCE_TYPE := 0x424F4E44  # 'BOND'
const COUNTRY_DOMAIN := 1
const ENTITY_SCOPE := 2
const Q16_ONE := 65536
const PRODUCER_ID := 192
const PENALTY_DAYS := 360

var _modifier_facade = null
var _bonds: Node = null
var _clock = null
var _country_handle := 0
var _rows: PackedInt64Array = PackedInt64Array()
var _last_default_day := -1
var _applied_count := 0
var _cleared_count := 0
var _last_reason := ""


func configure(modifier_facade, bonds: Node, country_handle: int, clock = null) -> void:
	_modifier_facade = modifier_facade
	_bonds = bonds
	_country_handle = country_handle
	_clock = clock
	if _bonds != null and not _bonds.settled.is_connected(_on_settled):
		_bonds.settled.connect(_on_settled)
	_refresh_rows()


func _facade_ready() -> bool:
	return _modifier_facade != null \
		and _modifier_facade.has_method("queue_apply") \
		and bool(_modifier_facade.is_configured()) \
		and _country_handle > 0


func _today() -> int:
	if _clock != null and _clock.has_method("day_index"):
		return int(_clock.day_index())
	return -1


func _on_settled(event: Dictionary) -> void:
	if String(event.get("kind", "")) == "default":
		apply_penalty()
		return
	# 付息成功且本金已清：立刻撤销违约 debuff，给玩家明确的正反馈。
	if _bonds != null and _bonds.has_method("status"):
		var st: Dictionary = _bonds.status()
		if int(st.get("outstanding", 0)) <= 0:
			clear_penalty()


## 违约时施加惩罚。UniqueSource + max_stacks=1 保证同一来源只有一行，
## 再次违约只会把同一行刷新到新的 360 天，不会叠出无限 debuff。
func apply_penalty() -> bool:
	if not _facade_ready():
		_last_reason = "modifier_runtime_unavailable"
		return false
	var request_id: int = _modifier_facade.queue_apply(
		PENALTY_KEY,
		{"domain": COUNTRY_DOMAIN, "scope": ENTITY_SCOPE,
			"entity_handle": _country_handle},
		{"type": SOURCE_TYPE, "id": _country_handle},
		PENALTY_DAYS, 1, _today(), PRODUCER_ID, Q16_ONE)
	if request_id <= 0:
		_last_reason = "modifier_enqueue_rejected"
		return false
	_last_default_day = _today()
	_applied_count += 1
	_last_reason = ""
	return true


## 撤销本模块持有的全部违约行（按 source type，不按 definition key，
## 避免定义改名后旧行残留）。返回实际入队的撤销命令数。
func clear_penalty() -> int:
	if not _facade_ready():
		return 0
	var listed: Dictionary = _modifier_facade.list_for_target(
		COUNTRY_DOMAIN, _country_handle, &"")
	var handles := PackedInt64Array(listed.get("handles", PackedInt64Array()))
	var source_types := PackedInt64Array(listed.get("source_types", PackedInt64Array()))
	var removed := 0
	for index in range(handles.size()):
		if index >= source_types.size():
			break
		if int(source_types[index]) != SOURCE_TYPE:
			continue
		if _modifier_facade.queue_remove(int(handles[index]), COUNTRY_DOMAIN,
				_today(), PRODUCER_ID) > 0:
			removed += 1
	if removed > 0:
		_cleared_count += removed
		_rows = PackedInt64Array()
	return removed


func _refresh_rows() -> void:
	if not _facade_ready():
		_rows = PackedInt64Array()
		return
	var listed: Dictionary = _modifier_facade.list_for_target(
		COUNTRY_DOMAIN, _country_handle, &"")
	var handles := PackedInt64Array(listed.get("handles", PackedInt64Array()))
	var source_types := PackedInt64Array(listed.get("source_types", PackedInt64Array()))
	var kept := PackedInt64Array()
	for index in range(handles.size()):
		if index < source_types.size() \
				and int(source_types[index]) == SOURCE_TYPE:
			kept.append(int(handles[index]))
	_rows = kept


func status() -> Dictionary:
	_refresh_rows()
	var remaining := -1
	if _last_default_day >= 0:
		var now := _today()
		if now >= _last_default_day:
			remaining = maxi(0, PENALTY_DAYS - (now - _last_default_day))
	return {
		"ok": _facade_ready(),
		"active": _rows.size() > 0,
		"rows": _rows.size(),
		"last_default_day": _last_default_day,
		"days_left": remaining,
		"applied": _applied_count,
		"cleared": _cleared_count,
		"reason": _last_reason,
	}
