extends RefCounted

## 来使事件与外交通知的全部文案。数值、国名、日期由后台填入 {占位符}，这里不写死。
## `bodies` 依次用于：我方对来使国友善、平常、冷淡。
## `refuse` 是默认选项：关闭暂停或屏蔽弹窗时自动选它，不得写成任何承诺。

const EVENTS := {
	"open_borders": {
		"title": "{from}请开边境",
		"bodies": [
			"{from}的使者说，两国往来已久，关口的木栅早该撤了。他们愿意先撤自己那一侧。",
			"{from}送来一份通行约书：双方军队可以借道，各自约束，不得滋扰。",
			"{from}与我们并不亲近，这次却提议互开关口。使者只说，绕路的代价两国都在付。",
		],
		"accept": {"text": "准许通行", "effects": ["双方好感 {goodwill}", "双方军队可以过境"],
			"done": "关口开了", "after": "使者带着约书回去，守关的人收起了木栅。"},
		"refuse": {"text": "婉拒", "effects": ["没有惩罚", "对方半年内不再提"],
			"done": "关口照旧", "after": "使者没有多说，收好约书离开了。"},
	},
	"non_aggression": {
		"title": "{from}愿立互不侵犯之约",
		"bodies": [
			"{from}的使者说，两国没有非打不可的理由，不如写下来，让后来的人也记得。",
			"{from}提议立约：期限之内，谁也不先动兵。约书已经用了他们的印。",
			"{from}信不过我们，正因如此才要一纸约书。使者把话说得很直。",
		],
		"accept": {"text": "立约", "effects": ["双方好感 {goodwill}", "{years} 年内互不宣战", "撕约会使好感大跌，并禁战一年"],
			"done": "约书已定", "after": "两份约书各留一份，印泥还没有干。"},
		"refuse": {"text": "婉拒", "effects": ["没有惩罚", "对方半年内不再提"],
			"done": "没有立约", "after": "使者记下答复，当天便启程了。"},
	},
	"alliance": {
		"title": "{from}请求结盟",
		"bodies": [
			"{from}的使者带来结盟的约书。他说，朋友之间本不需要这个，可打仗的时候需要。",
			"{from}提议结盟：一方有战事，另一方会被请求出兵。使者在等一个明白的答复。",
			"{from}并不喜欢我们，但他们更怕别的邻国。使者没有掩饰这一点。",
		],
		"accept": {"text": "结盟", "effects": ["双方好感 {goodwill}", "双方军队可以过境", "对方开战时会请我们出兵",
			"拒绝盟友的防守求援会失去同盟并损及外交信誉"],
			"done": "两国结盟", "after": "约书当众宣读。从今天起，{from}的敌人也会打量我们。"},
		"refuse": {"text": "暂不结盟", "effects": ["没有惩罚", "对方半年内不再提"],
			"done": "没有结盟", "after": "使者说他明白，约书原样带了回去。"},
	},
	"defensive_pact": {
		"title": "{from}提议缔结防御协定",
		"bodies": [
			"{from}的使者说，世道不太平，若有一方遭人攻打，另一方理当出手相护。",
			"{from}送来一份防御协定：仅在缔约方遭到宣战时互相驰援，不涉主动出征。",
			"{from}虽与我们并不热络，但眼下都担心外敌，因此提议守望相助。",
		],
		"accept": {"text": "缔结防御协定", "effects": ["双方好感 {goodwill}", "对方遭袭时会请我方防守参战",
			"拒绝防守求援或毁约将损及外交信誉"],
			"done": "防御协定已成", "after": "两国互许守望之约，各自记入国书。"},
		"refuse": {"text": "婉拒", "effects": ["没有惩罚", "对方半年内不再提"],
			"done": "未签防御协定", "after": "使者收好国书，告辞离去。"},
	},
	"trade_agreement": {
		"title": "{from}请签互惠通商协定",
		"bodies": [
			"{from}的使者带来商约：两国互免禁运、压低关税，让商队往来更顺畅。",
			"{from}提议签订互惠通商协定，{years} 年内双方维持优惠关税并不得互相禁运。",
			"{from}虽对我们有所保留，但算过商税账后，还是派人来谈通商之约。",
		],
		"accept": {"text": "签订商约", "effects": ["双方好感 {goodwill}", "{years} 年内互免禁运且关税不超过优惠档"],
			"done": "商约已定", "after": "双边商约盖印生效，关口随即下调了商税。"},
		"refuse": {"text": "婉拒", "effects": ["没有惩罚", "对方半年内不再提"],
			"done": "未签商约", "after": "使者记下答复，带着商约离开了。"},
	},
	"trade": {
		"title": "{from}派使者前来交易",
		"bodies": [
			"{from}的使者摊开一份交易单，言明双方各取所需，若觉得公道便可当场落印。",
			"{from}送来一份双边交易提议，条件列在单上，请我国斟酌。",
			"{from}带着一份交易单上门，态度算不上热切，但价码写得很明白。",
		],
		"accept": {"text": "达成交易", "effects": ["按清单立即交割，双方好感 {goodwill}"],
			"done": "交易达成", "after": "双方交换文书，约定的款项、领土与条款随即生效。"},
		"refuse": {"text": "拒绝交易", "effects": ["没有惩罚", "对方半年内不再重复此议"],
			"done": "拒绝交易", "after": "使者收起交易单，告辞离去。"},
	},
	"gift": {
		"title": "{from}送来礼物",
		"bodies": [
			"{from}的车队到了，箱子在堂前打开。使者说，只是一点心意。",
			"{from}送来一份礼金，没有附带条件。使者请我们过目。",
			"{from}忽然示好，送来礼金。殿上有人小声说，这钱收下容易，还起来难。",
		],
		"accept": {"text": "收下", "effects": ["国库收入 {amount} 金币", "我国对其好感 {goodwill}"],
			"done": "礼物收下了", "after": "礼金将入国库。"},
		"refuse": {"text": "退回", "effects": ["没有惩罚", "对方半年内不再送"],
			"done": "礼物退回", "after": "箱子重新封好，车队掉头回去了。"},
	},
	"call_to_arms": {
		"title": "{from}求援",
		"bodies": [
			"{enemy}打进了{from}。使者是连夜赶来的，靴子上还有泥。他只说了一句：约书上写着的。",
			"{enemy}向{from}开战。使者呈上同盟约书，请我们履行。",
			"{enemy}攻打{from}。两国早已生分，但约书还在，使者把它摊在桌上。",
		],
		"accept": {"text": "出兵相助", "costly": true, "effects": ["与{enemy}开战", "{enemy}对我好感 {goodwill}"],
			"done": "我们参战了", "after": "使者行了礼，转身就走。他还要赶回前线。"},
		"refuse": {"text": "拒绝", "costly": true, "effects": ["{from}对我好感 -{penalty}", "同盟解除", "{days} 日内双方不能宣战"],
			"done": "没有出兵", "after": "使者把约书留在桌上，没有带走。"},
	},
	"call_to_attack": {
		"title": "{from}邀我出兵",
		"bodies": [
			"{from}已对{enemy}开战。使者说，盟友一起去，仗会短一些。",
			"{from}向{enemy}宣战，请我们以盟友身份出兵。",
			"{from}先动了手，事后才来找盟友。使者说话时不太看人。",
		],
		"accept": {"text": "出兵相助", "costly": true, "effects": ["与{enemy}开战", "{enemy}对我好感 {goodwill}"],
			"done": "我们参战了", "after": "军令与使者同时出了城门。"},
		"refuse": {"text": "拒绝", "costly": true, "effects": ["{from}对我好感 -{penalty}", "同盟保留"],
			"done": "没有出兵", "after": "使者说他会如实转告。这场仗是他们自己挑的。"},
	},
	"peace": {
		"title": "{from}求和",
		"bodies": [
			"{from}的使者穿过战线来到这里。条款写在一张纸上，字数不多。",
			"{from}派人送来和约。战线上暂时没有动静，双方都在等这张纸的答复。",
			"{from}要求停战，措辞并不客气。使者把条款逐条念了一遍。",
		],
		"accept": {"text": "接受和约", "effects": ["战争结束，{days} 日内停战", "双方好感 {goodwill}"],
			"done": "停战了", "after": "使者带着用过印的和约回去。前线的号角晚了半日才停。"},
		"refuse": {"text": "继续作战", "costly": true, "effects": ["战争继续", "对方半年内不再提"],
			"done": "战争继续", "after": "使者折好那张纸，原路穿过了战线。"},
	},
	"expiring": {
		"title": "与{from}的约书将满",
		"bodies": [
			"与{from}的互不侵犯约书将在 {date} 期满。约书一失效，双方便可宣战。",
			"与{from}的互不侵犯约书将在 {date} 期满。约书一失效，双方便可宣战。",
			"与{from}的互不侵犯约书将在 {date} 期满。约书一失效，双方便可宣战。",
		],
		"accept": {"text": "提议续签", "effects": ["由{from}答复"],
			"done": "续约书已送出", "after": "续约书已递出。"},
		"refuse": {"text": "任其到期", "effects": ["约书按期失效，没有惩罚"],
			"done": "不再续签", "after": "约书会在期满那天自然作废。"},
	},
}

