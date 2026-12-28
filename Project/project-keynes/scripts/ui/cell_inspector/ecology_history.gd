extends RefCounted

## 只解释采样记录。窗口外最后一次观测仅用于确定左边界类型。
static func project(history: Dictionary, idx: int, vegetation: int, vitality: float) -> Dictionary:
	var days: PackedInt64Array = history.days
	var types: PackedByteArray = history.vegetation
	var values: PackedFloat32Array = history.vitality
	var today: int = history.current_day
	var year: int = history.days_per_year
	var start := today - 2 * year
	var first := days.bsearch(start)
	var changes: Array[int] = []
	var segments: Array[Dictionary] = []
	var nearest := -1
	var tolerance := ceili(float(history.sample_period) / 2.0)
	for i in range(maxi(0, first - 1), days.size()):
		var left := maxi(start, days[i])
		if segments.is_empty() or types[i] != types[i - 1]:
			if not segments.is_empty():
				segments.back().end = left
				changes.append(i)
			segments.append({"start": left, "end": today, "type": types[i]})
		var distance := absi(days[i] - (today - year))
		if distance <= tolerance: # 升序扫描，等距时保留较早的观测。
			nearest = i
			tolerance = distance - 1
	var duration := mini(2 * year, today - days[0]) if not days.is_empty() else 0
	var span := "最近两年" if duration == 2 * year else "已记录 %d 天" % duration
	var comparison := "同期记录不足"
	var comparison_tip := ""
	var delta := 0
	if nearest >= 0:
		delta = roundi(100.0 * (vitality - values[nearest]))
		comparison = "较去年同期基本持平" if delta == 0 else "较去年同期 %s %d 个百分点" % ["升" if delta > 0 else "降", absi(delta)]
		comparison_tip = "%s · 活力 %d%%" % [WorldClock.date_text_for_day(days[nearest], year), roundi(values[nearest] * 100)]
	var summary := "当前植被 · " + VegetationType.name_cn(vegetation)
	if not changes.is_empty():
		var last: int = changes.back()
		var age := today - days[last]
		summary = "%s → %s · %s" % [VegetationType.name_cn(types[last - 1]), VegetationType.name_cn(types[last]), "今天" if age == 0 else "%d 天前" % age]
	elif days.size() >= 2:
		summary = ("过去两年" if duration == 2 * year else "记录期间") + "均为" + VegetationType.name_cn(types[-1])
	return {"id": "ecology_history", "cell": idx, "today": today, "start": start, "year": year,
		"first": first, "days": days, "values": values, "types": types, "current": vitality,
		"span": span, "comparison": comparison, "comparison_tip": comparison_tip, "delta": delta,
		"summary": summary, "changes": changes.size(), "segments": segments}
