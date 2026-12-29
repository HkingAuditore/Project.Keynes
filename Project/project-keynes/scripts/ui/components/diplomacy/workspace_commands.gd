extends RefCounted

## 外交页的命令：先确认后果，再递交，按玩家序号等后台答复。

const Validation = preload("res://scripts/game/player_command_validation.gd")
const Feedback = preload("res://scripts/ui/ui_audio_feedback.gd")
const TREATY_COMMAND := {
	"open_borders": Validation.COMMAND_DIPLOMACY_OPEN_BORDERS,
	"non_aggression": Validation.COMMAND_DIPLOMACY_NON_AGGRESSION,
	"alliance": Validation.COMMAND_DIPLOMACY_ALLIANCE,
	"defensive_pact": Validation.COMMAND_DIPLOMACY_DEFENSIVE_PACT,
	"trade_agreement": Validation.COMMAND_DIPLOMACY_TRADE_AGREEMENT,
}
const KEY := {&"diplomacy.open_borders": "open_borders", &"diplomacy.trade_agreement": "trade_agreement",
	&"diplomacy.non_aggression": "non_aggression", &"diplomacy.defensive_pact": "defensive_pact",
	&"diplomacy.alliance": "alliance",
	&"diplomacy.propose_trade": "trade_deal", &"diplomacy.set_trade_stance": "trade",
	&"diplomacy.tariff_default": "trade", &"diplomacy.embargo": "trade",
	&"diplomacy.tariff_good": "tariff_good", &"diplomacy.send_gift": "gift"}
const LABEL := {"open_borders": "开放边境", "trade_agreement": "互惠通商", "non_aggression": "互不侵犯",
	"defensive_pact": "防御协定", "alliance": "结盟", "trade_deal": "双边交易",
	"trade": "贸易政策", "tariff_good": "单品税率", "gift": "送礼"}
const GIFT_LABEL := ["薄礼", "厚礼", "重礼"]

var _view # DiplomacyWorkspace；由宿主持有本对象，生命周期一致
## [{key, handle, sequence, day}]
var _waiting: Array = []
var _refused: Array = []
var _war := {"slot": -1, "day": -1}


func _init(view) -> void:
	_view = view


func pending_for(handle: int) -> Dictionary:
	return _keys(_waiting, handle)


func refused_for(handle: int) -> Dictionary:
	return _keys(_refused, handle)


func war_pending(slot: int) -> bool:
	return slot >= 0 and int(_war.slot) == slot


func mark_war(slot: int) -> void:
	_war = {"slot": slot, "day": _view.view_model().day()}
	_view.select_country(_view.selected_country())


## 正常由回执解除等待；两日仍无回执（例如读档）也要放开，避免按钮锁死。
func advance(day: int) -> void:
	_waiting = _waiting.filter(func(row): return day <= int(row.day) + 2)
	_refused = _refused.filter(func(row): return day <= int(row.day) + 30)
	if int(_war.slot) >= 0 and day > int(_war.day) + 1:
		_war = {"slot": -1, "day": -1}


