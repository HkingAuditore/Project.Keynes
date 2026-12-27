extends RefCounted

## Turns the published fronts, corps and offers into the words the pages print.
## Pure: it judges nothing itself, every verdict and number is the executor's.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")

const ORDERS := ["固守", "稳步推进", "全力进攻", "撤回中"]
# The player picks one of the first three; calling corps off is a recall.
const STANCES := 3
const ORDER_TIPS := [
	"不进攻",
	"状态 ≥75% 进攻",
	"状态 ≥25% 进攻",
]
const VERDICTS := {"unknown": "敌情不明", "weak": "明显劣势", "behind": "略处劣势", "even": "僵持",
	"ahead": "略占优势", "strong": "明显优势"}
const SUPPLY := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
const SHORTAGES := {"disconnected": "路线中断", "funds": "军费不足", "market": "市场缺货", "transport": "运输损耗"}
const ACTIVITY := ["待命", "前往战线", "驻守中", "推进中", "休整中", "接触中断",
	"无路可走", "返回途中", "待命", "交战中", "等待补员", "没有可返回的驻地"]
const PAUSED := {"supply": "军需", "ration": "口粮", "organization": "组织度", "morale": "士气"}
const UNAVAILABLE := {"empty": "还没有兵员", "withdraw": "这条线正在撤回", "busy": "忙碌，暂时调不动",
	"route": "没有可走的路线", "contact": "接触已中断", "planning": ""}
const ROLES := ["守线", "突破", "破城"]
const DIRECTIONS := [["西", "东"], ["北", "南"]]


static func verdict_color(verdict: String) -> Color:
	match verdict:
		"ahead", "strong": return Kit.OURS
		"weak", "behind": return Kit.FOE
	return Kit.MUTED


# ── names ────────────────────────────────────────────────────────────────

## Region first: a front spans many cells and should keep its name.
static func place(vm: MilitaryViewModel, cells: Array) -> String:
	var votes := {}
	for cell in cells:
		var region: String = vm.MilitaryCellNames._region_name(vm, int(cell))
		if region.is_empty():
			region = vm.settlement_name(int(cell))
		if not region.is_empty():
			votes[region] = int(votes.get(region, 0)) + 1
	var best := ""
	for region in votes:
		if best.is_empty() or votes[region] > votes[best] or (votes[region] == votes[best] and region < best):
			best = region
	return best


static func _middle(vm: MilitaryViewModel, cells: Array) -> Vector2:
	var map = vm._map()
	var width := int(map.width) if map != null and "width" in map else 0
	if width <= 0 or cells.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for cell in cells:
		sum += Vector2(int(cell) % width, floori(float(cell) / width))
	return sum / cells.size()


## `bases` maps an identity to its plain name. Two of the same name are told
## apart by the side they lie on, more of them by number.
static func distinct(bases: Dictionary, spots: Dictionary, suffix: String) -> Dictionary:
	var groups := {}
	for id in bases:
		groups.get_or_add(bases[id], []).append(id)
	var names := {}
	for base in groups:
		var ids: Array = groups[base]
		ids.sort()
		if ids.size() == 1:
			names[ids[0]] = base + suffix
			continue
		if ids.size() == 2:
			var apart: Vector2 = spots.get(ids[1], Vector2.ZERO) - spots.get(ids[0], Vector2.ZERO)
			if apart.length() >= 1.0:
				var axis := 0 if absf(apart.x) > absf(apart.y) else 1
				var second := int(apart[axis] > 0.0)
				names[ids[0]] = base + DIRECTIONS[axis][1 - second] + suffix
				names[ids[1]] = base + DIRECTIONS[axis][second] + suffix
				continue
		for index in ids.size():
			names[ids[index]] = "%s%s %d" % [base, suffix, index + 1]
	return names


