class_name MobilizationCategoryModel
extends RefCounted

## 阶层组织（民情）读数的展示层换算。地块档案不再单列「民情」页签：
## 每个阶层的组织阶段直接挂在人口页的阶层行上，只有进入示威 / 叛乱时
## 才在页首加一条警示。Q16 只在这里换算成比例与文案。

const STAGE_LABELS := ["平息", "不满", "抗议", "示威", "叛乱"]
const CAPITAL_FLAG := 2
## 阶梯只画会升级的四级；「平息」是阶梯的零点。
const LADDER_STEPS := 4
const PROFESSION_NAMES := {
	"soldier": "军士", "forager": "采猎渔民", "subsistence_farmer": "自耕农",
	"tenant_farmer": "佃农", "agricultural_worker": "农业工人",
	"artisan": "工匠坊主", "apprentice": "工坊匠工", "engineer": "技术工程师",
	"miner": "采掘工人", "industrial_worker": "产业工人",
	"merchant": "商人", "scholar": "学者", "researcher": "研究员",
	"serf": "依附劳工", "unemployed": "失业者", "landlord": "地主",
	"industrialist": "工业资本家", "manager": "经理", "state_office": "官署",
}


## 本格各阶层的组织状态，按职业稳定 id 索引。读不到或没有组织活动时返回空字典，
## 调用方据此整段不渲染。
static func by_profession(economy_facade, cell_idx: int) -> Dictionary:
	var out := {}
	if economy_facade == null or cell_idx < 0 or not economy_facade.has_method(
			"cell_mobilization_snapshot"):
		return out
	var snapshot: Dictionary = economy_facade.cell_mobilization_snapshot(cell_idx)
	if not bool(snapshot.get("ok", false)):
		return out
	var rows: Array = snapshot.get("rows", [])
	if rows.is_empty():
		return out
	var ids: PackedStringArray = economy_facade.profession_ids() \
		if economy_facade.has_method("profession_ids") else PackedStringArray()
	for raw in rows:
		var row: Dictionary = raw
		var profession := int(row.get("profession", -1))
		if profession < 0 or profession >= ids.size():
			continue
		var stage := clampi(int(row.get("stage", 0)), 0, 4)
		var org := clampf(float(clampi(int(row.get("mobilization_q16", 0)), 0, 65536))
			/ 65536.0, 0.0, 1.0)
		var key := String(ids[profession])
		var is_capital := (int(row.get("flags", 0)) & CAPITAL_FLAG) != 0
		# 同一职业理论上每格一行；若出现重复取更激烈的一行。
		if out.has(key) and int((out[key] as Dictionary).get("stage", 0)) > stage:
			continue
		out[key] = {
			"stage": stage,
			"stage_label": STAGE_LABELS[stage],
			"organization": org,
			"organization_text": "%d%%" % int(round(org * 100.0)),
			"accent": stage_accent(stage),
			"is_capital": is_capital,
			"tooltip": _tooltip(stage, org, is_capital),
		}
	return out


static func stage_accent(stage: int) -> Color:
	if stage >= 3:
		return UITokens.RISK
	if stage >= 1:
		return UITokens.WARN
	return UITokens.ACCENT


static func _tooltip(stage: int, org: float, is_capital: bool) -> String:
	var ladder := PackedStringArray()
	for i in range(4 if is_capital else STAGE_LABELS.size()):
		ladder.append("【%s】" % STAGE_LABELS[i] if i == stage else STAGE_LABELS[i])
	var lines := PackedStringArray([
		"组织阶段：%s" % "、".join(ladder),
		"组织度 %d%%" % int(round(org * 100.0)),
	])
	if is_capital:
		lines.append("首都最高到示威，不会独立")
	elif stage >= 3:
		lines.append("存在脱离风险")
	elif stage >= 1:
		lines.append("提升生活水平与满意度可平息")
	return "\n".join(lines)


