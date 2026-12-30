extends RefCounted

## 路径和观察依据只读取屏幕上的地块档案及已发布的页面模型。
const Prospect = preload("res://scripts/ui/components/colonization_target_prospect.gd")
const Inspect := {"population":"cohort", "consumer":"cohort", "resources":"resource", "market":"good", "fieldwork":"good"}
const Instructions := {"population":"点开一个职业，查看人数、岗位与待业", "resources":"点开一种资源，查看储量与每日变化",
	"fieldwork":"任选一种物资，看看每天的供需", "market":"点开刚才产出的商品，看日供给与需求", "consumer":"点开一个职业，查看人均收支与积蓄"}
const StageBody := {
	"population": "重点看有多少人在待业，这决定我们该扩产还是先补原料。",
	"resources": "留意资源储量和日变化，看看本地适合发展哪类产业。",
	"market": "别只看库存，把每天的供给、需求和价格对照着看。",
	"consumer": "看看这个职业每天净赚多少、手头有多少积蓄，能不能买得起生活物资。",
	"build": "核对好原料、岗位和国库费用，选一座本地缺货的建筑。",
	"reinvest": "结合刚才看到的市场缺口和人手，再挑一座合适的建筑。",
	"tax": "我们先小幅下调默认所得税，观察对居民和国库的影响。",
	"knowledge": "建好早期知识机构后，等学者到岗工作，就会持续产出科技值供科研使用。",
	"lodge": "核对好建材和国库费用，建好营地后才能训练新兵。",
	"recruit": "先组建 2 名征召兵的小编，既能巡卫，也不会一下抽空劳力。",
}
const ObservedTitle := {
	"home": "了解完{home}的基本情况了",
	"population": "看清了本地的就业情况",
	"resources": "摸清了本地的自然资源",
	"market": "看清了这件商品的供需",
	"consumer": "了解了族人的收支状况",
	"treasury": "看清了国库的余额与支出",
	"review": "调税前后的变化已经出来了",
	"settlement": "看清了{new_city}的资源特点",
	"politics": "看清了{new_city}的区划归属",
	"military": "了解完军团的编制条件了",
	"expenses": "核对完近 30 日的军饷开销了",
	"diplomacy": "看清了邻国对我们的态度",
}
const ObservedBody := {
	"home": "为了更好地查账，我们需要先把游戏时间暂停。",
	"population": "记住大概有多少人待业，接下来我们去看看本地有哪些自然资源。",
	"resources": "有了人手和资源，现在可以为族人建一座合适的建筑了。",
	"market": "货卖不卖得动还要看大家买不买得起，我们去看看族人的收支。",
	"consumer": "如果净收为负，就要留意积蓄还能撑多久。接下来决定要不要继续扩产。",
	"treasury": "留够开拓预算后，我们来试着微调一下全国税率。",
	"review": "如果满意当前税率就可以继续，或者点下方按钮恢复原税率。",
	"settlement": "接下来我们去看看{new_city}目前归哪片行政区管理。",
	"politics": "接下来我们为两座聚落挑选一项合适的国策。",
	"military": "要开始训练新兵，我们需要先在{home}建一座战士营地。",
	"expenses": "财务心里有数了，接下来去看看河谷之外的邻国。",
	"diplomacy": "看清对方的好感与摩擦后，可以试着开展一次和平外交。",
}
const Open := {"home":"点{home}", "population":"打开{home}人口", "resources":"查看{home}地理", "market":"打开物资清单", "fieldwork":"查看{new_city}物资",
	"consumer":"回到人口页", "treasury":"打开经济 · 国库", "review":"回看税收", "settlement":"查看{new_city}",
	"politics":"查看行政区划", "military":"打开军团页", "expenses":"打开国库", "diplomacy":"查看外交名录",
	"founding":"比较三户家风", "tax":"打开默认税率", "technology":"查看研究条件", "dispatch":"开拓新地",
	"land":"查看开拓进度", "ideology":"打开理念页", "knowledge":"找到早期知识机构", "lodge":"找到战士营地",
	"recruit":"打开军团编制", "peace":"查看和平方案", "production":"打开本地建筑", "build":"打开建造清单", "reinvest":"打开建造清单"}
