extends RefCounted
class_name DiplomacyProjection

## 把一国的已发布外交数据整理成档案各区。只排版和换算，不判断资格：
## 能否签约、宣战和原因全部来自后台。

const TREATIES := [
	{"id": "open_borders", "label": "开放边境", "icon": "diplomacy.open_borders",
		"accept": "accept_open_borders", "kind": 1, "term": "长期有效", "end": "撤销",
		"cost": "对方好感 -10，双方军队 90 日内撤离"},
	{"id": "non_aggression", "label": "互不侵犯", "icon": "diplomacy.non_aggression",
		"accept": "accept_non_aggression", "kind": 2, "term": "10 年", "end": "撕毁",
		"cost": "对方好感 -35，外交信誉下降，365 日内双方不能宣战"},
	{"id": "alliance", "label": "同盟", "icon": "diplomacy.alliance",
		"accept": "accept_alliance", "kind": 3, "term": "长期有效", "end": "解盟",
		"cost": "对方好感 -30，外交信誉下降，180 日内双方不能宣战"},
	{"id": "defensive_pact", "label": "防御协定", "icon": "diplomacy.alliance",
		"accept": "accept_defensive_pact", "kind": 4, "term": "长期有效", "end": "解除",
		"cost": "对方好感 -25，外交信誉下降，180 日内双方不能宣战"},
	{"id": "trade_agreement", "label": "互惠通商", "icon": "diplomacy.trade_favour",
		"accept": "accept_trade_agreement", "kind": 5, "term": "10 年", "end": "废约",
		"cost": "对方好感 -20，外交信誉下降，365 日内不可重签"},
]
const STANCE_BP := {"favour": 5000, "normal": 10000, "restrict": 20000}
const STANCE_ORDER := ["favour", "normal", "restrict", "embargo"]


static func attitude(dip: Dictionary) -> Dictionary:
	var opinion := int(dip.get("opinion", 0))
	return {"opinion": opinion, "text": DiplomacyText.signed(opinion),
		"tier": DiplomacyText.tier(opinion),
		"factors": factors(_dict(dip.get("opinion_breakdown")), DiplomacyText.OPINION)}


## 影响最大的在前；同分按代码排序，刷新时不跳动。
static func factors(raw: Dictionary, labels: Dictionary) -> Array:
	var out: Array = []
	for code in raw:
		var delta := int(raw[code])
		if delta != 0 and labels.has(String(code)):
			out.append({"code": String(code), "label": String(labels[String(code)]), "delta": delta})
	out.sort_custom(func(a, b):
		if absi(a.delta) != absi(b.delta):
			return absi(a.delta) > absi(b.delta)
		return a.code < b.code)
	return out