## 键为后台的条款编号（MilitaryPeaceTermKind）。来使国提出，我方承担。
const TERMS := {
	"0": "双方停战，各守旧界",
	"1": "我方割让{place}",
	"2": "我国并入{from}",
	"3": "我方赔款 {amount} 金币",
	"4": "我方分 {count} 期赔款，每期 {amount} 金币",
	"5": "我方交付{good} {amount} 单位",
	"6": "归还占领地{place}",
	"at_war": "{from}正与{enemies}交战",
}

const TRADE_TERMS := {
	"get_cash": "我方获得 {amount} 金币",
	"give_cash": "我方支付 {amount} 金币",
	"get_cell": "我方获得地块：{place}",
	"give_cell": "我方转让地块：{place}",
	"treaty": "双方缔结：{treaty}",
	"get_lift_embargo": "{from}解除对我国禁运（锁定 5 年）",
	"give_lift_embargo": "我国解除对{from}禁运（锁定 5 年）",
	"get_tariff_cap": "{from}将对我国关税上限降至 {rate}%（锁定 5 年）",
	"give_tariff_cap": "我国将对{from}关税上限降至 {rate}%（锁定 5 年）",
}

const TREATIES := {
	"open_borders": "开放边境",
	"non_aggression": "互不侵犯",
	"alliance": "同盟",
	"defensive_pact": "防御协定",
	"trade_agreement": "互惠通商",
	"gift": "赠礼",
}
const STANCES := {0: "优惠", 1: "正常", 2: "限制", 3: "禁运"}