const Next := {"home":"暂停游戏时间", "population":"查看本地资源", "resources":"去建造建筑", "market":"查看族人收支",
	"consumer":"决定是否扩产", "treasury":"调整全国税率", "review":"开拓新地", "settlement":"查看新地归属",
	"politics":"挑选国家理念", "military":"建造战士营地", "expenses":"了解河谷邻国", "diplomacy":"开展和平外交"}
const SECTION_LABELS := {"technology":"科技", "politics":"政务", "economy":"经济", "military":"军事", "diplomacy":"外交"}


static func city_name(player, cell: int, fallback := "聚落") -> String:
	if player == null or cell < 0:
		return fallback
	var economy = player.get_economy_facade() if player.has_method("get_economy_facade") else null
	if economy != null and economy.has_method("settlement_display_name"):
		var raw := String(economy.settlement_display_name(cell)).strip_edges()
		if not raw.is_empty() and not raw.begins_with("地块 "):
			return raw
	if player.has_method("dispatch_cell_display_name"):
		var display := String(player.dispatch_cell_display_name(cell)).strip_edges()
		if not display.is_empty() and display != "待选择" and not display.begins_with("地块 "):
			return display
	return fallback


static func format_text(text: String, player, guide) -> String:
	if text.is_empty():
		return ""
	var out := text
	if out.contains("{home}"):
		out = out.replace("{home}", city_name(player, guide.home, "首都"))
	if out.contains("{new_city}"):
		out = out.replace("{new_city}", city_name(player, guide.new_cell, "新聚落"))
	return out


static func row_button(panel, guide, id: String) -> Button:
	var list = null
	match id:
		"population", "consumer": list = panel._cohort_list
		"resources": list = panel._resource_list
		"market", "fieldwork": list = panel._market_list
	if not is_instance_valid(list) or not list.is_visible_in_tree(): return null
	var first: Button
	var good := "market_" + String(guide.evidence.get("good", ""))
	for key in list._row_refs:
		var button: Button = list._row_refs[key].get("button")
		if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled: continue
		if first == null: first = button
		if id == "market" and key == good: return button
		if id in ["consumer", "population"] and list._row_data.get(key, {}).get("profession_id") == "unemployed": return button
	return first


static func inspected(panel, guide, id: String) -> bool:
	if not Inspect.has(id): return true
	var dialog = panel._object_detail_dialog
	if not is_instance_valid(dialog): return false
	var row: Dictionary = dialog.displayed_row(Inspect[id])
	if row.is_empty(): return false
	if id == "market" and guide.evidence.has("good"):
		return row.get("good_id") == guide.evidence.good
	return true


static func selected_cohort(panel) -> Dictionary:
	return panel._object_detail_dialog.displayed_row("cohort")


static func cohort_text(row: Dictionary) -> String:
	if row.is_empty(): return "点一个职业，看看人均净收和积蓄。"
	return "%s · 人均净收 %s · 积蓄 %s\n职业综合满意度 %s" % [row.name, row.net, row.wealth, row.satisfaction]


static func market_text(panel, guide) -> String:
	var entry: Dictionary = panel._object_detail_dialog.displayed_row("good")
	var rows: Array = [entry] if not entry.is_empty() else panel._model.get("categories", {}).get("economy", {}).get("market_rows", [])
	for row in rows:
		if guide.evidence.has("good") and row.good_id != guide.evidence.good: continue
		if not guide.evidence.has("good") and entry.is_empty(): break
		var scope := "全国" if row.market_scope == WorldDifficulty.MarketScope.NATIONAL else "本市场"
		var bar: Dictionary = CellInspectorViewModel.good_dossier_model(row).supply_demand_bar
		return "%s · %s库存 %s\n供给 %s · 需求 %s · 价格 %s" % [row.name, scope, row.stock_plain, bar.right_text, bar.left_text, row.price]
	return "点一种物资，看供给、需求与库存。"


static func candidate(panel, player, cell: int, quote: Dictionary) -> String:
	var state = panel._state
	var view := Prospect.build_target_prospect(state.prospect_map, state.prospect_inspector, cell, player)
	var resources := PackedStringArray()
	for entry in view.get("resources", []):
		resources.append("%s%s" % [Prospect._compact_resource_name(entry.name), entry.density_name])
		if resources.size() >= 2: break
	var days = quote.get("travel_days", [])
	var trip := "%d 日" % days[0] if days.size() and days[0] > 0 else "路程待核对"
	var place := "、".join(resources) if not resources.is_empty() else "资源待勘察"
	return "%s · %s" % [trip, place]


