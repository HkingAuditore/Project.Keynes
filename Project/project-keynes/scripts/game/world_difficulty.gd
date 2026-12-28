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
## 普通需求缩放（`need_scale_q16`）驱动居民消费诉求与满意度分母（吃不到超额
## 部分会掉满意度）；生理生存线缩放（`survival_scale_q16`）与其解耦，单独驱动
## `survival_required_units`（饿死/冻死判定、生存刚需地板、生产者生存自留）、
## 承载力口粮分母（`_carrying_survival_food_per_person`）与殖民/开局生存口粮，
## 避免高难度 3× 生活诉求直接压垮石器时代单人食物盈余。
const Q16_ONE := 65536

const EASY := 0
const NORMAL := 1
const HARD := 2
const EXTREME := 3
const COUNT := 4
enum MarketScope { NATIONAL, ADMIN_DISTRICT }
const DEFAULT := NORMAL
## 需求倍率为 1 的测试基线。
const BASELINE := EASY

const PRESETS := [
	{
		"id": EASY,
		"key": "easy",
		"label": "简单",
		"hint": "居民需求与生存线均为基础水平，弹性曲线更平缓保底，全国共享商品市场。",
		"market_scope": MarketScope.NATIONAL,
		"need_scale_q16": [Q16_ONE, Q16_ONE, Q16_ONE],
		"survival_scale_q16": Q16_ONE,
		"elasticity_curve_q16": [49152, 75366, 55706, 49152, 78643, 52429, 81920, 49152],
		"ai_difficulty": "easy",
	},
	{
		"id": NORMAL,
		"key": "normal",
		"label": "普通",
		"hint": "居民需求提高至 1.5 倍（生理生存线保持 1.0 倍），弹性曲线为基准配置。各行政区独立市场，跨市场供给依赖实际运输。AI 国家获得小幅发展增益（产出 ×1.25、科研/建造/人口/贸易/军事 +10%~20%）。",
		"market_scope": MarketScope.ADMIN_DISTRICT,
		"need_scale_q16": [98304, 98304, 98304],
		"survival_scale_q16": Q16_ONE,
		"elasticity_curve_q16": [Q16_ONE, Q16_ONE, Q16_ONE, Q16_ONE, Q16_ONE, Q16_ONE, Q16_ONE, Q16_ONE],
		"ai_difficulty": "normal",
	},
	{
		"id": HARD,
		"key": "hard",
		"label": "困难",
		"hint": "居民需求提高至 3 倍（生理生存线 1.2 倍，超额需求影响满意度而非直接饿死），弹性曲线更陡峭。各行政区独立市场，跨市场供给依赖实际运输。AI 国家获得显著发展增益（产出 ×1.50、科研/建造/人口/贸易/军事 +20%~45%）。",
		"market_scope": MarketScope.ADMIN_DISTRICT,
		"need_scale_q16": [196608, 196608, 196608],
		"survival_scale_q16": 78643,
		"elasticity_curve_q16": [78643, 49152, 81920, 78643, 49152, 81920, 55706, 78643],
		"ai_difficulty": "hard",
	},
	{
		"id": EXTREME,
		"key": "extreme",
		"label": "极难",
		"hint": "居民需求提高至 3 倍（生理生存线 1.4 倍），弹性曲线最陡峭。各行政区独立市场，跨市场供给依赖实际运输。AI 国家获得强力发展增益（产出 ×2.00、科研/建造/人口/贸易/军事 +30%~80%）。",
		"market_scope": MarketScope.ADMIN_DISTRICT,
		"need_scale_q16": [196608, 196608, 196608],
		"survival_scale_q16": 91750,
		"elasticity_curve_q16": [91750, 32768, 98304, 91750, 32768, 98304, 45875, 91750],
		"ai_difficulty": "extreme",
	},
]

## 弹性曲线倍率槽位（Q16，65536 = 1.0）。与原生 `ELASTICITY_SCALE_*` 严格对齐：
##   0 wealth_elasticity  财富弹性指数倍率（越大越陡峭）
##   1 wealth_min         财富系数下限倍率（越大越保底）
##   2 wealth_max         财富系数上限倍率（越大上限越高）
##   3 price_elasticity   家庭价格→数量弹性指数倍率（越大越敏感）
##   4 price_floor        家庭价格刚需下限倍率（越大越保底）
##   5 price_cap          家庭低价复合放大上限倍率（越大上限越高）
##   6 good_price_elast   商品定价需求价格弹性倍率（定价公式除以弹性，越小波动越陡峭）
##   7 carrying_elast     承载力弹性与出生抑制/盈余/满意度包络倍率（越大越陡峭）
const ELASTICITY_WEALTH := 0
const ELASTICITY_WEALTH_MIN := 1
const ELASTICITY_WEALTH_MAX := 2
const ELASTICITY_PRICE := 3
const ELASTICITY_PRICE_FLOOR := 4
const ELASTICITY_PRICE_CAP := 5
const ELASTICITY_GOOD_PRICE := 6
const ELASTICITY_CARRYING := 7
const ELASTICITY_COUNT := 8
const ELASTICITY_MIN_Q16 := 16384
const ELASTICITY_MAX_Q16 := 262144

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
## `plan.base_qty_per_person`，必须用同一个系数。
static func scale_need_quantity(difficulty: int, tier: int, quantity: int) -> int:
	var scale := need_scale_for_tier(difficulty, tier)
	if scale == Q16_ONE:
		return quantity
	return maxi(1, roundi(quantity * float(scale) / float(Q16_ONE)))


## 返回生理生存线缩放系数（Q16，与普通需求缩放 `need_scale_q16` 解耦）。
static func survival_scale_q16(difficulty: int) -> int:
	return clampi(int(preset(difficulty).get("survival_scale_q16", Q16_ONE)),
		SCALE_MIN_Q16, SCALE_MAX_Q16)


## 生成期生存口粮与生存衣物的同比缩放，与原生 `survival_required_units` 同口径。
static func scale_survival_quantity(difficulty: int, quantity: int) -> int:
	var scale := survival_scale_q16(difficulty)
	if scale == Q16_ONE:
		return quantity
	return maxi(1, roundi(quantity * float(scale) / float(Q16_ONE)))


## 返回 8 项弹性曲线倍率（Q16，顺序见 `ELASTICITY_*`）。
static func elasticity_curve_q16(difficulty: int) -> PackedInt32Array:
	var raw: Array = preset(difficulty).get("elasticity_curve_q16", [])
	var curve := PackedInt32Array()
	curve.resize(ELASTICITY_COUNT)
	for i in range(ELASTICITY_COUNT):
		var value := Q16_ONE
		if i < raw.size():
			value = int(raw[i])
		curve[i] = clampi(value, ELASTICITY_MIN_Q16, ELASTICITY_MAX_Q16)
	return curve


static func elasticity_scale(difficulty: int, slot: int) -> int:
	var curve := elasticity_curve_q16(difficulty)
	return int(curve[clampi(slot, 0, ELASTICITY_COUNT - 1)])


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
	scaled.survival_scale_q16 = survival_scale_q16(difficulty)
	scaled.elasticity_curve_q16 = elasticity_curve_q16(difficulty)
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


## 生成期用的生存线系数：开局粮食与生存衣物与原生生存线同口径。
static func active_subsistence_scale_q16() -> int:
	return survival_scale_q16(_active_generation)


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
