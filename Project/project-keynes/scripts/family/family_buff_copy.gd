class_name FamilyBuffCopy
extends RefCounted

## Player-facing family buff copy. Display-only; never enters catalog hash.


static func interpolate_preference(template: String, range_text: String,
		strength_q16: int, strength_min_q16: int, strength_max_q16: int) -> String:
	var filled := template.strip_edges()
	if filled.is_empty():
		filled = range_text.strip_edges()
	var span := strength_max_q16 - strength_min_q16
	var t := 0.0 if span <= 0 else clampf(
		float(strength_q16 - strength_min_q16) / float(span), 0.0, 1.0)
	var regex := RegEx.new()
	regex.compile("([A-Z])∈\\[(-?[0-9]+(?:\\.[0-9]+)?)(%?)[,，]\\s*(-?[0-9]+(?:\\.[0-9]+)?)(%?)\\]")
	for found in regex.search_all(range_text):
		var symbol: String = found.get_string(1)
		var lo: float = float(found.get_string(2))
		var hi: float = float(found.get_string(4))
		var unit: String = found.get_string(3)
		if unit.is_empty():
			unit = found.get_string(5)
		var rendered: String = _format_quantity(lo + (hi - lo) * t) + unit
		if unit == "%":
			filled = filled.replace(symbol + "%", rendered)
		filled = filled.replace(symbol, rendered)
	return filled


static func prestige_statements(full_text: String,
		authored: Variant = null) -> PackedStringArray:
	var copied := PackedStringArray()
	if authored is PackedStringArray:
		copied = authored
	elif authored is Array:
		for item in authored:
			copied.append(String(item).strip_edges())
	if copied.size() >= 5:
		var trimmed := PackedStringArray()
		for index in range(5):
			trimmed.append(String(copied[index]).strip_edges())
		return trimmed
	var text := full_text.replace("<br>", "\n").replace("<br/>", "\n").strip_edges()
	var labels := ["威望Ⅰ", "威望Ⅱ", "威望Ⅲ", "威望Ⅳ", "威望Ⅴ"]
	var starts: Array[int] = []
	for label in labels:
		var found := text.find(label)
		if found < 0:
			return copied
		starts.append(found)
	var statements := PackedStringArray()
	for index in range(starts.size()):
		var start := int(starts[index])
		var end := text.length() if index + 1 >= starts.size() else int(starts[index + 1])
		statements.append(text.substr(start, end - start).strip_edges())
	return statements


static func statement_for_prestige(statements: PackedStringArray,
		prestige_level: int) -> String:
	if statements.is_empty():
		return ""
	if prestige_level <= 0:
		return "当前未达威望Ⅰ。"
	var index := clampi(prestige_level, 1, statements.size()) - 1
	return String(statements[index])


static func join_prestige(statements: PackedStringArray, fallback: String = "") -> String:
	if statements.is_empty():
		return fallback.strip_edges()
	return "\n".join(statements)


static func founding_effect_preview(statements: PackedStringArray,
		fallback: String = "") -> String:
	if not statements.is_empty():
		var first := String(statements[0]).strip_edges()
		if not first.is_empty():
			return first
	var clean := fallback.strip_edges()
	if clean.begins_with("当前未达威望"):
		return ""
	return clean


