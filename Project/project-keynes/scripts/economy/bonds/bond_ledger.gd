extends RefCounted
## 国债数值内核（纯函数，无状态、无引擎依赖）。
##
## 口径与 `ref/bond_math.py` 逐项一致，由 `tools/verify_bond_ledger.gd` 用
## `tools/bond_vectors.json` 里的 73 个对照向量锁住；改任一边都会被测试抓出来。
##
## 单位：1 货币单位 = 10000（与项目一致）；利率用 basis point。
## 一年按 360 日、一期 30 日，避免月份长度影响确定性。
##
## 本文件不读存档、不发命令、不碰 UI——它只回答"应该是多少"，
## 由 `country_bonds.gd` 决定"什么时候、对谁"执行。

const MONEY := 10_000
const DAYS_PER_YEAR := 360
const PERIOD_DAYS := 30
const PERIODS_PER_YEAR := DAYS_PER_YEAR / PERIOD_DAYS

const BASE_SPREAD_BP := 200
const WAR_SPREAD_BP := 200
const UNREST_MAX_BP := 100
const MIN_COUPON_BP := 100
const MAX_COUPON_BP := 2_500

const DEFAULT_AFTER_MISSES := 2
const STANDARD_CAP_BP := 6_000
const REAL_CAP_BP := 12_000

## 一期利息。principal × coupon × 30 / (10000 × 360) 可约简为 /120000，
## 先约简再乘除，避免大额本金时溢出。
static func period_interest(principal: int, coupon_bp_value: int) -> int:
	if principal <= 0 or coupon_bp_value <= 0:
		return 0
	return principal * coupon_bp_value / 120_000


static func annual_interest(principal: int, coupon_bp_value: int) -> int:
	if principal <= 0 or coupon_bp_value <= 0:
		return 0
	return principal * coupon_bp_value / MONEY


static func debt_ratio_bp(debt: int, gdp_year: int) -> int:
	if gdp_year <= 0:
		return 0
	return debt * 10_000 / gdp_year


## 票息 = 基准 + 债务比加成（最高 +800bp）+ 战争 + 动荡，夹在 [100, 2500]。
static func coupon_bp(debt: int, gdp_year: int, war: bool = false,
		unrest_bp: int = 0) -> int:
	var ratio := debt_ratio_bp(debt, gdp_year)
	var spread := BASE_SPREAD_BP + mini(800, ratio * 8 / 100)
	if war:
		spread += WAR_SPREAD_BP
	spread += mini(UNREST_MAX_BP, maxi(0, unrest_bp) * UNREST_MAX_BP / 10_000)
	return clampi(spread, MIN_COUPON_BP, MAX_COUPON_BP)


static func debt_cap(gdp_year: int, cap_bp: int = STANDARD_CAP_BP) -> int:
	return maxi(0, gdp_year) * cap_bp / 10_000


static func rating(debt: int, gdp_year: int, defaults: int = 0) -> String:
	if defaults >= 2:
		return "D"
	var ratio := debt_ratio_bp(debt, gdp_year)
	if ratio < 3_000:
		return "AAA"
	if ratio < 6_000:
		return "AA"
	if ratio < 9_000:
		return "A"
	if ratio < 12_000:
		return "BBB"
	if ratio < 16_000:
		return "BB"
	return "B"


## 发行一笔。返回 {ok, code, cash, debt, tranche}。
## code ∈ {"ok", "amount", "cap"}；失败时 cash/debt 原样返回，tranche 为空。
static func issue(cash: int, debt: int, principal: int, gdp_year: int,
		war: bool = false, unrest_bp: int = 0,
		cap_bp: int = STANDARD_CAP_BP) -> Dictionary:
	if principal <= 0:
		return {"ok": false, "code": "amount", "cash": cash, "debt": debt,
			"tranche": {}}
	if debt + principal > debt_cap(gdp_year, cap_bp):
		return {"ok": false, "code": "cap", "cash": cash, "debt": debt,
			"tranche": {}}
	var rate := coupon_bp(debt, gdp_year, war, unrest_bp)
	return {
		"ok": true,
		"code": "ok",
		"cash": cash + principal,
		"debt": debt + principal,
		"tranche": {
			"principal": principal,
			"coupon_bp": rate,
			"start_day": 0,
			"term_days": DAYS_PER_YEAR,
		},
	}


## 付一期利息。返回 {code, paid, cash, misses, defaults}。
## code ∈ {"paid", "miss", "default"}；paid 是实际支付额（miss/default 为 0）。
static func service(cash: int, misses: int, defaults: int,
		principal: int, coupon_bp_value: int) -> Dictionary:
	var due := period_interest(principal, coupon_bp_value)
	if cash >= due:
		return {"code": "paid", "paid": due, "cash": cash - due,
			"misses": 0, "defaults": defaults}
	var next_misses := misses + 1
	if next_misses >= DEFAULT_AFTER_MISSES:
		return {"code": "default", "paid": 0, "cash": cash,
			"misses": next_misses, "defaults": defaults + 1}
	return {"code": "miss", "paid": 0, "cash": cash,
		"misses": next_misses, "defaults": defaults}


## 固定税收、无新增开支时第几个月违约；永不违约返回 -1。
## 只用于 UI 提示（"还能撑几个月"），不参与模拟。
static func months_to_default(gdp_day: int, tax_bp: int, principal: int,
		coupon_bp_value: int, buffer_months: int = 3, max_months: int = 600) -> int:
	var monthly_tax := gdp_day * tax_bp / 10_000 * PERIOD_DAYS
	var cash := monthly_tax * buffer_months
	var misses := 0
	var defaults := 0
	for month in range(1, max_months + 1):
		cash += monthly_tax
		var step := service(cash, misses, defaults, principal, coupon_bp_value)
		cash = int(step["cash"])
		misses = int(step["misses"])
		defaults = int(step["defaults"])
		if String(step["code"]) == "default":
			return month
	return -1
