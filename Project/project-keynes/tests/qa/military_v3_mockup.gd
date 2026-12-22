extends SceneTree

## 军事 3.0 界面静态稿：正式主题 + 真实国家面板外壳，数据为假数据，不接任何命令。
##   godot --path Project/project-keynes -s res://tests/qa/military_v3_mockup.gd
## 输出 <repo>/tmp/military_v3/<状态>_<尺寸>.png。样式确认后由正式页面取代本文件。

const PANEL := "res://scenes/ui/country_panel.tscn"
const THEME := "res://assets/themes/player_session_theme.tres"
const INK := UITokens.DOSSIER_INK
const MUTED := UITokens.DOSSIER_INK_MUTED
const OURS := UITokens.DOSSIER_VERDIGRIS
const FOE := UITokens.DOSSIER_OXBLOOD
const WARN := Color("8a5a12")
const TITLE := 22
const VALUE := 20
const BODY := 16
const NOTE := 14

var _wide := false
var _out := ""


## 我方向左、敌方向右，中缝为界。整页唯一的条形图。
class Versus extends Control:
	var ours := 0.5
	var known := true
	func _init() -> void:
		custom_minimum_size.y = 16
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
	func _draw() -> void:
		var cut := floorf(size.x * ours)
		MilitaryPaperStyle.paper_bar(self, Rect2(0, 2, cut - 2, 12), OURS, 3, 2)
		if known:
			MilitaryPaperStyle.paper_bar(self, Rect2(cut + 2, 2, size.x - cut - 2, 12), FOE, 7, 2)
		else:
			for x in range(int(cut) + 6, int(size.x) - 6, 12):
				draw_line(Vector2(x, 12), Vector2(x + 6, 4), Color(FOE, 0.55), 2.0, true)
		draw_line(Vector2(size.x * 0.5, 0), Vector2(size.x * 0.5, 16), INK, 2.0)


class Rule extends Control:
	func _init() -> void:
		custom_minimum_size.y = 3
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		MilitaryPaperStyle.wobble_line(self, Vector2(0, 1), Vector2(size.x, 1), Color(UITokens.DOSSIER_RULE, 0.45), 1.0, 21, 0.5)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_out = ProjectSettings.globalize_path("res://").path_join("../../tmp/military_v3").simplify_path()
	DirAccess.make_dir_recursive_absolute(_out)
	var states := {"war": _war.bind("normal"), "war_unknown": _war.bind("unknown"), "war_hungry": _war.bind("hungry"),
		"open_front": _open_front, "peace": _peace, "corps": _corps, "corps_edit": _corps_edit, "readiness": _readiness}
	for size in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		_wide = size.x > 1500
		DisplayServer.window_set_size(size)
		root.size = size
		root.content_scale_size = size
		for id in states:
			var tab: int = 1 if id.begins_with("corps") else (2 if id == "readiness" else 0)
			await _capture(id, size, tab, states[id])
	print("military v3 mockup: done")
	quit(0)


func _capture(id: String, size: Vector2i, tab: int, build: Callable) -> void:
	var back := ColorRect.new()
	back.color = Color("55604f")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.theme = load(THEME)
	root.add_child(back)
	var panel := (load(PANEL) as PackedScene).instantiate() as Control
	back.add_child(panel)
	await process_frame
	panel.call("show_section", "military", {"country_name": "青川", "military": {}})
	await process_frame
	var host: Control = panel.find_child("SectionHost", true, false)
	for child in host.get_children():
		child.visible = false
	# 页签并入页眉，取代重复的「军事」标题。
	var row: Control = panel.find_child("HeaderRow", true, false)
	for name in ["HeaderDivider", "SectionIcon", "SectionBlock"]:
		var part := row.get_node_or_null(name) as Control
		if part != null:
			part.visible = false
	var tabs := _hbox(4)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 3:
		var button := Button.new()
		button.text = ["战局", "军团", "军备"][i]
		button.toggle_mode = true
		button.button_pressed = i == tab
		button.custom_minimum_size = Vector2(108, 42)
		button.theme_type_variation = &"PKChapterTab"
		button.add_theme_font_size_override("font_size", 18)
		tabs.add_child(button)
	row.add_child(tabs)
	row.move_child(tabs, row.get_node("CountryBlock").get_index() + 1)
	var page := MarginContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(page)
	page.add_child(build.call())
	for frame in 8:
		await process_frame
	if page.get_combined_minimum_size().y > host.size.y + 0.5 or page.get_combined_minimum_size().x > host.size.x + 0.5:
		print("[overflow] %s %s need %s have %s" % [id, size, page.get_combined_minimum_size(), host.size])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_out.path_join("%s_%d.png" % [id, size.x]))
	back.queue_free()
	await process_frame


