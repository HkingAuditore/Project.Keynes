class_name NarrativeEventFlow
extends RefCounted

## Presents the executor's published offer and committed outcome.

signal offer_changed(offer: Dictionary)
signal event_resolved(record: Dictionary)

var _controller = null
var _ui_manager = null
var _service = null
var _ai_client = null

var _locked: bool = false
var _active_offer_id: int = 0
var _active_offer_generation: int = 0
var _outcome_record: Dictionary = {}
var _pending_image_request_offer_id: int = 0
var _settling_offer_id: int = 0
## 在议和窗口内直接答复或还价时静默消费对应来使事件，避免重复弹出事件结果框。
var _silent_offer_id: int = 0
## 后台发布的弹窗设置：GM 隐藏事件界面时，地图提示也一并收起。
var _popups_suppressed: bool = false

## 常规事件不再自动弹窗、不停表，只在地图浮出提示气泡由玩家点击展开；
## 但后台要求强制停表等待玩家处理的事件（武装叛乱危机、宣战通报、强制外交和议/参战请求等）
## 仍须强制弹窗并清掉地图提示，与 C++ RuntimeNarrative::is_mandatory_offer 保持一致。


static func _dict_bool(dict: Dictionary, key: String) -> bool:
	var value: Variant = dict.get(key, false)
	return value != null and bool(value)


static func is_war_declaration_offer(offer: Dictionary) -> bool:
	if offer.is_empty():
		return false
	if _dict_bool(offer, "war_declaration_offer"):
		return true
	if String(offer.get("event_id", "")) == "military.war_declared.player_defender":
		return true
	var meta = offer.get("meta", {})
	return meta is Dictionary and String(meta.get("kind", "")) == "war_declared"


const _DIPLO_PROPOSE_PEACE := 5
const _DIPLO_PROPOSE_CALL_TO_ARMS := 6


static func is_mandatory_offer(offer: Dictionary) -> bool:
	if offer.is_empty():
		return false
	if _dict_bool(offer, "rebellion_offer") or is_war_declaration_offer(offer):
		return true
	var meta = offer.get("meta", {})
	if not (meta is Dictionary):
		return false
	var kind := String(meta.get("kind", ""))
	if kind == "diplomacy":
		if meta.has("proposal_kind"):
			var pk := int(meta.get("proposal_kind", 0))
			return pk == _DIPLO_PROPOSE_PEACE or pk == _DIPLO_PROPOSE_CALL_TO_ARMS
		return _dict_bool(meta, "mandatory")
	return kind == "rebellion_crisis" or kind == "war_declared"


func configure(controller, _runtime_host, _clock, ui_manager, service, ai_client = null) -> void:
	_controller = controller
	_ui_manager = ui_manager
	_service = service
	_ai_client = ai_client

	if _service != null:
		if _service.has_signal("offer_ready"):
			var cb_ready := Callable(self, "_on_service_offer_ready")
			if not _service.offer_ready.is_connected(cb_ready):
				_service.offer_ready.connect(cb_ready)
		if _service.has_signal("offer_changed"):
			var cb_changed := Callable(self, "_on_service_offer_changed")
			if not _service.offer_changed.is_connected(cb_changed):
				_service.offer_changed.connect(cb_changed)
		if _service.has_signal("choice_resolved"):
			var cb_resolved := Callable(self, "_on_service_choice_resolved")
			if not _service.choice_resolved.is_connected(cb_resolved):
				_service.choice_resolved.connect(cb_resolved)

	if _ui_manager != null:
		if _ui_manager.has_signal("narrative_event_option_selected"):
			var cb_opt := Callable(self, "on_option_chosen")
			if not _ui_manager.narrative_event_option_selected.is_connected(cb_opt):
				_ui_manager.narrative_event_option_selected.connect(cb_opt)
		if _ui_manager.has_signal("narrative_event_outcome_acknowledged"):
			var cb_ack := Callable(self, "on_outcome_acknowledged")
			if not _ui_manager.narrative_event_outcome_acknowledged.is_connected(cb_ack):
				_ui_manager.narrative_event_outcome_acknowledged.connect(cb_ack)


func set_service(service) -> void:
	_service = service


func set_ai_client(ai_client) -> void:
	_ai_client = ai_client


func set_popups_suppressed(value: bool) -> void:
	_popups_suppressed = value


func is_locked() -> bool:
	return _locked


func is_open() -> bool:
	return _locked


## 玩家点击地图提示后展开事件面板。
func open_from_marker(marker: Dictionary) -> void:
	if marker.is_empty() or _popups_suppressed or _settling_offer_id != 0 or not _outcome_record.is_empty():
		return
	# 暂停时可能已有新发布帧，气泡只用于核对身份，面板使用最新内容。
	if _service != null and _service.has_method("refresh_offer"):
		_service.refresh_offer()
	var offer := _resolve_active_offer()
	var offer_id := int(offer.get("offer_id", 0))
	var offer_generation := int(offer.get("offer_generation", offer.get("generation", 1)))
	if offer.is_empty() or offer_id != int(marker.get("offer_id", 0)) \
			or offer_generation != int(marker.get("offer_generation", marker.get("generation", 1))) \
			or is_mandatory_offer(offer):
		try_present()
		return
	_locked = true
	_active_offer_id = offer_id
	_active_offer_generation = offer_generation
	if _ui_manager != null and _ui_manager.has_method("show_narrative_event_offer"):
		_ui_manager.show_narrative_event_offer(offer)
		_maybe_request_ai_illustration(offer)


