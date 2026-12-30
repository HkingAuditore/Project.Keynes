extends SceneTree

func _init() -> void:
	var ext := DCWorldExt.new()
	var report: Dictionary = ext.council_self_test()
	print("council ledger ", report)
	quit(0 if report.get("ok", false) else 1)