static func front_names(vm: MilitaryViewModel) -> Dictionary:
	var snap := vm.snapshot()
	var enemies := {}
	for war in snap.get("wars", []):
		enemies[int(war.war_id)] = vm.war_card(war).enemy_name
	var bases := {}
	var spots := {}
	for line in snap.get("fronts", []):
		var cells := Array(line.get("objective_candidates", []))
		var name := place(vm, cells)
		if name.is_empty():
			name = "对" + String(enemies.get(int(line.war_id), "敌"))
		bases[int(line.front_id)] = name
		spots[int(line.front_id)] = _middle(vm, cells)
	return distinct(bases, spots, "线")


static func corps_names(snap: Dictionary) -> Dictionary:
	var counts := {}
	var names := {}
	for row in snap.get("corps", []):
		var name := String(row.get("name", ""))
		names[int(row.id)] = name if not name.is_empty() else "第 %d 军团" % row.id
		counts[names[int(row.id)]] = int(counts.get(names[int(row.id)], 0)) + 1
	for id in names:
		if counts[names[id]] > 1:
			names[id] = "%s #%d" % [names[id], id]
	return names


# ── fronts ───────────────────────────────────────────────────────────────

## Fulfilled share of today's rations, 0..1; -1 when nobody needed any.
static func ration_share(line: Dictionary) -> float:
	for flow in line.get("supply_flow", []):
		if int(flow.class_id) == 0 and int(flow.get("daily_need", 0)) > 0:
			return clampf(float(flow.fulfilled) / float(flow.daily_need), 0.0, 1.0)
	return -1.0


const POSTURES := {
	"battle": "会战中",
	"pushing": "我方推进",
	"pushed": "敌方推进",
	"stalemate": "僵持对峙",
	"uncovered": "无人驻守",
}

static func signed_score(points: float) -> String:
	return "0.0" if absf(points) < 0.05 else "%+.1f" % points

static func posture_color(posture: String) -> Color:
	match posture:
		"battle": return Kit.WARN
		"pushing": return Kit.OURS
		"pushed", "uncovered": return Kit.FOE
	return Kit.MUTED

## The one thing to know about a line, for the list: [text, colour].
static func headline(line: Dictionary) -> Array:
	if not line.get("active", false):
		return ["已结束", Kit.MUTED]
	if line.get("uncovered", false):
		return ["无人驻守", Kit.FOE]
	var food := ration_share(line)
	if food >= 0.0 and food < 0.5:
		return ["缺粮", Kit.FOE]
	var posture := String(line.get("posture", ""))
	if POSTURES.has(posture):
		return [POSTURES[posture], posture_color(posture)]
	var verdict := String(line.get("assessment", {}).get("verdict", "unknown"))
	return [VERDICTS[verdict], verdict_color(verdict)]


static func own_text(outlook: Dictionary) -> String:
	var heads := "%s 人" % Kit.heads(outlook.get("own_heads", 0))
	if not outlook.has("own_power"):
		return heads
	if outlook.has("effective_power"):
		return "有效战力 %s" % Kit.heads(outlook.effective_power)
	return "战力 %s（%s）" % [Kit.heads(outlook.own_power), heads]


## Strength first when the line publishes it; a quote for a new line has heads only.
static func enemy_text(outlook: Dictionary) -> String:
	var known := String(outlook.get("enemy_known", "none"))
	var rated := outlook.has("enemy_power_min")
	if known != "full" and known != "partial":
		return "战力未知" if rated else "兵力未知"
	var least := "至少" if known == "partial" else ""
	var heads := "%s 人" % Kit.heads(outlook.get("enemy_heads_min", 0))
	if not rated:
		return ("至少 " if known == "partial" else "") + heads
	if known == "full" and outlook.has("opposing_power"):
		return "有效战力 %s" % Kit.heads(outlook.opposing_power)
	return "战力%s %s（%s）" % [least, Kit.heads(outlook.enemy_power_min), heads]


