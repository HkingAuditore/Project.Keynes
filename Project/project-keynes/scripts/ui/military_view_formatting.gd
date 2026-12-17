extends RefCounted

const MilitaryLogisticsProjection = preload("res://scripts/ui/military_logistics_projection.gd")
const MONEY_SCALE := 10000.0
const Q16 = MilitaryLogisticsProjection.Q16
const BP := 10000.0


static func _era_label(era: int) -> String:
	var eras := ["石器", "农耕", "王国", "帝国", "探索", "启蒙", "蒸汽", "电气", "原子", "信息", "智能"]
	return String(eras[clampi(era, 0, eras.size() - 1)])


# ── formatting ───────────────────────────────────────────────────────────

static func _as_dict(value) -> Dictionary:
	return MilitaryLogisticsProjection._as_dict(value)


static func _as_array(value) -> Array:
	return value if value is Array else []


static func money(raw) -> float:
	return float(raw) / MONEY_SCALE


static func _money_text(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw) / MONEY_SCALE, 2)


static func _count(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw), 1)


static func _ratio(raw) -> float:
	return MilitaryLogisticsProjection._ratio(raw)


static func _raw_q16(raw) -> float:
	return float(raw) / Q16


static func _percent(value: float) -> String:
	return "%d%%" % int(round(clampf(value, 0.0, 1.0) * 100.0))


static func _bp(raw) -> String:
	return "%.0f%%" % (float(raw) / BP * 100.0)