func _resolve_active_offer() -> Dictionary:
	if _service == null:
		return {}
	var offer: Dictionary = {}
	if _service.has_method("active_offer"):
		var raw = _service.active_offer()
		if raw is Dictionary:
			offer = raw
	if offer.is_empty():
		return {}
	var status := String(offer.get("status", "OPEN"))
	if status != "OPEN" and status != "ACTIVE" and int(offer.get("offer_id", 0)) <= 0:
		return {}
	if int(offer.get("offer_id", 0)) <= 0 and String(offer.get("event_id", "")).is_empty():
		return {}
	return offer


var _presenting := false
var _choosing := false


func try_present() -> void:
	if _presenting or _choosing:
		return
	_presenting = true
	_try_present_impl()
	_presenting = false


func _try_present_impl() -> void:
	if _service == null or _settling_offer_id != 0:
		return
	if _popups_suppressed:
		_withdraw_offer()
		return
	if not _outcome_record.is_empty():
		if not _locked or not _ui_manager.is_narrative_event_modal_open():
			_locked = true
			_ui_manager.show_narrative_event_outcome({"record": _outcome_record})
		return

	var offer := _resolve_active_offer()
	if offer.is_empty():
		_withdraw_offer()
		return
	var offer_id := int(offer.get("offer_id", 1))
	var offer_gen := int(offer.get("offer_generation", offer.get("generation", 1)))
	var changed := offer_id != _active_offer_id or offer_gen != _active_offer_generation
	_active_offer_id = offer_id
	_active_offer_generation = offer_gen

	if is_mandatory_offer(offer):
		if changed:
			offer_changed.emit({})
		if is_war_declaration_offer(offer) and _ui_manager != null \
				and _ui_manager.has_method("show_war_declaration_defender"):
			var banner_open: bool = _ui_manager.has_method("is_war_declaration_banner_open") \
				and bool(_ui_manager.is_war_declaration_banner_open())
			if changed or not _locked or not banner_open:
				_locked = true
				_ui_manager.show_war_declaration_defender(offer)
			return
		if changed or not _locked or _ui_manager == null or not _ui_manager.is_narrative_event_modal_open():
			_locked = true
			if _ui_manager != null and _ui_manager.has_method("show_narrative_event_offer"):
				_ui_manager.show_narrative_event_offer(offer)
				_maybe_request_ai_illustration(offer)
		return

	# 常规待处理事件只以地图提示气泡发布，不再自动弹窗；展开由玩家点击气泡触发。
	if changed:
		if _locked:
			if _ui_manager != null and _ui_manager.has_method("close_narrative_event_offer"):
				_ui_manager.close_narrative_event_offer()
			_locked = false
		offer_changed.emit(offer)


## 事件已解决、过期或被 GM 隐藏：收起面板与地图提示。
func _withdraw_offer() -> void:
	if _locked:
		if _ui_manager != null and _ui_manager.has_method("close_narrative_event_offer"):
			_ui_manager.close_narrative_event_offer()
		if _ui_manager != null and _ui_manager.has_method("close_war_declaration_banner"):
			_ui_manager.close_war_declaration_banner()
		_locked = false
	if _active_offer_id == 0 and _active_offer_generation == 0:
		return
	_active_offer_id = 0
	_active_offer_generation = 0
	offer_changed.emit({})


func _maybe_request_ai_illustration(offer: Dictionary) -> void:
	if _ai_client == null or _ui_manager == null:
		return
	var offer_id := int(offer.get("offer_id", 0))
	if offer_id <= 0 or offer_id == _pending_image_request_offer_id:
		return
	var image_path := String(offer.get("image_path", "")).strip_edges()
	if not image_path.is_empty() and (ResourceLoader.exists(image_path) or FileAccess.file_exists(image_path)):
		return
	var visual_prompt := String(offer.get("ai_visual_prompt", "")).strip_edges()
	var event_id := String(offer.get("event_id", "")).strip_edges()
	if visual_prompt.is_empty():
		return
	if _ai_client.has_method("request_event_illustration"):
		_pending_image_request_offer_id = offer_id
		_ai_client.request_event_illustration(event_id, visual_prompt, func(result: Dictionary) -> void:
			if int(_active_offer_id) != offer_id or not _locked:
				return
			var tex: Texture2D = result.get("texture", null) as Texture2D
			if tex != null and _ui_manager != null and _ui_manager.has_method("set_narrative_event_illustration"):
				_ui_manager.set_narrative_event_illustration(tex)
		)


