class_name AdminDistrictsInlineControls
extends RefCounted

## AdminDistrictsWorkspace 的就地交互绑定与状态同步（纯绑定 .tscn 节点，零运行期 Control 构造）：
## 1. 顶部常驻状态反馈条（规划模式下亦可见）；
## 2. 标题栏就地改名编辑器（country.admin.district.rename）；
## 3. 区划税制卡内嵌五税种粗调抽屉（滑条 + ±1%/±5% 步进 + 单税种恢复继承全国 + 跳转经济面板细调）。


static func bind_status_banner(banner: PanelContainer, icon: IconBadge, btn_dismiss: Button) -> void:
	if icon != null:
		icon.set_semantic(&"action.pin", UITokens.ACCENT)
	if btn_dismiss != null:
		btn_dismiss.pressed.connect(func() -> void:
			if banner != null:
				banner.visible = false)


static func show_status(banner: PanelContainer, banner_lbl: Label, legacy_lbl: Label,
		msg: String, is_error: bool) -> void:
	if legacy_lbl != null:
		legacy_lbl.text = msg
		legacy_lbl.theme_type_variation = &"PKDangerText" if is_error else &"PKDossierCaption"
		legacy_lbl.visible = false
	if banner == null or banner_lbl == null:
		return
	banner_lbl.text = msg
	banner_lbl.theme_type_variation = &"PKDangerText" if is_error else &"PKDossierCaption"
	var was_vis := banner.visible
	banner.visible = not msg.is_empty()
	if banner.visible and not was_vis:
		UIAnimation.fade_slide_in(banner, Vector2(0.0, -4.0), UITokens.ANIM_FAST, 0.5)


static func bind_rename_controls(btn_rename: Button, rename_row: HBoxContainer,
		rename_input: LineEdit, btn_save: Button, btn_default: Button, btn_cancel: Button,
		on_open: Callable, on_submit: Callable, on_cancel: Callable) -> void:
	if btn_rename != null:
		btn_rename.pressed.connect(on_open)
		UIAnimation.bind_tactile_button(btn_rename)
	if rename_input != null:
		rename_input.text_submitted.connect(func(txt: String) -> void: on_submit.call(txt))
	if btn_save != null:
		btn_save.pressed.connect(func() -> void:
			on_submit.call(rename_input.text if rename_input != null else ""))
		UIAnimation.bind_tactile_button(btn_save)
	if btn_default != null:
		btn_default.pressed.connect(func() -> void: on_submit.call(""))
		UIAnimation.bind_tactile_button(btn_default)
	if btn_cancel != null:
		btn_cancel.pressed.connect(on_cancel)
	if rename_row != null:
		rename_row.visible = false


static func bind_coarse_tax_drawer(drawer: PanelContainer,
		on_apply_rate_pct: Callable, on_reset_kind: Callable,
		on_open_fine: Callable, on_close: Callable) -> void:
	if drawer == null:
		return
	var btn_close := drawer.get_node("%BtnCloseDrawer") as Button
	var slider := drawer.get_node("%RateSlider") as HSlider
	var val_lbl := drawer.get_node("%LiveValue") as Label
	var baseline := drawer.get_node("%BaselineHint") as Label
	var btn_m5 := drawer.get_node("%BtnTaxMinus5") as Button
	var btn_m1 := drawer.get_node("%BtnTaxMinus1") as Button
	var btn_p1 := drawer.get_node("%BtnTaxPlus1") as Button
	var btn_p5 := drawer.get_node("%BtnTaxPlus5") as Button
	var btn_apply := drawer.get_node("%BtnApplySlider") as Button
	var btn_inherit := drawer.get_node("%BtnInheritKind") as Button
	var btn_fine := drawer.get_node("%BtnOpenFineTax") as Button

	btn_close.pressed.connect(on_close)
	for pair in [[btn_m5, -5], [btn_m1, -1], [btn_p1, 1], [btn_p5, 5]]:
		var b: Button = pair[0]
		var delta: int = int(pair[1])
		b.pressed.connect(func() -> void:
			var kind_id := int(drawer.get_meta("kind_id", -1))
			if kind_id < 0:
				return
			var cur_bp := int(drawer.get_meta("rate_bp", 0))
			var next_pct := clampi(int(round(float(cur_bp) / 100.0)) + delta, -1000, 100)
			on_apply_rate_pct.call(kind_id, next_pct))
		UIAnimation.bind_tactile_button(b)

	slider.value_changed.connect(func(v: float) -> void:
		if bool(drawer.get_meta("syncing", false)):
			return
		var pct := int(round(v))
		val_lbl.text = "%d%%" % pct
		var nat_pct := int(round(float(int(drawer.get_meta("nat_bp", 0))) / 100.0))
		var diff := pct - nat_pct
		var sgn := "+" if diff > 0 else ""
		baseline.text = "全国基准 %d%%（%s%d%%）" % [nat_pct, sgn, diff])

	btn_apply.pressed.connect(func() -> void:
		var kind_id := int(drawer.get_meta("kind_id", -1))
		if kind_id >= 0:
			on_apply_rate_pct.call(kind_id, int(round(slider.value))))
	UIAnimation.bind_tactile_button(btn_apply)

	btn_inherit.pressed.connect(func() -> void:
		var kind_id := int(drawer.get_meta("kind_id", -1))
		if kind_id >= 0:
			on_reset_kind.call(kind_id))
	UIAnimation.bind_tactile_button(btn_inherit)

	btn_fine.pressed.connect(func() -> void:
		on_open_fine.call(String(drawer.get_meta("tax_page", "income"))))
	UIAnimation.bind_tactile_button(btn_fine)