# ── 战局 ────────────────────────────────────────────────────────────────

func _war(kind: String) -> Control:
	var body := _hbox(18)
	body.add_child(_front_list(0, kind == "hungry"))
	var card := _sheet()
	body.add_child(card)
	var split: Control = _hbox(30) if _wide else _vbox(0)
	card.add_child(split)
	var main := _vbox(9)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(main)
	var title := _hbox(10)
	title.add_child(_label("青阳北线", TITLE, INK, "title"))
	title.add_child(_gap())
	title.add_child(_label({"normal": "略占优势", "unknown": "敌情不明", "hungry": "略处劣势"}[kind], VALUE,
		{"normal": OURS, "unknown": MUTED, "hungry": FOE}[kind], "strong"))
	main.add_child(title)
	var sides := _hbox(8)
	sides.add_child(_label("我方 4200 人", BODY, OURS, "strong"))
	sides.add_child(_gap())
	sides.add_child(_label("敌方 兵力未知" if kind == "unknown" else "敌方 约 3600 人", BODY, FOE, "strong"))
	main.add_child(sides)
	var bar := Versus.new()
	bar.ours = {"normal": 0.58, "unknown": 0.5, "hungry": 0.42}[kind]
	bar.known = kind != "unknown"
	main.add_child(bar)
	var why := _hbox(22)
	for item in {"normal": [["＋", "两面夹击", OURS], ["－", "敌方城防", FOE], ["－", "口粮 82%", WARN]],
			"unknown": [["＋", "补给充足", OURS], ["－", "敌方城防", FOE]],
			"hungry": [["－", "口粮只有 31%", FOE], ["－", "敌方城防", FOE], ["＋", "两面夹击", OURS]]}[kind]:
		why.add_child(_label("%s %s" % [item[0], item[1]], BODY, item[2], "strong"))
	why.add_child(_gap())
	why.add_child(_label({"normal": "预计 18–26 天拿下青阳", "unknown": "派军团靠近后才能估算", "hungry": "补足口粮前难以推进"}[kind], BODY, INK, "strong"))
	main.add_child(why)
	main.add_child(Rule.new())
	var orders := _hbox(8)
	for i in 4:
		orders.add_child(_choice(["固守", "稳步推进", "全力进攻", "全线撤回"][i], i == 1))
	orders.add_child(_gap())
	orders.add_child(_label("目标", BODY, MUTED))
	orders.add_child(_select("青阳", 110))
	main.add_child(orders)
	main.add_child(Rule.new())
	main.add_child(_assign_row("第一军团", "4200 / 5000 人", "驻守中", true, false))
	main.add_child(_assign_row("第二军团", "1800 / 2000 人", "空闲，6 天可到", kind == "normal", kind == "normal"))
	main.add_child(_assign_row("第三军团", "900 / 1500 人", "在河口线，9 天可到", false, false))
	main.add_child(_stretch())
	var foot := _hbox(12)
	if kind == "normal":
		foot.add_child(_label("增派 1 支 · 每日口粮 +18 · 军费不变", BODY, INK))
	else:
		foot.add_child(_label("勾选军团即可增派，取消勾选即可调回", BODY, MUTED))
	foot.add_child(_gap())
	var send := _button("确认调配", true)
	send.disabled = kind != "normal"
	foot.add_child(send)
	main.add_child(foot)
	if _wide:
		var side := _vbox(10)
		side.custom_minimum_size.x = 380
		split.add_child(side)
		side.add_child(_label("近 14 天", BODY, INK, "strong"))
		for line in [["占领地块", "+2", OURS], ["我方伤亡", "310 人", FOE], ["敌方伤亡", "520 人", OURS], ["补员到达", "180 人", INK]]:
			side.add_child(_pair(line[0], line[1], line[2]))
		side.add_child(Rule.new())
		side.add_child(_label("战争分 +27", BODY, INK, "strong"))
		for line in [["会战", "+14", OURS], ["占领", "+9", OURS], ["伤亡", "+4", OURS]]:
			side.add_child(_pair(line[0], line[1], line[2]))
	return body