## `pending` 为本页已递交、尚未收到结果的命令 id；`refused` 为最近一次被拒的原因代码。
static func treaties(dip: Dictionary, day: int, pending: Dictionary = {}, refused: Dictionary = {}) -> Array:
	var out: Array = []
	for spec in TREATIES:
		var id := String(spec.id)
		var accept := _dict(dip.get(spec.accept))
		var active := bool(dip.get(id, false))
		var row := {"id": id, "label": spec.label, "icon": spec.icon, "state": "willing",
			"note": "对方愿意 · %s" % spec.term, "action": "提议", "enabled": true, "danger": false,
			"cost": spec.cost, "factors": factors(_dict(accept.get("factors")), DiplomacyText.ACCEPTANCE)}
		var code := String(accept.get("reason", ""))
		var gap := int(accept.get("threshold", 0)) - int(accept.get("score", 0))
		var price := int(accept.get("cash_to_balance", -1))
		var renew := active and bool(accept.get("renew", false))
		var until := int(dip.get("non_aggression_until", -1)) if id == "non_aggression" \
			else int(dip.get("trade_agreement_until", -1)) if id == "trade_agreement" else -1
		if pending.has(id) or pending.has("trade_deal"):
			row.merge({"state": "pending", "note": "", "action": "等候", "enabled": false}, true)
		elif active and not renew:
			row.merge({"state": "active", "danger": true, "action": spec.end,
				"note": "有效至 %s" % DiplomacyText.date(until) if until >= 0 else "生效中"}, true)
		elif code == "recent_breach":
			var cd_key := "defensive_pact_cooldown_until" if id == "defensive_pact" \
				else ("trade_agreement_cooldown_until" if id == "trade_agreement" else "nap_cooldown_until")
			row.merge({"state": "cooldown", "enabled": false,
				"note": "%s 后可再提" % DiplomacyText.date(int(dip.get(cd_key, day)))}, true)
		elif code in ["at_war", "embargo_active", "deal_pending"]:
			row.merge({"state": "blocked", "enabled": false, "note": DiplomacyText.reason(code)}, true)
		elif bool(accept.get("negotiable", false)) and (renew or not bool(accept.get("accepted", false))):
			var notes := PackedStringArray()
			if renew:
				notes.append("%s 期满" % DiplomacyText.date(until))
			if bool(accept.get("lift_embargo", false)):
				notes.append("含解除禁运")
			if price > 0:
				notes.append("建议补足 %s 金币" % DiplomacyViewModel._money_text(price))
				if price > int(dip.get("treasury", 0)):
					notes.append("可换用其他筹码")
			row.merge({"state": "negotiable", "action": "续签" if renew else "谈判", "renew": renew,
				"negotiate": true, "cash_to_balance": price, "lift_embargo": bool(accept.get("lift_embargo", false)),
				"note": " · ".join(notes)}, true)
		elif not bool(accept.get("accepted", false)):
			row.merge({"state": "unwilling", "enabled": false, "action": "不可签署",
				"note": "意愿不足 · 还差 %d 点" % maxi(1, gap)}, true)
			if refused.has(id):
				row.state = "refused"
				row.note = "对方已拒绝 · 还差 %d 点" % maxi(1, gap)
		out.append(row)
	return out


static func trade(dip: Dictionary, import_bp: int = -1, pending: Dictionary = {}, export_bp: int = -1) -> Dictionary:
	var embargo_us := bool(dip.get("embargo_by_us", false))
	var embargo_them := bool(dip.get("embargo_by_them", false))
	var import_mult := int(dip.get("tariff_default_bp", 10000))
	var export_mult := int(dip.get("export_tariff_default_bp", import_mult))
	var ours := stance(embargo_us, import_mult)
	var ours_export := stance(embargo_us, export_mult)
	var theirs_import := stance(embargo_them, int(dip.get("their_tariff_default_bp", 10000)))
	var theirs_export := stance(embargo_them, int(dip.get("their_export_tariff_default_bp",
		int(dip.get("their_tariff_default_bp", 10000)))))
	var goods := _dict(dip.get("tariff_goods")).size() + _dict(dip.get("export_tariff_goods")).size()
	var effect := ""
	if embargo_us or embargo_them:
		effect = "双边贸易已停"
	else:
		var parts := PackedStringArray()
		parts.append(_rate_effect_text("进口税", "进口补贴", import_bp, import_mult, ours == "custom"))
		if export_bp >= 0 or export_mult < 0:
			parts.append(_rate_effect_text("出口税", "出口补贴", export_bp, export_mult, false))
		var clean := PackedStringArray()
		for p in parts:
			if not p.is_empty():
				clean.append(p)
		effect = " · ".join(clean)
	var theirs_text := "对方对我：%s" % DiplomacyText.STANCE[theirs_import]
	if theirs_import != theirs_export and theirs_import != "embargo":
		theirs_text = "对方对我：进口 %s / 出口 %s" % [DiplomacyText.STANCE[theirs_import], DiplomacyText.STANCE[theirs_export]]
	return {"stance": ours, "export_stance": ours_export, "embargo": embargo_us,
		"import_mult_bp": import_mult, "export_mult_bp": export_mult,
		"theirs": theirs_import, "theirs_text": theirs_text,
		"effect": effect, "goods": goods, "goods_text": "%d 项单品定税" % goods if goods > 0 else "",
		"pending": pending.has("trade")}


static func _rate_effect_text(tax_label: String, sub_label: String, base_bp: int, mult_bp: int, custom_prefix: bool) -> String:
	if mult_bp < 0:
		var ref_bp := 1000 if base_bp <= 0 else base_bp
		var sub_bp := roundi(ref_bp * float(-mult_bp) / 10000.0)
		return "%s %s" % [sub_label, percent(sub_bp)]
	if base_bp == 0:
		return "本国未征%s，调整无效" % tax_label if tax_label == "进口税" else "未征%s" % tax_label
	if base_bp > 0:
		var actual := roundi(base_bp * float(mult_bp) / 10000.0)
		if actual != base_bp:
			return "%s %s 调为 %s" % [tax_label, percent(base_bp), percent(actual)]
		return "%s%s %s" % ["自定义 · " if custom_prefix else "", tax_label, percent(actual)]
	return ""


