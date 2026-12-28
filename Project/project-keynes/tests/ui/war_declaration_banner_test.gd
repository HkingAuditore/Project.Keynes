extends SceneTree

## 验证 WarDeclarationBanner（被宣战 & 主动宣战 Plan A）和 HudAlertStrip 交战告警旗帜。
## 传入 `-- --capture-dir=<abs_dir>` 且不带 `--headless` 时，额外输出两张实际渲染截图供肉眼核查。

const WarDeclarationBannerScript = preload("res://scripts/ui/components/war_declaration_banner.gd")
const HudAlertStripScript = preload("res://scripts/ui/components/hud_alert_strip.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	if not ok:
		_failures.append(label)


func _capture_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			return arg.substr("--capture-dir=".length()).strip_edges()
	return ""


func _run() -> void:
	var capture_dir := _capture_dir()
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(host)

	# 暖色地图底板（仅用于渲染截图时检验纸卷边缘透底与对比度）
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.76, 0.72, 0.60, 1.0)
	host.add_child(bg)

	var banner := WarDeclarationBannerScript.new()
	host.add_child(banner)
	await process_frame

	var compare := [
		{
			"id": "territory",
			"title": "领土对比",
			"segments": [
				{"label": "本国", "text": "12 格", "value": 12.0, "color": UITokens.DOSSIER_BRASS},
				{"label": "唐帝国", "text": "28 格", "value": 28.0, "color": UITokens.DOSSIER_SLATE},
			],
		},
		{
			"id": "soldiers",
			"title": "兵力对比",
			"segments": [
				{"label": "本国", "text": "420 人", "value": 420.0, "color": UITokens.DOSSIER_VERDIGRIS},
				{"label": "唐帝国", "text": "1,150 人", "value": 1150.0, "color": UITokens.DOSSIER_OXBLOOD},
			],
		},
	]

	# 1. 被宣战视角
	var ack_hits := []
	banner.defender_acknowledged.connect(func(oid: int, gen: int, loc: int, wid: int) -> void:
		ack_hits.append({"offer_id": oid, "gen": gen, "loc": loc, "war_id": wid})
	)
	banner.open_defender({
		"offer_id": 701,
		"offer_generation": 701,
		"war_id": 9,
		"day": 117,
		"date_text": "第 117 日",
		"attacker_name": "唐帝国",
		"attacker_color": UITokens.DOSSIER_OXBLOOD,
		"defender_name": "新国家",
		"defender_color": UITokens.DOSSIER_BRASS,
		"war_aim_text": "取得地区 · 河谷",
		"border_note": "接壤战线 2 处",
		"compare": compare,
		"locate_cell": 42,
	})
	_expect("defender banner opens visibly", banner.is_banner_open())
	banner._skip_to_settled(true)
	await process_frame
	await process_frame
	if not capture_dir.is_empty():
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png(capture_dir.path_join("war_banner_defender.png"))
	banner._primary_btn.pressed.emit()
	_expect("defender primary button emits acknowledge with locate_cell",
		ack_hits.size() == 1 and int(ack_hits[0].offer_id) == 701 and int(ack_hits[0].loc) == 42)
	banner.close_banner(true)

	# 2. 主动宣战视角（方案 A：确认 + 落印）
	var confirm_hits := []
	banner.attacker_confirm_requested.connect(func(handle: int, _p: Dictionary) -> void:
		confirm_hits.append(handle)
	)
	banner.open_attacker({
		"target_handle": 202,
		"support_lines": DiplomacyProjection.war_support_lines({
			"ally_names": ["燕国", "魏国"], "attacking_ally_names": ["楚国"]}),
		"target_slot": 1,
		"day": 118,
		"attacker_name": "新国家",
		"attacker_color": UITokens.DOSSIER_BRASS,
		"defender_name": "唐帝国",
		"defender_color": UITokens.DOSSIER_OXBLOOD,
		"border_note": "接壤 · 边域 4 面",
		"compare": compare,
		"locate_cell": 42,
	})
	banner._skip_to_settled(true)
	await process_frame
	_expect("attacker banner starts with 落印宣战 CTA", banner._primary_btn.text == "落印宣战")
	_expect("both coalitions visible before declaring", banner._support_scroll.is_visible_in_tree()
		and banner._support_label.text == "可能为对方参战（2 国）：燕国、魏国\n可能为我方参战（1 国）：楚国"
		and banner._intel_label.text == "接壤 · 边域 4 面")
	banner._primary_btn.pressed.emit()
	_expect("pressing 落印宣战 submits target handle", confirm_hits == [202])
	banner.apply_attacker_command_result({"ok": true})
	await process_frame
	await process_frame
	_expect("accepted declaration updates headline and CTA",
		banner._headline.text.contains("战书已发") and banner._primary_btn.text == "定位边境")
	if not capture_dir.is_empty():
		var img2 := root.get_texture().get_image()
		if img2 != null:
			img2.save_png(capture_dir.path_join("war_banner_attacker.png"))
	banner.close_banner(true)

	banner.open_attacker({"target_handle": 203, "support_lines": PackedStringArray([
		"可能为对方参战（80 国）：" + "北方王国、".repeat(79) + "南国"])})
	banner._skip_to_settled(true)
	await process_frame
	await process_frame
	_expect("long coalition scrolls within the banner", banner._support_scroll.get_v_scroll_bar().visible
		and banner._support_label.text.ends_with("南国") and banner._primary_btn.is_visible_in_tree())
	banner.close_banner(true)
	banner.open_attacker({"target_handle": 204})
	_expect("no stale warning on next target", not banner._support_scroll.visible and banner._support_label.text.is_empty())
	banner.close_banner(true)

	# 3. HudAlertStrip 交战持久告警旗帜
	var alerts := HudAlertStripScript.build_alerts(
		{}, false, 0.0, 0.0, false, 0, {}, {}, {},
		[{"war_id": 9, "enemy_slot": 1, "enemy_name": "唐帝国"}])
	_expect("HudAlertStrip puts active war first with risk tone",
		alerts.size() == 1 and String(alerts[0].key) == "active_war"
		and String(alerts[0].tone) == "risk" and String(alerts[0].label) == "交战 · 唐帝国")

	layer.queue_free()
	await process_frame
	print("war declaration banner: %d failures" % _failures.size())
	for f in _failures:
		print("  [FAIL] %s" % f)
	quit(0 if _failures.is_empty() else 1)
