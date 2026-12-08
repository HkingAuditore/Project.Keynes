extends RefCounted
## 家族商号凭证的纯定价规则：只读数字，无世界、无随机、无帧驱动。
##
## NAV = 家族资产净值 EMA × 倍数(利率, 风险溢价, 战争/动荡)
## 每 5 日重估一次（与生产周期同频）；单次涨跌幅有界；崩盘不产生负资产。
##
## 不 require 国债模块：没有国债时用 BASE_RATE_BP 基准利率；有国债时
## 服务层把国债收益率填进 view.rate_bp 即可（可选集成）。

const REVAL_DAYS := 5
## 无国债时的基准利率 4%。
const BASE_RATE_BP := 400
## 利率敏感度：利率每 100bp，NAV 倍数减少 NAV_RATE_SENS_BP。
const NAV_RATE_SENS_BP := 300
## 风险溢价基点（固定，代表凭证相对国债的流动性折价）。
const RISK_PREMIUM_BP := 250
## 战争/动荡折价基点。
const WAR_DISCOUNT_BP := 500
## 单次重估最大涨跌幅（±8%）。
const MAX_MOVE_BP := 800
## EMA 权重（新资产占比，Q16 的 1/3 附近）。
const EMA_ALPHA_Q16 := 21845
## 价格下限：净值再低也不归零（避免负资产）。
const MIN_NAV := 1


## view:
##   asset_value   当前家族净资产（cash_claim + productive + building）
##   prev_nav      上次 NAV（首次用 0，表示初始化）
##   rate_bp       国债收益率；缺失用 BASE_RATE_BP
##   war           0/1 是否战争或动荡
##   bootstrapping 首次重估（直接取目标价，不受涨跌幅限）
## 返回 {ok, nav, target, reason}
static func revalue(view: Dictionary) -> Dictionary:
	var asset := maxi(0, int(view.get("asset_value", 0)))
	var prev := maxi(0, int(view.get("prev_nav", 0)))
	var rate := int(view.get("rate_bp", BASE_RATE_BP))
	if rate <= 0:
		rate = BASE_RATE_BP
	var war := bool(view.get("war", false))
	# 倍数：基础 1.0，利率上升压低估值，风险溢价与战争再压。
	var multiple_bp := 10000 - (rate - BASE_RATE_BP) * NAV_RATE_SENS_BP / 100 \
		- RISK_PREMIUM_BP - (WAR_DISCOUNT_BP if war else 0)
	multiple_bp = maxi(1000, multiple_bp)
	var target := maxi(MIN_NAV, asset * multiple_bp / 10000)
	if prev <= 0 or bool(view.get("bootstrapping", false)):
		return {"ok": true, "nav": target, "target": target, "reason": "init"}
	# 单次涨跌幅有界。
	var max_up := prev * (10000 + MAX_MOVE_BP) / 10000
	var max_down := prev * (10000 - MAX_MOVE_BP) / 10000
	var nav := clampi(target, maxi(MIN_NAV, max_down), maxi(MIN_NAV, max_up))
	var reason := "bounded"
	if nav == target:
		reason = "ok"
	return {"ok": true, "nav": nav, "target": target, "reason": reason}


## EMA：把新观测的资产净值平滑进旧值。prev<=0 时直接返回观测值。
static func ema(prev: int, observed: int) -> int:
	if prev <= 0:
		return maxi(0, observed)
	return maxi(0, (prev * (65536 - EMA_ALPHA_Q16) + \
		maxi(0, observed) * EMA_ALPHA_Q16) / 65536)


## 认购额度：国库现金的 N% 上限，单次不超过该上限。
static func subscribe_cap(treasury_cash: int, cap_bp: int = 1000) -> int:
	return maxi(0, treasury_cash) * maxi(0, mini(cap_bp, 10000)) / 10000


## 赎回折价：提前赎回按 NAV 的 (10000 - penalty_bp) 折算。
static func redeem_value(nav: int, quantity: int, penalty_bp: int = 500) -> int:
	return maxi(0, nav) * maxi(0, quantity) * maxi(0, 10000 - mini(penalty_bp, 10000)) / 10000
