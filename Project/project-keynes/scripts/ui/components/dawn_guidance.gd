extends RefCounted

## 路径和观察依据只读取屏幕上的地块档案及已发布的页面模型。
const Prospect = preload("res://scripts/ui/components/colonization_target_prospect.gd")
const Inspect := {"population":"cohort", "consumer":"cohort", "resources":"resource", "market":"good", "fieldwork":"good"}
const Instructions := {"population":"点一个职业，查看这群人的工作。", "resources":"点一种资源，核对储量。",
	"fieldwork":"选一种物资，看每天的供需。", "market":"点刚才产出的商品，对照日供给与需求。", "consumer":"点一个职业查看人均收支。"}
const Observed := {"home":"母城临河。记住这里的人口。", "population":"记下待业人数，再看本地能生产什么。",
	"resources":"核对储量。采集靠野生资源，耕作靠旱地。", "market":"先比较日供给和日需求，再看库存。",
	"consumer":"净收为负时，再看积蓄能否支撑开销。", "settlement":"对照两地人口，下一步查管辖。",
	"review":"面板显示最新值，卡片保留首次对照。",
	"diplomacy":"查看接壤摩擦与近期往来对好感的影响。"}
const Open := {"home":"找到母城", "population":"打开母城人口", "resources":"查看母城地理", "market":"打开物资清单", "fieldwork":"查看新聚落物资",
	"consumer":"回到人口页", "treasury":"打开国家经济 · 国库", "review":"回看税收", "settlement":"查看新聚落",
	"politics":"查看行政区划", "military":"打开军团页", "expenses":"打开国库", "diplomacy":"查看外交名录",
	"founding":"比较三户家风", "tax":"打开默认税率", "technology":"查看研究条件", "dispatch":"打开家族派遣",
	"land":"查看开拓进度", "district":"打开行政区划", "ideology":"打开理念页", "lodge":"找到战士营地",
	"recruit":"打开军团编制", "peace":"查看和平方案", "production":"打开本地建筑", "build":"打开建造清单", "reinvest":"打开建造清单"}
const Next := {"home":"练习暂停", "population":"找一找本地原料", "resources":"为族人添岗位", "market":"查族人的收支",
	"consumer":"根据收支做决定", "treasury":"试着调税", "review":"准备开拓", "settlement":"查新地归属",
	"politics":"给母城区命名", "military":"为新兵建营", "expenses":"了解河谷之外", "diplomacy":"比较和平方案"}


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
	if id in ["build", "reinvest", "lodge"] and not panel.building_workspace_open():
		return {"node":panel._build_button, "text":"点建造，先看每座需要什么"}
	var chapter := "geography" if id in ["resources", "settlement"] else "economy"
	if id not in Inspect and id != "settlement": return {}
	if panel.current_tab() != chapter:
		return {"node":panel._chapter_nav, "rect":panel._chapter_nav.chapter_rect(chapter),
			"text":"点地理，查看自然资源" if chapter == "geography" else "点这座聚落的经济页"}
	if chapter == "economy":
		var segment := "market" if id in ["market", "fieldwork"] else "population"
		if panel.economy_segment() != segment:
			var tab = panel.find_child("EconomySegment_" + segment, true, false)
			return {"node":tab, "text":"点物资" if segment == "market" else "点人口"}
	return {}


static func district_pending(ui) -> bool:
	var panel = ui._country_panel._politics_workspace._districts
	return panel.is_visible_in_tree() and panel._dossier.get("read_view_pending", false)


static func lesson_caption(step: Dictionary, ui, guide, player, target: Control) -> String:
	var id: String = step.id
	match id:
		"tax":
			if target == ui._country_panel._economy_dossier._scope_option: return "将调税范围切回全国默认税制"
			if target is Button: return "点所得税，查看默认税率"
		"clock": return "先点播放，再练习暂停" if player._world_clock.paused else "点暂停，让日期停住"
		"build": return "点绿色价格，购买一座" if target is Button else "选一项本地能生产的产业"
		"lodge": return "核对材料，点价格建营" if target is Button else "搜索战士营地"
		"recruit":
			var editor = ui._country_panel._military_workspace._corps_page._editor
			if not editor.is_visible_in_tree(): return "编辑军团，改成 2 名征召兵" if guide.feedback.has(id) else "点新建军团"
			if target == editor._total._edit: return "输入 2，按回车"
			if target == editor._total._readout: return "点人数，输入 2，按回车"
			if target == editor._save: return "核对 2 名征召兵，再保存"
			if target == editor._rally: return "选择母城作为集结地"
			return "选择征召兵"
		"dispatch":
			var planner = ui._colonization_panel
			if planner._selected_quote.is_empty(): return "选择一户有余力的家族"
			if planner._target_cell < 0: return "点选择目的地"
			if int(planner._population.value) != 1: return "当前 %d 人，改为 1 人再确认" % int(planner._population.value)
			return "核对路程和物资，派遣 1 人"
		"technology":
			var research = ui._country_panel._technology_workspace
			if research._selected_technology == guide.thinking: return "将前置科技“思考”加入队列"
			if research._selected_technology == guide.war_bands: return "将战团组织加入研究队列"
		"ideology":
			var ideas = ui._country_panel._politics_workspace._ideology
			if ideas._draw_waiting(): return "抽取已提交，请稍候"
			if ideas._offer_layer.is_visible_in_tree(): return "选中一张牌，点确认选择"
			if ideas._snapshot.get("offer_active", false): return "点查看候选，继续上次的选择"
		"population": return "点一行查看职业和人数"
		"consumer": return "点职业，查看账目"
		"resources": return "点一种资源，查看储量"
		"market", "fieldwork": return "点商品，查看市场供需"
		"politics": return "在名录中选中新聚落所在的一行"
		"district":
			var districts = ui._country_panel._politics_workspace._districts
			if target == districts._btn_rename: return "点改名，保留原有辖区"
			if target == districts._btn_rename_save: return "点保存，确认新名称"
			if target is LineEdit: return "输入新名称，点保存"
			return "选回母城所在的区"
		"peace": return "核对费用，确认或返回" if ui._country_panel._diplomacy_workspace._confirm.visible else "比较条约条件，也可选择送礼"
	return step.action


static func waiting(guide, id: String, target: Control) -> bool:
	match id:
		"land": return true
		"production": return target != null
		"station": return guide.evidence.has("order")
		"review": return not guide.evidence.has("after_tax") or not guide.pending_tax.is_empty()
		"recruit": return guide.evidence.has("recruit_requested")
		"lodge": return guide.evidence.has("lodge_requested")
		"peace": return guide.evidence.has("diplomacy_sequence")
		"district": return guide.evidence.has("rename")
		"tax": return not guide.pending_tax.is_empty()
		"build", "reinvest": return guide.pending_build >= 0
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
