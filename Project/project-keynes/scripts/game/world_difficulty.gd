class_name WorldDifficulty
extends RefCounted

## 世界难度：档位、居民需求缩放系数、AI 难度的唯一真源。
##
## 需求系数按 `data/economy/needs/*.tres` 的 `satisfaction_tier` 分三档：
##   tier 1 基本/生存（食物、衣物、住房、能源、卫生、医疗）
##   tier 2 舒适
##   tier 3 奢侈（`living_cost_weight_q16` 为 0：放大它既不抬工资底线也不抬饿死线）
##
## 简单档使用基础需求。需要未缩放数值的测试显式用 BASELINE，普通为默认档。
##
## 这组倍数同时是生存线（`survival_required_units`）和承载力分母
## （`_carrying_survival_food_per_person`）的倍数，所以改数字前先看
## docs/plans/world-difficulty-needs-assessment.md 的 5.7 与 6。
const Q16_ONE := 65536

const EASY := 0
const NORMAL := 1
const HARD := 2
const EXTREME := 3
const HELL := 4
const COUNT := 5
enum MarketScope { NATIONAL, ADMIN_DISTRICT }
const DEFAULT := NORMAL
## 需求倍率为 1 的测试基线。
const BASELINE := EASY

const PRESETS := [
	{
		"id": EASY,
		"key": "easy",
		"label": "简单",
		"hint": "居民需求为基础水平，全国共享商品市场。",
		"market_scope": MarketScope.NATIONAL,
		"need_scale_q16": [Q16_ONE, Q16_ONE, Q16_ONE],
		"ai_difficulty": "easy",
	},
	{
		"id": NORMAL,
		"key": "normal",
		"label": "普通",
		"hint": "居民需求提高至 1.5 倍，全国共享商品市场。",
		"market_scope": MarketScope.NATIONAL,
		"need_scale_q16": [98304, 98304, 98304],
		"ai_difficulty": "normal",
	},
	{
		"id": HARD,
		"key": "hard",
		"label": "困难",
		"hint": "居民需求提高至 3 倍，全国共享商品市场。",
		"market_scope": MarketScope.NATIONAL,
		"need_scale_q16": [196608, 196608, 196608],
		"ai_difficulty": "hard",
	},
	{
		"id": EXTREME,
		"key": "extreme",
		"label": "极难",
		"hint": "居民需求提高至 6 倍，全国共享商品市场。",
		"market_scope": MarketScope.NATIONAL,
		"need_scale_q16": [393216, 393216, 393216],
		"ai_difficulty": "extreme",
	},
	{
		"id": HELL,
		"key": "hell",
		"label": "地狱",
		"hint": "居民需求提高至 6 倍。各行政区拥有独立市场，未划区地块各自交易，跨市场供给依赖实际运输。",
		"market_scope": MarketScope.ADMIN_DISTRICT,
		"need_scale_q16": [393216, 393216, 393216],
		"ai_difficulty": "extreme",
	},
]

## 三个档位系数的合法区间（Q16）。下限保证系数不为 0：原生侧把
## `base_qty_per_person <= 0` 当作"该需求不适用"，会让满意度维度整个消失。
const SCALE_MIN_Q16 := 4096
const SCALE_MAX_Q16 := 1048576


static func preset(difficulty: int) -> Dictionary:
	var index := normalize(difficulty)
	return PRESETS[index] as Dictionary


## 把任意输入收进合法档位；未知值（含旧存档里缺失的字段）都按默认档处理。
static func normalize(value) -> int:
	var index := int(value)
	if index < 0 or index >= COUNT:
		return DEFAULT
	return index


static func key_of(difficulty: int) -> String:
	return String(preset(difficulty).get("key", "normal"))


static func label_of(difficulty: int) -> String:
	return String(preset(difficulty).get("label", "普通"))


static func hint_of(difficulty: int) -> String:
	return String(preset(difficulty).get("hint", ""))