static func path(panel, id: String) -> Dictionary:
	if not panel.visible: return {}
	if id in ["build", "reinvest", "knowledge", "lodge"] and not panel.building_workspace_open():
		return {"node":panel._build_button, "text":"点击右下角「建造」，打开建造清单"}
	if id in ["knowledge", "lodge"] and panel.building_workspace_open():
		var workspace = panel._construction_workspace
		var want_sector := "knowledge" if id == "knowledge" else "military"
		var sector_label := "知识" if id == "knowledge" else "军事"
		if is_instance_valid(workspace) and is_instance_valid(workspace._sector_nav) and workspace._sector_nav.is_visible_in_tree():
			if String(workspace._model.get("sector", "")) != want_sector:
				var rect: Rect2 = workspace._sector_nav.chapter_rect(want_sector)
				return {"node":workspace._sector_nav, "rect":rect if rect.has_area() else workspace._sector_nav.get_global_rect(),
					"text":"切到「%s」分类页签" % sector_label}
		return {}
	if id == "production":
		if panel.current_tab() != "economy":
			return {"node":panel._chapter_nav, "rect":panel._chapter_nav.chapter_rect("economy"),
				"text":"切到右侧「经济」页签"}
		if panel.economy_segment() != "buildings":
			var tab = panel.find_child("EconomySegment_buildings", true, false)
			if tab != null:
				return {"node":tab, "text":"切到「建筑」列表查看开工情况"}
		return {}
	var chapter := "geography" if id in ["resources", "settlement"] else "economy"
	if id not in Inspect and id != "settlement": return {}
	if panel.current_tab() != chapter:
		return {"node":panel._chapter_nav, "rect":panel._chapter_nav.chapter_rect(chapter),
			"text":"切到右侧「地理」页签" if chapter == "geography" else "切到右侧「经济」页签"}
	if chapter == "economy":
		var segment := "market" if id in ["market", "fieldwork"] else "population"
		if panel.economy_segment() != segment:
			var tab = panel.find_child("EconomySegment_" + segment, true, false)
			return {"node":tab, "text":"切到「物资」查看商品供需" if segment == "market" else "切到「人口」查看各职业"}
	return {}


static func _country_nav_button(country: Control, section_id: String) -> Control:
	if country == null:
		return null
	var desktop = country._nav_buttons.get(section_id) as Control
	if is_instance_valid(desktop) and desktop.is_visible_in_tree():
		return desktop
	var mobile = country._mobile_nav_buttons.get(section_id) as Control
	if is_instance_valid(mobile) and mobile.is_visible_in_tree():
		return mobile
	return null


static func _country_close_button(country: Control) -> Control:
	if country == null:
		return null
	var btn := country.get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CloseButton") as Control
	return btn if is_instance_valid(btn) and btn.is_visible_in_tree() else null


static func _hud_section_button(ui, section_id: String) -> Control:
	if ui == null or ui._country_action_bar == null:
		return null
	var btn = ui._country_action_bar._buttons.get(section_id) as Control
	return btn if is_instance_valid(btn) and btn.is_visible_in_tree() else null


