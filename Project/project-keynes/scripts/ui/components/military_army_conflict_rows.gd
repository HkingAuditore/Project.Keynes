extends RefCounted

## Updates the military workspace's army, logistics, and conflict displays.

const MilitaryTableRows = preload("res://scripts/ui/components/military_table_rows.gd")
const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")


# ── armies & logistics ─────────────────────────────────────────────────
#
static func _refresh_armies(workspace: MilitaryWorkspace) -> void:
	var data: Dictionary = workspace._vm.build("armies", {"army": workspace._selected_army})
	var rows: Array = data.get("rows", [])
	workspace._selected_army = int(data.get("selected", 0))
	var total := 0
	for row in rows:
		total += int(row.headcount)
	if rows.is_empty(): workspace._army_caption.set_pressed_no_signal(false)
	workspace._army_table.visible = workspace._army_caption.button_pressed
	workspace._army_caption.text = ("▾  " if workspace._army_table.visible else "▸  ") + (
		"部队档案　%d 支 · %s 人" % [rows.size(), MilitaryTableRows._count(total)])
	workspace.get_node("%ArmyGrid").visible = not rows.is_empty()
	if workspace._army_table.visible and workspace._changed("army_rows", rows):
		workspace._apply_army_rows(rows)
	workspace._army_table.selected_id = workspace._selected_army
	workspace._army_table.queue_redraw()
	if workspace.current_chapter() != "armies": return
	var convoys: Array = data.get("convoys", [])
	var at_risk := 0 if workspace._reserve.visible else convoys.filter(func(c): return float(c.risk) >= 0.25).size()
	workspace._convoy_table.visible = not convoys.is_empty()
	workspace._convoy_caption.visible = not convoys.is_empty()
	workspace._convoy_caption.get_parent().visible = not convoys.is_empty()
	if not convoys.is_empty():
		workspace._convoy_caption.text = ("%d 支 · %d 支高风险" % [convoys.size(), at_risk]) if at_risk > 0 \
			else "%d 支" % convoys.size()
	if workspace._changed("convoys", convoys):
		workspace._apply_convoys(convoys)
	var procurement_text := String(data.get("procurement_text", ""))
	workspace._procurement_label.visible = not procurement_text.is_empty()
	workspace._procurement_label.text = procurement_text
	var convoy_card := workspace.get_node_or_null("%ConvoyCard") as Control
	if convoy_card != null:
		convoy_card.visible = not convoys.is_empty() or not procurement_text.is_empty()

static func _apply_army_rows(workspace: MilitaryWorkspace, rows: Array) -> void:
	MilitaryTableRows._apply_army_rows( workspace._army_table, rows)

static func _apply_convoys(workspace: MilitaryWorkspace, convoys: Array) -> void:
	MilitaryTableRows._apply_convoys( workspace._convoy_table, convoys)

static func _on_army_action(workspace: MilitaryWorkspace, handle, action_id: String) -> void:
	match String(action_id):
		"locate":
			workspace.locate_cell_requested.emit(workspace._army_cell(int(handle)))
		"dossier":
			workspace._open_army_dossier(int(handle))

## 「定位」= 镜头落到部队所在格；「档案」= 打开军务档案（外壳会顺带对焦）。
static func _open_army_dossier(workspace: MilitaryWorkspace, handle: int) -> void:
	if handle <= 0:
		return
	workspace._selected_army = handle
	workspace.dossier_requested.emit("army", handle, workspace._army_cell(handle))

static func _army_cell(workspace: MilitaryWorkspace, handle: int) -> int:
	for raw in workspace._vm.armies():
		if int(raw.get("handle", 0)) == handle:
			return int(raw.get("cell", -1))
	return -1

static func selected_army(workspace: MilitaryWorkspace) -> int:
	return workspace._selected_army

static func set_selected_army(workspace: MilitaryWorkspace, army_handle: int) -> void:
	workspace._selected_army = army_handle
	if workspace.is_node_ready():
		workspace._refresh_armies()

static func _on_convoy_selected(workspace: MilitaryWorkspace, convoy_id) -> void:
	for raw in workspace._vm.snapshot().get("convoys", []):
		if int(raw.get("id", 0)) == int(convoy_id):
			workspace.locate_cell_requested.emit(int(raw.get("current_cell", -1)))