func ask_treaty(id: String) -> void:
	var sheet: Dictionary = _view.sheet()
	var active := bool(sheet.diplomacy.get(id, false))
	var spec: Dictionary = DiplomacyProjection.TREATIES.filter(func(row): return row.id == id)[0]
	var source: Button = _view._treaty_rows.get_child(TREATY_COMMAND.keys().find(id)).action_button()
	var row: Dictionary = DiplomacyProjection.treaties(sheet.diplomacy, _view.view_model().day(),
		pending_for(int(sheet.handle)))[TREATY_COMMAND.keys().find(id)]
	if not row.enabled:
		return
	if row.get("negotiate", false):
		var items := [{"kind": "treaty", "side": 0, "treaty": int(spec.kind)}]
		if row.lift_embargo:
			if sheet.diplomacy.get("embargo_by_us", false):
				items.append({"kind": "lift_embargo", "side": 0})
			if sheet.diplomacy.get("embargo_by_them", false):
				items.append({"kind": "lift_embargo", "side": 1})
		_view._open_trade_table(items, int(row.cash_to_balance))
		return
	var submit := func() -> void:
		_submit(id, TREATY_COMMAND[id], {"target": int(sheet.handle), "enabled": not active}, source)
	if active:
		_view._confirm.ask("%s%s？" % [spec.end, spec.label] if id != "alliance" else "与%s解盟？" % sheet.name,
			PackedStringArray([String(spec.cost)]), String(spec.end), true, source, submit)
	elif id == "defensive_pact":
		_view._confirm.ask("与%s缔结防御协定？" % sheet.name, PackedStringArray([
			"任一方遭到宣战时，另一方会被请求防守参战。", "主动出征不触发求援。", "拒绝防守求援或毁约将损及外交信誉。"]),
			"提议", false, source, submit)
	elif id == "alliance":
		_view._confirm.ask("与%s结盟？" % sheet.name, PackedStringArray([
			"一方开战，另一方会被请求参战。", "拒绝盟友的防守求援会失去同盟并损及外交信誉。", "双方军队可以过境。"]), "提议", false, source, submit)
	else:
		submit.call()


func submit_trade(target_handle: int, items: Array, source: Button) -> Dictionary:
	var result := _request(Validation.COMMAND_DIPLOMACY_TRADE_PROPOSE, {"target": target_handle, "items": items}, source)
	if bool(result.get("ok", false)):
		_waiting.append({"key": "trade_deal", "handle": target_handle, "sequence": int(result.get("sequence", -1)),
			"day": _view.view_model().day()})
		_view.select_country(_view.selected_country())
	return result


func ask_stance(stance: String) -> void:
	var sheet: Dictionary = _view.sheet()
	var source: Button = _view._trade.button(stance)
	var submit := func() -> void:
		_submit("trade", Validation.COMMAND_DIPLOMACY_TRADE_STANCE, {"target": int(sheet.handle), "stance": stance}, source)
	if stance != "embargo":
		submit.call()
		return
	var lines := PackedStringArray(["双边贸易全部停止。", "对方好感下降。"])
	if bool(sheet.diplomacy.get("alliance", false)):
		lines.append("同盟随之解除：好感再降 30，180 日内双方不能宣战。")
	_view._confirm.ask("对%s禁运？" % sheet.name, lines, "禁运", true, source, submit)


func set_tariff_default(direction: int, mult_bp: int, source: Control) -> void:
	var sheet: Dictionary = _view.sheet()
	var handle := int(sheet.get("handle", 0))
	if handle == 0:
		return
	_submit("trade", Validation.COMMAND_DIPLOMACY_TARIFF_DEFAULT,
		{"target": handle, "direction": direction, "mult_bp": mult_bp}, source)


func set_embargo(enable: bool, source: Button) -> void:
	var sheet: Dictionary = _view.sheet()
	var handle := int(sheet.get("handle", 0))
	if handle == 0:
		return
	_submit("trade", Validation.COMMAND_DIPLOMACY_EMBARGO,
		{"target": handle, "enabled": enable}, source)


func set_good_tariff(good_index: int, direction: int, mult_bp: int, source: Control) -> void:
	var sheet: Dictionary = _view.sheet()
	var handle := int(sheet.get("handle", 0))
	if handle == 0 or good_index < 0:
		return
	var result := _request(Validation.COMMAND_DIPLOMACY_TARIFF_GOOD,
		{"target": handle, "good": good_index, "direction": direction, "mult_bp": mult_bp}, source)
	if bool(result.get("ok", false)):
		_view.flash("单品税率已递交，次日生效", false)