func _front_list(selected: int, hungry: bool) -> Control:
	var list := _vbox(4)
	list.custom_minimum_size.x = 300 if _wide else 222
	list.add_child(_label("对赤原", TITLE, INK, "title"))
	var score := _hbox(10)
	score.add_child(_label("战争分 +27", BODY, OURS, "strong"))
	score.add_child(_gap())
	score.add_child(_label("第 61 天", NOTE, MUTED))
	list.add_child(score)
	list.add_child(Rule.new())
	var rows := [["青阳北线", "缺粮" if hungry else "略占优势", FOE if hungry else OURS], ["青阳南线", "无人驻守", FOE], ["河口线", "僵持", MUTED]]
	for i in rows.size():
		list.add_child(_row(rows[i][0], rows[i][1], rows[i][2], i == selected))
	list.add_child(_row("＋ 开辟新战线", "", MUTED, selected == 3))
	list.add_child(_stretch())
	var peace := _button("议和")
	peace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(peace)
	return list


func _open_front() -> Control:
	var body := _hbox(18)
	body.add_child(_front_list(3, false))
	var card := _sheet()
	body.add_child(card)
	var main := _vbox(9)
	card.add_child(main)
	main.add_child(_label("开辟新战线", TITLE, INK, "title"))
	var who := _hbox(10)
	who.add_child(_label("派出", BODY, MUTED))
	who.add_child(_select("第二军团 · 1800 人", 230))
	who.add_child(_gap())
	who.add_child(_label("地图上已标出可选的边境段", NOTE, MUTED))
	main.add_child(who)
	main.add_child(Rule.new())
	var columns := _hbox(12)
	for i in 4:
		var cell := _label(["边境段", "行程", "补给", "守军"][i], NOTE, MUTED, "strong")
		cell.custom_minimum_size.x = [190, 110, 110, 0][i]
		columns.add_child(cell)
	main.add_child(columns)
	for row in [["赤原东岸", "14 天", "71%", "至少 400 人", true, INK], ["赤原西山口", "9 天", "88%", "至少 2100 人", false, INK],
			["铁湾", "无法到达", "—", "需要海运科技", false, MUTED]]:
		var button := _row_button(row[4])
		button.disabled = row[5] == MUTED
		var line := _hbox(12)
		line.set_anchors_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 12
		for i in 4:
			var cell := _label(row[i], BODY, row[5], "strong" if i == 0 else "body")
			cell.custom_minimum_size.x = [178, 110, 110, 0][i]
			line.add_child(cell)
		button.add_child(line)
		main.add_child(button)
	main.add_child(_stretch())
	var foot := _hbox(12)
	foot.add_child(_label("途中预计损失 11 人 · 到达后自动转为稳步推进", BODY, INK))
	foot.add_child(_gap())
	foot.add_child(_button("确认出发", true))
	main.add_child(foot)
	return body


