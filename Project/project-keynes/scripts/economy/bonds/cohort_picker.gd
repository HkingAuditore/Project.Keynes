extends RefCounted
## 从人口快照里挑「本格人口最多的 cohort」。
##
## 这是国债、平准仓、凭证都要用的同一个问题：钱从一个聚合账户进出，得先知道
## 对手方是谁。原生侧在叙事效果里已经这么算（`economy_runtime_narrative.cpp`
## 的 `primary_cohort`），而 `population_cell_snapshot(cell, true)` 已经把
## `handles / populations / funds_by_cohort` 全给了脚本——所以这里不需要新增
## 原生查询，只是把同一套规则在 GDScript 里写一遍。
##
## 纯函数：只吃一个快照字典，不读世界、不发命令。

## 返回 {ok, handle, population, cash, profession_id, index}。
## 平局取数组里靠前的一个——快照按 slot 顺序生成，结果稳定。
static func primary(snapshot: Dictionary) -> Dictionary:
	var empty := {"ok": false, "handle": 0, "population": 0, "cash": 0,
		"profession_id": -1, "index": -1}
	if not bool(snapshot.get("ok", false)):
		return empty
	var handles = snapshot.get("handles", null)
	var populations = snapshot.get("populations", null)
	if handles == null or populations == null:
		return empty
	var n := mini(handles.size(), populations.size())
	if n <= 0:
		return empty
	var funds = snapshot.get("funds_by_cohort", null)
	var professions = snapshot.get("profession_ids", null)

	var best := -1
	var best_pop := 0
	for i in n:
		var people := int(populations[i])
		if people <= 0:
			continue
		if int(handles[i]) == 0:
			continue
		if people > best_pop:
			best_pop = people
			best = i
	if best < 0:
		return empty
	return {
		"ok": true,
		"handle": int(handles[best]),
		"population": best_pop,
		"cash": int(funds[best]) if funds != null and best < funds.size() else 0,
		"profession_id": int(professions[best]) if professions != null \
			and best < professions.size() else -1,
		"index": best,
	}


## 在若干格里找人口最多的那个 cohort（首都优先，找不到再全扫）。
## `snapshots` 是 [(cell, snapshot)]；返回里多一个 cell 字段。
static func primary_across(snapshots: Array) -> Dictionary:
	var best := {"ok": false, "handle": 0, "population": 0, "cash": 0,
		"profession_id": -1, "index": -1, "cell": -1}
	for item in snapshots:
		var cell := int(item[0])
		var picked: Dictionary = primary(item[1])
		if not bool(picked["ok"]):
			continue
		if int(picked["population"]) > int(best["population"]):
			best = picked.duplicate()
			best["cell"] = cell
	return best