static func extract_trait_badges(description: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var clean := description.strip_edges()
	if clean.is_empty():
		return out
	var regex := RegEx.new()
	regex.compile("(增加|提高|提升|扩大|偏爱|减少|降低|缩减|排斥)\\s*([0-9]+(?:\\.[0-9]+)?%?)")
	for m in regex.search_all(clean):
		var verb := m.get_string(1)
		var amount := m.get_string(2)
		var positive := verb in ["增加", "提高", "提升", "扩大", "偏爱"]
		var prefix := "+" if positive else "-"
		out.append({
			"text": "%s%s" % [prefix, amount],
			"positive": positive,
			"delta": float(amount.trim_suffix("%")) * (1.0 if positive else -1.0),
		})
	return out


## 展示层去重：仅在各级的完整前缀一致时提取共同条件；不同条件完整保留。
static func founding_effect_rows(statements: PackedStringArray) -> Dictionary:
	var rows: Array[Dictionary] = []
	var shared := ""
	var same := statements.size() > 1
	for index in statements.size():
		var original := statements[index].strip_edges()
		var body := original
		var label_end := body.find("：")
		if body.begins_with("威望") and label_end >= 0:
			body = body.substr(label_end + 1).strip_edges()
		var split := body.find("：")
		var context := body.substr(0, split + 1) if split >= 0 else ""
		if index == 0:
			shared = context
		elif context != shared:
			same = false
		rows.append({"level": index + 1, "body": body, "original": original})
	if not same or shared.is_empty():
		shared = ""
	else:
		for row in rows:
			row["body"] = String(row["body"]).trim_prefix(shared).strip_edges()
	return {"context": shared.trim_suffix("："), "rows": rows}


static func trait_factor_percent(description: String,
		strength_ratio: float = 0.65) -> float:
	var badges := extract_trait_badges(description)
	if not badges.is_empty():
		var delta := float(badges[0].get("delta", 0.0))
		return clampf(100.0 + delta, 15.0, 200.0)
	return clampf(70.0 + clampf(strength_ratio, 0.0, 1.0) * 90.0, 15.0, 200.0)


static func axis_short_label(axis: int) -> String:
	match axis:
		0:
			return "产业投资"
		1:
			return "职业从业"
		2:
			return "民生消费"
		3:
			return "偏好物资"
		_:
			return "家风门风"


static func _format_quantity(value: float) -> String:
	var scaled: float = snapped(value, 0.1)
	if is_equal_approx(scaled, round(scaled)):
		return str(int(round(scaled)))
	return String.num(scaled, 1)


## 档位描述里的“常驻/一次性”句式，不算触发条件，卡片上不加条件标签。
const UNCONDITIONAL_CONTEXT_PREFIXES := [
	"成功开拓时",
	"该家族分支所在的本地块会",
	"该家族所在的本地块会",
]
## 触发条件原句（「当…时」之间的部分）→ 卡片用的短语。卡片一行放不下长句，短语统一用「…时」收尾。
## 新增带条件的家族效果时在这里补一条；tests/family/family_condition_label_test.gd 会检查数据里每条条件都有对应短语。
const CONDITION_LABELS := {
	"该家族发生分家": "分家时",
	"该家族分支的威望等级提升": "威望提升时",
	"该家族完成投资建设": "投资建设时",
	"该家族成功开拓一个新地块": "开拓新地块时",
	"该家族拥有对应数量的异地分支": "异地分支达标时",
	"该家族拥有对应数量的分支": "分支数达标时",
	"该家族在本地经营至少三个经济部门": "三部门经营时",
	"该家族70%以上建筑资产集中于一个经济部门": "产业专精时",
	"该家族拥有某条生产链的全部环节": "产业链齐全时",
	"该家族占本地某产业链60%以上产能": "产业链主导时",
	"该家族人均财富高于当地平均值两倍": "人均富足时",
	"家族人口达到对应门槛": "人口达标时",
	"本地至少存在三个经济部门的建筑": "多部门并立时",
	"本地70%以上建筑集中于一个经济部门": "本地专精时",
	"本地完整拥有某条生产链的原料、加工与成品建筑": "本地产业链齐全时",
	"本地至少拥有三类知识建筑": "知识建筑齐备时",
	"本地存在可采掘或可捕捞资源": "有可采资源时",
	"本地存在消耗自然资源进行生产的建筑": "有资源型建筑时",
	"本地制造类建筑数量达到对应档位要求": "制造业达标时",
	"本地存在至少三类自然资源": "资源丰富时",
	"本地失业率高于15%": "失业率偏高时",
	"本地聚落等级提升": "聚落升级时",
	"本地完成跨地区贸易": "完成外贸时",
	"本地在30日内完成20次跨地区贸易": "外贸活跃时",
	"本地处于炎热天气": "炎热天气时",
	"本地发生降雨天气": "降雨时",
	"本地正在发生旱灾": "旱灾时",
	"本地为洪泛平原": "洪泛平原时",
	"本地块在海旁边": "临海时",
	"本地为丘陵或山地且存在矿产": "山地有矿时",
	"本地为河流或洪泛平原且发生降雨": "河滨降雨时",
	"当地可以生产谷物": "可产谷物时",
	"当地生活必需品不足": "必需品短缺时",
	"当地温度低于寒冷线": "严寒时",
	"本城制造业产出占比不低于45%": "制造业为主时",
	"所属国家至少拥有10个地块且30日内完成100次跨地区贸易": "国家贸易繁荣时",
	"所属国家进入新时代": "新时代开启时",
	"同行政区划内同时存在采掘主导与制造主导的不同地块": "矿冶分工时",
	"同行政区划内至少有3个临河或沿海地块": "水运成网时",
	"同行政区划内超过60%的有人口地块集中于同一主导部门": "产区专精时",
	"分支位于行政区划治所且下属地块提供至少2类本城没有的自然资源": "腹地补材时",
}
const CONDITION_UNKNOWN_LABEL := "特定条件时"
## 没有「当…」的短前缀（如「夏季」）直接当标签用，超过这个长度的多半是机制描述，不加标签。
const BARE_CONDITION_MAX_LEN := 6


## 把完整的生效条件句压成卡片用的短标签：
## 「当本地处于炎热天气时，该家族分支所在的本地块会获得以下效果」→「炎热天气」。
## 没有触发条件（常驻、一次性）返回空串。
static func condition_chip(context: String) -> String:
	var text := context.strip_edges().trim_suffix("：").strip_edges()
	if text.is_empty():
		return ""
	for prefix in UNCONDITIONAL_CONTEXT_PREFIXES:
		if text.begins_with(prefix):
			return ""
	# 「该家族发生分家」「该家族分支的威望等级…」这类是效果说明，不是触发条件。
	if text.begins_with("该") or text.begins_with("本地块") or text.begins_with("新地块"):
		return ""
	if not text.begins_with("当"):
		# 「夏季」这类短前缀；「本地每完成15次贸易便叠加1层」之类的机制描述不是条件。
		if text.length() <= BARE_CONDITION_MAX_LEN and not text.contains("，") \
				and not text.ends_with("效果"):
			return text
		return ""
	var comma := text.find("，")
	if comma < 0:
		return ""
	var clause := text.substr(1, comma - 1).strip_edges().trim_suffix("时")
	if clause.begins_with("本地连续干旱") and clause.ends_with("日"):
		var days := clause.trim_prefix("本地连续干旱").trim_suffix("日")
		if days.is_valid_int() and days.to_int() > 0:
			return "干旱%s日" % days
	return String(CONDITION_LABELS.get(clause, CONDITION_UNKNOWN_LABEL))


## 取某一威望档描述自带的条件标签；该档没有触发条件时返回空串。
static func effect_condition_chip(statements: PackedStringArray, level: int) -> String:
	if statements.is_empty():
		return ""
	var body := String(statements[clampi(level, 1, statements.size()) - 1]).strip_edges()
	var label_end := body.find("：")
	if body.begins_with("威望") and label_end >= 0:
		body = body.substr(label_end + 1).strip_edges()
	var split := body.find("：")
	if split < 0:
		return ""
	return condition_chip(body.substr(0, split))