## 页首警示：只在有阶层进入示威 / 叛乱时给一条，点名最激烈的阶层。
static func escalation_insight(names_by_stage: Dictionary, is_capital: bool = false) -> Dictionary:
	for stage in [4, 3]:
		var names: PackedStringArray = names_by_stage.get(stage, PackedStringArray())
		if names.is_empty():
			continue
		var warning := "%s已%s。" % ["、".join(names), "起事叛乱" if stage == 4 else "上街示威"]
		warning += "首都不会独立，改善民生可缓和局势。" if is_capital else "若继续恶化，此地可能脱离本国。"
		return {"id": "mobilization_warning", "text": warning,
			"icon": "status.warning", "accent": UITokens.RISK}
	return {}


static func profession_label(economy_facade, profession: int) -> String:
	if economy_facade == null:
		return "阶层"
	var ids: PackedStringArray = economy_facade.profession_ids()
	if profession < 0 or profession >= ids.size():
		return "阶层"
	var key := String(ids[profession])
	return String(PROFESSION_NAMES.get(key, key))


## Count of owned cells at 示威/叛乱 for the alert strip badge. 0 means hide it.
static func unrest_count(economy_facade, country_handle: int) -> int:
	if country_handle == 0 or economy_facade == null or not economy_facade.has_method(
			"country_mobilization_summary"):
		return 0
	# Country handles store the zero-based slot in the low word.
	var slot := country_handle & 0xFFFFFFFF
	var summary: Dictionary = economy_facade.country_mobilization_summary(slot)
	if not bool(summary.get("ok", false)) or int(summary.get("country_slot", -1)) != slot:
		return 0
	return maxi(0, int(summary.get("unrest_cell_count", 0)))


## Sorted unique owned cell indices currently at stage >= 3 (示威/叛乱).
static func unrest_cells(country_facade, economy_facade, country_handle: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if country_handle == 0 or economy_facade == null:
		return out
	var has_summary: bool = economy_facade.has_method("country_mobilization_summary")
	var has_cell_snap: bool = economy_facade.has_method("cell_mobilization_snapshot")
	if not has_summary and not has_cell_snap:
		return out
	var expected_count := 0
	var found := {}
	if has_summary:
		var slot := country_handle & 0xFFFFFFFF
		var summary: Dictionary = economy_facade.country_mobilization_summary(slot)
		if not bool(summary.get("ok", false)) or int(summary.get("country_slot", -1)) != slot:
			return out
		expected_count = maxi(0, int(summary.get("unrest_cell_count", 0)))
		if expected_count == 0:
			return out
		for raw in summary.get("top_cells", []):
			if raw is Dictionary and int((raw as Dictionary).get("stage", 0)) >= 3:
				var c := int((raw as Dictionary).get("cell", -1))
				if c >= 0:
					found[c] = true
	# top_cells caps at 8 rows including stages 1-2; scan owned cells when incomplete.
	if (not has_summary or found.size() < expected_count) \
			and has_cell_snap and country_facade != null and country_facade.has_method("snapshot"):
		var country_snap: Dictionary = country_facade.snapshot(country_handle)
		if bool(country_snap.get("ok", false)):
			for cell_idx in country_snap.get("territory_cells", PackedInt32Array()):
				var c := int(cell_idx)
				if c < 0 or found.has(c):
					continue
				var cell_snap: Dictionary = economy_facade.cell_mobilization_snapshot(c)
				if not bool(cell_snap.get("ok", false)):
					continue
				for raw_row in cell_snap.get("rows", []):
					if raw_row is Dictionary and int((raw_row as Dictionary).get("stage", 0)) >= 3:
						found[c] = true
						break
	var sorted_cells: Array[int] = []
	for cell_key in found.keys():
		sorted_cells.append(int(cell_key))
	sorted_cells.sort()
	for c in sorted_cells:
		out.append(c)
	return out