static func sync_coarse_tax_drawer(drawer: PanelContainer, kind_entry: Dictionary,
		pending_bp: int = -999999) -> void:
	if drawer == null:
		return
	if kind_entry.is_empty():
		drawer.visible = false
		return
	var kind_id := int(kind_entry.get("id", 0))
	var label := String(kind_entry.get("label", "税种"))
	var page := String(kind_entry.get("page", "income"))
	var has_pending := pending_bp != -999999
	var is_pending_inherit := pending_bp == -888888
	var nat_bp := int(kind_entry.get("national_rate", 0))
	var rate_bp := nat_bp if is_pending_inherit else (pending_bp if has_pending else int(kind_entry.get("rate", 0)))
	var is_abs := bool(kind_entry.get("is_absolute", false)) and not has_pending
	var is_custom := false if is_pending_inherit else (true if has_pending else bool(kind_entry.get("is_custom_default", false)))
	var ov_cnt := int(kind_entry.get("override_count", 0))

	drawer.set_meta("syncing", true)
	drawer.set_meta("kind_id", kind_id)
	drawer.set_meta("tax_page", page)
	drawer.set_meta("rate_bp", rate_bp)
	drawer.set_meta("nat_bp", nat_bp)

	var title := drawer.get_node("%DrawerTitle") as Label
	var baseline := drawer.get_node("%BaselineHint") as Label
	var abs_notice := drawer.get_node("%AbsoluteNotice") as Label
	var ctrl_row := drawer.get_node("%ControlRow") as Control
	var slider := drawer.get_node("%RateSlider") as HSlider
	var val_lbl := drawer.get_node("%LiveValue") as Label
	var btn_inherit := drawer.get_node("%BtnInheritKind") as Button
	var btn_fine := drawer.get_node("%BtnOpenFineTax") as Button

	title.text = ("就地粗调：%s（待次日生效）" % label) if has_pending else ("就地粗调：%s" % label)
	var nat_txt := String(kind_entry.get("national_rate_text", "0%"))
	if is_custom and not is_abs:
		var diff_pct := int(round(float(rate_bp - nat_bp) / 100.0))
		var sgn := "+" if diff_pct > 0 else ""
		baseline.text = "全国基准 %s（%s%d%%）" % [nat_txt, sgn, diff_pct]
	else:
		baseline.text = "沿用全国基准 %s" % nat_txt

	abs_notice.visible = is_abs
	ctrl_row.visible = not is_abs
	if not is_abs:
		var pct := int(round(float(rate_bp) / 100.0))
		slider.min_value = minf(-50.0, float(pct))
		slider.max_value = maxf(60.0, float(pct))
		slider.value = float(pct)
		val_lbl.text = "%d%%" % pct

	btn_inherit.disabled = not is_custom
	btn_inherit.text = "恢复继承全国" if is_custom else "已继承全国默认"
	btn_fine.text = ("经济面板细调（已覆写 %d 项）→" % ov_cnt) if ov_cnt > 0 else "前往经济面板细调单项 →"
	drawer.set_meta("syncing", false)
	drawer.visible = true
