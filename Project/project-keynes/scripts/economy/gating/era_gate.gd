extends RefCounted
## 时代/科技双门的纯规则（§4.1）：默认关闭，可由玩法模块可选接入。
##
## 内容侧（2-3 个科技、交易所建筑、修正器/触发器/效果/理念的 .tres）
## 尚未制作，所以门控默认关闭：国债/凭证在开局即可用，已验证的链路不受影响。
## 等 .tres 内容落地后把 REQUIRE_CONTENT 打开，并填对应 stable id。
##
## 门控是"可选集成"：模块自己决定是否调用，不 require 本文件。

## 是否强制内容门（内容落地前保持 false）。
const REQUIRE_CONTENT := false

## 建议的时代索引与科技 stable id（内容侧就绪后启用）。
const BOND_MIN_ERA := 2       # 王国时代
const BOND_TECH := &"tech.bills_and_house"
const EQUITY_MIN_ERA := 3     # 帝国时代
const EQUITY_TECH := &"tech.joint_stock_company"


## view: {era_index, completed_technologies(PackedStringArray), kind:"bond"|"equity"}
## 返回 {ok, reason}
static func check(view: Dictionary) -> Dictionary:
	if not REQUIRE_CONTENT:
		return {"ok": true, "reason": "content_gate_disabled"}
	var era := int(view.get("era_index", -1))
	var kind := String(view.get("kind", ""))
	var min_era := BOND_MIN_ERA if kind == "bond" else EQUITY_MIN_ERA
	var tech := BOND_TECH if kind == "bond" else EQUITY_TECH
	if era < 0:
		return {"ok": false, "reason": "era_unknown"}
	if era < min_era:
		return {"ok": false, "reason": "era_locked"}
	var completed: PackedStringArray = view.get("completed_technologies", PackedStringArray())
	if not completed.has(String(tech)):
		return {"ok": false, "reason": "tech_locked"}
	return {"ok": true, "reason": "ok"}
