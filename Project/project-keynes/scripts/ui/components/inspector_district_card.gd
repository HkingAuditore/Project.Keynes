class_name InspectorDistrictCard
extends RefCounted

## 右侧地块档案中的「行政区划与税制」纸片卡（纯 .tscn 节点驱动，零运行期 Control 构造）：
## - 统一图着色色标 + 治所/辖格摘要；
## - 五税种药丸概览 + 点击展开就地粗调抽屉（滑条 / ±1% / ±5% / 恢复全国默认）；
## - 一键跳转「经济 → 税收」精细调节单项覆写，或跳转「政务 → 行政区划」查看全区档案；
## - 卡片内就地状态反馈（不再误写入军务档案状态栏）。

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const Palette = preload("res://scripts/ui/admin_district_palette.gd")
const CardScene := preload("res://scenes/ui/inspector_district_card.tscn")

const SHORT_TAX_NAMES := ["所得", "交易", "营业", "进口", "出口"]


static func build(panel: Control, host: Control, info: Dictionary) -> void:
	if info.is_empty():
		return
	var card := CardScene.instantiate() as PanelContainer
	var cell_id := int(info.get("cell", -1))
	var is_player_owned := bool(info.get("is_player_owned", false))
	var is_covered := bool(info.get("is_covered", false))
	var district_id := int(info.get("district_id", 0))
	var is_center := bool(info.get("is_center", false))
	var is_capital := bool(info.get("is_capital_district", false))
	var has_custom_tax := bool(info.get("has_custom_tax", false))
	var district_count := int(info.get("district_count", 0))
	var district_limit := int(info.get("district_limit", 1))
	var cell_cnt := int(info.get("district_cell_count", 0))
	var center_name := String(info.get("center_name", "")).strip_edges()
	var district_name := String(info.get("district_name", "")).strip_edges()
	if district_name.is_empty() and is_covered:
		district_name = "首都直辖区" if is_capital else "第 %d 行政区" % district_id

	var swatch_col: Color = info.get("color",
		Palette.fallback_color(district_id, 0) if (is_covered and district_id > 0) else UITokens.ARCHIVE_INK_MUTED)

	(card.get_node("Body/Header/Swatch") as ColorRect).color = swatch_col
	(card.get_node("Body/Header/Icon") as IconBadge).set_semantic(
		&"action.pin" if is_center else (&"metric.territory" if is_covered else &"summary.overview"),
		swatch_col)
	(card.get_node("Body/Header/Title") as Label).text = district_name if is_covered else "未划入行政区"
	(card.get_node("Body/Header/Role") as Label).text = \
		"首都治所" if (is_center and is_capital) else ("行政治所" if is_center else ("区划辖地" if is_covered else "未归区散地"))

	var tax_summary: Dictionary = info.get("tax_summary", {})
	var cdef_cnt := int(tax_summary.get("custom_default_count", 0))
	var ov_cnt := int(tax_summary.get("override_count", 0))

	var desc := card.get_node("Body/Desc") as Label
	var national := int(info.get("market_scope", -1)) == 0
	if is_covered:
		var parts := PackedStringArray(["全国共同市场" if national else "行政区共同市场"])
		if int(info.get("family_count", -1)) >= 0:
			parts.append("家族 %d/%d · 可立 %d 家" % [info.family_count, info.family_limit, info.family_remaining])
		if not center_name.is_empty() and not is_center:
			parts.append("治所：%s" % center_name)
		if cell_cnt > 0:
			parts.append("辖 %d 格" % cell_cnt)
		if has_custom_tax:
			parts.append("特化税（%d 默认 · %d 细项）" % [cdef_cnt, ov_cnt] if (cdef_cnt > 0 or ov_cnt > 0) else "特化区划税制")
		else:
			parts.append("沿用全国默认税率")
		desc.text = " · ".join(parts)
	else:
		desc.text = "%s · 沿用全国默认税率 · 无法产生新家族" % ("全国共同市场" if national else "单格独立市场")

	var status_lbl := card.get_node("Body/LocalStatus") as Label
	var show_local_status := func(msg: String, is_err: bool = false) -> void:
		status_lbl.text = msg
		status_lbl.theme_type_variation = &"PKDangerText" if is_err else &"PKDossierCaption"
		status_lbl.visible = not msg.is_empty()

	var btn_row := card.get_node("Body/BtnRow") as Control
	var add_btn := card.get_node("Body/BtnRow/AddBtn") as Button
	var move_capital_btn := card.get_node("Body/BtnRow/MoveCapitalBtn") as Button
	var remove_btn := card.get_node("Body/BtnRow/RemoveBtn") as Button
	var coarse_toggle_btn := card.get_node("Body/BtnRow/CoarseToggleBtn") as Button
	var tax_btn := card.get_node("Body/BtnRow/TaxBtn") as Button
	var politics_btn := card.get_node("Body/BtnRow/PoliticsBtn") as Button

	if is_player_owned and cell_id >= 0:
		btn_row.visible = true
		if is_covered and district_id > 0:
			_bind_inline_tax_section(panel, card, district_id, tax_summary, coarse_toggle_btn, show_local_status)
			tax_btn.visible = true
			IconButton.apply_with_text(tax_btn, &"tax.section", "经济细调 →", IconButton.SMALL,
				"打开「经济 → 税收」并锁定本行政区精细编辑单项覆写")
			tax_btn.pressed.connect(func() -> void:
				panel.emit_signal("open_country_district_tax_requested", district_id))
			UIAnimation.bind_tactile_button(tax_btn)

			politics_btn.visible = true
			politics_btn.tooltip_text = "打开「政务 → 行政区划」查看本区完整经济与聚落档案"
			politics_btn.pressed.connect(func() -> void:
				if panel.has_signal("open_country_district_politics_requested"):
					panel.emit_signal("open_country_district_politics_requested", district_id))
			UIAnimation.bind_tactile_button(politics_btn)

		if not is_center:
			add_btn.visible = true
			var at_limit := district_limit > 0 and district_count >= district_limit
			add_btn.disabled = at_limit
			var add_label := "名额已满 (%d/%d)" % [district_count, district_limit] if at_limit \
				else "设为治所 (%d/%d)" % [district_count, district_limit]
			var add_tip := "推进时代或研究行政科技可提升区划名额上限" if at_limit \
				else "悬停在地图预览辐射范围；首次点击查看预计覆盖，再次点击确认设治所"
			IconButton.apply_with_text(add_btn, &"action.pin", add_label, IconButton.SMALL, add_tip)
			var add_armed := [false]
			add_btn.mouse_entered.connect(func() -> void:
				if not add_btn.disabled:
					panel.emit_signal("admin_district_preview_requested", cell_id, true))
			add_btn.mouse_exited.connect(func() -> void:
				if not add_armed[0]:
					panel.emit_signal("admin_district_preview_requested", cell_id, false))
			add_btn.pressed.connect(func() -> void:
				var ctrl = panel.get("_player_controller")
				if not add_armed[0]:
					add_armed[0] = true
					panel.emit_signal("admin_district_preview_requested", cell_id, true)
					add_btn.text = "确认设为治所？"
					add_btn.theme_type_variation = &"PKPrimaryButton"
					var preview_note := "再次点击确认将此地块设为新行政中心，次日生效。"
					if ctrl != null and ctrl.has_method("preview_admin_district"):
						var prev: Dictionary = ctrl.preview_admin_district(cell_id, 0)
						if bool(prev.get("ok", false)) and bool(prev.get("can_create", false)):
							var cov: PackedInt32Array = prev.get("covered_cells", PackedInt32Array())
							var newly := int(prev.get("newly_covered_count", cov.size()))
							preview_note = "预计管辖 %d 格（新归区散地 %d 格）；再次点击确认设立，次日生效。" % [cov.size(), newly]
					show_local_status.call(preview_note, false)
					return
				add_armed[0] = false
				add_btn.theme_type_variation = &"PKTabButton"
				panel.emit_signal("admin_district_preview_requested", cell_id, false)
				if ctrl != null and ctrl.has_method("request_command"):
					var res: Dictionary = ctrl.request_command(&"country.admin.district.add", {"center_cell": cell_id})
					var ok := bool(res.get("ok", false))
					if ok:
						add_btn.disabled = true
						add_btn.text = "待次日设治所"
					else:
						add_btn.text = add_label
					show_local_status.call("" if ok
						else ("无法设立：%s" % String(res.get("message", res.get("reason", "条件不满足")))), not ok)
				else:
					panel.emit_signal("admin_district_add_requested", cell_id))
			UIAnimation.bind_tactile_button(add_btn)
		elif not is_capital:
			remove_btn.visible = true
			remove_btn.tooltip_text = "再次点击确认撤销此治所，原辖区地块将就近并入其他区划或退回独立散地"
			var armed := [false]
			remove_btn.pressed.connect(func() -> void:
				if not armed[0]:
					armed[0] = true
					remove_btn.text = "确认撤销？"
					remove_btn.theme_type_variation = &"PKPrimaryButton"
					show_local_status.call("再次点击确认撤销此行政中心。", false)
					return
				armed[0] = false
				remove_btn.text = "撤销治所"
				remove_btn.theme_type_variation = &"PKTabButton"
				var ctrl = panel.get("_player_controller")
				if ctrl != null and ctrl.has_method("request_command"):
					var res: Dictionary = ctrl.request_command(
						&"country.admin.district.remove", {"district_id": district_id, "center_cell": cell_id})
					var ok := bool(res.get("ok", false))
					if ok:
						remove_btn.disabled = true
						remove_btn.text = "待次日撤销"
					show_local_status.call("" if ok
						else ("撤销失败：%s" % String(res.get("message", res.get("reason", "条件不满足")))), not ok)
				else:
					panel.emit_signal("admin_district_remove_requested", district_id, cell_id))
			UIAnimation.bind_tactile_button(remove_btn)

		var capital_cell := int(info.get("capital_cell", -1))
		var is_capital_cell := (capital_cell >= 0 and cell_id == capital_cell) \
			or (is_center and is_capital)
		if not is_capital_cell:
			move_capital_btn.visible = true
			var seat_blocks_capital := is_center and not is_capital
			move_capital_btn.disabled = seat_blocks_capital
			IconButton.apply_with_text(move_capital_btn, &"country.politics", "迁都至此",
				IconButton.SMALL,
				"此地已是治所。先把治所迁走，才能把首都迁到这里。" if seat_blocks_capital
				else "把首都迁到此地。直辖区的名称和税率一起迁来，次日生效。")
			if not seat_blocks_capital:
				var capital_armed := [false]
				move_capital_btn.pressed.connect(func() -> void:
					if not capital_armed[0]:
						capital_armed[0] = true
						move_capital_btn.text = "确认迁都？"
						move_capital_btn.theme_type_variation = &"PKPrimaryButton"
						show_local_status.call("再次点击确认迁都，次日生效。直辖区的名称和税率会一起迁来。", false)
						return
					capital_armed[0] = false
					move_capital_btn.theme_type_variation = &"PKTabButton"
					var ctrl = panel.get("_player_controller")
					if ctrl != null and ctrl.has_method("request_command"):
						var res: Dictionary = ctrl.request_command(
							&"country.capital.move", {"cell": cell_id})
						var ok := bool(res.get("ok", false))
						if ok:
							move_capital_btn.disabled = true
							move_capital_btn.text = "待次日迁都"
						else:
							move_capital_btn.text = "迁都至此"
						show_local_status.call("" if ok
							else ("无法迁都：%s" % String(res.get("message", res.get("reason", "条件不满足")))), not ok)
					else:
						show_local_status.call("现在还不能迁都。", true)
				)
			UIAnimation.bind_tactile_button(move_capital_btn)

	host.add_child(card)


