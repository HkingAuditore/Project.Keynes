extends RefCounted
## 把地图层的当日战报补上地名，交给地图特效和合并提示。

const Kit := preload("res://scripts/ui/components/military/military_kit.gd")


static func bind(host, layers) -> void:
	if layers == null or not "war_fx" in layers or layers.has_meta("war_feedback"):
		return
	layers.set_meta("war_feedback", true)
	var host_ref: WeakRef = weakref(host)
	layers.war_fx.war_report.connect(func(report: Dictionary):
		var target = host_ref.get_ref()
		if target != null and is_instance_valid(target):
			present(target, layers, report))


static func present(host, layers, report: Dictionary) -> void:
	var vm = host._military_view_model() if host.has_method("_military_view_model") else null
	var named := func(cell: int) -> String:
		return vm.cell_name(cell) if vm != null else "地块 %d" % cell
	var won := 0
	var lost := 0
	for battle in report.battles:
		if battle.won:
			won += 1
		else:
			lost += 1
		battle["title"] = "%s 会战%s" % [named.call(battle.cell), "获胜" if battle.won else "失利"]
		battle["detail"] = "我损 %s · 敌损 %s" % [Kit.heads(battle.ours), Kit.heads(battle.enemy)]
	var taken := []
	var fallen := []
	for capture in report.captures:
		(taken if capture.gained else fallen).append(named.call(capture.cell))
	layers.war_fx.play(report)
	if host._research_toast != null:
		host._research_toast.show_war_report(won, lost, taken, fallen)
