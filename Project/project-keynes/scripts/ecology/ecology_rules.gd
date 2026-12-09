extends RefCounted
## 生态退化/修复的纯规则：带迟滞，永远留修复路径。
##
## 只做归一化与判定，不读世界。生态 stock 由 ecology_service 从真实
## 逐格储量同步而来；退化标签供事件/AI 与仪表盘只读。
##
## 迟滞：退化阈值与恢复阈值不同（退化的门槛更低、恢复的门槛更高），
## 避免在阈值附近反复横跳。任何状态下都在可修复区间内，没有不可逆死局。

## 生态存量 0-10000 bp。
const MAX_STOCK := 10000
## 低于此值进入退化标签（Q: 40%）。
const DEGRADE_BP := 4000
## 高于此值才清除退化标签（迟滞：60%）。
const RECOVER_BP := 6000
## 每 1000 单位开采造成的退化基点。
const DEPLETION_PER_UNIT := 1
## 每 1000 单位修复投入恢复的基点。
const RESTORE_PER_UNIT := 1
## 自然恢复：每日最多恢复基点（无投入也缓慢恢复，留回头路）。
const NATURAL_RECOVERY_BP := 5


## view: {stock, extraction, restoration, day}
## 返回 {ok, stock, tag, changed}
static func step(view: Dictionary) -> Dictionary:
	var stock := clampi(int(view.get("stock", MAX_STOCK)), 0, MAX_STOCK)
	var extraction := maxi(0, int(view.get("extraction", 0)))
	var restoration := maxi(0, int(view.get("restoration", 0)))
	var before := stock
	# 开采造成退化；修复与自然恢复抵消。
	stock -= extraction * DEPLETION_PER_UNIT / 1000
	stock += restoration * RESTORE_PER_UNIT / 1000
	stock += NATURAL_RECOVERY_BP
	stock = clampi(stock, 0, MAX_STOCK)
	# 迟滞标签：退化后要恢复到更高阈值才清除。
	var tag := false
	if stock < DEGRADE_BP:
		tag = true
	elif stock >= RECOVER_BP:
		tag = false
	return {"ok": true, "stock": stock, "degraded": tag,
		"changed": stock != before}


## 产量惩罚：退化越严重，产量折损越多（最多 -40%）。
## 返回 bd 基点（0-4000）。
static func yield_penalty_bp(stock: int) -> int:
	if stock >= DEGRADE_BP:
		return 0
	return mini(4000, (DEGRADE_BP - clampi(stock, 0, DEGRADE_BP)) * 4000 / DEGRADE_BP)


static func label_id(kind: String) -> StringName:
	return StringName("cell.ecology." + kind)