static func _bind_inline_tax_section(panel: Control, card: PanelContainer, district_id: int,
		tax_summary: Dictionary, coarse_toggle_btn: Button, show_status: Callable) -> void:
	var kinds: Array = tax_summary.get("kinds", [])
	if kinds.is_empty():
		return
	var tax_sec := card.get_node("Body/TaxSection") as Control
	var drawer := card.get_node("Body/TaxSection/CoarseDrawer") as PanelContainer
	var pills: Array[Button] = [
		card.get_node("Body/TaxSection/TaxPills/TaxPill0") as Button,
		card.get_node("Body/TaxSection/TaxPills/TaxPill1") as Button,
		card.get_node("Body/TaxSection/TaxPills/TaxPill2") as Button,
		card.get_node("Body/TaxSection/TaxPills/TaxPill3") as Button,
		card.get_node("Body/TaxSection/TaxPills/TaxPill4") as Button,
	]
	var kind_title := drawer.get_node("Col/TopRow/KindTitle") as Label
	var base_lbl := drawer.get_node("Col/TopRow/BaselineLabel") as Label
	var close_btn := drawer.get_node("Col/TopRow/CloseBtn") as Button
	var abs_hint := drawer.get_node("Col/AbsHint") as Label
	var slider_row := drawer.get_node("Col/SliderRow") as Control
	var slider := slider_row.get_node("RateSlider") as HSlider
	var rate_val := slider_row.get_node("RateVal") as Label
	var m5 := slider_row.get_node("Minus5Btn") as Button
	var m1 := slider_row.get_node("Minus1Btn") as Button
	var p1 := slider_row.get_node("Plus1Btn") as Button
	var p5 := slider_row.get_node("Plus5Btn") as Button
	var apply_btn := drawer.get_node("Col/DrawerActions/ApplyBtn") as Button
	var inherit_btn := drawer.get_node("Col/DrawerActions/InheritBtn") as Button
	var fine_btn := drawer.get_node("Col/DrawerActions/FineTaxBtn") as Button

	tax_sec.visible = true
	coarse_toggle_btn.visible = true
	var state := {"active_kind": -1, "pending_bp": {}, "syncing": false}

	var refresh_ui := func() -> void:
		var act := int(state.active_kind)
		var pend_map: Dictionary = state.pending_bp
		coarse_toggle_btn.text = "收起粗调" if act >= 0 else "粗调区划税"
		for i in range(mini(pills.size(), kinds.size())):
			var k: Dictionary = kinds[i]
			var kid := int(k.get("id", i))
			var p_btn := pills[i]
			var has_p := pend_map.has(kid)
			var p_bp := int(pend_map.get(kid, -999999))
			var is_inh := p_bp == -888888
			var r_txt := String(k.get("national_rate_text", "0%")) if is_inh else (
				AdminDistrictViewModelScript.format_tax_rate(p_bp, 0) if has_p else String(k.get("rate_text", "0%")))
			var is_cust := false if is_inh else (true if has_p else bool(k.get("is_custom_default", false)))
			var short_nm: String = String(SHORT_TAX_NAMES[i]) if i < SHORT_TAX_NAMES.size() else String(k.get("label", ""))
			p_btn.text = "%s %s%s" % [short_nm, r_txt, "·特" if is_cust else ""]
			p_btn.set_pressed_no_signal(act == i)
			p_btn.theme_type_variation = &"PKPrimaryButton" if act == i else &"PKTabButton"
			p_btn.tooltip_text = "点击就地粗调本区%s（全国基准 %s）" % [
				String(k.get("label", "")), String(k.get("national_rate_text", "0%"))]

		if act < 0 or act >= kinds.size():
			drawer.visible = false
			return
		var ak: Dictionary = kinds[act]
		var ak_id := int(ak.get("id", act))
		var has_ap := pend_map.has(ak_id)
		var ap_bp := int(pend_map.get(ak_id, -999999))
		var is_ap_inh := ap_bp == -888888
		var nat_bp := int(ak.get("national_rate", 0))
		var cur_bp := nat_bp if is_ap_inh else (ap_bp if has_ap else int(ak.get("rate", 0)))
		var is_abs := bool(ak.get("is_absolute", false)) and not has_ap
		var is_cust_a := false if is_ap_inh else (true if has_ap else bool(ak.get("is_custom_default", false)))

		state.syncing = true
		drawer.set_meta("cur_bp", cur_bp)
		drawer.set_meta("nat_bp", nat_bp)
		drawer.set_meta("tax_page", String(ak.get("page", "income")))
		kind_title.text = "粗调：%s%s" % [String(ak.get("label", "")), "（待生效）" if has_ap else ""]
		var nat_txt := String(ak.get("national_rate_text", "0%"))
		if is_cust_a and not is_abs:
			var diff := int(round(float(cur_bp - nat_bp) / 100.0))
			base_lbl.text = "全国 %s (%s%d%%)" % [nat_txt, "+" if diff > 0 else "", diff]
		else:
			base_lbl.text = "沿用全国 %s" % nat_txt
		abs_hint.visible = is_abs
		slider_row.visible = not is_abs
		apply_btn.visible = not is_abs
		if not is_abs:
			var pct := int(round(float(cur_bp) / 100.0))
			slider.min_value = minf(-50.0, float(pct))
			slider.max_value = maxf(60.0, float(pct))
			slider.value = float(pct)
			rate_val.text = "%d%%" % pct
		inherit_btn.disabled = not is_cust_a
		inherit_btn.text = "恢复全国" if is_cust_a else "已继承全国"
		state.syncing = false
		drawer.visible = true

	var submit_pct := func(target_pct: int) -> void:
		var act := int(state.active_kind)
		if act < 0 or act >= kinds.size():
			return
		var ctrl = panel.get("_player_controller")
		if ctrl == null or not ctrl.has_method("request_command"):
			return
		var ak: Dictionary = kinds[act]
		var kid := int(ak.get("id", act))
		var bp := clampi(target_pct * 100, -100000, 10000)
		var res: Dictionary = ctrl.request_command(&"country.admin.district.tax.set_default",
			{"district_id": district_id, "kind": kid, "rate_basis_points": bp, "assessment_mode": 0})
		var ok := bool(res.get("ok", false))
		if ok:
			(state.pending_bp as Dictionary)[kid] = bp
			refresh_ui.call()
			show_status.call("", false)
		else:
			show_status.call("调税失败：%s" % String(res.get("message", res.get("reason", "无效参数"))), true)

	for i in range(mini(pills.size(), kinds.size())):
		var idx := i
		pills[i].pressed.connect(func() -> void:
			state.active_kind = -1 if int(state.active_kind) == idx else idx
			refresh_ui.call())
		UIAnimation.bind_tactile_button(pills[i])

	coarse_toggle_btn.pressed.connect(func() -> void:
		state.active_kind = -1 if int(state.active_kind) >= 0 else 0
		refresh_ui.call())
	UIAnimation.bind_tactile_button(coarse_toggle_btn)

	close_btn.pressed.connect(func() -> void:
		state.active_kind = -1
		refresh_ui.call())

	slider.value_changed.connect(func(v: float) -> void:
		if bool(state.syncing):
			return
		var pct := int(round(v))
		rate_val.text = "%d%%" % pct
		var nat_pct := int(round(float(int(drawer.get_meta("nat_bp", 0))) / 100.0))
		var diff := pct - nat_pct
		base_lbl.text = "全国 %d%% (%s%d%%)" % [nat_pct, "+" if diff > 0 else "", diff])

	for pair in [[m5, -5], [m1, -1], [p1, 1], [p5, 5]]:
		var b: Button = pair[0]
		var d_pct: int = int(pair[1])
		b.pressed.connect(func() -> void:
			var cur_pct := int(round(float(int(drawer.get_meta("cur_bp", 0))) / 100.0))
			submit_pct.call(clampi(cur_pct + d_pct, -1000, 100)))
		UIAnimation.bind_tactile_button(b)

	apply_btn.pressed.connect(func() -> void:
		submit_pct.call(int(round(slider.value))))
	UIAnimation.bind_tactile_button(apply_btn)

	inherit_btn.pressed.connect(func() -> void:
		var act := int(state.active_kind)
		if act < 0 or act >= kinds.size():
			return
		var ctrl = panel.get("_player_controller")
		if ctrl == null or not ctrl.has_method("request_command"):
			return
		var ak: Dictionary = kinds[act]
		var kid := int(ak.get("id", act))
		var res: Dictionary = ctrl.request_command(&"country.admin.district.tax.clear_default",
			{"district_id": district_id, "kind": kid})
		var ok := bool(res.get("ok", false))
		if ok:
			(state.pending_bp as Dictionary)[kid] = -888888
			refresh_ui.call()
			show_status.call("", false)
		else:
			show_status.call("恢复失败：%s" % String(res.get("message", res.get("reason", "未知原因"))), true))
	UIAnimation.bind_tactile_button(inherit_btn)

	fine_btn.pressed.connect(func() -> void:
		panel.emit_signal("open_country_district_tax_requested", district_id))
	UIAnimation.bind_tactile_button(fine_btn)

	refresh_ui.call()