## UI 选项列表（OptionButton 形状）：[{label, value}]。选项控件用它，避免
## 在多个页面里各写一份档位文案。
static func option_items() -> Array:
	var items: Array = []
	for preset in PRESETS:
		items.append({
			"label": String(preset.get("label", "")),
			"value": int(preset.get("id", 0)),
			"hint": String(preset.get("hint", "")),
		})
	return items


## 返回 3 项 Q16 系数（索引 0 = tier 1 基本/生存）。
static func need_scale_q16(difficulty: int) -> PackedInt32Array:
	var raw: Array = preset(difficulty).get("need_scale_q16", [])
	var scale := PackedInt32Array()
	scale.resize(3)
	for tier in range(3):
		var value := Q16_ONE
		if tier < raw.size():
			value = int(raw[tier])
		scale[tier] = clampi(value, SCALE_MIN_Q16, SCALE_MAX_Q16)
	return scale


## tier 取自 `needs/*.tres` 的 `satisfaction_tier`（1..3）。
static func need_scale_for_tier(difficulty: int, tier: int) -> int:
	var scale := need_scale_q16(difficulty)
	return int(scale[clampi(tier - 1, 0, 2)])


## 生成期 GDScript 的同比缩放：`starter_settlement_bootstrap` 等直接读
## `plan.base_qty_per_person`，必须用同一个系数，否则开局口粮按简单档配、
## 需求按当前档算，第一天就饥荒。
static func scale_need_quantity(difficulty: int, tier: int, quantity: int) -> int:
	var scale := need_scale_for_tier(difficulty, tier)
	if scale == Q16_ONE:
		return quantity
	return maxi(1, roundi(quantity * float(scale) / float(Q16_ONE)))


## AI 难度档位（`country_ai_catalog.gd` 的枚举值）。
static func ai_difficulty(difficulty: int) -> String:
	return String(preset(difficulty).get("ai_difficulty", "normal"))


## 把难度写进一份新的 `EconomyProfile`。调用方拿到的是副本，
## 不修改共享的 `res://data/economy/default_economy.tres`。
static func apply_to_profile(profile, difficulty: int):
	if profile == null or difficulty < 0 or difficulty >= COUNT:
		return null
	var scaled = profile.duplicate(true)
	scaled.market_scope = int(preset(difficulty).market_scope)
	scaled.world_difficulty = difficulty
	scaled.need_scale_by_tier_q16 = need_scale_q16(difficulty)
	return scaled


## 生成期求解使用的难度（出生地评分、开局建筑配比、开局衣物需求）。
##
## 这是一份**生成期**口径：出生地求解链是纯静态函数，逐层加参数会让
## start_location_policy / routes / planner / supply_search 四个文件都要改签名，
## 所以用一份显式的过程状态代替。规则：
##   1. 每次生成在求解入口写入（值来自本次世界的新游戏配置）；
##   2. 没有新游戏配置时写回 BASELINE，不继承上一次世界；
##   3. 它只影响生成期装配，不参与逐日模拟，逐日结果只取决于配置与存档。
static var _active_generation := BASELINE


static func set_active_generation(difficulty: int) -> void:
	_active_generation = normalize(difficulty)


static func active_generation() -> int:
	return _active_generation


## 生成期用的 tier 1（基本/生存）系数：开局粮食与衣物都是这一档。
static func active_subsistence_scale_q16() -> int:
	return need_scale_for_tier(_active_generation, 1)


## 玩家向的一行说明，例如「困难（基本 ×3.00）」。系数三档同值时只报一个数。
static func describe(difficulty: int) -> String:
	var scale := need_scale_q16(difficulty)
	var uniform := scale[0] == scale[1] and scale[1] == scale[2]
	if uniform:
		return "%s（需求 ×%.2f）" % [label_of(difficulty), float(scale[0]) / float(Q16_ONE)]
	return "%s（基本 ×%.2f，舒适 ×%.2f，奢侈 ×%.2f）" % [
		label_of(difficulty),
		float(scale[0]) / float(Q16_ONE),
		float(scale[1]) / float(Q16_ONE),
		float(scale[2]) / float(Q16_ONE),
	]