# ── war & peace ─────────────────────────────────────────────────────────
#
# 这一页只回答「在打谁、打到什么程度、要不要谈」。条款编辑器在议和面板里
# （每张战争卡的「议和」按钮打开它），战报属于战争细节，也不在这里堆。

const WarCardScene := preload("res://scenes/ui/military_war_card.tscn")

static func _refresh_war(workspace: MilitaryWorkspace) -> void:
	var data: Dictionary = workspace._vm.build("war", {"war": workspace._selected_war})
	workspace._war_data = data
	var wars: Array = data.get("wars", [])
	workspace._selected_war = int(data.get("selected", 0))
	workspace._campaigns.refresh(workspace._vm)
	workspace._war_empty.visible = wars.is_empty() and not workspace._campaigns.visible
	workspace.get_node("%WarGrid").visible = not wars.is_empty()
	if not workspace._war_cards.is_empty():
		var war_list := (workspace._war_cards[0] as Node).get_parent()
		while workspace._war_cards.size() < wars.size() and war_list != null:
			var extra := WarCardScene.instantiate() as Control
			war_list.add_child(extra)
			extra.call("set_action", "议和")
			extra.connect("action_requested", func(war_id: int) -> void:
				workspace.peace_negotiation_requested.emit(war_id))
			extra.gui_input.connect(workspace._on_war_card_input.bind(extra))
			extra.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			if extra.has_method("set_type_scale"):
				extra.call("set_type_scale", UITokens.FONT_VALUE)
			workspace._war_cards.append(extra)
	for index in range(workspace._war_cards.size()):
		var card: Control = workspace._war_cards[index]
		card.visible = index < wars.size()
		if card.visible:
			card.set_data(wars[index])
			card.modulate = Color.WHITE if int(wars[index].id) == workspace._selected_war \
				else Color(1, 1, 1, 0.72)
	workspace._refresh_declare(data)
	workspace._aim.refresh(workspace)
	workspace._refresh_fronts(data)
	workspace._front_command.refresh(workspace._vm, workspace._selected_war, data.get("fronts", []))

# ── 宣战：邻国候选（真实领土图 + Country 名称）──────────────────────────

static func _refresh_declare(workspace: MilitaryWorkspace, data: Dictionary) -> void:
	var rows: Array = data.get("declare", [])
	workspace._declare_caption.text = "%d 个邻国" % rows.size() if not rows.is_empty() else ""
	var empty := rows.is_empty()
	var bound := workspace._vm.session_bound()
	workspace.get_node("%WarLowerGrid").visible = not empty or not bound or workspace._war_empty.visible
	workspace._declare_table.visible = not empty
	workspace._declare_empty.visible = empty
	workspace._declare_empty.text = "暂无邻国" if bound \
		else "邻国信息暂不可用"
	if workspace._changed("declare", rows):
		var table_rows: Array = []
		for row in rows:
			var reason := String(row.reason)
			var state := reason if not reason.is_empty() else "可宣战"
			var tone := UITokens.DOSSIER_OXBLOOD if bool(row.can_declare) \
				else UITokens.DOSSIER_INK_MUTED
			var actions: Array = []
			if bool(row.can_declare) and int(row.handle) != 0:
				actions.append({"id": "declare", "icon": "military.war.front",
					"tooltip": "向%s宣战" % String(row.name)})
			table_rows.append({
				"id": int(row.id),
				"muted": not bool(row.can_declare),
				"tooltip": "%s\n边域 %d 格 · %s" % [String(row.name), int(row.cells), state],
				"cells": {
					"name": {"text": String(row.name), "icon": "country.military",
						"color": UITokens.DOSSIER_INK},
					"capital": {"text": String(row.capital)},
					"cells": {"text": "%d" % int(row.cells), "sort": float(row.cells)},
					"state": {"text": state, "color": tone},
					"actions": {},
				},
				"actions": actions,
			})
		workspace._declare_table.set_rows(table_rows)

static func _on_war_card_input(workspace: MilitaryWorkspace, event: InputEvent, card: Control) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		workspace._selected_war = int(card.war_id)
		workspace._refresh_war()