func _peace() -> Control:
	var page := _vbox(8)
	var head := _hbox(14)
	head.add_child(_label("目前没有战争", TITLE, INK, "title"))
	head.add_child(_gap())
	head.add_child(_label("可派军团 2 支 · 6000 人", BODY, INK, "strong"))
	page.add_child(head)
	page.add_child(Rule.new())
	var columns := _hbox(12)
	for i in 4:
		var cell := _label(["邻国", "已见兵力", "评估", "关系"][i], NOTE, MUTED, "strong")
		cell.custom_minimum_size.x = [210, 170, 170, 0][i]
		columns.add_child(cell)
	page.add_child(columns)
	for row in [["赤原", "至少 1200 人", "可以一战", "冷淡", OURS, "查看宣战"], ["白河", "未知", "先侦察边境", "停战至 2 年 3 月", MUTED, ""],
			["铁湾", "至少 9000 人", "明显劣势", "敌视", FOE, "查看宣战"]]:
		var line := _hbox(12)
		line.custom_minimum_size.y = 46
		for i in 4:
			var cell := _label(row[i], BODY, row[4] if i == 2 else INK, "strong" if i in [0, 2] else "body")
			cell.custom_minimum_size.x = [210, 170, 170, 0][i]
			line.add_child(cell)
		line.add_child(_gap())
		if row[5] != "":
			line.add_child(_button(row[5]))
		page.add_child(line)
		page.add_child(Rule.new())
	return page


# ── 军团 ────────────────────────────────────────────────────────────────

func _corps_list() -> Control:
	var list := _vbox(4)
	list.custom_minimum_size.x = 300 if _wide else 222
	list.add_child(_label("军团", NOTE, MUTED, "strong"))
	for row in [["第一军团", "青阳北线", OURS, true], ["第二军团", "空闲", MUTED, false], ["第三军团", "缺员 600", FOE, false]]:
		list.add_child(_row(row[0], row[1], row[2], row[3]))
	list.add_child(_row("＋ 新建军团", "", MUTED, false))
	return list


func _corps() -> Control:
	var body := _hbox(18)
	body.add_child(_corps_list())
	var card := _sheet()
	body.add_child(card)
	var main := _vbox(10)
	card.add_child(main)
	var head := _hbox(10)
	head.add_child(_label("第一军团", TITLE, INK, "title"))
	head.add_child(_label("驻守青阳北线", BODY, OURS, "strong"))
	head.add_child(_gap())
	head.add_child(_button("在地图上查看"))
	head.add_child(_button("调整编制", true))
	main.add_child(head)
	var stats := _hbox(0)
	for item in [["人数", "4200 / 5000", INK], ["组织度", "84%", INK], ["士气", "71%", INK], ["口粮", "82%", WARN], ["每日军费", "2350", INK]]:
		var block := _vbox(0)
		block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		block.add_child(_label(item[0], NOTE, MUTED))
		block.add_child(_label(item[1], VALUE, item[2], "strong"))
		stats.add_child(block)
	main.add_child(stats)
	main.add_child(_label("800 人补员在途，6 天后满编", BODY, INK))
	main.add_child(Rule.new())
	for item in [["military.unit.legionary", "军团步兵", "3600 / 4000", "守线"], ["military.unit.cavalry", "骑兵", "600 / 800", "突破"], ["military.unit.siege_train", "攻城营", "0 / 200", "破城"]]:
		main.add_child(_unit_row(item))
	main.add_child(_stretch())
	main.add_child(_label("适合守线。攻城营到位前，打坚城会很慢。", BODY, INK, "strong"))
	return body


func _unit_row(item: Array) -> Control:
	var line := _hbox(12)
	line.custom_minimum_size.y = 38
	line.add_child(MilitaryPaperStyle.sticker(item[0], 34))
	var name := _label(item[1], BODY, INK, "strong")
	name.custom_minimum_size.x = 130
	line.add_child(name)
	var count := _label(item[2], BODY, FOE if item[2].begins_with("0 ") else INK)
	count.custom_minimum_size.x = 140
	line.add_child(count)
	line.add_child(_label(item[3], BODY, MUTED))
	return line