## 逐级接力指路：当目标控件尚不可见时，返回当下屏幕上立刻能点的下一步入口。
static func relay_step(ui, guide, player, step: Dictionary) -> Dictionary:
	var id: String = step.id
	var target_key: String = step.target
	var country = ui._country_panel
	var panel = ui._right_panel
	var planner = ui._colonization_panel
	if id == "military" and not player.panel_access.lock_reason("military").is_empty():
		target_key = "technology"
	elif id in ["diplomacy", "peace"] and not player.panel_access.lock_reason("diplomacy").is_empty():
		target_key = "military"

	# 1. 需要回到地图/地块但国家面板挡住了
	var needs_map := id in ["clock", "speed", "home", "population", "resources", "build", "reinvest", "production", "market", "consumer", "knowledge", "lodge", "settlement", "fieldwork"]
	if needs_map and country.is_panel_open():
		var close_btn := _country_close_button(country)
		if close_btn != null:
			return {"node": close_btn, "text": "先关闭国家面板，回到地图"}
		return {}

	# 2. 需要开拓派遣面板
	if target_key in ["dispatch", "land"]:
		if country.is_panel_open():
			var close_btn := _country_close_button(country)
			if close_btn != null:
				return {"node": close_btn, "text": "先关闭国家面板，回到地图"}
		if not planner.visible:
			if target_key == "dispatch":
				var col_btn = panel._colonization_button as Button if is_instance_valid(panel) else null
				if panel.visible and is_instance_valid(col_btn) and col_btn.is_visible_in_tree() and not col_btn.disabled:
					return {"node": col_btn, "text": "点击右栏右上角「开拓」打开派遣面板"}
				if panel.visible and panel._cell_index == guide.home and panel.current_tab() == "families" and is_instance_valid(panel._family_list):
					for refs: Dictionary in panel._family_list._row_refs.values():
						var fbtn = refs.get("dispatch") as Button
						if is_instance_valid(fbtn) and fbtn.is_visible_in_tree() and not fbtn.disabled:
							return {"node": fbtn, "text": "点击家族旁的「派遣」"}
				# 未选中可开拓地块时，直接交给地图金圈高亮空白地块，不再误指顶栏「派遣」。
				return {}
			var btn := ui._top_bar._dispatch_button as Control
			if is_instance_valid(btn) and btn.is_visible_in_tree():
				return {"node": btn, "text": "点击顶栏「派遣」查看队伍进度"}
			return {}
		if target_key == "land" and planner._current_tab != "expeditions":
			return {"node": planner._tabs, "text": "切到「进行中」查看筹备与行军进度"}
		if target_key == "dispatch" and planner._current_tab != "quotes":
			return {"node": planner._tabs, "text": "切到「开拓」选择家族和目的地"}
		return {}

	# 3. 国家面板内各板块（经济/科技/政务/军事/外交）
	var finance_chapters := {"treasury": "treasury", "tax": "tax", "review": "tax"}
	var country_section := ""
	if finance_chapters.has(target_key):
		country_section = "economy"
	elif target_key in ["politics", "ideology"]:
		country_section = "politics"
	elif target_key in ["technology", "military", "diplomacy"]:
		country_section = target_key
	if not country_section.is_empty():
		var sec_label: String = SECTION_LABELS.get(country_section, country_section)
		if not country.is_panel_open():
			var hud_btn := _hud_section_button(ui, country_section)
			if hud_btn != null:
				return {"node": hud_btn, "text": "从底部打开「%s」面板" % sec_label}
			return {}
		if country.current_section() != country_section:
			var nav_btn := _country_nav_button(country, country_section)
			if nav_btn != null:
				return {"node": nav_btn, "text": "切到左侧「%s」板块" % sec_label}
			return {}
		if country_section == "economy":
			var want_chapter: String = finance_chapters[target_key]
			if country._economy_dossier.current_chapter() != want_chapter:
				var nav = country._economy_dossier._chapter_nav
				if is_instance_valid(nav) and nav.is_visible_in_tree():
					var rect: Rect2 = nav.chapter_rect(want_chapter)
					var cname := "国库" if want_chapter == "treasury" else "税收"
					return {"node": nav, "rect": rect if rect.has_area() else nav.get_global_rect(),
						"text": "切到「%s」页签" % cname}
		elif country_section == "politics":
			var want_tab := "ideology" if target_key == "ideology" else "districts"
			var pw = country._politics_workspace
			if pw.active_tab() != want_tab and is_instance_valid(pw._nav) and pw._nav.is_visible_in_tree():
				var rect: Rect2 = pw._nav.chapter_rect(want_tab)
				var tname := "理念" if want_tab == "ideology" else "行政区划"
				return {"node": pw._nav, "rect": rect if rect.has_area() else pw._nav.get_global_rect(),
					"text": "切到「%s」页签" % tname}
		elif country_section == "military":
			var mw = country._military_workspace
			if mw.current_chapter() != "corps":
				var tab = mw._tabs.get("corps") as Control
				if is_instance_valid(tab) and tab.is_visible_in_tree():
					return {"node": tab, "text": "切到「军团」页签，才能新建军团" if id == "recruit" else "切到「军团」页签查看编制条件"}
		return {}

	# 4. 地块档案内的逐级路径
	if panel.visible and not country.is_panel_open() and not planner.visible:
		var want_cell: int = int(guide.home)
		if id in ["production", "market"] and guide.built_cell >= 0:
			want_cell = int(guide.built_cell)
		elif id in ["settlement", "fieldwork"]:
			want_cell = int(guide.new_cell)
		if panel._cell_index == want_cell:
			return path(panel, id)
	return {}


