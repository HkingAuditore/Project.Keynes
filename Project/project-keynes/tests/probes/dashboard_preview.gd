extends Node
## 仪表盘预览：用一组有代表性的逐日数据渲染经济仪表盘并截图。
## 纯 UI 预览，不依赖世界生成；数据形状与真实接线完全一致。

const DashScript = preload("res://scripts/economy/dashboard/economy_dashboard.gd")


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _series() -> Array:
	# 红线 = 债务/成本，绿线 = 资产/储备，蓝线 = 价格/指标，金线 = 生态/存量
	return [
		{"id": "debt", "title": "国债 · 未偿本金", "values": [
			0, 0, 500, 500, 500, 1200, 1200, 1800, 1800, 2400, 2400, 2100, 2100, 1600, 1600, 1600],
			"accent": UITokens.CHRONICLE_RED, "value_text": "1.6 万", "note": "每 90 日付息；违约会推高票息、拉低评级。"},
		{"id": "grain", "title": "平准仓 · 主粮价格", "values": [
			105, 108, 112, 118, 121, 117, 110, 104, 99, 96, 100, 103, 102, 98, 95, 97],
			"accent": UITokens.CHRONICLE_PENCIL_BLUE, "value_text": "97", "note": "买点=上限×60%，卖点=×95%；中间死区不交易。"},
		{"id": "nav", "title": "凭证 · 商号净值 NAV", "values": [
			1.00, 1.02, 1.05, 1.03, 1.08, 1.12, 1.09, 1.14, 1.18, 1.15, 1.21, 1.19, 1.24, 1.22, 1.26, 1.25],
			"accent": UITokens.FAMILY_BRASS, "value_text": "1.25", "min_value": 1.0, "note": "5 日重估；单次 ±8%、下限 1；分红守恒。"},
		{"id": "eco", "title": "生态 · 首都格存量", "values": [
			10000, 9980, 9930, 9840, 9710, 9520, 9250, 8880, 8380, 7900, 8100, 8400, 8700, 8950, 9150, 9280],
			"accent": UITokens.FAMILY_GREEN, "value_text": "9280", "note": "开采致退化（迟滞 40%/60%），修复工程留回头路。"},
		{"id": "cash", "title": "国库现金", "values": [
			8200, 8100, 8600, 8500, 8300, 8900, 8700, 9100, 8800, 9200, 9400, 9100, 9600, 9800, 9500, 9900],
			"accent": UITokens.CHRONICLE_BRASS, "value_text": "9900", "note": "国债发行/偿还、平准仓买卖共用同一国库。"},
		{"id": "shortage", "title": "缺口 · 最紧急地块压力", "values": [
			0.2, 0.25, 0.3, 0.42, 0.5, 0.44, 0.38, 0.31, 0.28, 0.35, 0.4, 0.33, 0.27, 0.22, 0.18, 0.15],
			"accent": UITokens.CHRONICLE_PENCIL_GOLD, "value_text": "0.15", "note": "跨地块按紧急度排序，指出最缺什么。"},
	]


func _run() -> void:
	var dash = DashScript.new()
	dash.name = "EconomyDashboard"
	add_child(dash)
	dash.configure_layout()
	dash.set_title("国家经济仪表盘")
	dash.set_subtitle("国债 · 平准仓 · 凭证 · 生态 · 国库 · 缺口 — 逐日变化一览")
	dash.set_series(_series())
	dash.open_dashboard()

	# 等几帧让布局与 _draw 完成
	for _i in range(6):
		await RenderingServer.frame_post_draw

	var out := OS.get_environment("PK_SHOT")
	if out.is_empty():
		out = "user://dashboard_preview.png"
	var tex := get_viewport().get_texture()
	if tex == null:
		print("[dash-preview] viewport texture is null (headless?)")
		get_tree().quit(2)
		return
	var img := tex.get_image()
	var err := img.save_png(out)
	print("[dash-preview] screenshot=", out, " err=", err, " size=", img.get_size())
	get_tree().quit(0)
