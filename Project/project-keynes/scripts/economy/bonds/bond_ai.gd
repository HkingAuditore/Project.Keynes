extends RefCounted
## 外国发债的决策规则：只看一组数字，不读世界、不碰账本、不发命令。
##
## 这样它可以像 `bond_ledger.gd` 一样在没有世界、没有原生扩展的环境里单独测；
## 真正掏钱的动作留给 `country_bonds.gd`（唯一碰世界的一层）。
##
## 规则刻意保守：只有当国库现金低于半年财政收入、且债务没顶到上限时才借，
## 每国两次发行至少隔一期（90 日）。没有随机数，同一组输入永远得到同一答案。

## 单笔最小发行额（原始单位，1 货币单位 = 10000）。
const MIN_ISSUE := 500_000
## 现金低于「年财政收入 × 这个比例」才算缺钱。
const STRESS_BP := 5000
## 一次借「年财政收入 × 这个比例」，给后续付息留出空间。
const TARGET_BP := 1500
## 两次发行之间的最短间隔，与付息周期一致。
const COOLDOWN_DAYS := 90

## view: {day, cash, annual_base, debt, cap, next_issue_day}
## 返回 {ok, action: "issue"|"none", principal, reason}
static func decide(view: Dictionary) -> Dictionary:
	var day := int(view.get("day", 0))
	var cash := int(view.get("cash", 0))
	var base := int(view.get("annual_base", 0))
	var debt := int(view.get("debt", 0))
	var cap := int(view.get("cap", 0))
	var next_issue_day := int(view.get("next_issue_day", -1))
	if base <= 0:
		return _none("warming_up")
	if cap <= 0 or debt >= cap:
		return _none("at_cap")
	if next_issue_day >= 0 and day < next_issue_day:
		return _none("cooldown")
	# 有钱的国家不借钱：这是财政工具，不是自动收入。
	if cash * 10000 >= base * STRESS_BP:
		return _none("funded")
	var room := cap - debt
	if room < MIN_ISSUE:
		# 剩余额度已低于最小发行额：不借。clampi 在这里会把下限抬过上限，
		# 给出一个账本必然拒绝、却已被当成有效决策的数字。
		return _none("no_room")
	var target := base * TARGET_BP / 10000
	var principal := mini(maxi(target, MIN_ISSUE), room)
	return {"ok": true, "action": "issue", "principal": principal, "reason": "deficit"}


static func _none(reason: String) -> Dictionary:
	return {"ok": true, "action": "none", "principal": 0, "reason": reason}
