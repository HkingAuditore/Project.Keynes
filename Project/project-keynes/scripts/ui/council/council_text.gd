extends RefCounted

## Text only. All visibility, ranking, follow-up and attribution come from the committed day.
const Display = preload("res://scripts/economy/economy_facade_display.gd")
const TITLES := {
	"land":"开拓与迁居", "work":"改善母城就业", "money":"平衡收支与供应", "science":"安排科研",
	"era":"推进时代", "politics":"治理领土与社会", "military":"组织军队", "diplomacy":"处理对外关系",
}
const ACTIONS := {
	"geography":"查看资源", "families":"当地家族", "dispatch":"另选地点", "progress":"在途队伍",
	"population":"查看人口", "buildings":"建造与拆除", "industry":"比较产业", "market":"市场与贸易",
	"treasury":"国库与采购", "tax":"查看税率", "strata":"阶层民生", "technology":"研究队列",
	"era":"晋升条件", "politics":"体制与迁都", "districts":"行政区划", "ideology":"查看理念",
	"military":"军务与补给", "corps":"征召与编组", "diplomacy":"外交与协定", "annual":"对照年报",
}
const KINDS := {
	"expedition":"开拓与迁居", "family":"扶持家族", "build":"营造", "demolish":"拆除", "research":"科研",
	"remove":"移出队列", "research_policy":"科研安排", "tax":"税收调整", "budget":"采购分配", "capital":"迁都",
	"regime":"政治体制", "district":"区划与政令", "ideology":"理念", "narrative":"事件抉择", "era":"时代晋升",
	"reward":"时代奖励", "trade":"对外交易", "diplomacy":"外交", "military":"军务", "war":"宣战", "peace":"议和",
	"cancel":"撤回派遣", "law":"法令",
	"office":"顾问交接", "sales":"扩建后的销路",
}
const STATUS := {
	"QUEUED":"已受理，等待筹备", "PREPARING":"正在筹备物资", "STARTED":"已出发", "CLAIMED":"已开拓新领土",
	"RELOCATED":"已迁入己方领土", "RETURNED":"已返回出发地", "TARGET_LOST_RETURNING":"目标失效，正在返程",
	"CANCELLED_RETURNING":"已撤回，正在返程", "RETURNING":"正在返程", "CANCELLED":"已取消",
	"PREPARING_ABORTED":"筹备已中止", "PREPARING_UNBUILDABLE":"地点已无法落户，筹备中止",
	"PREPARING_RETRY":"出发受阻，物资已保留，将再次尝试",
	"PREPARING_TARGET_LOST":"地点已被占用，队伍尚未出发，筹备已取消",
	"PREPARING_POPULATION_INSUFFICIENT":"出发地人口不足，筹备中止", "PREPARING_PAYLOAD_INVALID":"随行物资不符合要求，筹备中止",
	"unobserved":"未能核实投产，请查看当地产业", "awaiting":"待你选择奖励",
	"available":"有新选择", "queued":"已入研究队列", "activating":"研究完成，等待生效", "learned":"已掌握",
	"effective":"已生效", "rejected":"未能执行", "removed":"已移除", "observing":"已生效，等待完整结算期",
	"budget_wait":"已受理，等待经济结算采用", "budget_active":"已采用，等待本期实付汇总",
	"budget_settled":"首期实付已核对", "budget_legacy":"旧档仅保留申请，缺少结算凭据",
	"settled":"结算已公布", "replaced":"已被后续调整取代", "started":"已开工", "operating":"已投产，观察销路",
	"reviewed":"已完成观察", "check_sales":"连续两期产量高于销量，建议查市场", "unlocked":"入口已开放",
	"proposed":"已提议，尚未签订", "responded":"已收到答复", "advanced":"已晋升", "progress":"已更新晋升安排",
	"contact":"初次接触，外交已开放", "signed":"已签订", "pending":"等待结算", "paid":"已支付",
	"no_sample":"缺少对应税种的结算样本", "moving":"行军中", "redirected":"原行军目标已变更", "arrived":"已抵达",
	"issued":"命令已下达，详情见军务", "submitted":"已受理，等待执行", "unavailable":"原部队已不在名册中",
	"declared":"战争已开始", "ended":"战争已结束",
	"refused":"对方未接受议和条件", "received":"已收到款项", "payable":"已同意，款项待结算",
	"envoy_declined":"已谢绝来使的提议",
	"retired":"到龄卸任", "appointed":"顾问就任", "reassigned":"职责调整", "departed":"离任", "died":"顾问离世",
	"sales_watch":"请核对销路和加工需求", "sales_cleared":"本期产出已无新增留存", "sales_reviewed":"留存仍在，建议核对需求",
	"stock_rising":"未售产量持续留存，市场库存也在增长", "sales_unknown":"近期缺少可比较的产销数据",
	"selected":"已选定，等待生效", "founded":"已立族", "not_founded":"本次未能立族",
	"declined":"已选择谢绝议和", "unconfirmed":"未见执行结果，请核对现状", "deploying":"向前线调动中",
	"deployed":"已在前线展开", "assembling":"集结中", "withdrawing":"正在撤回", "withdrawal_ended":"撤回指令已结束，见当前位置",
	"route_blocked":"行军受阻，请核对路线", "holding":"已驻防", "patrolling":"已开始区域巡防", "formed":"已编组",
	"shortfall":"兵力仍有缺口", "recruiting":"征召中", "training":"训练中", "equipping":"训练单等待装备",
	"course_lost":"训练单已结束，未查到转训记录", "trained":"已完成训练", "trained_part":"部分人员完成训练",
	"exploring":"正在探索", "scout_returning":"探索队返程中", "explore_paused":"交战中，探索暂停",
	"explored":"已完成探索并返回", "partly_explored":"已返程，部分地区无法观察", "stranded":"探索队未找到返程路线",
}