static func stance(embargo: bool, mult_bp: int) -> String:
	if embargo:
		return "embargo"
	for id in STANCE_BP:
		if STANCE_BP[id] == mult_bp:
			return id
	return "custom"


static func war(dip: Dictionary, gate: Dictionary, relation: Dictionary) -> Dictionary:
	if String(relation.get("state", "")) == "war":
		return {"mode": "peace", "label": "议和", "enabled": int(relation.get("war_id", 0)) > 0,
			"war_id": int(relation.get("war_id", 0)),
			"note": "已战 %d 日 · 战争分 %s" % [int(relation.get("days", 0)), String(relation.get("score_text", "0"))]}
	var allies: PackedStringArray = PackedStringArray(dip.get("ally_names", []))
	return {"mode": "declare", "label": "宣战", "enabled": bool(gate.get("enabled", false)),
		"note": String(gate.get("reason", "")), "allies": allies}


## 名录每行最多两个标记，按紧要程度取前两个。
static func badges(dip: Dictionary, relation: Dictionary, day: int) -> Array:
	var out: Array = []
	var add := func(icon: String, label: String, tone: String) -> void:
		out.append({"icon": icon, "label": label, "tone": tone})
	if String(relation.get("state", "")) == "war":
		add.call("military.war.front", "交战 %d 日" % int(relation.get("days", 0)), "bad")
	if bool(dip.get("alliance", false)):
		add.call("diplomacy.alliance", "同盟", "good")
	if bool(dip.get("defensive_pact", false)) and not bool(dip.get("alliance", false)):
		add.call("diplomacy.alliance", "防御协定", "good")
	if int(dip.get("envoys", 0)) > 0:
		add.call("diplomacy.envoy", "来使等候", "warn")
	if int(dip.get("truce_until", -1)) > day:
		add.call("system.calendar", "停战至 %s" % DiplomacyText.date(int(dip.truce_until)), "warn")
	for key in ["nap_cooldown_until", "alliance_cooldown_until", "defensive_pact_cooldown_until"]:
		if int(dip.get(key, -1)) > day:
			var cd_name := "撕约冷却" if key.begins_with("nap") else ("解盟冷却" if key.begins_with("alliance") else "防约冷却")
			add.call("system.calendar", "%s至 %s" % [cd_name, DiplomacyText.date(int(dip[key]))], "warn")
	if bool(dip.get("trade_agreement", false)):
		add.call("diplomacy.trade_favour", "互惠通商", "good")
	if bool(dip.get("non_aggression", false)):
		add.call("diplomacy.non_aggression", "互不侵犯", "good")
	if bool(dip.get("embargo_by_us", false)) or bool(dip.get("embargo_by_them", false)):
		add.call("diplomacy.embargo", "禁运", "bad")
	if bool(dip.get("open_borders", false)) and not bool(dip.get("alliance", false)):
		add.call("diplomacy.open_borders", "开放边境", "good")
	return out


static func percent(bp: int) -> String:
	return "%d%%" % (bp / 100) if bp % 100 == 0 else "%.1f%%" % (bp / 100.0)


static func reputation_text(rep: int) -> String:
	var tier := "守信" if rep >= 15 else ("失信" if rep <= -15 else "平常")
	return "%s (%s)" % [tier, DiplomacyText.signed(rep)]


static func _dict(value) -> Dictionary:
	return value if value is Dictionary else {}


static func war_support_lines(diplomacy: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	var defenders := PackedStringArray(diplomacy.get("ally_names", []))
	var attackers := PackedStringArray(diplomacy.get("attacking_ally_names", []))
	if not defenders.is_empty():
		lines.append("可能为对方参战（%d 国）：%s" % [defenders.size(), "、".join(defenders)])
	if not attackers.is_empty():
		lines.append("可能为我方参战（%d 国）：%s" % [attackers.size(), "、".join(attackers)])
	return lines
