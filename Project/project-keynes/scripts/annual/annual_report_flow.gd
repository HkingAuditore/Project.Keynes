extends RefCounted
class_name AnnualReportFlow

const ViewModel = preload("res://scripts/ui/annual_report_view_model.gd")
const ScribeScript = preload("res://scripts/annual/annual_chronicle_scribe.gd")
var _controller
var _host
var _ui
var _scribe = null
var _waiting_key := ""
var _waiting_model := {}
var _queued: int = 0
var _report_id: int = 0
var _open: bool = false
var _history_offset: int = 0
var _catalogs: Dictionary = {}
var _reopen_pending: bool = false
var _viewed: Array[int] = []
var _confirmation_error := ""
var _popups_suppressed: bool = false
func configure(controller, host, ui) -> void:
	_controller = controller
	_host = host
	_ui = ui
	if _host != null and _host.has_signal("annual_report_ready"):
		_host.annual_report_ready.connect(queue_report)
	if _ui != null and _ui.has_signal("annual_history_requested"):
		_ui.annual_history_requested.connect(request_history)
		_ui.annual_report_closed.connect(_on_closed)
		_ui.annual_report_selected.connect(_select_report)
		_ui.annual_history_page_requested.connect(_load_history)
	if _ui != null and _ui.has_signal("annual_report_workspace_available"):
		# Present after Godot finishes mounting or showing the workspace.
		_ui.annual_report_workspace_available.connect(try_present, CONNECT_DEFERRED)
	_ensure_scribe()


## 年报润色需要一个能 add_child 的宿主，而 PlayerController 上已经挂着叙事用的
## NarrativeAiClient。复用它，不再建第二个客户端——凭据、endpoint 归一化、超时全在那一份里。
## 客户端由叙事运行时配置，可能晚于年报流程；所以每次用前再试一次，不在 configure 里一次定生死。
func _ensure_scribe() -> void:
	if _scribe != null:
		return
	if _controller == null or not (_controller is Node):
		return
	var client = null
	# 用 get() 而不是 `in`：属性不存在时两者都返回空，但 get() 不会因为
	# 属性名写错而在运行时抛「Invalid get index」之外的东西，读起来也更直白。
	client = _controller.get("_narrative_ai_client")
	if client == null:
		return
	var node = ScribeScript.new()
	node.name = "AnnualChronicleScribe"
	_controller.add_child(node)
	node.configure(client)
	node.finished.connect(_on_polished)
	_scribe = node

func is_open() -> bool:
	return _open

func set_popups_suppressed(value: bool) -> void:
	if value == _popups_suppressed:
		return
	_popups_suppressed = value
	if value and _open:
		_open = false
		_viewed.clear()
		_waiting_key = ""
		_waiting_model = {}
		_ui.close_annual_report()


func queue_report(id: int) -> void:
	_queued = id
	try_present()
	if _queued == id and not _open and not _popups_suppressed:
		_prewarm_polish(id)


func _prewarm_polish(id: int) -> void:
	_ensure_scribe()
	if _scribe == null or id <= 0 or _host == null:
		return
	if not _scribe.enabled():
		return
	if not _host.has_method("annual_report_snapshot") \
			or not _host.has_method("annual_report_catalogs"):
		return
	var report: Dictionary = _host.annual_report_snapshot(id)
	if not bool(report.get("ok", false)):
		return
	var previous: Dictionary = _host.annual_report_snapshot(id - 1) if id > 1 else {}
	var model := ViewModel.build(report, previous, _host.annual_report_catalogs())
	if _scribe.cached(model).is_empty():
		_scribe.request(model)

func _confirmation_reason() -> String:
	return String(_controller.player_confirmation_reason())


func try_present() -> void:
	if _popups_suppressed:
		return
	if _host == null or _ui == null or _open:
		return
	if _ui.has_method("can_open_annual_report") and not _ui.can_open_annual_report():
		return
	var reason := _confirmation_reason()
	if not reason.is_empty() and reason != "annual_report_confirmation_required":
		return
	if _reopen_pending:
		if not bool(_host.annual_report_status().get("ok", false)):
			return
		_show(_report_id, false)
	elif _queued > 0 and reason == "annual_report_confirmation_required":
		var id := _queued
		_queued = 0
		_show(id, true)


