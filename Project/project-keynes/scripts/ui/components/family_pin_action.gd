extends RefCounted
## The capacity limit applies to houses, but every pin tracks exactly one branch.
static func cells(pins: Dictionary) -> Dictionary:
	var result := {}
	for stable in pins: result[stable] = pins[stable].cell
	return result

static func describe(button: Button, selected: Dictionary, stable: int, cell: int, long_label := false) -> void:
	button.disabled = not selected.has(stable) and selected.size() >= 3
	if not selected.has(stable):
		button.text = "钉选"
		button.tooltip_text = "已钉选三家，请先取消一项" if button.disabled else "在地图上保留此分支的效果与进度（最多三家）"
	elif selected[stable] == cell:
		button.text = "取消钉选" if long_label else "取消"
		button.tooltip_text = "从地图移除此分支的钉选卡"
	else:
		button.text = "改钉此支" if long_label else "改钉"
		button.tooltip_text = "将此家族的钉选卡切换到本分支，不占用新名额"
