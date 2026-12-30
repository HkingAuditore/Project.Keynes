extends RefCounted

## Concise copy and visual metadata for the 6 stateless advisor triggers.

const DOMAIN_ICONS := {
	"era": &"hud.clock.calendar",
	"science": &"hud.country.technology",
	"money": &"hud.country.economy",
	"work": &"hud.country.economy",
	"land": &"hud.overlay.geography",
}

const DOMAIN_COLORS := {
	"era": UITokens.ERA_BADGE_GOLD,
	"science": UITokens.DOSSIER_VERDIGRIS,
	"money": UITokens.DOSSIER_OXBLOOD,
	"work": UITokens.DOSSIER_BRASS,
	"land": UITokens.DOSSIER_INK_SOFT,
}


static func icon_for(hint: Dictionary) -> StringName:
	return DOMAIN_ICONS.get(String(hint.get("domain", "")), &"hud.country.ideology")


static func accent_for(hint: Dictionary) -> Color:
	return DOMAIN_COLORS.get(String(hint.get("domain", "")), UITokens.DOSSIER_BRASS)


static func _tech_name(player, id: int) -> String:
	if id < 0 or player == null or player._country_facade == null:
		return ""
	var names = player._country_facade.native_catalog().get("technology_display_names", [])
	return str(names[id]) if id < names.size() else ""


static func _building_name(player, id: int) -> String:
	if id < 0 or player == null or player._economy_facade == null:
		return ""
	return String(player._economy_facade.building_display_name(id))


static func _good_name(player, id: int) -> String:
	if id < 0 or player == null or player._economy_facade == null:
		return ""
	return String(player._economy_facade.good_display_name(id))


static func _city_name(player, hint: Dictionary, cell: int = -1) -> String:
	var published := String(hint.get("city", "")).strip_edges()
	if not published.is_empty():
		return published
	var target := cell if cell >= 0 else int(hint.get("cell", -1))
	if target < 0 or player == null or player._economy_facade == null:
		return "本城"
	if player._economy_facade.has_method("settlement_display_name"):
		var name := String(player._economy_facade.settlement_display_name(target)).strip_edges()
		if not name.is_empty() and not name.begins_with("地块 "):
			return name
	return "本城"


static func _money(value: int) -> String:
	return String.num(value / 10000.0, 1)


static func title(player, hint: Dictionary) -> String:
	match String(hint.get("reason", "")):
		"reward": return "时代奖励待选"
		"ready": return "可晋升时代"
		"war_available": return "可研战团组织"
		"idle": return "科研队列空闲"
		"supply_build": return "缺少科研机构"
		"supply_material": return "科研建料不足"
		"shortage":
			var good := _good_name(player, int(hint.get("subject", -1)))
			return ("%s紧缺" % good) if not good.is_empty() else "物资紧缺"
		"build_industry", "expand_industry", "unemployed", "unemployed_restricted":
			var city := _city_name(player, hint)
			return "%s劳力待业" % city
		"second": return "可建第二聚落"
		"expand": return "发现可拓空地"
	return "国事建议"


static func speaker_label(player, hint: Dictionary) -> String:
	var sp: Variant = hint.get("speaker", {})
	if sp is Dictionary:
		var person := String(sp.get("person", "")).strip_edges()
		var family := String(sp.get("family", "")).strip_edges()
		if not person.is_empty() and not family.is_empty():
			return "%s · %s 进言" % [family, person]
		if not person.is_empty():
			return "%s 进言" % person
		if not family.is_empty():
			return "%s 进言" % family
	var meta: Dictionary = hint.get("meta", {})
	var city := _city_name(player, hint)
	var city_prefix := "" if city == "本城" else city
	match String(hint.get("domain", "")):
		"era":
			return "%s长老 进言" % (city_prefix if not city_prefix.is_empty() else "城中")
		"science":
			return "%s学堂塾师 进言" % city_prefix
		"money":
			return "%s市集商贾 进言" % city
		"work":
			return "%s坊间匠人 进言" % city
		"land":
			var src := _city_name(player, hint, int(meta.get("source", -1)))
			return "%s边地斥候 进言" % src
	return "%s父老 进言" % (city_prefix if not city_prefix.is_empty() else "城中")