static func money(value: int) -> String:
	return String.num(value / 10000.0, 2)

# Annual totals already contain both retained and archived decisions. The two
# readers share the lines and never recompute past results from today's world.
static func year_lines(year: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if year.get("built", 0) > 0: lines.append("竣工 %d 座" % year.built)
	if year.get("demolished", 0) > 0: lines.append("拆除 %d 座" % year.demolished)
	if year.get("spent", 0) > 0: lines.append("营造实付合计 " + money(year.spent))
	if year.get("market_goods", 0) > 0: lines.append("营造购入物资 " + String.num(year.market_goods / 1000.0, 2))
	if year.get("goods", 0) > 0: lines.append("营造动用库存 " + String.num(year.goods / 1000.0, 2))
	if year.get("migrants", 0) > 0: lines.append("成功落户的派遣计划共 %d 人" % year.migrants)
	for key in year.totals:
		var parts: PackedStringArray = key.split("/", true, 1)
		lines.append("%s　%s　%d 件" % [KINDS.get(parts[0], "国事"), STATUS.get(parts[1], "已结案"), year.totals[key]])
	return lines

static func year_review(player, frame: Dictionary, year_id: int) -> Dictionary:
	var length := int(frame.get("year_length", 0))
	if length <= 0 or year_id < 0: return {}
	var review := {}
	for year in frame.get("years", []):
		if year.year == year_id:
			review = {"year":year_id, "summary":year_lines(year), "entries":[]}
			break
	if review.is_empty(): return {}
	var start := length * year_id
	for row in frame.get("records", []):
		if row.open or row.date < start or row.date >= start + length: continue
		var decision := WorldClock.date_text_for_day(row.date, length) + "　" + headline(row)
		var evidence := PackedStringArray()
		var opinion := original_opinion(player, row)
		if not opinion.is_empty(): evidence.append("当时建议　" + opinion)
		if row.kind != "office" and not row.speaker.is_empty(): evidence.append(adviser(player, row.speaker))
		if row.has("employment_plan"): evidence.append(proposals(player, row))
		else:
			var note := alternate_opinion(player, row)
			if not note.is_empty(): evidence.append(note)
		review.entries.append({"id":row.id, "date":row.date, "title":decision, "result":details(player, row, length),
			"evidence":"\n".join(evidence), "kept":row.major or row.pinned})
	review.entries.sort_custom(func(a, b): return a.id > b.id if a.date == b.date else a.date > b.date)
	return review

static func tech(player, id: int) -> String:
	if id < 0 or player._country_facade == null: return ""
	var names = player._country_facade.native_catalog().get("technology_display_names", [])
	return str(names[id]) if id < names.size() else ""

static func building(player, id: int) -> String:
	if id < 0 or player._economy_facade == null: return ""
	return player._economy_facade.building_display_name(id)

static func person_name(person: Dictionary) -> String:
	if person.is_empty(): return "暂缺，由国事总览跟进"
	return Display.format_person_name(person.surname, person.given_name, int(person.get("name_disambiguator", 0)),
		person.get("culture_group_naming_format", ""), person.get("culture_group_separator", "·"))

static func office(area: String) -> String:
	return {"state":"国务", "finance":"财政", "industry":"产业"}.get(area, "国务")

static func adviser(player, person: Dictionary) -> String:
	if person.is_empty(): return "国事指引 · 暂无顾问任职"
	var role := office(str(person.get("area", "state")))
	var job := building(player, int(person.building_type_id))
	var parts := PackedStringArray([role + "顾问  " + person_name(person), ("%d岁" if person.has("birth_day") else "约%d岁") % person.age])
	if not job.is_empty(): parts.append("任职于" + job)
	if person.get("job_interest", false): parts.append("本人从业")
	if person.get("family_interest", false): parts.append("家族持有该产业")
	elif person.get("has_industries", false): parts.append("家族在境内有产业")
	return " · ".join(parts)

static func interest(person: Dictionary) -> String:
	var links := PackedStringArray()
	if person.get("job_interest", false): links.append("本人从业")
	if person.get("family_interest", false): links.append("家族持有该产业")
	return " · ".join(links)

static func same_person(a: Dictionary, b: Dictionary) -> bool:
	return not a.is_empty() and a.get("stable_id") == b.get("stable_id")

static func alternate_opinion(player, row: Dictionary) -> String:
	if not row.has("other") or row.other.is_empty() or row.status == "available": return ""
	var note := other_view(row.kind)
	if note.is_empty(): return ""
	var byline := "兼任" + office(row.other.get("area", "finance")) + "顾问" if same_person(row.speaker, row.other) else adviser(player, row.other)
	return byline + "　" + note

static func other_view(kind: String) -> String:
	match kind:
		"work", "build", "demolish": return "先核对国库能否同时负担扩建和采购。"
		"money", "tax", "budget", "trade": return "保留雇工和周转所需的资金，再考虑提高税率。"
		"expedition": return "先核对随行物资，母城也需要留粮和劳力。"
	return ""

static func title(goal: Dictionary) -> String:
	if goal.reason == "second": return "建立第二座聚落"
	if goal.key == "science" and goal.reason == "available": return "研究战团组织，开启军事"
	return TITLES[goal.key]

static func study_progress(study: Dictionary) -> String:
	if study.is_empty(): return ""
	return "队列第 %d 位，进度 %s%%" % [study.position, String.num(100.0 * float(study.points) / maxf(1, study.cost), 1)]

# The proposal carries the objective even when there is no named adviser.
static func proposal(player, plan: Dictionary, initial: Dictionary, area: String) -> String:
	var role := office(area)
	var name := role + "顾问"
	if plan.speaker.is_empty(): name = "国事指引"
	elif not same_person(plan.speaker, initial): name += " " + person_name(plan.speaker)
	var relation := interest(plan.speaker)
	if not relation.is_empty(): name += "（" + relation + "）"
	var reason := "按可增加的岗位比较" if area == "industry" else "按国库现金支出比较"
	var expense := "需现金 %s" % money(plan.quote) if plan.quote > 0 else "无需现金"
	if plan.materials > 0: expense += "，动用库存 %s" % String.num(plan.materials / 1000.0, 2)
	return "%s　%s，优先看%s。每座 %d 个岗位，%s。" % [name, reason, building(player, plan.type), plan.seats, expense]

static func proposals(player, data: Dictionary) -> String:
	if not data.has("employment_plan"): return ""
	var work: Dictionary = data.employment_plan
	var fiscal: Dictionary = data.finance_plan
	var views := PackedStringArray()
	views.append(proposal(player, work, data.speaker, "industry"))
	if work.type != fiscal.type:
		views.append(proposal(player, fiscal, data.speaker, "finance"))
	else:
		var fiscal_name := "财政顾问" if not fiscal.speaker.is_empty() else "财政角度"
		if not fiscal.speaker.is_empty() and not same_person(work.speaker, fiscal.speaker):
			fiscal_name += " " + person_name(fiscal.speaker)
			var links := interest(fiscal.speaker)
			if not links.is_empty(): fiscal_name += "（" + links + "）"
		views.append(fiscal_name + "　这项方案的现金支出也最低，仍要给日常采购留钱。")
	return "\n".join(views)

static func research_supply(player, source: Dictionary) -> String:
	var name := building(player, source.type)
	if source.has("quote"):
		return "上期科研实付为零。可查看母城的%s，建一座的现金报价为 %s，还需有人到岗。" % [name, money(source.quote)]
	var material: String = player._economy_facade.good_display_name(source.good)
	return "上期科研实付为零。%s可以产出科技点。按母城首选配方，建一座还缺%s %s，可先查市场。" % [
		name, material, String.num(source.missing / 1000.0, 3)]

static func _finance(player, f: Dictionary) -> String:
	var lines := PackedStringArray(["国库余额 %s。" % money(f.get("cash", 0))])
	var report: Dictionary = f.get("fiscal_report", {})
	if not report.is_empty():
		lines.append("%s结算，税收实收 %s，补贴与采购等支出 %s。" % [
			WorldClock.date_text_for_day(report.sample, f.year_length), money(report.collected), money(report.paid)])
	var budget: Dictionary = f.get("budget_report", {})
	if not budget.is_empty(): lines.append("当前采购日限额 %s。" % money(budget.limit))
	var shortage: Dictionary = f.get("shortage", {})
	if not shortage.is_empty():
		lines.append("母城市场的%s约有 %d%% 的需求未满足，建议先查供货和贸易。" % [
			player._economy_facade.good_display_name(shortage.good), shortage.percent])
	else: lines.append("调税前先核对家庭和产业的负担，实收要等结算。")
	return "".join(lines)

static func _advance(g: Dictionary, f: Dictionary) -> String:
	var hint: Dictionary = f.get("era_hint", {})
	var key: String = hint.get("key", "")
	if key == "reward": return hint.text
	if f.get("reward_pending", false): return "晋升已完成，请在时代界面选择奖励。"
	if key == "tech":
		if hint.missing == 0: return "本时代科技是必需条件，请在晋升界面核对研究进度。"
		return "晋升必需的本时代科技已掌握 %d / %d 项，还差 %d 项。可到研究队列查看已揭示的候选。" % [hint.current, hint.target, hint.missing]
	if key in ["population", "buildings", "trade"]:
		return "晋升条件已满足 %d / %d 项。可优先改善%s（%s），也可选其他未满足的条件。" % [f.met, f.required, hint.label, hint.text]
	var note: String = {"ready":"条件已满足，可发起晋升。", "purchasing":"正在收购物资，可暂停。",
		"completing":"物资已备齐，等待晋升结算。", "paused":"收购已暂停，可以恢复。",
		"max":"已进入最后一个时代。"}.get(g.reason, "晋升条件已满足 %d / %d 项。请核对必需条件。" % [f.met, f.required])
	if g.reason in ["purchasing", "paused"]: note += " 物资进度 %d%%。" % f.get("era_progress", 0)
	if key == "goods": note += " %s还缺 %s，建议核对采购分配。" % [hint.label, String.num(hint.missing / 1000.0, 3)]
	return note

static func advice(player, g: Dictionary, f: Dictionary) -> String:
	match g.key:
		"land":
			if g.reason == "survey": return "附近暂未找到可报价的空地。查看母城人口与资源，或另选已探索地点询价。"
			return "附近有 %d 处可询价。迁出人口会减少母城劳力，还需筹备口粮和随行物资。%s" % [g.sites.size(),
				"首次在无主地落户后开放政务。" if g.reason == "second" else "迁入己方领土只改变人口分布。"]
		"work":
			var why: String = {"staff":"先看用工缺口，扩建后也可能招不到人。", "match":"先核对岗位与人口是否匹配，再决定是否扩建。", "jobs":"先查销路，再比较扩建的岗位与支出。"}[g.reason]
			var budget := " 国库可用现金 %s。" % money(g.treasury) if g.has("employment_plan") else ""
			return "母城有 %d 人待业、%d 个空岗。%s就业由居民自行选择。%s" % [f.get("unemployed", 0), f.get("vacancies", 0), why, budget]
		"money": return _finance(player, f)
		"science":
			match g.reason:
				"available": return "战团组织已可研究。安排队列和投入后，等到掌握才能组织军队。"
				"queued": return "战团组织已排入队列。可以查看进度和投入，掌握后才能组织军队。"
				"activating": return "战团组织已完成研究，等待正式生效。"
			var option := tech(player, g.subject)
			if not option.is_empty():
				var effects = player._country_facade.native_catalog().get("technology_effect_summaries", [])
				if g.subject < effects.size() and not str(effects[g.subject]).strip_edges().is_empty():
					return "可研究「%s」。%s" % [option, str(effects[g.subject]).strip_edges()]
			return "可研究「%s」。调整投入会挤占其他研究的份额。" % option if not option.is_empty() else "查看已揭示的研究、所缺条件与投入比例。"
		"era": return _advance(g, f)
		"politics": return "查看当前体制、理念取舍和辖区。迁都前先核对目标与代价，待答事项由你亲自决定。"
		"military":
			var info: Dictionary = f.get("strength", {})
			if info.is_empty(): return "先核对兵源与补给，再征召、编组或调动军团。"
			return strength(info) + "。先查补给和兵源，再决定是否征召、编组或派出探索队。"
		"diplomacy": return "查看已接触国家的态度、来使与协定。交易等对方答复，付款以国库实际结算为准。"
	return ""

static func original_opinion(player, r: Dictionary) -> String:
	if not r.has("opinion"): return ""
	match r.topic:
		"work":
			return {"staff":"先核对劳力，扩建后可能招不到人。", "match":"待业和空岗并存，先看岗位能否匹配。",
				"jobs":"当地缺岗位，先查销路和扩建费用。"}.get(r.opinion, "")
		"land":
			return {"survey":"当时附近未找到可报价的空地，建议另选地点询价。", "second":"可在无主地建立第二座聚落，落户后开放政务。",
				"expand":"可继续开拓，迁出前为母城留足劳力与口粮。"}.get(r.opinion, "")
		"science":
			var name := tech(player, int(r.get("option", -1)))
			if r.opinion == "queued": return "战团组织正在排队，建议核对科研投入。"
			if r.opinion == "activating": return "战团组织已研究完成，需等待生效。"
			return "可研究「%s」，注意其他领域的投入。" % name if not name.is_empty() else "先查看已揭示的研究与条件。"
		"money":
			if r.has("prior_shortage"):
				return "母城的%s约有 %d%% 的需求未满足，建议先查供货和贸易。" % [
					player._economy_facade.good_display_name(r.prior_shortage.good), r.prior_shortage.percent]
			return "先查缺货和采购分配。调税后需等完整周期才能核对实收。"
		"era": return "核对晋升所需的物资和预算。"
		"politics": return "先核对辖区、体制与理念受影响的范围。"
		"military": return "先核对兵源和补给。"
		"diplomacy": return "先核对对方态度与协定条件。"
	return ""

static func strength(info: Dictionary) -> String:
	return "全国兵力 %d 人，目标 %d 人，正在征召 %d 人，训练中 %d 人" % [info.soldiers, info.target_heads, info.enlisting, info.training]

static func news_lines(rows: Array) -> PackedStringArray:
	var lines := PackedStringArray()
	var groups := {}
	for row in rows:
		var key := str(row.id)
		if row.kind in ["build", "demolish"] and row.status != "rejected":
			key = "%s/%d/%d/%s" % [row.kind, row.cell, row.subject, row.status]
		elif row.kind == "military" and row.sequence > 0 and row.status != "rejected":
			key = "%s/%d/%s" % [row.kind, row.sequence, row.status]
		if not groups.has(key): groups[key] = [row, 0]
		groups[key][1] += 1
	for value in groups.values():
		var title := headline(value[0])
		if value[1] > 1:
			if value[0].kind == "military": title = "%d 支军团　%s" % [value[1], STATUS.get(value[0].status, "有新进展")]
			else: title += "（共 %d 笔）" % value[1]
		lines.append(title)
	return lines

static func headline(r: Dictionary) -> String:
	if r.kind == "office": return person_name(r.speaker) + "　" + STATUS.get(r.status, "职务更替")
	if r.kind == "expedition" and r.status == "available" and r.cell >= 0 and r.has("estimate"):
		return "地块 %d 可询价，路程约 %d 天" % [r.cell, r.estimate]
	if r.kind == "research" and r.status == "available": return "已可研究战团组织"
	if r.kind == "era" and r.status == "available": return "可开始筹备时代晋升"
	var subject := " · 地块 %d" % r.cell if r.kind in ["expedition", "build", "demolish", "sales"] and r.cell >= 0 else ""
	if r.kind == "military" and str(r.get("action", "")).contains("corps.") and r.subject > 0: subject = " · 军团 %d" % r.subject
	var result: String = STATUS.get(r.status, "未执行，请核对最新条件")
	if r.get("unlocked", false): result += "，政务已开放"
	return "%s%s　%s" % [KINDS.get(r.kind, "国事"), subject, result]

static func _policy_details(player, r: Dictionary, lines: PackedStringArray, year_length: int) -> void:
	if r.has("weights"):
		for i in r.weights.size(): lines.append(["农业", "工程", "科学", "社会"][i] + " %s%%" % String.num(r.weights[i] / 100.0, 2))
	if r.has("allocation"):
		var names := {"treasury_share_bp":"每日国库占比", "research_share_bp":"科研", "era_share_bp":"晋升", "colonization_share_bp":"开拓"}
		if r.has("applied_day"): lines.append("%s采用，日限额 %s" % [WorldClock.date_text_for_day(r.applied_day, year_length), money(r.daily[0])])
		else: lines.append("申请分配")
		for key in names:
			var amount := int(r.get("applied", r.allocation)[key])
			var value := "%s%%" % String.num(amount / 100.0, 2).trim_suffix(".0") if amount >= 0 else ("自动分配" if r.has("applied") else "沿用")
			if amount >= 0 and r.allocation[key] < 0: value += "（沿用）"
			lines.append(names[key] + " " + value)
		if r.has("daily"):
			lines.append("当期日额　科研 %s，晋升 %s，开拓 %s" % [money(r.daily[1]), money(r.daily[2]), money(r.daily[3])])
		if r.has("budget_paid"):
			lines.append("本期实付　科研 %s，晋升 %s，开拓 %s" % [money(r.budget_paid[0]), money(r.budget_paid[1]), money(r.budget_paid[2])])
		if r.has("research_source"): lines.append("结算时的建议　" + research_supply(player, r.research_source))
	if r.kind == "family" and r.has("choice"):
		lines.append("第 %d 位候选" % (r.choice + 1))
		if r.cell >= 0: lines.append("地块 %d" % r.cell)
	if r.kind == "reward" and r.has("choice"): lines.append("第 %d 项奖励" % (r.choice + 1))
	if r.kind == "capital" and r.cell >= 0: lines.append("新都选址 · 地块 %d" % r.cell)
	if r.kind == "regime" and r.has("law"):
		for entry in player._country_facade.political_regime_catalog_view().get("definitions", []):
			if entry.id == r.law:
				lines.append(entry.display_name)
				break
	if r.kind == "research_policy" and r.has("choice"):
		if r.opcode == 9: lines.append("开启科研自动采购" if r.choice else "关闭科研自动采购")
		elif r.opcode == 8:
			lines.append(tech(player, r.subject))
			lines.append("移动到队尾" if r.choice < 0 else "移至队列第 %d 位" % (r.choice + 1))
	if r.kind == "district" and r.has("opcode"):
		lines.append({29:"设立辖区", 30:"撤销辖区", 35:"迁移治所", 36:"辖区更名", 38:"划入辖区", 39:"移出辖区", 41:"人口引导", 42:"产业导向"}.get(r.opcode, "调整辖区"))
		if r.subject > 0: lines.append("辖区 %d" % r.subject)
		if r.cell >= 0: lines.append("地块 %d" % r.cell)
		if r.has("choice") and r.opcode == 41: lines.append({0:"保持平衡", 1:"鼓励迁入", 2:"引导疏散"}.get(r.choice, "待核对"))
		if r.has("choice") and r.opcode == 42: lines.append({-1:"无导向", 0:"农业优先", 1:"采掘优先", 2:"制造优先", 3:"能源优先", 4:"知识优先"}.get(r.choice, "行业 %d" % r.choice))
	if r.kind == "ideology" and r.has("opcode"):
		lines.append({3:"开启候选", 4:"选取理念", 5:"采纳理念", 6:"移除理念", 7:"推广理念", 10:"更换候选", 11:"禁用候选"}.get(r.opcode, "理念调整"))
		if r.subject >= 0 and player._ideology_facade != null:
			for entry in player._ideology_facade.catalog_view().get("ideologies", []):
				if entry.dense_id == r.subject:
					lines.append(entry.display_name)
					break

static func details(player, r: Dictionary, year_length := 365) -> String:
	var lines := PackedStringArray()
	_policy_details(player, r, lines, year_length)
	if r.kind == "office":
		for area in r.succession:
			lines.append(office(area) + "顾问　" + person_name(r.succession[area]))
		if r.status == "retired": lines.append("卸任顾问不改变原岗位和收入。")
	if not str(r.get("label", "")).is_empty(): lines.append(r.label)
	if r.has("payment"):
		var direction := "支出" if r.outgoing else "收入"
		if r.status == "rejected": direction = "未结算的" + direction
		elif r.open: direction = "待结算的" + direction
		lines.append(direction + " " + money(r.payment))
	if r.has("action"):
		var action := String(r.action).trim_prefix("military.")
		var action_name: String = {"corps.move":"军团调动", "corps.hold":"驻防", "corps.explore":"探索", "army.move":"部队调动",
			"era.advance.start":"开始晋升采购", "era.advance.pause":"暂停晋升采购", "era.advance.resume":"恢复晋升采购",
			"corps.create":"新建军团", "train":"转训", "corps.stop":"停止调动", "army.create":"编组", "diplomacy.embargo":"禁运",
			"corps.apply_template":"应用编制", "corps.deploy_batch":"批量部署", "corps.assign_front":"部署至前线", "corps.assign_war":"派往战场",
			"corps.edit":"修订编制", "corps.template":"创建编制", "corps.remove":"撤销军团", "corps.recall":"撤回军团", "corps.open_front":"开辟战线",
			"corps.merge":"合并军团", "corps.split":"拆分军团", "scout.create":"派出斥候", "army.explore":"探索", "army.station":"转为驻军",
			"army.area_control":"区域巡防", "army.stop":"停止行军", "army.stance":"调整姿态", "army.transfer":"调拨兵力", "army.reinforce":"补员",
			"army.set_template":"设定编制", "army.rename":"部队更名", "army.disband":"解散", "army.split":"拆分部队", "army.merge":"合并部队",
			"force.set_target":"调整兵力目标", "force.set_levy":"调整征召", "force.set_auto_discharge":"自动退役", "set_mobilization":"动员等级",
			"policy.set_budget":"军费预算", "policy.set_reserve":"军需储备", "policy.set_wage":"军饷", "policy.set_procurement":"军需采购",
			"front.set_order":"战线命令", "front.set_objective":"战线目标", "war.set_strategy":"作战方针", "war.set_objective":"战争目标",
			"config.set_quality_policy":"装备品质", "config.auto_retrain":"自动转训", "barracks.pause":"调整兵营训练", "garrison.transfer_cell":"驻军转移",
			"diplomacy.defensive_pact":"共同防御", "diplomacy.non_aggression":"互不侵犯", "diplomacy.trade_agreement":"贸易协定",
			"diplomacy.open_borders":"开放边境", "diplomacy.tariff_good":"商品关税", "diplomacy.set_trade_stance":"贸易立场",
			"war.declare":"宣战", "peace.propose":"提出议和", "peace.respond":"答复来使",
			"diplomacy.tariff_default":"关税", "diplomacy.alliance":"结盟", "diplomacy.send_gift":"赠礼", "diplomacy.propose_trade":"交易提议"}.get(action, "")
		if not action_name.is_empty(): lines.append(action_name)
		if r.has("choice") and action in ["diplomacy.embargo", "diplomacy.defensive_pact", "diplomacy.non_aggression", "diplomacy.trade_agreement", "diplomacy.alliance", "diplomacy.open_borders", "force.set_levy"]:
			lines.append("开启" if r.choice == 1 else "解除")
		if r.has("choice") and action == "set_mobilization": lines.append("等级 %d" % r.choice)
		if r.has("policy_value") and action in ["policy.set_budget", "policy.set_procurement", "diplomacy.tariff_default", "diplomacy.tariff_good"]:
			lines.append("恢复默认" if r.policy_value < 0 else "%s%%" % String.num(r.policy_value / 100.0, 2))
		if r.has("destination") and r.destination > 0:
			var dest := "战场" if action == "corps.assign_war" else "编制" if action == "corps.apply_template" else "前线"
			lines.append(dest + " %d" % r.destination)
		if r.has("soldiers"): lines.append(strength(r))
		if r.has("requested"): lines.append("计划转训 %d 人" % r.requested)
		if r.has("trained"): lines.append("确认转训 %d 人" % r.trained)
		elif r.has("in_course") and r.open: lines.append("在训 %d 人，已训练 %d / %d 天" % [r.in_course, r.days_done, r.days_total])
		if r.has("quota"): lines.append("编制 %d 人，实到 %d 人" % [r.quota, r.get("heads", 0)])
		elif r.has("heads"): lines.append("兵力 %d 人" % r.heads)
		if action.ends_with(".move") and r.cell >= 0: lines.append("目的地 %d" % r.cell)
		if r.has("location"): lines.append("现处地块 %d" % r.location)
		if r.has("supply"):
			var was := "%d%% → " % roundi(r.initial_supply * 100.0 / 65536.0) if r.get("initial_supply", r.supply) != r.supply else ""
			lines.append("近三日补给 %s%d%%" % [was, roundi(r.supply * 100.0 / 65536.0)])
	if r.kind == "expedition":
		if r.subject > 0: lines.append("派遣令 %d" % r.sequence if r.sequence > 0 else "在途记录 %d" % r.id)
		if r.get("population", 0) > 0: lines.append("出发地 %d，计划迁移 %d 人" % [r.source_cell, r.population])
		if r.status == "available" and r.has("source_cell"):
			lines.append("当时可从地块 %d 出发。派遣前请核对最新人选和物资。" % r.source_cell)
		elif r.has("estimate"): lines.append("当时报价 %d 天" % r.estimate)
		if r.open and r.get("due", -1) > 0: lines.append("预计%s抵达" % WorldClock.date_text_for_day(r.due, year_length))
	if r.kind in ["research", "remove"]:
		lines.append(tech(player, r.subject))
		if r.status == "queued" and r.has("study"): lines.append(study_progress(r.study))
	if r.kind == "tax":
		var scope := String(r.get("scope", "")).split("/")
		if scope[0] == "country": lines.append("全国")
		elif scope.size() >= 2 and scope[0] == "district": lines.append("辖区 " + scope[1])
		elif scope.size() >= 2 and scope[0] == "cell": lines.append("地块 " + scope[1])
		if r.subject >= 0 and r.subject < 5: lines.append(["所得税", "消费税", "营业税", "进口税", "出口税"][r.subject])
		if r.get("tax_item", -1) >= 0:
			if r.subject == 2: lines.append(building(player, r.tax_item))
			elif r.subject in [1, 3, 4]: lines.append(player._economy_facade.good_display_name(r.tax_item))
		if r.has("rate"): lines.append("定额 %s" % money(r.rate) if r.get("mode", 0) == 1 else "税率 %s%%" % String.num(r.rate / 100.0, 2))
		elif r.status != "rejected": lines.append("已清除相应设置")
		if r.has("actual"):
			lines.append("本税种全国实收 %s，税基 %s" % [money(r.actual), money(r.base_after)])
			lines.append("此前等长周期实收 %s，税基 %s。同期变化还受其他因素影响" % [money(r.baseline), money(r.base_before)] if r.comparable else "缺少等长基期，暂不能比较")
	if r.kind in ["build", "demolish"]:
		lines.append(building(player, r.subject))
		if r.has("ordered_units"):
			if r.kind == "demolish": lines.append("计划拆除 %d 座，实际拆除 %d 座" % [r.ordered_units, r.accepted_units])
			elif r.status == "rejected": lines.append("申请建造 %d 座，未开工" % r.ordered_units)
			else: lines.append("开工 %d 座" % r.accepted_units)
		if r.kind == "build" and r.has("prior_quote"): lines.append("当时每座报价 %s" % money(r.prior_quote))
		lines.append("实付 %s" % money(r.get("paid", 0)))
		if r.get("goods", 0) > 0: lines.append("动用库存 %s" % String.num(r.goods / 1000.0, 2))
		if r.get("market_goods", 0) > 0: lines.append("市场购入 %s" % String.num(r.market_goods / 1000.0, 2))
		if r.status == "started" and r.has("due"): lines.append("预计%s竣工" % WorldClock.date_text_for_day(r.due, year_length))
		if r.has("completed_units"):
			lines.append("%s竣工 %d 座" % [WorldClock.date_text_for_day(r.first_output_day, year_length), r.completed_units])
		elif r.has("first_output_day"): lines.append("%s确认当地同业新增产能" % WorldClock.date_text_for_day(r.first_output_day, year_length))
		if r.has("idle_now"): lines.append("母城待业 %d → %d 人" % [r.unemployed, r.idle_now])
	if r.kind in ["build", "sales"]:
		if r.kind == "sales":
			lines.append("%s扩建后，当期同业产出 %s，售出 %s" % [building(player, r.subject), String.num(r.output / 1000.0, 2), String.num(r.sold / 1000.0, 2)])
		if r.has("retained"): lines.append("当地同业当期未售留存 %s" % String.num(r.retained / 1000.0, 2))
		if r.has("stock"):
			var product: String = player._economy_facade.good_display_name(r.product)
			var previous := String.num(r.stock_before / 1000.0, 2) + " → " if r.get("stock_comparable", false) else ""
			lines.append("所属市场%s库存 %s%s，近期需求均值 %s" % [product, previous, String.num(r.stock / 1000.0, 2), String.num(r.demand / 1000.0, 2)])
			if (r.status == "check_sales" or r.kind == "sales") and r.has("processor"):
				lines.append("本地%s可加工%s，可核对原料需求" % [building(player, r.processor), product])
		if r.has("now"): lines.append("当地同业到岗 %s%d 人，包含同期其他变化" % ["%d → " % r.before if r.baseline_known else "", r.now])
	if r.status == "rejected" or not STATUS.has(r.status):
		var reason := String(r.get("reason", r.status))
		if r.kind in ["expedition", "cancel"]: lines.append(PlayerController._colonization_command_message(reason.to_lower()))
		elif r.kind in ["build", "demolish"]: lines.append(CellInspectorViewModel.CONSTRUCTION_REASON_TEXT.get(reason, "请重新核对建造条件。"))
		else: lines.append({"embargo_active":"禁运仍在生效，须先核对贸易限制。", "diplomacy_payment_failed":"款项未到账，交易没有结算。",
			"procurement_share_over_allocated":"科研、晋升和开拓的份额合计超过 100%，原分配继续执行。",
			"procurement_share_invalid":"采购占比超出可用范围，请重新核对。", "procurement_country_invalid":"当前国家无法调整采购分配。",
			"proposal_withdrawn":"对方的提议已经失效，未达成协议。", "diplomacy_reply_rejected":"答复未能送达，请核对外交现状。",
			"military_path_unreachable":"无法到达目的地，请查看通行路线。", "command_no_training_garrison":"当地没有可用的驻军。",
			"technology_locked":"须先掌握相应科技。", "era_reward_modifier_commit_missing":"奖励效果未能生效，请返回时代界面。"}.get(reason, "请回到原入口核对条件（%s）" % reason))
	return " · ".join(lines)