func on_option_chosen(offer_id: int, offer_generation: int, option_index: int) -> Dictionary:
	if _choosing or _settling_offer_id != 0 or not _outcome_record.is_empty():
		return {"ok": false, "code": "narrative_choice_already_pending"}
	_choosing = true
	var result: Dictionary = {}
	if _controller != null and _controller.has_method("request_command"):
		result = _controller.request_command(&"narrative.choose", {
			"offer_id": offer_id,
			"offer_generation": offer_generation,
			"option_index": option_index,
		})

	_choosing = false
	if not bool(result.get("ok", false)):
		if result.get("code") == "narrative_offer_mismatch":
			try_present()
			if not _locked or offer_id != _active_offer_id or offer_generation != _active_offer_generation:
				return result
			result["message"] = "暂时无法提交选择，请重新打开事件。"
		var err_msg := String(result.get("message", result.get("reason", "操作未生效，请重试。")))
		if _ui_manager != null and _ui_manager.has_method("show_narrative_event_error"):
			_ui_manager.show_narrative_event_error(err_msg)
		return result

	_settling_offer_id = offer_id
	_withdraw_offer()
	return result


## 跳转到议和窗口等工作区时临时收起事件面板，但保留后台待答复提议；
## 若玩家未在工作区答复就关闭窗口，notify_workspace_closed 会重新展示。
func defer_for_workspace() -> void:
	if _locked:
		if _ui_manager != null and _ui_manager.has_method("close_narrative_event_offer"):
			_ui_manager.close_narrative_event_offer()
		_locked = false


## 若当前活跃来使事件正是指定战争/提案的敌方求和，则静默通过 narrative.choose 消费它，
## 既解除 mandatory 强制暂停锁，又不重复弹出叙事结果框。
func resolve_active_peace_offer(war_id: int, proposal_id: int, accept: bool) -> Dictionary:
	var offer := _resolve_active_offer()
	if offer.is_empty():
		return {"handled": false}
	var meta = offer.get("meta", {})
	if not (meta is Dictionary):
		return {"handled": false}
	if String((meta as Dictionary).get("kind", "")) != "diplomacy":
		return {"handled": false}
	if int((meta as Dictionary).get("proposal_kind", 0)) != 5:
		return {"handled": false}
	var offer_proposal := int((meta as Dictionary).get("proposal_id", 0))
	var offer_war := int((meta as Dictionary).get("war_id", -1))
	if proposal_id > 0 and offer_proposal != proposal_id:
		return {"handled": false}
	if proposal_id <= 0 and offer_war != war_id:
		return {"handled": false}
	var offer_id := int(offer.get("offer_id", 0))
	var offer_generation := int(offer.get("offer_generation", offer.get("generation", 1)))
	_silent_offer_id = offer_id
	var result := on_option_chosen(offer_id, offer_generation, 0 if accept else 1)
	if not bool(result.get("ok", false)):
		_silent_offer_id = 0
	return {"handled": true, "result": result}


func on_choice_rejected(result: Dictionary) -> void:
	if _settling_offer_id == 0 or _settling_offer_id != int(result.get("offer_id", 0)):
		return
	if _silent_offer_id == _settling_offer_id:
		_silent_offer_id = 0
	_settling_offer_id = 0
	if _service != null and _service.has_method("refresh_offer"):
		_service.refresh_offer()
	try_present()


func on_outcome_acknowledged() -> void:
	_outcome_record = {}
	_pending_image_request_offer_id = 0
	if _ui_manager != null and _ui_manager.has_method("close_narrative_event_offer"):
		_ui_manager.close_narrative_event_offer()
	if _controller != null and _controller.has_method("clear_cell_highlights"):
		_controller.clear_cell_highlights()

	_locked = false
	_active_offer_id = 0
	_active_offer_generation = 0
	offer_changed.emit({})
	try_present()


func _on_service_offer_ready(_offer: Dictionary = {}) -> void:
	try_present()


func _on_service_offer_changed(_offer: Dictionary = {}) -> void:
	try_present()


func _on_service_choice_resolved(record: Dictionary) -> void:
	event_resolved.emit(record)
	if _settling_offer_id == 0 or _settling_offer_id != int(record.get("offer_id", 0)):
		return
	var silent := _silent_offer_id == _settling_offer_id
	if silent:
		_silent_offer_id = 0
	_settling_offer_id = 0
	if silent or _popups_suppressed or (bool(record.get("notice_only", false)) \
			and String(record.get("event_id", "")) == "military.war_declared.player_defender"):
		on_outcome_acknowledged()
		return
	if _ui_manager != null and _ui_manager.has_method("show_narrative_event_outcome"):
		_outcome_record = record
		try_present()
	else:
		on_outcome_acknowledged()


func capture() -> Dictionary:
	return {"settling_offer": _settling_offer_id}


func restore(state: Dictionary) -> void:
	_locked = false
	_outcome_record = {}
	_active_offer_id = 0
	_active_offer_generation = 0
	_settling_offer_id = int(state.get("settling_offer", 0))