static func reason(player, hint: Dictionary) -> String:
	var meta: Dictionary = hint.get("meta", {})
	match String(hint.get("reason", "")):
		"reward":
			return "「好消息！新纪元已经开了，大伙都翘首盼着呢，您快去挑咱们的时代赏格吧！」"
		"ready":
			return "「时局与积累皆已就绪！全城上下都在等您拍板，不妨迈入新的时代！」"
		"war_available":
			return "「外头世道越来越乱，咱们可不能手无寸铁啊——快把『战团组织』研出来拉起队伍吧！」"
		"idle":
			var name := _tech_name(player, int(hint.get("subject", -1)))
			if not name.is_empty():
				return "「学堂这会儿全空着呢，太浪费工夫了！大伙商量着，不如先研究『%s』？」" % name
			return "「哎呀，学堂案头空荡荡的没人干活，您快给大伙指个研究方向吧！」"
		"supply_build":
			var b := _building_name(player, int(hint.get("subject", -1)))
			var quote := int(meta.get("quote", 0))
			var city := _city_name(player, hint)
			return "「科研款拨下去愣是一分花不出去！%s连座%s都没有，赶紧盖一座吧，大概花 %s。」" % [city, b, _money(quote)]
		"supply_material":
			var b := _building_name(player, int(hint.get("subject", -1)))
			var g := _good_name(player, int(meta.get("good", -1)))
			var city := _city_name(player, hint)
			return "「急死人了，想盖%s结果%s不够用！您快去%s市集上瞧瞧能不能买着！」" % [b, g, city]
		"shortage":
			var g := _good_name(player, int(hint.get("subject", -1)))
			var city := _city_name(player, hint)
			return "「%s的%s快断货啦！将近 %d%% 的需求买不到，街坊邻里都在犯愁呢！」" % [city, g, int(meta.get("percent", 0))]
		"build_industry":
			var b := _building_name(player, int(hint.get("subject", -1)))
			var city := _city_name(player, hint)
			var u := int(meta.get("unemployed", 0))
			var jobs := int(meta.get("jobs", 0))
			var seats := int(meta.get("seats", 0))
			var sg := _good_name(player, int(meta.get("shortage_good", -1)))
			var sp := int(meta.get("shortage_percent", 0))
			var macro := _unemployment_macro(city, u, jobs)
			if not sg.is_empty() and sp > 0 and seats > 0:
				return "「%s眼下缺口在%s上（约 %d%% 买不到），不妨新起一座%s，每座能添约 %d 个岗位。」" % [macro, sg, sp, b, seats]
			if seats > 0:
				return "「%s不妨新起一座%s，每座便能添约 %d 个岗位。」" % [macro, b, seats]
			return "「%s不妨新起一座%s，先安顿大伙的营生。」" % [macro, b]
		"expand_industry":
			var b := _building_name(player, int(hint.get("subject", -1)))
			var city := _city_name(player, hint)
			var u := int(meta.get("unemployed", 0))
			var jobs := int(meta.get("jobs", 0))
			var seats := int(meta.get("seats", 0))
			var sg := _good_name(player, int(meta.get("shortage_good", -1)))
			var sp := int(meta.get("shortage_percent", 0))
			var macro := _unemployment_macro(city, u, jobs)
			if not sg.is_empty() and sp > 0 and seats > 0:
				return "「%s%s运转顺畅，且%s缺口约 %d%%，可优先扩建（每座增约 %d 个岗位）。」" % [macro, b, sg, sp, seats]
			if seats > 0:
				return "「%s%s人手满员、销路不错，扩建一座可再添约 %d 个岗位。」" % [macro, b, seats]
			return "「%s%s生意正好，不妨扩建以多提供些岗位。」" % [macro, b]
		"unemployed":
			var city := _city_name(player, hint)
			var u := int(meta.get("unemployed", 0))
			var jobs := int(meta.get("jobs", 0))
			var macro := _unemployment_macro(city, u, jobs)
			return "「%s眼下暂未挑出合适的在建项，建议去地块建筑页看看能添些什么营生。」" % macro
		"unemployed_restricted":
			var city := _city_name(player, hint)
			var u := int(meta.get("unemployed", 0))
			var jobs := int(meta.get("jobs", 0))
			var macro := _unemployment_macro(city, u, jobs)
			if bool(meta.get("has_diplomacy", false)):
				return "「%s眼下政体下官府不便直接兴建，不妨去产业里瞧瞧哪行值得减税扶持，或拉动内需与外销。」" % macro
			return "「%s眼下政体下官府不便直接兴建，不妨去产业里瞧瞧哪行值得减税扶持、拉动内需。」" % macro
		"second":
			var src := _city_name(player, hint, int(meta.get("source", -1)))
			return "「大喜事！离%s才 %d 天路程就有片好地，正是拓土安民、再立聚落的好时机！」" % [src, int(meta.get("travel", 0))]
		"expand":
			var src := _city_name(player, hint, int(meta.get("source", -1)))
			return "「从%s走上 %d 天就有片无主好地，乡亲们都按捺不住了，快派人过去拓荒吧！」" % [src, int(meta.get("travel", 0))]
	return ""