## At most three reasons, as [good for us, text].
static func reasons(line: Dictionary) -> Array:
	var out := []
	var food := ration_share(line)
	if food >= 0.0 and food < 0.995:
		out.append([false, "口粮只有 %d%%" % roundi(food * 100.0) if food < 0.5 else "口粮 %d%%" % roundi(food * 100.0)])
	for factor in line.get("assessment", {}).get("factors", []):
		var effect := int(factor.effect_bp)
		var good := effect > 0 if factor.ours else effect < 0
		var text := ""
		match String(factor.code):
			"fort": text = "我方城防" if factor.ours else "敌方城防"
			"terrain": text = "地形对我方有利" if good else "地形对敌有利"
			"river": text = "敌军须渡河" if factor.ours else "要渡河进攻"
			"first_month": text = "开战首月，我方有备" if factor.ours else "开战首月，敌方有备"
			"condition": text = "部队状态不足"
			"crowded": text = "预备队越多，新增战力越少"
			"shelter": text = "地形和城防可依托" if good else "地势不利防守"
		if not text.is_empty():
			out.append([good, text])
	return out.slice(0, 3)


static func deployment_text(view: Dictionary) -> String:
	if view.get("enemy_known", "none") != "full" or not view.has("front_width"):
		return ""
	var total := "总战力  我 %s（%s人） · 敌 %s（%s人）" % [Kit.heads(view.own_power),
		Kit.heads(view.own_heads), Kit.heads(view.enemy_power_min), Kit.heads(view.enemy_heads_min)]
	var line := "%d 处接触 · 宽度 %s · 展开 %s · 预备 %s" % [view.contacts,
		Kit.heads(view.front_width), Kit.heads(view.deployed), Kit.heads(view.reserves)]
	var chance := int(view.get("win_bp", -1))
	if chance >= 0:
		line += "\n预计会战胜率约 %.1f%% · 日常推进 %+.1f%%" % [chance / 100.0, view.daily_bp / 100.0]
	return total + "\n" + line


static func forecast(vm: MilitaryViewModel, line: Dictionary, compact := false) -> String:
	var view: Dictionary = line.get("assessment", {})
	if not line.get("active", false):
		return "重新接触前按兵不动"
	if line.get("uncovered", false):
		return "无人驻守"
	if int(view.get("own_heads", 0)) <= 0:
		return "军团还在补员"
	var food := ration_share(line)
	if food >= 0.0 and food < 0.5:
		return "缺粮"
	var verdict := String(view.get("verdict", "unknown"))
	if verdict == "unknown":
		return ""
	if not view.get("attacking", false):
		return {"strong": "守得住", "ahead": "守得住", "even": "勉强守得住", "behind": "有被突破的危险",
			"weak": "很可能守不住"}[verdict]
	if view.get("blocked", false):
		return "目标方向缺少进攻部队" if int(view.get("target_cell", -1)) < 0 else "目标方向战力不足，暂时无法突破"
	if view.get("enemy_known", "none") == "partial" and int(view.get("days_min", -1)) < 0:
		return "敌情不全" if compact else "仅见部分敌军，无法估计推进时间"
	var low := int(view.get("days_min", -1))
	var high := int(view.get("days_max", -1))
	var goal := vm.cell_name(int(view.get("target_cell", -1)))
	if low < 0:
		return "难以攻克%s" % goal
	if high < 0:
		return "预计 %d 天以上" % low
	if compact:
		return "%s · 约 %s 天" % [goal, str(low) if low == high else "%d–%d" % [low, high]]
	var progress := clampi(roundi(float(line.get("push_q16", 32768)) * 100.0 / 65536.0), 0, 100)
	return "我军正逼近%s，进度 %d%%，约 %s 天" % [goal, progress, str(low) if low == high else "%d–%d" % [low, high]]


static func shortages(line: Dictionary) -> Array:
	var out := []
	for flow in line.get("supply_flow", []):
		var need := int(flow.get("daily_need", 0))
		if need <= 0 or int(flow.fulfilled) >= need:
			continue
		var why := PackedStringArray()
		for code in SHORTAGES:
			if int(flow.get("reasons", {}).get(code, 0)) > 0:
				why.append(SHORTAGES[code])
		out.append([SUPPLY[flow.class_id], "%d%%" % floori(100.0 * float(flow.fulfilled) / need), "、".join(why)])
	return out