func request_history() -> void:
	if _host == null:
		return
	var reason := _confirmation_reason()
	if not reason.is_empty() and reason != "annual_report_confirmation_required":
		return
	var history: Dictionary = _host.annual_report_history(0, 64)
	var rows: Array = history.get("reports", [])
	var id: int = int(rows[0].get("id", 0)) if not rows.is_empty() else 0
	_show(id, false)


func _show(id: int, ceremonial: bool) -> void:
	_open = true
	_report_id = id
	_history_offset = 0
	_select_report(id, ceremonial)
	if _open:
		_load_history(0)


func _select_report(id: int, ceremonial: bool = false) -> void:
	_report_id = id
	var report: Dictionary = _host.annual_report_snapshot(id) if id > 0 else {}
	var previous: Dictionary = _host.annual_report_snapshot(id - 1) if id > 1 else {}
	# 目录里现在带「这一矿种认出来了没有」，而认矿会跨年发生 —— 缓存住就会在
	# 第一次开卷那一刻把资源栏永久钉死。这里不是热路径（开卷一次、换年一次），
	# 每次重取。
	_catalogs = _host.annual_report_catalogs()
	var model: Dictionary = ViewModel.build(report, previous, _catalogs)
	if not _confirmation_error.is_empty():
		model["confirmation_error"] = _confirmation_error
	_waiting_key = ""
	_waiting_model = {}
	_ensure_scribe()
	if model.available and _scribe != null and _scribe.enabled():
		var cached: Dictionary = _scribe.cached(model)
		if cached.is_empty():
			_waiting_key = ScribeScript.cache_key(model)
			_waiting_model = model
			var pending := {"id": id, "year": model.year, "country_name": model.country_name,
				"era_name": model.era_name, "art_path": model.art_path, "available": false,
				"title": model.title, "waiting": true, "chapters": [{"title":"报告编撰中……", "number":1}]}
			_present(pending, false)
			if _open:
				_scribe.request(model)
			return
		ViewModel.apply_body(model, cached)
	_present(model, ceremonial)


func _on_polished(key: String, body: Dictionary) -> void:
	if not _open or key != _waiting_key:
		return
	var model := _waiting_model
	_waiting_model = {}
	_waiting_key = ""
	if not body.is_empty() and _scribe.enabled():
		ViewModel.apply_body(model, body)
	_present(model, false)
	if _open:
		_load_history(_history_offset)


func _present(model: Dictionary, ceremonial: bool) -> void:
	var id := int(model.get("id", 0))
	_ui.show_annual_report(model, ceremonial)
	if _ui.has_method("is_annual_report_open") and not bool(_ui.is_annual_report_open()):
		push_error("[annual] report workspace failed to open for id=%d" % id)
		_open = false
		_reopen_pending = true
		return
	_reopen_pending = false
	if (model.available or model.get("waiting", false)) and not _viewed.has(id):
		_viewed.append(id)


func _load_history(offset: int) -> void:
	_history_offset = maxi(0, offset)
	var history: Dictionary = _host.annual_report_history(_history_offset, 64)
	var rows: Array = history.get("reports", [])
	_ui.set_annual_history(rows, _history_offset, rows.size() == 64)

func _on_closed(_id: int) -> void:
	if not _open:
		return
	_open = false
	_waiting_key = ""
	_waiting_model = {}
	# Closing after browsing history also acknowledges the annual report the
	# player actually opened first, rather than reopening it immediately.
	var unconfirmed: Array[int] = []
	_confirmation_error = ""
	for viewed_id in _viewed:
		var receipt: Dictionary = _host.mark_annual_report_presented(viewed_id)
		if bool(receipt.get("admitted", false)):
			if viewed_id == _queued:
				_queued = 0
		else:
			unconfirmed.append(viewed_id)
			_confirmation_error = {
				"annual_report_reward_pending": "年报奖励尚未结算，暂时无法确认。",
				"annual_report_not_found": "这份年报尚未准备好。",
			}.get(receipt.get("code", ""), "年报暂时无法确认。")
	_viewed = unconfirmed
	if not unconfirmed.is_empty():
		_report_id = unconfirmed[0]
		_reopen_pending = true


func capture() -> Dictionary:
	return {"open": _open or _reopen_pending, "report_id": _report_id,
		"viewed": _viewed.duplicate()}


func restore(state: Dictionary) -> void:
	_waiting_key = ""
	_waiting_model = {}
	_open = false
	_confirmation_error = ""
	_report_id = int(state.get("report_id", 0))
	_viewed.clear()
	for id in state.get("viewed", []):
		_viewed.append(int(id))
	_reopen_pending = bool(state.get("open", false))
