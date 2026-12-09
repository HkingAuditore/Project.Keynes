extends Node
## 国债面板预览：用 stub 数据渲染带趋势图的国债窗口并截图。

const PanelScript = preload("res://scripts/economy/bonds/bonds_panel.gd")

var _stub: Node = null


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	_stub = Node.new()
	_stub.name = "BondsStub"
	add_child(_stub)
	# 用脚本给 stub 加 status() 与信号（面板只认这些）。
	_stub.set_script(_make_stub_script())

	var panel = PanelScript.new()
	panel.name = "BondsPanel"
	add_child(panel)
	panel.configure_layout()
	panel.bind(_stub)
	panel._toggle_open()
	# 模拟多次发行/付息：每次 _refresh 采样一个新点，让趋势曲线可见。
	for _i in range(8):
		panel._refresh()

	for _i in range(6):
		await RenderingServer.frame_post_draw

	var out := OS.get_environment("PK_SHOT")
	if out.is_empty():
		out = "user://bonds_panel_preview.png"
	var tex := get_viewport().get_texture()
	if tex == null:
		print("[bonds-preview] no viewport texture")
		get_tree().quit(2)
		return
	var img := tex.get_image()
	var err := img.save_png(out)
	print("[bonds-preview] screenshot=", out, " err=", err, " size=", img.get_size())
	get_tree().quit(0)


func _make_stub_script() -> Script:
	var s := GDScript.new()
	s.source_code = """extends Node
signal changed
signal settled(event: Dictionary)
signal failed(code: String, detail: String)
var _n := 0
func status() -> Dictionary:
    _n += 1
    var steps: Array = [0, 0, 500, 500, 500, 1200, 1200, 1800]
    var debt: int = int(steps[mini(_n - 1, steps.size() - 1)]) * 10000
    return {
        \"ok\": true, \"outstanding\": debt, \"rating\": \"BBB\",
        \"tranches\": [{\"id\": 1, \"principal\": 18000000, \"coupon_bp\": 250, \"next_due_day\": 90}],
        \"next_due_day\": 90, \"debt_cap\": 50000000, \"treasury_cash\": 99000000,
        \"defaults\": 1, \"misses\": 1, \"annual_base\": 20000000,
    }
func consequence_status() -> Dictionary:
    return {\"ok\": true, \"active\": true, \"rows\": 1,
        \"days_left\": 240, \"last_default_day\": 240}
"""
	s.reload()
	return s