## 键为后台的记录种类；值为 [标题, 正文]。
const NOTICES := {
	"signed": ["{from}答应了", "{from}同意{treaty}，约书已生效。"],
	"refused": ["{from}没有答应", "{from}拒绝了我方提出的{treaty}。"],
	"broken": ["{from}毁约", "{from}终止了与我国的{treaty}。"],
	"expired": ["约书期满", "与{from}的{treaty}约书已经期满。"],
	"trade": ["{from}调整贸易政策", "{from}对我国贸易改为{stance}。"],
	"gift_sent": ["礼物已送达", "{from}收下 {amount} 金币，对我好感 +{goodwill}。"],
	"gift_received": ["礼金到账", "{from}赠送的 {amount} 金币已经入库。"],
	"payment_failed": ["付款没有成功", "国库现金不足，给{from}的 {amount} 金币没有付出，约定作废。"],
	"payment_missing": ["对方没有付款", "{from}付不出约定的 {amount} 金币，此事作罢。"],
	"joined": ["{from}应约参战", "{from}履行盟约，加入了我方的战争。"],
	"stayed_out": ["{from}没有出兵", "{from}拒绝了我方的参战请求。"],
	"peace_refused": ["{from}拒绝议和", "{from}没有接受我方的和约，战争继续。"],
	"void": ["约定没有成立", "与{from}的约定在答复途中已失去条件，没有生效。"],
	"trade_deal": ["双边交易达成", "与{from}的双边交易已交割完成。"],
	"trade_refused": ["{from}拒绝交易", "{from}没有接受我方提出的交易条件。"],
}

const WARS := {
	"attacked": ["对玩家宣战", "{from}对我国宣战。"],
	"with_allies": "{allies}同日参战。",
	"enemy_ally": ["敌方盟友参战", "{from}应{ally}之请，对我国开战。"],
	"our_join": ["应盟友之请参战", "应{ally}之请，我国对{enemy}开战。"],
	"ours": ["本国宣战", "我国对{enemy}宣战。"],
}


static func packet() -> Dictionary:
	return {"events": EVENTS, "terms": TERMS, "trade_terms": TRADE_TERMS,
		"treaties": TREATIES, "stances": STANCES, "notices": NOTICES, "wars": WARS}