func _corps_edit() -> Control:
	var body := _hbox(18)
	body.add_child(_corps_list())
	var card := _sheet()
	body.add_child(card)
	var main := _vbox(9)
	card.add_child(main)
	var head := _hbox(10)
	head.add_child(_label("调整编制", TITLE, INK, "title"))
	var name := LineEdit.new()
	name.text = "第一军团"
	name.custom_minimum_size.x = 200
	head.add_child(name)
	head.add_child(_gap())
	head.add_child(_label("补员", BODY, MUTED))
	head.add_child(_select("普通", 96))
	main.add_child(head)
	main.add_child(Rule.new())
	for item in [["military.unit.legionary", "军团步兵", "4000", "守线", "+0"], ["military.unit.cavalry", "骑兵", "1000", "突破", "+200"], ["military.unit.siege_train", "攻城营", "400", "破城", "+200"]]:
		var line := _hbox(10)
		line.custom_minimum_size.y = 44
		line.add_child(MilitaryPaperStyle.sticker(item[0], 34))
		var label := _label(item[1], BODY, INK, "strong")
		label.custom_minimum_size.x = 104
		line.add_child(label)
		var role := _label(item[3], BODY, MUTED)
		role.custom_minimum_size.x = 70
		line.add_child(role)
		line.add_child(_step("－"))
		var count := _label(item[2], VALUE, INK, "strong")
		count.custom_minimum_size.x = 84
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_child(count)
		line.add_child(_step("＋"))
		line.add_child(_label(item[4] if item[4] != "+0" else "", BODY, OURS, "strong"))
		main.add_child(line)
	main.add_child(Rule.new())
	main.add_child(_label("满编 5400 人（+400）· 每日军费 2680（+330）· 约 45 天练成", BODY, INK, "strong"))
	main.add_child(_label("还缺攻城器械 40 件，需从市场采购", BODY, WARN, "strong"))
	main.add_child(_stretch())
	var foot := _hbox(12)
	foot.add_child(_button("更多"))
	foot.add_child(_gap())
	foot.add_child(_button("取消"))
	foot.add_child(_button("保存编制", true))
	main.add_child(foot)
	return body


# ── 军备 ────────────────────────────────────────────────────────────────

func _readiness() -> Control:
	var page := _vbox(9)
	var head := _hbox(14)
	head.add_child(_label("动员", TITLE, INK, "title"))
	head.add_child(_label("现有 7800 人", BODY, INK, "strong"))
	page.add_child(head)
	var tiers := _hbox(10)
	for item in [["常备", "8500 人", "每日 7730", true], ["局部动员", "1.06 万人", "每日 9640", false], ["全国动员", "1.28 万人", "每日 1.16 万", false], ["极限动员", "1.7 万人", "每日 1.55 万", false]]:
		var button := _choice("", item[3])
		var paper := _flat(INK if item[3] else Color("fbf3dd"), 4)
		paper.border_color = INK if item[3] else Color(INK, 0.38)
		paper.set_border_width_all(1)
		for state in ["normal", "pressed", "hover", "hover_pressed"]:
			button.add_theme_stylebox_override(state, paper)
		var ink: Color = Color("fbf1d8") if item[3] else INK
		button.custom_minimum_size.y = 88
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var block := _vbox(0)
		block.set_anchors_preset(Control.PRESET_FULL_RECT)
		block.offset_left = 14
		block.alignment = BoxContainer.ALIGNMENT_CENTER
		block.add_child(_label(item[0] + (" · 当前" if item[3] else ""), BODY, ink, "strong"))
		block.add_child(_label(item[1], VALUE, ink, "strong"))
		block.add_child(_label(item[2], NOTE, Color(ink, 0.82)))
		button.add_child(block)
		tiers.add_child(button)
	page.add_child(tiers)
	page.add_child(Rule.new())
	var split := _hbox(40)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(split)
	var goods := _vbox(4)
	goods.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	goods.add_child(_label("军需", TITLE, INK, "title"))
	for item in [["military.supply.ration", "口粮", "够用 2 天", "市场缺货", FOE], ["military.good.ammunition", "弹药", "够用 6 天", "军费不足", WARN], ["military.supply.fodder", "饲料", "够用 21 天", "", INK]]:
		var line := _hbox(10)
		line.custom_minimum_size.y = 38
		line.add_child(MilitaryPaperStyle.sticker(item[0], 32))
		var name := _label(item[1], BODY, INK, "strong")
		name.custom_minimum_size.x = 70
		line.add_child(name)
		var days := _label(item[2], BODY, item[4], "strong")
		days.custom_minimum_size.x = 120
		line.add_child(days)
		line.add_child(_label(item[3], BODY, MUTED))
		goods.add_child(line)
	split.add_child(goods)
	var school := _vbox(8)
	school.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	school.add_child(_label("训练与兵营", TITLE, INK, "title"))
	school.add_child(_pair("训练中", "640 人 · 最快 8 天", INK))
	school.add_child(_pair("等待装备", "200 人", WARN))
	school.add_child(_pair("兵营空位", "120 / 9000", INK))
	split.add_child(school)
	page.add_child(_button_row(["兵营明细", "高级条例"]))
	return page