static func bubble(player, hint: Dictionary) -> String:
	var meta: Dictionary = hint.get("meta", {})
	match String(hint.get("reason", "")):
		"reward": return "新纪元开了，快挑时代赏格！"
		"ready": return "条件全齐了，快晋升时代吧！"
		"war_available": return "快研『战团组织』拉起队伍吧！"
		"idle": return "学堂空着呢，快安排新课题！"
		"supply_build": return "科研花不出钱，快盖科研机构！"
		"supply_material": return "盖科研机构缺料，快查市集！"
		"shortage":
			var g := _good_name(player, int(hint.get("subject", -1)))
			var city := _city_name(player, hint)
			return "%s%s快断货了（缺 %d%%）" % [city, g, int(meta.get("percent", 0))]
		"build_industry":
			var b := _building_name(player, int(hint.get("subject", -1)))
			return "%s有人闲着，快新建%s！" % [_city_name(player, hint), b]
		"expand_industry":
			return "%s %d 人闲着呢，快扩建产业！" % [_city_name(player, hint), int(meta.get("unemployed", 0))]
		"unemployed":
			return "%s %d 人待业，现有岗位已满！" % [_city_name(player, hint), int(meta.get("unemployed", 0))]
		"unemployed_restricted":
			return "%s %d 人待业（岗位已满）" % [_city_name(player, hint), int(meta.get("unemployed", 0))]
		"second":
			return "附近有好地，快建第二聚落！"
		"expand":
			return "附近有好地可拓（%d 天）！" % int(meta.get("travel", 0))
	return title(player, hint)


static func _unemployment_macro(city: String, unemployed: int, jobs: int) -> String:
	if jobs > 0:
		return "%s现有 %d 名乡亲待业，城里 %d 个岗位已全部占满（无空岗），需要多提供岗位。" % [city, unemployed, jobs]
	return "%s现有 %d 名乡亲待业、城中暂无空岗，需要多提供岗位。" % [city, unemployed]


static func action_label(hint: Dictionary) -> String:
	match String(hint.get("action", "")):
		"era": return "去查看"
		"technology": return "去研究"
		"producer": return "去建造"
		"market": return "查市场"
		"industry": return "看产业"
		"build_pick": return "去建造"
		"buildings": return "看建筑"
		"site": return "看报价"
	return "前往"