static func district_pending(ui) -> bool:
	var panel = ui._country_panel._politics_workspace._districts
	return panel.is_visible_in_tree() and panel._dossier.get("read_view_pending", false)


static func income_tax_info(player) -> Dictionary:
	if player == null or player.get("_country_facade") == null:
		return {}
	var policy: Dictionary = player._country_facade.tax_policy_snapshot(player.get_player_country_handle())
	var rates = policy.get("default_rates_basis_points", [])
	var modes = policy.get("default_assessment_modes", [])
	if rates.is_empty():
		return {}
	var bp := int(rates[0])
	var mode := int(modes[0]) if not modes.is_empty() else 0
	return {"bp": bp, "mode": mode}


static func tax_target_hint(player) -> String:
	var info := income_tax_info(player)
	if info.is_empty():
		return "将默认所得税下调 1 个百分点并按回车"
	var bp := int(info.bp)
	var mode := int(info.mode)
	if mode == TaxLaneEditor.TAX_MODE_ABSOLUTE:
		return "当前为定额所得税（%s），试做小幅调整并回车" % TaxLaneEditor._format_value(bp, mode)
	var next_bp := bp - 100 if bp >= 100 else bp + 100
	var verb := "下调" if next_bp < bp else "上调"
	return "当前 %s，试%s至 %s 并按回车" % [
		TaxLaneEditor._format_value(bp, mode),
		verb,
		TaxLaneEditor._format_value(next_bp, mode),
	]


static func step_data_text(step: Dictionary, ui, guide, player) -> String:
	if guide == null or step.is_empty():
		return ""
	var id := String(step.get("id", ""))
	match id:
		"home":
			var fam := String(guide.evidence.get("family", "")).strip_edges()
			return ("已立族 · " + fam) if not fam.is_empty() else ""
		"knowledge":
			return String(guide.feedback.get("knowledge", "")).strip_edges()
		"harvest":
			var lines := PackedStringArray()
			var harvest := String(guide.evidence.get("harvest", "")).strip_edges()
			if not harvest.is_empty():
				lines.append(harvest)
			var cost = guide.evidence.get("cost", -1)
			if typeof(cost) in [TYPE_INT, TYPE_FLOAT] and cost >= 0:
				lines.append("本次建造花费 %s" % cash(cost))
			return "\n".join(lines)
		"market":
			var note := market_text(ui._right_panel, guide) if is_instance_valid(ui._right_panel) else ""
			return note if not note.begins_with("点一种") else ""
		"consumer":
			var row := selected_cohort(ui._right_panel) if is_instance_valid(ui._right_panel) else {}
			return cohort_text(row) if not row.is_empty() else ""
		"decision":
			var lines := PackedStringArray()
			var mnote := String(guide.evidence.get("market_note", "")).strip_edges()
			var cnote := String(guide.evidence.get("consumer_note", "")).strip_edges()
			if not mnote.is_empty():
				lines.append("市场：" + mnote)
			if not cnote.is_empty():
				lines.append("居民：" + cnote)
			return "\n".join(lines)
		"treasury":
			var country = player.get("_country_facade") if player != null else null
			if country != null:
				var snap: Dictionary = country.snapshot(player.get_player_country_handle())
				var cur_cash = snap.get("cash", null)
				var lines := PackedStringArray(["当前国库 %s" % cash(cur_cash)])
				var init_cash = guide.evidence.get("initial", {}).get("国库", null)
				if init_cash != null and cur_cash != null:
					lines.append("开局 %s → 当前 %s" % [cash(init_cash), cash(cur_cash)])
				return "\n".join(lines)
		"tax":
			var lines := PackedStringArray([tax_target_hint(player)])
			var country = player.get("_country_facade") if player != null else null
			if country != null:
				var snap: Dictionary = country.snapshot(player.get_player_country_handle())
				lines.append("当前国库 %s" % cash(snap.get("cash", null)))
			return "\n".join(lines)
		"review":
			var before: Dictionary = guide.evidence.get("before_tax", {})
			var after: Dictionary = guide.evidence.get("after_tax", {})
			var lines := PackedStringArray()
			if not guide.tax_change.is_empty():
				lines.append(guide.tax_change)
			if not before.is_empty() and not after.is_empty():
				lines.append(comparison(before, after, ["国库", "实收", "人口"]))
			var rev_fb := String(guide.feedback.get("review", "")).strip_edges()
			if not rev_fb.is_empty():
				lines.append(rev_fb)
			return "\n".join(lines)
		"expenses":
			var lines := PackedStringArray()
			var payroll = guide.evidence.get("payroll", null)
			if payroll != null:
				lines.append("本军团近 30 日军饷 %s" % cash(payroll))
			var country = player.get("_country_facade") if player != null else null
			if country != null:
				var snap: Dictionary = country.snapshot(player.get_player_country_handle())
				lines.append("当前国库 %s" % cash(snap.get("cash", null)))
			return "\n".join(lines)
		"recap":
			var lines := PackedStringArray()
			var recap_fb := String(guide.feedback.get("recap", "")).strip_edges()
			if not recap_fb.is_empty():
				lines.append("独立查账：" + recap_fb)
			var init_totals: Dictionary = guide.evidence.get("initial", {})
			if not init_totals.is_empty() and player != null and player.get("_country_facade") != null:
				var now_totals: Dictionary = guide.totals(player)
				lines.append(comparison(init_totals, now_totals, ["国库", "领土", "人口", "产业"]))
			return "\n".join(lines)
	return ""