# ── corps ────────────────────────────────────────────────────────────────

## Where a corps is and what it is doing: [text, colour].
static func corps_status(row: Dictionary, fronts: Dictionary) -> Array:
	if row.get("closing", false):
		return ["解散中", Kit.MUTED]
	var activity := int(row.get("activity", 0))
	if activity in [5, 6, 11]:
		return [ACTIVITY[activity], Kit.FOE]
	if int(row.get("scouting_heads", 0)) > 0:
		return ["侦查中", Kit.INK]
	if row.get("opening", false):
		return ["去开辟新战线", Kit.INK]
	if row.get("recalling", false):
		return ["返回途中", Kit.MUTED]
	var front := int(row.get("front_id", 0))
	if front:
		return [fronts.get(front, "战线"), Kit.OURS]
	if int(row.get("actual_heads", 0)) <= 0:
		if String(row.get("fill_status", "")) == "standby":
			return ["平时休编", Kit.MUTED]
		return ["等待兵员", Kit.WARN]
	if int(row.get("marching_heads", 0)) > 0:
		return ["行军中", Kit.INK]
	return ["空闲", Kit.MUTED]


## The line below the numbers: how the corps gets to full strength.
static func fill_text(row: Dictionary) -> String:
	var coming := int(row.get("incoming_heads", 0))
	var short := int(row.get("unassigned_heads", 0))
	match String(row.get("fill_status", "")):
		"full": return "已满编"
		"standby": return "平时休编，开战自动征召"
		"empty": return "还没有设置编制"
		"settling": return ""
		"returning": return "%s 人正在返回驻地" % Kit.heads(row.get("returning_heads", 0))
		"marching": return "%s 人补员在途，%d 天后满编" % [Kit.heads(coming), int(row.get("fill_days", 0))]
	if coming > 0:
		return "%s 人补员在途，还缺 %s 人" % [Kit.heads(coming), Kit.heads(short)]
	return "还缺 %s 人，等待征募和训练" % Kit.heads(short) if short > 0 else ""


## Shares of foot, horse and guns, 0..1. `pairs` is [unit, heads, ...].
static func role_shares(vm: MilitaryViewModel, pairs) -> Array:
	var sums := [0.0, 0.0, 0.0]
	var total := 0.0
	for i in range(0, pairs.size(), 2):
		sums[vm.class_of(int(pairs[i]))] += float(pairs[i + 1])
		total += float(pairs[i + 1])
	return sums if total <= 0.0 else sums.map(func(value): return value / total)


static func speciality(_vm: MilitaryViewModel, _pairs) -> String:
	return ""


## What sending these corps to `front` means. Missing quotes are named, never
## counted as zero: a partial total would make the move look cheaper.
static func deployment(rows: Array, front: int) -> Dictionary:
	var days := 0
	var food := 0
	var missing := PackedStringArray()
	for row in rows:
		var quote: Dictionary = row.get("deployments", {}).get(front, {})
		if quote.get("status", "") != "ready":
			var why: String = UNAVAILABLE.get(quote.get("status", ""), "")
			if not why.is_empty() and not why in missing:
				missing.append(why)
			continue
		days = maxi(days, int(quote.days))
		food += int(quote.get("ration_delta", 0))
	return {"days": days, "food": food, "missing": "、".join(missing)}


# ── opening a front ──────────────────────────────────────────────────────

static func segment_names(vm: MilitaryViewModel) -> Dictionary:
	var snap := vm.snapshot()
	var enemies := {}
	for war in snap.get("wars", []):
		enemies[int(war.war_id)] = vm.war_card(war).enemy_name
	var bases := {}
	var spots := {}
	for row in snap.get("open_front_options", []):
		var cells := Array(row.cells)
		var name := place(vm, cells)
		if name.is_empty():
			name = enemies.get(int(row.war_id), "敌方")
		bases[int(row.segment_id)] = name + ("海岸" if row.coastal else "边境")
		spots[int(row.segment_id)] = _middle(vm, cells)
	return distinct(bases, spots, "")


