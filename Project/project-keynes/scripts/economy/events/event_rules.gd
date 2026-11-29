extends RefCounted
## 事件骨架的纯规则：8 根事件 + 标签门控分支 + 三档难度。
##
## 不读世界、不发命令、不写国库。服务层负责按标签选事件、把后果转成 effect /
## 命令（松耦合原则：事件不直接扣国库）。
##
## 确定性：用 LCG 伪随机，同种子同输入永远同输出，不依赖引擎随机、不依赖帧率。
## 事件按 30 日判定一次（休闲契约：日内不跳动）。

const CHECK_DAYS := 30
## 三档难度：事件触发阈值（bp），越低越频繁。
const DIFFICULTY_EASE_BP := 2500
const DIFFICULTY_NORMAL_BP := 1500
const DIFFICULTY_HARD_BP := 800

## 8 根事件。每根挂 2-4 个分支，分支有 required_tag（标签门控）与 effects。
const ROOTS: Array[Dictionary] = [
	{"id": "drought", "name": "旱灾", "branches": [
		{"tag": "country.agricultural", "effects": ["food_price_up", "famine_migration"]},
		{"tag": "country.manufacturing", "effects": ["input_cost_up"]},
		{"tag": "", "effects": ["mild_shortage"]},
	]},
	{"id": "mine_accident", "name": "矿难", "branches": [
		{"tag": "country.resource", "effects": ["output_drop", "strike"]},
		{"tag": "country.trade_hub", "effects": ["import_shift", "tariff_change"]},
		{"tag": "", "effects": ["local_grief"]},
	]},
	{"id": "guild_strike", "name": "行会罢工", "branches": [
		{"tag": "fiscal.high_saving", "effects": ["quick_settle"]},
		{"tag": "fiscal.fragile", "effects": ["unrest_spread"]},
		{"tag": "", "effects": ["wage_cost_up"]},
	]},
	{"id": "trade_embargo", "name": "外贸禁运", "branches": [
		{"tag": "structure.trade_exposed", "effects": ["shortage", "black_market"]},
		{"tag": "country.agricultural", "effects": ["export_loss"]},
		{"tag": "", "effects": ["mild_impact"]},
	]},
	{"id": "bank_run", "name": "银行挤兑", "branches": [
		{"tag": "fiscal.high_debt", "effects": ["chain_failure"]},
		{"tag": "fiscal.high_saving", "effects": ["one_off_shock"]},
		{"tag": "", "effects": ["confidence_drop"]},
	]},
	{"id": "war_mobilization", "name": "战争动员", "branches": [
		{"tag": "fiscal.balanced", "effects": ["smooth_bond"]},
		{"tag": "fiscal.fragile", "effects": ["tax_hike", "default_risk"]},
		{"tag": "", "effects": ["mobilize"]},
	]},
	{"id": "harvest_boom", "name": "丰收", "branches": [
		{"tag": "country.agricultural", "effects": ["food_price_down", "stock_up"]},
		{"tag": "country.trade_hub", "effects": ["export_boom"]},
		{"tag": "", "effects": ["mild_surplus"]},
	]},
	{"id": "technology_breakthrough", "name": "技术突破", "branches": [
		{"tag": "country.manufacturing", "effects": ["productivity_up"]},
		{"tag": "country.resource", "effects": ["extraction_up"]},
		{"tag": "", "effects": ["research_boost"]},
	]},
]


## 确定性伪随机（LCG）：只用于事件选择，不进模拟热路径。
static func next_random(state: int) -> int:
	return (int(state) * 1103515245 + 12345) & 0x7FFFFFFF


## 触发判定：rng%10000 < threshold_bp 则触发。
static func should_trigger(rng_state: int, difficulty: String) -> bool:
	var threshold := threshold_bp(difficulty)
	return (next_random(rng_state) % 10000) < threshold


static func threshold_bp(difficulty: String) -> int:
	match difficulty:
		"ease": return DIFFICULTY_EASE_BP
		"hard": return DIFFICULTY_HARD_BP
		_: return DIFFICULTY_NORMAL_BP


## 选根事件：rng 决定索引。
static func pick_root(rng_state: int) -> Dictionary:
	var index := next_random(rng_state) % ROOTS.size()
	return ROOTS[index]


## 按标签分叉：优先匹配第一个 required_tag 非空且标签命中的分支；
## 都不命中则用空 tag 的兜底分支。返回 effects 数组（稳定 ID）。
static func resolve_branch(root: Dictionary, tags: PackedStringArray) -> Array:
	var fallback: Array = []
	for branch in root.get("branches", []):
		var tag := String(branch.get("tag", ""))
		if tag.is_empty():
			fallback = branch.get("effects", [])
			continue
		for t in tags:
			if String(t) == tag:
				return branch.get("effects", []).duplicate()
	return fallback.duplicate()


## 后果强度：难度越高，后果越强（hard=1.25, normal=1.0, ease=0.75），
## 但只产出系数，真正的 effect 量由服务层按系数调整。
static func severity(difficulty: String) -> float:
	match difficulty:
		"ease": return 0.75
		"hard": return 1.25
		_: return 1.0