# ── 基本元件 ─────────────────────────────────────────────────────────────

func _label(text: String, size: int, color: Color, kind := "body") -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_override("font", UITokens.UI_DISPLAY_FONT if kind == "title"
		else (UITokens.UI_FONT_BOLD if kind == "strong" else UITokens.UI_FONT))
	return label


func _pair(key: String, value: String, color: Color) -> Control:
	var line := _hbox(8)
	line.add_child(_label(key, BODY, MUTED))
	line.add_child(_gap())
	line.add_child(_label(value, BODY, color, "strong"))
	return line


func _button(text: String, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(96, 38)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", BODY)
	if primary:
		button.theme_type_variation = &"PKSealPrimaryButton"
		button.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	return button


func _button_row(texts: Array) -> Control:
	var line := _hbox(10)
	for text in texts:
		line.add_child(_button(text))
	return line


func _step(text: String) -> Button:
	var button := _button(text)
	button.custom_minimum_size = Vector2(42, 38)
	return button


func _choice(text: String, on: bool) -> Button:
	var button := _button(text)
	button.toggle_mode = true
	button.button_pressed = on
	if on:
		var ink := _flat(INK, 4)
		for state in ["normal", "pressed", "hover", "hover_pressed"]:
			button.add_theme_stylebox_override(state, ink)
		for key in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(key, Color("fbf1d8"))
		button.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	return button


func _select(text: String, width: float) -> OptionButton:
	var choice := OptionButton.new()
	choice.add_item(text)
	choice.custom_minimum_size = Vector2(width, 38)
	choice.add_theme_font_size_override("font_size", BODY)
	return choice


func _assign_row(name: String, heads: String, status: String, on: bool, changed: bool) -> Control:
	var line := _hbox(12)
	line.custom_minimum_size.y = 34
	var box := CheckBox.new()
	box.text = name
	box.button_pressed = on
	box.custom_minimum_size.x = 140
	box.add_theme_font_size_override("font_size", BODY)
	box.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	for state in ["normal", "pressed", "hover", "hover_pressed", "focus", "disabled"]:
		box.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for key in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		box.add_theme_color_override(key, INK)
	line.add_child(box)
	var count := _label(heads, BODY, INK)
	count.custom_minimum_size.x = 150
	line.add_child(count)
	line.add_child(_label(status, BODY, MUTED))
	line.add_child(_gap())
	if changed:
		line.add_child(_label("将增派", BODY, OURS, "strong"))
	return line


func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style


func _row_button(on: bool) -> Button:
	var button := Button.new()
	button.custom_minimum_size.y = 42
	var style := _flat(Color(INK, 0.09) if on else Color(INK, 0.0), 3)
	if on:
		style.border_color = INK
		style.border_width_left = 4
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, style)
	return button


func _row(name: String, status: String, color: Color, on: bool) -> Button:
	var button := _row_button(on)
	var line := _hbox(6)
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 12
	line.offset_right = -8
	line.add_child(_label(name, BODY, INK, "strong"))
	line.add_child(_gap())
	line.add_child(_label(status, NOTE, color, "strong"))
	button.add_child(line)
	return button


func _sheet() -> PanelContainer:
	var card := MilitaryFramePanel.new()
	card.content_margin = Vector4(22, 16, 22, 14)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return card


func _hbox(gap: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	return box


func _vbox(gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	return box


func _gap() -> Control:
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return space


func _stretch() -> Control:
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return space