static func lesson_caption(step: Dictionary, ui, guide, player, target: Control) -> String:
	var id: String = step.id
	match id:
		"tax":
			var dossier = ui._country_panel._economy_dossier
			var workspace = dossier.economy_workspace()
			if target == dossier._scope_option: return "把调税范围切回全国默认税制"
			if target == workspace._tax_tabs._buttons.get("income"): return "切回「所得税」查看全国默认税率"
			return tax_target_hint(player)
		"clock": return "先点击播放，再试着暂停一次" if player._world_clock.paused else "点击右上角暂停键，或按空格键"
		"build", "reinvest": return "点击绿色价格按钮即可动工" if target is Button else "选一座本地有原料、有需求的建筑"
		"knowledge": return "点击绿色价格按钮建造早期知识机构" if target is Button else "切到「知识」分类，找到早期知识机构"
		"lodge": return "点击绿色价格按钮建造战士营地" if target is Button else "切到「军事」分类，找到战士营地"
		"recruit":
			var editor = ui._country_panel._military_workspace._corps_page._editor
			if not editor.is_visible_in_tree(): return "打开军团编辑，调整为 2 名征召兵" if guide.feedback.has(id) else "点击新建军团开始编组"
			if target == editor._total._edit: return "输入 2 后按回车确认"
			if target == editor._total._readout: return "点击人数栏，改成 2 后按回车"
			if target == editor._save: return "确认 2 名征召兵无误后点击保存"
			if target == editor._rally: return format_text("选择{home}作为集结地", player, guide)
			return "选择征召兵作为兵种"
		"dispatch":
			var planner = ui._colonization_panel
			if planner._selected_quote.is_empty(): return "先选一户人手充裕的家族"
			if planner._target_cell < 0: return "点击「选择目的地」，再到地图上选金圈"
			if int(planner._population.value) != 1: return "当前 %d 人，建议先改为 1 人给母城留足劳力" % int(planner._population.value)
			return "核对路程和国库费用后，确认派遣 1 人"
		"technology":
			var research = ui._country_panel._technology_workspace
			if research._selected_technology == guide.thinking: return "先把前置科技「思考」加入研究队列"
			if research._selected_technology == guide.war_bands: return "把「战团组织」加入队列，完成后即可解锁军事"
		"ideology":
			var ideas = ui._country_panel._politics_workspace._ideology
			if ideas._draw_waiting(): return "抽取请求已提交，稍等候选出现"
			if ideas._offer_layer.is_visible_in_tree(): return "比较效果和代价，选中一项后确认"
			if ideas._snapshot.get("offer_active", false): return "点击查看候选，继续上次的选择"
		"population": return "点开一行职业，查看人数、岗位与待业"
		"consumer": return "点开一个职业，查看人均净收与积蓄"
		"resources": return "点开一种资源，查看储量与每日变化"
		"market", "fieldwork": return "点开商品，查看日供给、日需求与库存"
		"politics": return format_text("在区划列表里选中{new_city}所在行", player, guide)
		"peace": return "核对费用和好感后确认或返回" if ui._country_panel._diplomacy_workspace._confirm.visible else "选一项条约或送礼来改善关系"
	return format_text(step.action, player, guide)


