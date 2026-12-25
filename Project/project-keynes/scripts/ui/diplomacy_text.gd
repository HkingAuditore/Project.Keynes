extends RefCounted
class_name DiplomacyText

## 外交代码到中文的唯一对照。后台只发布代码和数值；新增代码必须在这里补文案，
## `tests/ui/diplomacy_projection_test.gd` 会拿原生源码里的代码逐个核对。

const OPINION := {
	"base_affinity": "民风亲疏",
	"border_friction": "接壤摩擦",
	"power_balance": "国力悬殊",
	"common_enemies": "共同敌人",
	"common_allies": "共同盟友",
	"treaty_bonus": "现有条约",
	"trade_and_tariff": "贸易政策",
	"war_and_truce": "战争旧怨",
	"dynamic_events": "近期往来",
}

const ACCEPTANCE := {
	"base_reluctance": "天然顾虑",
	"opinion": "对我好感",
	"reputation": "外交信誉",
	"allies": "已是盟友",
	"defensive_pact": "防御协定",
	"non_aggression": "互不侵犯",
	"deterrence": "我方国力",
	"open_borders": "开放边境",
	"common_enemies": "共同敌人",
	"existing_allies": "已有盟友",
	"at_war": "正在交战",
	"embargo_active": "贸易禁运",
	"recent_breach": "撕约未久",
	"deal_pending": "付款途中",
}

## 命令被拒或条件不符时，写在按钮旁的短句。
const REASON := {
	"opinion_too_low": "意愿不足",
	"embargo_active": "须先解除禁运",
	"recent_breach": "撕约冷却中",
	"at_war": "交战中",
	"deal_pending": "条约付款途中",
	"deal_reparations_due": "战争赔款未清",
	"gift_no_income": "本国没有足够收入",
	"gift_treasury_short": "国库现金不足",
	"gift_on_the_way": "上一份礼物还在路上",
	"command_country_unknown": "该国已不存在",
	"war_bad_opponent": "无法对该国宣战",
	"war_already_active": "正在交战",
	"war_truce_active": "停战中",
	"war_allies": "双方结盟，须先解盟",
	"war_defensive_pact_active": "防御协定生效中",
	"war_defensive_cooldown": "防御协定冷却中",
	"war_non_aggression_active": "互不侵犯生效中",
	"war_breach_cooldown": "撕约冷却中",
	"war_alliance_cooldown": "解盟冷却中",
	"war_no_soldiers": "没有可用兵力",
	"offer_value_too_low": "报价不足，对方不愿接受",
	"trade_empty_or_too_large": "交易清单为空或项数过多",
	"trade_treasury_short": "国库现金不足",
	"trade_target_treasury_short": "对方国库现金不足",
	"trade_cannot_cede_last_cell": "不能转让最后一处领土",
	"trade_cell_is_capital": "不能交易首都所在地块",
	"trade_cell_occupied": "被占领地块不可交易",
	"trade_cell_in_combat": "交战中的地块不可交易",
	"trade_cell_not_owned": "该地块不属于交易方",
	"trade_both_sides_cash": "双方不可同时列出现金",
	"trade_no_embargo_to_lift": "当前并无生效禁运可解除",
	"trade_tariff_already_lower": "当前关税已不高于该上限",
	"treaty_already_active": "该条约已经生效",
}

const STANCE := {"favour": "优惠", "normal": "正常", "restrict": "限制", "embargo": "禁运", "custom": "自定义"}


const TREATY := {1: "开放边境", 2: "互不侵犯", 3: "同盟", 4: "防御协定", 5: "互惠通商"}

## 往来记录。键为后台的记录种类；数组依次是我方、对方所为。
const HISTORY := {
	1: ["签订%s", "签订%s"], 2: ["谢绝%s", "拒绝%s"], 3: ["我方终止%s", "对方终止%s"], 4: ["%s期满", "%s期满"],
	6: ["我方贸易改为%s", "对方贸易改为%s"], 7: ["送出 %s 金币", "收到 %s 金币"],
	8: ["付款未成", "对方付款未成"], 9: ["我方应约参战", "对方应约参战"], 10: ["我方未应参战之请", "对方未应参战之请"],
	11: ["议和", "议和"], 12: ["我方拒绝议和", "对方拒绝议和"], 13: ["约定未能成立", "约定未能成立"],
	14: ["达成双边交易", "达成双边交易"], 15: ["我方拒绝交易", "对方拒绝交易"],
}


static func history(row: Dictionary) -> String:
	var kind := int(row.get("kind", 0))
	if not HISTORY.has(kind):
		return ""
	var text := String(HISTORY[kind][0 if bool(row.get("ours", false)) else 1])
	var subject := ""
	match kind:
		1, 2, 3, 4: subject = String(TREATY.get(int(row.get("detail", 0)), "赠礼"))
		6: subject = String(STANCE.values()[clampi(int(row.get("detail", 1)), 0, 3)])
		7: subject = str(int(row.get("value", 0)) / 10000)
	return "%s　%s" % [date(int(row.get("day", 0))), text % subject if text.contains("%s") else text]


static func reason(code: String) -> String:
	return String(REASON.get(code, ""))


static func date(day: int) -> String:
	return WorldClock.date_text_for_day(day)


static func tier(opinion: int) -> String:
	if opinion >= 60:
		return "亲密"
	if opinion >= 20:
		return "友善"
	if opinion > -20:
		return "中立"
	return "冷淡" if opinion > -60 else "敌视"


static func signed(value: int) -> String:
	return "%+d" % value if value != 0 else "0"
