extends RefCounted


## 主粮与产线/升级族折叠的展开状态。
## 只影响本页 rows 的生成，进度与报价仍按真实 type 走。
var _construction_expanded_ranks: Dictionary = {}
var _construction_expanded_crops: Dictionary = {}
var _construction_expanded_chains: Dictionary = {}


func snapshot() -> Dictionary:
	return {
		"ranks": _construction_expanded_ranks,
		"crops": _construction_expanded_crops,
		"chains": _construction_expanded_chains,
	}


## 切换一个折叠卡的展开状态；返回 false 表示不是折叠动作。
func toggle(action: Dictionary) -> bool:
	var kind := String(action.get("kind", ""))
	var rank := int(action.get("rank", -1))
	if kind == "toggle_rank":
		if _construction_expanded_ranks.has(rank):
			_construction_expanded_ranks.erase(rank)
		else:
			_construction_expanded_ranks[rank] = true
		return true
	if kind == "toggle_crop":
		var key := "%d|%s" % [rank, String(action.get("crop", ""))]
		if _construction_expanded_crops.has(key):
			_construction_expanded_crops.erase(key)
		else:
			_construction_expanded_crops[key] = true
		return true
	if kind == "toggle_chain":
		var chain := String(action.get("chain", ""))
		if chain.is_empty():
			return false
		if _construction_expanded_chains.has(chain):
			_construction_expanded_chains.erase(chain)
		else:
			_construction_expanded_chains[chain] = true
		return true
	return false