static func waiting(guide, id: String, target: Control) -> bool:
	match id:
		"land": return true
		"production": return target != null
		"station": return guide.evidence.has("order")
		"review": return not guide.evidence.has("after_tax") or not guide.pending_tax.is_empty()
		"recruit": return guide.evidence.has("recruit_requested")
		"lodge": return guide.evidence.has("lodge_requested")
		"peace": return guide.evidence.has("diplomacy_sequence")
		"tax": return not guide.pending_tax.is_empty()
		"build", "reinvest", "knowledge": return guide.pending_build >= 0
		"dispatch": return guide.pending_dispatch >= 0
		"technology": return guide.evidence.has("research_requested")
	return false


static func idea_status(ui, guide, player) -> String:
	var ideas = ui._country_panel._politics_workspace._ideology
	var district := String(guide.evidence.get("district", ""))
	var prefix := "行政区 · " + district + "\n" if not district.is_empty() else ""
	if ideas._draw_waiting(): return prefix + "已请求抽取，等待候选。"
	if ideas._snapshot.get("offer_active", false):
		if ideas._offer_layer.is_visible_in_tree(): return prefix + "选中一张牌后，点确认选择。"
		return prefix + "候选已保留，查看不再花费理念点。"
	return prefix + ("可以抽取理念" if player.ideology_offer_eligibility().get("can_draw", false) else "暂不可抽取，可先经营或稍后再学")


# 与物资详情共用展示值。若精度舍入后相同，按玩家看见的数字判为相同。
static func flow_question(row: Dictionary) -> Dictionary:
	if String(row.get("good_id", "")).is_empty() or String(row.get("name", "")).is_empty(): return {}
	for key in ["supply_float", "household_demand_float", "business_demand_float", "procurement_demand_float"]:
		if typeof(row.get(key)) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(row[key]): return {}
	var imports = row.get("import_flow_float", 0.0)
	if typeof(imports) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(imports): return {}
	var bar: Dictionary = CellInspectorViewModel.good_dossier_model(row).supply_demand_bar
	var answer := 2 if bar.left_text == bar.right_text else (0 if bar.left_value > bar.right_value else 1)
	var scope := "全国" if row.get("market_scope") == WorldDifficulty.MarketScope.NATIONAL else "本市场"
	return {"good": row.good_id, "answer": answer,
		"text": "%s · %s\n总需求 %s · 市场供给 %s" % [row.name, scope, bar.left_text, bar.right_text]}


static func fieldwork_prompt(panel, guide) -> String:
	if not panel.visible: return "自己找到新聚落，查一种物资。"
	if panel._cell_index != guide.new_cell: return "请选开拓队建立的新聚落。"
	if panel.current_tab() != "economy" or panel.economy_segment() != "market": return "在新聚落档案里找出物资清单。"
	return "点一种物资，看它每天的供需。"


static func quote_text(row: Dictionary) -> String:
	if row.get("blocked", false):
		return row.get("reason_text", "请检查建材与国库")
	var jobs := PackedStringArray()
	for job in row.get("preview", {}).get("jobs", []):
		jobs.append(String(job.name) + String(job.text))
	var parts := PackedStringArray(["%s · 费用 %s" % [row.name, row.get("cash_text", "—")]])
	if not jobs.is_empty():
		parts.append("每座 · " + "、".join(jobs))
	var materials: String = row.get("materials_text", "")
	if not materials.is_empty():
		parts.append(materials.left(42))
	return "\n".join(parts)


static func comparison(before: Dictionary, after: Dictionary, keys: Array) -> String:
	var lines := PackedStringArray()
	for key in keys:
		var start = before.get(key)
		var end = after.get(key)
		if key in ["国库", "实收"]:
			start = "%.2f" % (float(start) / 10000.0) if start != null else "—"
			end = "%.2f" % (float(end) / 10000.0) if end != null else "—"
		lines.append("%s     %s  →  %s" % [key, start if start != null else "—", end if end != null else "—"])
	return "\n".join(lines)


static func cash(value) -> String:
	return "—" if value == null else UITokens.format_compact_number_cn(float(value) / 10000.0, 2)
