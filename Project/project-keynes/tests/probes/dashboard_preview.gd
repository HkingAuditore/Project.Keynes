extends Node
## 仪表盘预览：用一组有代表性的逐日数据渲染经济仪表盘并截图。
## 纯 UI 预览，不依赖世界生成；数据形状与真实接线完全一致。

const DashScript = preload("res://scripts/economy/dashboard/economy_dashboard.gd")


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _series() -> Array:
	# 每列 = 一张"一眼诊断"卡片：徽章 + 问题 + 改法 + 虚线警戒线。
	return [
		{"id": "debt", "title": "国债 · 未偿本金", "values": [
			0, 0, 500, 500, 500, 1200, 1200, 1800, 1800, 2400, 2400, 2100, 2100, 1600, 1600, 1600],
			"accent": UITokens.CHRONICLE_RED, "value_text": "1.6 万",
			"level": 1, "badge": "注意", "warning_value": 2400.0, "warning_below": false,
			"finding": "债务接近上限（48%），利息开始吃掉财政。",
			"action": "收紧发债节奏，优先偿还高息批次。"},
		{"id": "stab", "title": "平准仓 · 累计净支出", "values": [
			0, 20, 60, 110, 170, 240, 320, 410, 500, 590, 680, 770, 860, 950, 1040, 1130],
			"accent": UITokens.CHRONICLE_PENCIL_BLUE, "value_text": "1130",
			"level": 1, "badge": "注意", "warning_value": 0.0, "warning_below": false,
			"finding": "平准仓累计净支出 0.11 万：低吸高抛没赚回来。",
			"action": "拉大买卖价差，别在同一价位反复买卖。"},
		{"id": "nav", "title": "凭证 · 商号净值 NAV", "values": [
			1.00, 1.02, 1.05, 1.03, 1.08, 1.12, 1.09, 1.14, 1.18, 1.15, 1.21, 1.19, 1.24, 1.22, 1.26, 1.25],
			"accent": UITokens.FAMILY_BRASS, "value_text": "1.25", "min_value": 1.0,
			"level": 0, "badge": "正常", "warning_value": 1.0, "warning_below": true,
			"finding": "净值 1.25 高于面值，凭证在增值。",
			"action": "可继续认购；单次重估上限 ±8%。"},
		{"id": "eco", "title": "生态 · 首都格存量", "values": [
			10000, 9980, 9930, 9840, 9710, 9520, 9250, 8880, 8380, 7900, 7200, 6400, 5600, 4900, 4200, 3800],
			"accent": UITokens.FAMILY_GREEN, "value_text": "3800",
			"level": 2, "badge": "危险", "warning_value": 4000.0, "warning_below": true,
			"finding": "秋 · 生态已退化（38%）：当地产量被扣。",
			"action": "投修复工程，把存量拉回 60% 才脱退化标签。"},
		{"id": "cash", "title": "国库现金", "values": [
			8200, 8100, 8600, 8500, 8300, 8900, 8700, 9100, 8800, 9200, 9400, 9100, 9600, 9800, 9500, 9900],
			"accent": UITokens.CHRONICLE_BRASS, "value_text": "9900",
			"level": 0, "badge": "正常",
			"finding": "国库现金充足（0.99 万），能覆盖日常采购与付息。",
			"action": "留意国债到期日，别把现金一次花光。"},
		{"id": "events", "title": "事件 · 累计触发", "values": [
			0, 0, 0, 1, 1, 1, 2, 2, 3, 3, 3, 4, 4, 5, 5, 5],
			"accent": UITokens.CHRONICLE_PENCIL_GOLD, "value_text": "5",
			"level": 0, "badge": "正常",
			"finding": "当前 标准 难度，已触发 5 次事件。",
			"action": "真实模式才是完整形态，可随时切换难度。"},
	]


func _run() -> void:
	var dash = DashScript.new()
	dash.name = "EconomyDashboard"
	add_child(dash)
	dash.configure_layout()
	dash.set_title("国家经济仪表盘")
	dash.set_subtitle("每张图都标好了：现在是正常、注意还是危险，以及该怎么改。")
	dash.set_series(_series())
	dash.set_verdict(2, ["秋 · 生态已退化（38%）：当地产量被扣。",
		"债务接近上限（48%），利息开始吃掉财政。"])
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
