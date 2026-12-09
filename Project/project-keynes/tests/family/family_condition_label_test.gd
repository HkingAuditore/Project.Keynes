extends SceneTree

## Every conditional family effect in the shipped data needs a card-sized
## condition phrase; unmapped sentences would silently fall back to a vague label.

const FamilyBuffCopy = preload("res://scripts/family/family_buff_copy.gd")
const BUFF_PATH := "res://data/economy/family_official_buffs.json"
const MAX_LABEL_LEN := 8

var _failures: Array[String] = []


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures.append(label)
		push_error("  [FAIL] %s" % label)


func _collect(node: Variant, out: Array) -> void:
	if node is Dictionary:
		var tiers: Variant = node.get("prestige_descriptions", null)
		if tiers is Array and not tiers.is_empty():
			out.append(tiers)
		for key in node:
			_collect(node[key], out)
	elif node is Array:
		for item in node:
			_collect(item, out)


func _run() -> void:
	var file := FileAccess.open(BUFF_PATH, FileAccess.READ)
	_expect("buff data opens", file != null)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	var groups: Array = []
	_collect(parsed, groups)
	_expect("buff data has effect tiers", not groups.is_empty())

	var conditional := 0
	var unmapped := PackedStringArray()
	var too_long := PackedStringArray()
	for group in groups:
		var statements := PackedStringArray()
		for raw in group:
			statements.append(String(raw))
		for level in range(1, statements.size() + 1):
			var chip := FamilyBuffCopy.effect_condition_chip(statements, level)
			if chip.is_empty():
				continue
			conditional += 1
			if chip == FamilyBuffCopy.CONDITION_UNKNOWN_LABEL:
				unmapped.append(String(statements[level - 1]).left(60))
			if chip.length() > MAX_LABEL_LEN:
				too_long.append(chip)
	_expect("some effects carry a trigger condition", conditional > 0)
	_expect("every trigger sentence has a mapped phrase: %s" % "; ".join(unmapped),
		unmapped.is_empty())
	_expect("phrases fit one card line: %s" % "; ".join(too_long), too_long.is_empty())
	_expect("prestige-up effect reads as 威望提升时", FamilyBuffCopy.condition_chip(
		"当该家族分支的威望等级提升时，威望提升的家族分支会获得以下效果") == "威望提升时")
	_expect("mechanism text without 当 gets no label", FamilyBuffCopy.condition_chip(
		"本地每完成15次跨地区贸易便叠加1层") == "")
	_expect("unknown trigger falls back to a generic phrase, not raw text",
		FamilyBuffCopy.condition_chip("当某个没登记的条件成立时，该家族会获得以下效果")
			== FamilyBuffCopy.CONDITION_UNKNOWN_LABEL)

	if _failures.is_empty():
		print("family condition labels: all checks passed")
		quit(0)
	else:
		push_error("family condition labels: %d failures" % _failures.size())
		quit(1)


func _initialize() -> void:
	_run.call_deferred()