## Corps free to leave, from the executor's own offers.
static func idle_corps(snap: Dictionary) -> Array:
	var ids := []
	for row in snap.get("open_front_options", []):
		for offer in row.corps:
			if not int(offer.corps_id) in ids:
				ids.append(int(offer.corps_id))
	return ids


## Why the button is off; empty when a front can be opened.
static func open_front_block(snap: Dictionary) -> String:
	return open_front_block_for_war(snap, 0)


static func open_front_block_for_war(snap: Dictionary, war_id: int) -> String:
	var options := []
	for row in snap.get("open_front_options", []):
		if war_id <= 0 or int(row.get("war_id", 0)) == war_id:
			options.append(row)
	if options.is_empty():
		return "没有可去的边境"
	var has_corps := false
	for row in options:
		if not row.get("corps", []).is_empty():
			has_corps = true
			break
	if not has_corps:
		return "没有空闲军团"
	for row in options:
		for offer in row.corps:
			if offer.status != "route":
				return ""
	return "没有可走的路线"


# ── peace ────────────────────────────────────────────────────────────────

static func neighbors(vm: MilitaryViewModel) -> Array:
	var snap := vm.snapshot()
	var outlooks: Dictionary = snap.get("neighbor_outlooks", {})
	var diplomacy: Dictionary = snap.get("diplomacy", {})
	var rows := []
	for row in vm.declare_candidates():
		if row.war:
			continue
		var view: Dictionary = outlooks.get(row.slot, {})
		var verdict := String(view.get("verdict", "unknown"))
		var opinion = diplomacy.get(row.slot, {}).get("opinion")
		rows.append({"id": row.id, "slot": row.slot, "handle": row.handle, "name": row.name,
			"seen": enemy_text(view), "sight": view.get("enemy_known", "none"), "heads": view.get("enemy_heads_min", 0), "verdict": verdict,
			"judgement": {"strong": "明显占优", "ahead": "可以一战", "even": "势均力敌", "behind": "略处劣势",
				"weak": "明显劣势"}.get(verdict, "情报不明"),
			"relation": String(row.reason) if not row.can_declare else ("" if opinion == null else attitude(int(opinion))),
			"can_declare": row.can_declare})
	return rows


static func attitude(opinion: int) -> String:
	if opinion >= 60: return "亲密"
	if opinion >= 20: return "友善"
	if opinion > -20: return "中立"
	return "冷淡" if opinion > -60 else "敌视"


## Corps that could march today, and their men.
static func available_corps(snap: Dictionary) -> Array:
	var count := 0
	var heads := 0
	for row in snap.get("corps", []):
		if not row.get("closing", false) and not int(row.get("front_id", 0)) and int(row.get("actual_heads", 0)) > 0:
			count += 1
			heads += int(row.actual_heads)
	return [count, heads]


# ── alerts the lists cannot show ─────────────────────────────────────────

## Trouble in another war, and corps that are stuck. Lines of the war on screen
## already carry their own warning, so they are not repeated here.
static func alerts(vm: MilitaryViewModel, war: int, fronts: Dictionary, corps: Dictionary) -> Array:
	var out := []
	var snap := vm.snapshot()
	for item in snap.get("front_alerts", []):
		if int(item.war_id) == war:
			continue
		out.append({"kind": "front", "war": int(item.war_id), "id": int(item.front_id), "level": int(item.level),
			"text": "%s%s" % [fronts.get(int(item.front_id), "战线"), {"uncovered": "无人驻守",
				"understrength": "兵力不足", "supply": "缺粮" if int(item.get("class_id", 0)) == 0 else "缺军需"}[item.code]]})
	for row in snap.get("corps", []):
		if not row.get("closing", false) and int(row.get("activity", 0)) in [5, 6, 11]:
			out.append({"kind": "corps", "war": 0, "id": int(row.id), "level": 2,
				"text": "%s%s" % [corps[int(row.id)], ACTIVITY[row.activity]]})
	out.sort_custom(func(a, b): return a.level > b.level if a.level != b.level else a.id < b.id)
	return out.slice(0, 3)