static func _on_declare_selected(workspace: MilitaryWorkspace, row_id) -> void:
	var row: Dictionary = workspace._declare_row(int(row_id))
	if row.is_empty():
		return
	if not bool(row.can_declare):
		workspace._flash("%s 目前无法宣战：%s" % [String(row.name), String(row.reason)], true)
		return
	workspace._aim.declare(row)
	workspace._viewport.ensure_control_visible.call_deferred(workspace._aim)

static func _on_declare_action(workspace: MilitaryWorkspace, row_id, action_id: String) -> void:
	if action_id == "declare":
		workspace._on_declare_selected(row_id)

static func _declare_row(workspace: MilitaryWorkspace, row_id: int) -> Dictionary:
	for row in workspace._war_data.get("declare", []):
		if int(row.id) == row_id:
			return row
	return {}

# ── 战线 ────────────────────────────────────────────────────────────────

static func _refresh_fronts(workspace: MilitaryWorkspace, data: Dictionary) -> void:
	var rows: Array = data.get("fronts", [])
	# 和平（无战线）时空态整节不渲染；仅数据源缺失时给出原因提示（后果提示保留）。
	var front_source_missing := not bool(data.get("front_source", true))
	workspace.get_node("%WarGrid/FrontCard").visible = not rows.is_empty() or front_source_missing
	workspace._front_empty.visible = rows.is_empty() and front_source_missing
	if front_source_missing:
		workspace._front_empty.text = "暂时读不到战线情报。"
	if workspace._changed("fronts", rows):
		var zone_counts := {}
		for row in rows:
			var z := String(row.zone)
			zone_counts[z] = int(zone_counts.get(z, 0)) + 1
		var list_rows: Array = []
		for row in rows:
			var engaged_share := float(row.engaged_share)
			var z := String(row.zone)
			var front_label := "%s #%d" % [z, row.front_id] if (row.front_id and int(zone_counts.get(z, 0)) > 1) else z
			list_rows.append({
				"id": String(row.id),
				"label": front_label,
				"text": String(row.text) if row.engaged_edges else "对峙 · %d 处接触" % int(row.edges),
				"value": engaged_share,
				"color": UITokens.DOSSIER_OXBLOOD if engaged_share > 0.0
					else UITokens.DOSSIER_SLATE,
				"tooltip": "%s · %d 处接触\n色条表示交战接触占比。点击进入战线指挥" % [z, int(row.edges)],
			})
		workspace._front_list.set_rows(list_rows)

## 持久战线直接指挥；无身份的旧图层只提供只读档案。
static func _on_front_selected(workspace: MilitaryWorkspace, row_id) -> void:
	for row in workspace._war_data.get("fronts", []):
		if String(row.id) == String(row_id):
			if int(row.get("front_id", 0)) > 0:
				workspace.open_front_command(row.war_id, row.front_id)
				return
			var edge_key := int(row.get("edge_key", int(row.cell) * 6))
			workspace.dossier_requested.emit("front", edge_key, int(row.cell))
			return

# ── commands ────────────────────────────────────────────────────────────

static func _request(workspace: MilitaryWorkspace, id: StringName, args: Dictionary) -> Dictionary:
	if workspace._player_controller == null or not workspace._player_controller.has_method("request_command"):
		workspace._flash("命令暂未接通，请稍后重试。", true)
		return {}
	var result: Dictionary = workspace._player_controller.request_command(id, args)
	if bool(result.get("ok", false)):
		var msg := String(result.get("message", "")).strip_edges()
		# 过滤「已排队 / 第 X 日结算」这类冗余回执，避免顶栏噪点与整页抖动；
		# 短回执（如测试契约中的「命令已下达」）在页头右侧静默展示，不推挤下方内容。
		if not msg.is_empty() and not ("排队" in msg or "结算" in msg):
			workspace._flash(msg, false)
		else:
			workspace._flash("", false)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(workspace, &"confirm")
	else:
		workspace._flash(String(result.get("message", "无法执行该指令")), true)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(workspace, &"close")
	return result

static func _show_status(workspace: MilitaryWorkspace, text: String, danger: bool) -> void:
	workspace._status_label.text = text
	workspace._status_label.visible = not text.is_empty()
	workspace._status_label.theme_type_variation = &"PKDangerText" if danger else &"PKDossierCaption"