func ask_gift() -> void:
	var sheet: Dictionary = _view.sheet()
	var costs: Array = sheet.diplomacy.get("gift_costs", [])
	var gains: Array = sheet.diplomacy.get("gift_opinion", [])
	if costs.size() != 3 or gains.size() != 3:
		return
	var treasury := int(sheet.diplomacy.get("treasury", 0))
	_view._confirm.choose("赠礼给%s" % sheet.name, range(3).map(func(i: int) -> Dictionary:
		var cost := int(costs[i])
		var gain := int(gains[i])
		var redundant: bool = i > 0 and gain <= int(gains[i - 1])
		var affordable: bool = cost <= treasury
		var note := "%s 金币，对方好感 +%d" % [DiplomacyViewModel._money_text(cost), gain]
		var reason := ""
		if redundant:
			note += "（无提升）"
			reason = "与前一档好感相同，无需更高档位"
		elif not affordable:
			reason = "国库不足"
		return {
			"label": GIFT_LABEL[i],
			"note": note,
			"enabled": affordable and not redundant,
			"reason": reason,
		}),
		_view._gift_button, func(tier: int) -> void:
			_submit("gift", Validation.COMMAND_DIPLOMACY_GIFT, {"target": int(sheet.handle), "tier": tier}, _view._gift_button))


func declare_war() -> void:
	var sheet: Dictionary = _view.sheet()
	var handle := int(sheet.get("handle", 0))
	if handle == 0:
		return
	if not _view.war_declare_ceremony_requested.get_connections().is_empty():
		var payload: Dictionary = preload("res://scripts/ui/game_ui/war_declaration_routes.gd") \
			.build_attacker_payload(_view.view_model(), sheet, handle)
		_view.war_declare_ceremony_requested.emit(payload)
		return
	_view._confirm.ask("向%s宣战？" % sheet.name, war_lines(sheet), "宣战", true, _view._declare_button, func() -> void:
		var result := _request(Validation.COMMAND_MILITARY_WAR_DECLARE, {"target": handle}, _view._declare_button)
		if bool(result.get("ok", false)):
			mark_war(int(sheet.slot)))


static func war_lines(sheet: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray(["双方现有条约全部作废。"])
	lines.append_array(DiplomacyProjection.war_support_lines(sheet.diplomacy))
	return lines


func settled(id: StringName, result: Dictionary) -> void:
	var ok := bool(result.get("ok", false))
	if id == &"military.war.declare":
		if not ok:
			_war = {"slot": -1, "day": -1}
			_view.flash("宣战未成：%s" % String(result.get("message", "")), true)
			_view.select_country(_view.selected_country())
		return
	var key := String(KEY.get(id, ""))
	var sequence := int(result.get("sequence", -1))
	for row in _waiting:
		if row.key == key and int(row.sequence) == sequence:
			_waiting.erase(row)
			_refused = _refused.filter(func(old): return old.key != key or old.handle != row.handle)
			if not ok:
				_refused.append(row)
			break
	if not ok:
		_view.flash("%s未成：%s" % [LABEL.get(key, "外交"), String(result.get("message", "对方没有接受。"))], true)
	_view.view_model().invalidate_diplomacy_cache()
	if _view.is_node_ready() and _view.view_model().available():
		_view.select_country(_view.selected_country())


func _submit(key: String, id: StringName, args: Dictionary, source: Control) -> void:
	var result := _request(id, args, source)
	if bool(result.get("ok", false)):
		_waiting.append({"key": key, "handle": int(args.target), "sequence": int(result.get("sequence", -1)),
			"day": _view.view_model().day()})
		_view.select_country(_view.selected_country())


func _request(id: StringName, args: Dictionary, source: Control) -> Dictionary:
	var controller = _view.player_controller()
	var result := {"ok": false, "message": "暂时无法递交。"}
	if controller != null and controller.has_method("request_command"):
		result = controller.request_command(id, args)
	if bool(result.get("ok", false)):
		UIAnimation.stamp_confirm(source)
		var audio: Node = source.get_node_or_null("/root/GameAudio") if source != null and source.is_inside_tree() else null
		if audio != null and audio.has_method("play_event_cue"):
			audio.play_event_cue(&"diplomacy_envoy")
		else:
			Feedback.play_for(source, &"confirm")
	else:
		_view.flash(String(result.get("message", "暂时无法递交。")), true)
		UIAnimation.reject_shake(source)
		Feedback.play_for(source, &"close")
	return result


static func _keys(rows: Array, handle: int) -> Dictionary:
	var out := {}
	for row in rows:
		if int(row.handle) == handle:
			out[row.key] = true
	return out
