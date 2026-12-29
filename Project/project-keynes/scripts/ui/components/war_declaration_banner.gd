class_name WarDeclarationBanner
extends Control

## 横贯屏幕中部的剪纸长卷宣战演出与确认台。
## 支持双视角：
##   - defender（被宣战）：撕纸裂开 + 朱砂战印重砸 + 纸屑微扬，默认配合后台暂停；
##   - attacker（主动宣战 · 方案 A）：作为外交「宣战」的最终确认台，展开手绘战书，
##     玩家点击「落印宣战」后盖下朱砂火漆印并提交宣战命令。
## 所有动效走 UIAnimation / reduced_motion()，无无限循环，支持 1280x720 / 21:9 / 移动窄屏。

signal defender_acknowledged(offer_id: int, offer_generation: int, locate_cell: int, war_id: int)
signal attacker_confirm_requested(target_handle: int, payload: Dictionary)
signal locate_cell_requested(cell: int)
signal open_wars_requested(war_id: int)
signal banner_closed()

const Visuals = preload("res://scripts/ui/components/war_declaration_visuals.gd")
const PlayerSessionTheme: Theme = preload("res://assets/themes/player_session_theme.tres")
const ScrollBannerTexture: Texture2D = preload("res://assets/ui/war_declaration/war_scroll_banner_v1.png")
const BattleSealTexture: Texture2D = preload("res://assets/military/map/military_battle_seal_v1.png")
const WaxSealTexture: Texture2D = preload("res://assets/ui/ideology_v2/fx_red_seal.png")
const PaperBurstTexture: Texture2D = preload("res://assets/ui/ideology_v2/fx_paper_burst.png")
const PaperConfettiTexture: Texture2D = preload("res://assets/ui/ideology_v1/paper_confetti.png")
const ScrollRevealShader: Shader = preload("res://shaders/ui/war_scroll_reveal.gdshader")
const StampGlintShader: Shader = preload("res://shaders/ui/annual_stamp_glint.gdshader")
const UIAudioFeedbackScript = preload("res://scripts/ui/ui_audio_feedback.gd")

const MODE_DEFENDER := &"defender"
const MODE_ATTACKER := &"attacker"
const SKIP_GUARD_MS := 420

var _mode: StringName = MODE_DEFENDER
var _is_open := false
var _settled := false
var _attacker_stamped := false
var _opened_ms := 0
var _payload: Dictionary = {}

var _backdrop: ColorRect
var _scroll_stage: Control
var _underlay_ribbon: TextureRect
var _scroll_tex: TextureRect
var _scroll_mat: ShaderMaterial
var _content_center: CenterContainer
var _content_box: VBoxContainer

var _kicker_date: Label
var _kicker_tag: Label
var _headline: Label

var _left_crest: Visuals.PapercutCrest
var _left_name: Label
var _left_role: Label
var _clash_stage: Control
var _clash_stroke: Visuals.ClashStroke
var _seal_rect: TextureRect
var _seal_mat: ShaderMaterial
var _seal_burst: CPUParticles2D
var _confetti_burst: CPUParticles2D
var _right_crest: Visuals.PapercutCrest
var _right_name: Label
var _right_role: Label

var _intel_row: HBoxContainer
var _intel_label: Label
var _support_scroll: ScrollContainer
var _support_label: Label
var _compare_row: HBoxContainer
var _territory_bar: Visuals.StrengthCompareBar
var _soldier_bar: Visuals.StrengthCompareBar
var _error_label: Label

var _actions_row: HBoxContainer
var _primary_btn: Button
var _secondary_btn: Button

var _anim_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = PlayerSessionTheme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_tree()
	resized.connect(_relayout)


func is_banner_open() -> bool:
	return _is_open and visible


func open_defender(payload: Dictionary) -> void:
	_mode = MODE_DEFENDER
	_payload = payload.duplicate(true)
	_attacker_stamped = false
	_settled = false
	_opened_ms = Time.get_ticks_msec()
	_populate_content()
	_relayout()
	_show_with_ceremony(true)


func open_attacker(payload: Dictionary) -> void:
	_mode = MODE_ATTACKER
	_payload = payload.duplicate(true)
	_attacker_stamped = false
	_settled = false
	_opened_ms = Time.get_ticks_msec()
	_populate_content()
	_relayout()
	_show_with_ceremony(false)


func apply_attacker_command_result(result: Dictionary) -> void:
	if not _is_open or _mode != MODE_ATTACKER:
		return
	var ok := bool(result.get("ok", false))
	if not ok:
		_primary_btn.disabled = false
		_secondary_btn.disabled = false
		_error_label.text = String(result.get("message", result.get("reason", "暂时无法递交宣战。")))
		_error_label.visible = true
		UIAnimation.reject_shake(_scroll_stage)
		UIAudioFeedbackScript.play_for(_primary_btn, &"close")
		return

	_attacker_stamped = true
	var target_name := String(_payload.get("defender_name", "敌国"))
	_kicker_tag.text = "战书已发"
	_headline.text = "战书已发 · 向 %s 宣战" % target_name
	if bool(result.get("was_paused", false)):
		_error_label.text = "宣战已递交，将于次日生效；继续时间后会自动暂停并展开战线部署。"
		_error_label.visible = true
	else:
		_error_label.text = ""
		_error_label.visible = false
	_play_seal_slam(true)
	_update_action_buttons()


func close_banner(immediate: bool = false) -> void:
	if not _is_open and not visible:
		return
	_kill_tween()
	_is_open = false
	if immediate or UIAnimation.reduced_motion():
		visible = false
		banner_closed.emit()
		return
	_anim_tween = create_tween().set_parallel(true)
	_anim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_anim_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_anim_tween.tween_property(_backdrop, "modulate:a", 0.0, UITokens.ANIM_FAST)
	_anim_tween.tween_property(_scroll_stage, "modulate:a", 0.0, UITokens.ANIM_FAST)
	_anim_tween.tween_property(_scroll_stage, "scale", Vector2(1.0, 0.94), UITokens.ANIM_FAST)
	_anim_tween.chain().tween_callback(func() -> void:
		visible = false
		_scroll_stage.scale = Vector2.ONE
		banner_closed.emit()
	)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_ev := event as InputEventKey
		if key_ev.keycode == KEY_ESCAPE:
			if not _settled:
				_skip_to_settled()
			else:
				_on_secondary_pressed()
			get_viewport().set_input_as_handled()
		elif key_ev.keycode == KEY_SPACE or key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER:
			if not _settled:
				_skip_to_settled()
				get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _settled:
			_skip_to_settled()
			accept_event()


# ── UI 树构建 ─────────────────────────────────────────────────────────────

func _build_tree() -> void:
	_backdrop = ColorRect.new()
	_backdrop.name = "WarmInkBackdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.11, 0.08, 0.06, 0.56)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_scroll_stage = Control.new()
	_scroll_stage.name = "ScrollStage"
	_scroll_stage.anchor_left = 0.0
	_scroll_stage.anchor_right = 1.0
	_scroll_stage.anchor_top = 0.5
	_scroll_stage.anchor_bottom = 0.5
	_scroll_stage.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_scroll_stage)

	# 底层朱砂撕纸衬层（同样带手撕毛边，垂直微错位形成立体剪纸叠层感）
	_underlay_ribbon = TextureRect.new()
	_underlay_ribbon.name = "CrimsonUnderlayRibbon"
	_underlay_ribbon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_underlay_ribbon.offset_top = 7.0
	_underlay_ribbon.offset_bottom = 7.0
	_underlay_ribbon.texture = ScrollBannerTexture
	_underlay_ribbon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_underlay_ribbon.stretch_mode = TextureRect.STRETCH_SCALE
	_underlay_ribbon.self_modulate = Color(0.62, 0.17, 0.13, 0.88)
	_underlay_ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll_stage.add_child(_underlay_ribbon)

	# 横贯全屏的手撕宣纸长卷底图 + 撕裂/展开 shader
	_scroll_mat = ShaderMaterial.new()
	_scroll_mat.shader = ScrollRevealShader
	_scroll_mat.set_shader_parameter("progress", 1.0)
	_scroll_mat.set_shader_parameter("mode", 0)
	_scroll_mat.set_shader_parameter("tear_glow", 0.0)

	_scroll_tex = TextureRect.new()
	_scroll_tex.name = "ScrollPaperTexture"
	_scroll_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll_tex.texture = ScrollBannerTexture
	_scroll_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scroll_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_scroll_tex.material = _scroll_mat
	_scroll_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll_stage.add_child(_scroll_tex)

	# 内容居中容器（严格内缩在双朱砂边线以内，超宽屏下限制阅读宽度）
	_content_center = CenterContainer.new()
	_content_center.name = "ContentCenter"
	_content_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content_center.offset_top = 48.0
	_content_center.offset_bottom = -48.0
	_content_center.mouse_filter = Control.MOUSE_FILTER_PASS
	_scroll_stage.add_child(_content_center)

	_content_box = VBoxContainer.new()
	_content_box.name = "ContentColumn"
	_content_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_content_box.add_theme_constant_override("separation", 10)
	_content_center.add_child(_content_box)

	# 1. 顶部眉签
	var kicker_row := HBoxContainer.new()
	kicker_row.alignment = BoxContainer.ALIGNMENT_CENTER
	kicker_row.add_theme_constant_override("separation", 14)
	_content_box.add_child(kicker_row)

	_kicker_date = Label.new()
	_kicker_date.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_kicker_date.add_theme_font_size_override("font_size", 13)
	_kicker_date.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	kicker_row.add_child(_kicker_date)

	_kicker_tag = Label.new()
	_kicker_tag.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_kicker_tag.add_theme_font_size_override("font_size", 13)
	_kicker_tag.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	kicker_row.add_child(_kicker_tag)

	# 2. 手写体主标题
	_headline = Label.new()
	_headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_headline.add_theme_font_override("font", UITokens.dossier_font("hand"))
	_headline.add_theme_font_size_override("font_size", 36)
	_headline.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	_content_box.add_child(_headline)

	# 3. 双方剪纸徽章对峙带 + 中央印章
	var clash_row := HBoxContainer.new()
	clash_row.alignment = BoxContainer.ALIGNMENT_CENTER
	clash_row.add_theme_constant_override("separation", 20)
	_content_box.add_child(clash_row)

	var left_col := _build_belligerent_side(true)
	clash_row.add_child(left_col)

	_clash_stage = Control.new()
	_clash_stage.custom_minimum_size = Vector2(210.0, 96.0)
	_clash_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clash_row.add_child(_clash_stage)

	_clash_stroke = Visuals.ClashStroke.new()
	_clash_stroke.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clash_stroke.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clash_stage.add_child(_clash_stroke)

	_seal_burst = _make_paper_particles(PaperBurstTexture, 8, 120.0, 210.0, 0.42)
	_clash_stage.add_child(_seal_burst)

	_confetti_burst = _make_paper_particles(PaperConfettiTexture, 12, 90.0, 180.0, 0.58)
	_clash_stage.add_child(_confetti_burst)

	_seal_mat = ShaderMaterial.new()
	_seal_mat.shader = StampGlintShader
	_seal_mat.set_shader_parameter("sweep", -0.5)

	_seal_rect = TextureRect.new()
	_seal_rect.name = "WarSeal"
	_seal_rect.custom_minimum_size = Vector2(92.0, 92.0)
	_seal_rect.size = Vector2(92.0, 92.0)
	_seal_rect.pivot_offset = Vector2(46.0, 46.0)
	_seal_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_seal_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_seal_rect.material = _seal_mat
	_seal_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clash_stage.add_child(_seal_rect)

	var right_col := _build_belligerent_side(false)
	clash_row.add_child(right_col)

	# 4. 极简情报行（接壤战线 / 诉求；空则不渲染）
	_intel_row = HBoxContainer.new()
	_intel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_intel_row.add_theme_constant_override("separation", 12)
	_content_box.add_child(_intel_row)

	_intel_label = Label.new()
	_intel_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intel_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_intel_label.add_theme_font_size_override("font_size", 14)
	_intel_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	_intel_row.add_child(_intel_label)

	_support_scroll = ScrollContainer.new()
	_support_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content_box.add_child(_support_scroll)
	_support_label = Label.new()
	_support_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_support_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_support_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_support_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_support_label.add_theme_font_size_override("font_size", 17)
	_support_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	_support_scroll.add_child(_support_label)

	# 5. 双方领土与兵力对比条（同标尺双段条，尊重迷雾）
	_compare_row = HBoxContainer.new()
	_compare_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_compare_row.add_theme_constant_override("separation", 24)
	_content_box.add_child(_compare_row)

	_territory_bar = Visuals.StrengthCompareBar.new()
	_compare_row.add_child(_territory_bar)

	_soldier_bar = Visuals.StrengthCompareBar.new()
	_compare_row.add_child(_soldier_bar)

	# 错误回显（命令被拒时内联展示，平时隐藏不占空间）
	_error_label = Label.new()
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_error_label.add_theme_font_size_override("font_size", 13)
	_error_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	_error_label.visible = false
	_content_box.add_child(_error_label)

	# 6. 底部行动按钮行（≥44dp）
	_actions_row = HBoxContainer.new()
	_actions_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions_row.add_theme_constant_override("separation", 16)
	_content_box.add_child(_actions_row)

	_primary_btn = Button.new()
	_primary_btn.name = "PrimaryActionButton"
	_primary_btn.custom_minimum_size = Vector2(180.0, 44.0)
	_primary_btn.theme_type_variation = &"PKPrimaryButton"
	_primary_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_primary_btn.pressed.connect(_on_primary_pressed)
	UIAnimation.bind_tactile_button(_primary_btn)
	_actions_row.add_child(_primary_btn)

	_secondary_btn = Button.new()
	_secondary_btn.name = "SecondaryActionButton"
	_secondary_btn.custom_minimum_size = Vector2(132.0, 44.0)
	_secondary_btn.theme_type_variation = &"PKSecondaryButton"
	_secondary_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_secondary_btn.pressed.connect(_on_secondary_pressed)
	UIAnimation.bind_tactile_button(_secondary_btn)
	_actions_row.add_child(_secondary_btn)

	_primary_btn.focus_neighbor_right = _secondary_btn.get_path()
	_secondary_btn.focus_neighbor_left = _primary_btn.get_path()


func _build_belligerent_side(is_left: bool) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.custom_minimum_size = Vector2(180.0, 96.0)
	box.add_theme_constant_override("separation", 4)

	var crest := Visuals.PapercutCrest.new()
	crest.custom_minimum_size = Vector2(54.0, 54.0)
	crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(crest)

	var name_lbl := Label.new()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_override("font", UITokens.dossier_font("serif_strong"))
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	box.add_child(name_lbl)

	var role_lbl := Label.new()
	role_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	role_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	role_lbl.add_theme_font_size_override("font_size", 12)
	role_lbl.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if is_left else UITokens.DOSSIER_SLATE)
	box.add_child(role_lbl)

	if is_left:
		_left_crest = crest
		_left_name = name_lbl
		_left_role = role_lbl
	else:
		_right_crest = crest
		_right_name = name_lbl
		_right_role = role_lbl
	return box


func _make_paper_particles(tex: Texture2D, count: int, v_min: float, v_max: float,
		life: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = tex
	p.one_shot = true
	p.emitting = false
	p.amount = count
	p.lifetime = life
	p.explosiveness = 0.92
	p.spread = 180.0
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.angular_velocity_min = -220.0
	p.angular_velocity_max = 220.0
	p.gravity = Vector2(0.0, 160.0)
	p.scale_amount_min = 0.04
	p.scale_amount_max = 0.09
	p.color = Color(0.96, 0.91, 0.80, 0.82)
	return p


# ── 内容填充与自适应布局 ──────────────────────────────────────────────────

func _populate_content() -> void:
	var day := int(_payload.get("day", -1))
	var date_text := String(_payload.get("date_text", ""))
	if date_text.is_empty() and day >= 0:
		date_text = WorldClock.date_text_for_day(day)
	_kicker_date.text = date_text
	_kicker_date.visible = not date_text.is_empty()

	var attacker_name := String(_payload.get("attacker_name", "敌国"))
	var defender_name := String(_payload.get("defender_name", "本国"))
	var attacker_color: Color = _payload.get("attacker_color", UITokens.DOSSIER_OXBLOOD)
	var defender_color: Color = _payload.get("defender_color", UITokens.DOSSIER_BRASS)

	_left_name.text = attacker_name
	_left_role.text = "进攻方"
	_left_crest.configure(attacker_name, attacker_color, true)

	_right_name.text = defender_name
	_right_role.text = "防守方"
	_right_crest.configure(defender_name, defender_color, false)

	if _mode == MODE_DEFENDER:
		_kicker_tag.text = "紧急战报 · 被宣战"
		_headline.text = "%s 向我国宣战" % attacker_name
		_underlay_ribbon.self_modulate = Color(0.60, 0.16, 0.12, 0.88)
		_seal_rect.texture = BattleSealTexture
		_clash_stroke.configure(true)
	else:
		_kicker_tag.text = "签发战书 · 主动宣战"
		_headline.text = "向 %s 宣战" % defender_name
		_underlay_ribbon.self_modulate = Color(0.66, 0.28, 0.14, 0.84)
		_seal_rect.texture = WaxSealTexture
		_clash_stroke.configure(false)

	_intel_label.text = String(_payload.get("border_note", "")).strip_edges()
	_intel_row.visible = not _intel_label.text.is_empty()
	var support := PackedStringArray(_payload.get("support_lines", []))
	_support_label.text = "\n".join(support)
	_support_scroll.visible = _mode == MODE_ATTACKER and not support.is_empty()
	_support_scroll.scroll_vertical = 0

	# 领土与兵力对比条（仅在有已发布数据时渲染）
	var compare: Array = _payload.get("compare", [])
	var terr_dict: Dictionary = {}
	var sold_dict: Dictionary = {}
	for entry in compare:
		if not (entry is Dictionary):
			continue
		var cid := String(entry.get("id", ""))
		if cid == "territory":
			terr_dict = entry
		elif cid == "soldiers":
			sold_dict = entry
	_territory_bar.configure(terr_dict)
	_soldier_bar.configure(sold_dict)
	_compare_row.visible = _territory_bar.visible or _soldier_bar.visible

	_error_label.text = ""
	_error_label.visible = false
	_update_action_buttons()


func _update_action_buttons() -> void:
	_primary_btn.disabled = false
	_secondary_btn.disabled = false
	if _mode == MODE_DEFENDER:
		var locate_cell := int(_payload.get("locate_cell", -1))
		_primary_btn.text = "定位战线并备战" if locate_cell >= 0 else "查看战事档案"
		_secondary_btn.text = "知晓"
	elif not _attacker_stamped:
		_primary_btn.text = "落印宣战"
		_secondary_btn.text = "暂缓"
	else:
		var locate_cell := int(_payload.get("locate_cell", -1))
		_primary_btn.text = "定位边境" if locate_cell >= 0 else "前往战事"
		_secondary_btn.text = "完成"


func _relayout() -> void:
	var vp := size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var narrow := vp.x < 860.0
	var banner_h := 430.0 if not narrow else minf(vp.y - 48.0, 450.0)
	if _support_scroll.visible:
		var support_height := 2 * _support_label.get_line_height() + 8
		_support_scroll.custom_minimum_size.y = support_height
		banner_h = minf(vp.y - 24.0, banner_h + support_height + 10.0)
	_scroll_stage.offset_top = -banner_h * 0.5
	_scroll_stage.offset_bottom = banner_h * 0.5
	_scroll_stage.pivot_offset = Vector2(vp.x * 0.5, banner_h * 0.5)

	var content_w := clampf(vp.x - 64.0, 320.0, 900.0)
	_content_box.custom_minimum_size = Vector2(content_w, 0.0)
	_headline.add_theme_font_size_override("font_size", 28 if narrow else 36)
	_clash_stage.custom_minimum_size = Vector2(140.0 if narrow else 210.0, 88.0 if narrow else 96.0)
	var seal_sz := 76.0 if narrow else 92.0
	_seal_rect.custom_minimum_size = Vector2(seal_sz, seal_sz)
	_seal_rect.size = Vector2(seal_sz, seal_sz)
	_seal_rect.pivot_offset = Vector2(seal_sz * 0.5, seal_sz * 0.5)
	_seal_rect.position = (_clash_stage.custom_minimum_size - _seal_rect.size) * 0.5
	_seal_burst.position = _clash_stage.custom_minimum_size * 0.5
	_confetti_burst.position = _clash_stage.custom_minimum_size * 0.5

	var bar_w := clampf((content_w - 40.0) * 0.46, 200.0, 340.0) if not narrow else clampf(content_w - 24.0, 220.0, 340.0)
	_territory_bar.custom_minimum_size = Vector2(bar_w, 42.0)
	_soldier_bar.custom_minimum_size = Vector2(bar_w, 42.0)


# ── 动效演出（严格遵循 reduced_motion()，无循环动画）──────────────────────

func _show_with_ceremony(is_defender: bool) -> void:
	_kill_tween()
	_is_open = true
	visible = true

	if UIAnimation.reduced_motion():
		_backdrop.modulate.a = 1.0
		_scroll_stage.modulate.a = 1.0
		_scroll_stage.position.y = (size.y - _scroll_stage.size.y) * 0.5
		_scroll_mat.set_shader_parameter("mode", 0 if is_defender else 1)
		_scroll_mat.set_shader_parameter("progress", 1.0)
		_scroll_mat.set_shader_parameter("tear_glow", 0.0)
		_content_box.modulate.a = 1.0
		_actions_row.modulate.a = 1.0
		_seal_rect.scale = Vector2.ONE
		_seal_rect.modulate.a = 1.0 if is_defender else 0.30
		_settled = true
		_primary_btn.grab_focus()
		return

	_backdrop.modulate.a = 0.0
	_scroll_stage.modulate.a = 1.0
	_content_box.modulate.a = 0.0
	_actions_row.modulate.a = 0.0
	_scroll_mat.set_shader_parameter("mode", 0 if is_defender else 1)
	_scroll_mat.set_shader_parameter("progress", 0.0)
	_scroll_mat.set_shader_parameter("tear_glow", 1.0 if is_defender else 0.35)
	_seal_mat.set_shader_parameter("sweep", -0.5)

	if is_defender:
		_seal_rect.modulate.a = 0.0
		_seal_rect.scale = Vector2(1.42, 1.42)
		_anim_tween = create_tween()
		_anim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		# Phase 1: 暗纸遮罩 + 中央横向撕纸破开
		_anim_tween.set_parallel(true)
		_anim_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_method(_set_scroll_progress, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_method(_set_tear_glow, 1.0, 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		# Phase 2: 战书内容浮现
		_anim_tween.chain().set_parallel(true)
		_anim_tween.tween_property(_content_box, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		# Phase 3: 朱砂战印重砸 + 纸屑爆发 + 扫光
		_anim_tween.chain().tween_callback(func() -> void: _play_seal_slam(false))
		_anim_tween.tween_interval(0.24)
		# Phase 4: 按钮浮现并聚焦
		_anim_tween.chain().tween_property(_actions_row, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_callback(_mark_settled)
	else:
		# Attacker (Plan A): 战书自左向右舒展，火漆印以半透明预览态待玩家亲手「落印宣战」
		_seal_rect.modulate.a = 0.28
		_seal_rect.scale = Vector2(1.06, 1.06)
		_anim_tween = create_tween()
		_anim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_anim_tween.set_parallel(true)
		_anim_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_method(_set_scroll_progress, 0.0, 1.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_method(_set_tear_glow, 0.35, 0.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_anim_tween.chain().set_parallel(true)
		_anim_tween.tween_property(_content_box, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.tween_property(_actions_row, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_anim_tween.chain().tween_callback(_mark_settled)


func _play_seal_slam(standalone: bool) -> void:
	var audio := get_node_or_null("/root/GameAudio")
	if audio != null and audio.has_method("play_event_cue"):
		audio.play_event_cue(&"war_declared")
	else:
		UIAudioFeedbackScript.play_for(self, &"family_seal")
	if UIAnimation.reduced_motion():
		_seal_rect.modulate.a = 1.0
		_seal_rect.scale = Vector2.ONE
		return
	_seal_burst.restart()
	_confetti_burst.restart()
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_seal_rect.scale = Vector2(1.45, 1.45)
	_seal_rect.modulate.a = 0.0 if not standalone else 0.55
	tw.set_parallel(true)
	tw.tween_property(_seal_rect, "modulate:a", 1.0, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_seal_rect, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 纸卷轻微垂直回弹 3px（只抖纸面，不动地图）
	var base_top := _scroll_stage.offset_top
	var base_bot := _scroll_stage.offset_bottom
	tw.tween_property(_scroll_stage, "offset_top", base_top + 3.0, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_scroll_stage, "offset_bottom", base_bot + 3.0, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().set_parallel(true)
	tw.tween_property(_scroll_stage, "offset_top", base_top, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_scroll_stage, "offset_bottom", base_bot, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_stamp_glint, -0.5, 1.5, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _skip_to_settled(force: bool = false) -> void:
	if not force and Time.get_ticks_msec() - _opened_ms < 80:
		return
	_kill_tween()
	_backdrop.modulate.a = 1.0
	_scroll_mat.set_shader_parameter("progress", 1.0)
	_scroll_mat.set_shader_parameter("tear_glow", 0.0)
	_content_box.modulate.a = 1.0
	_actions_row.modulate.a = 1.0
	_seal_rect.scale = Vector2.ONE
	_seal_rect.modulate.a = 1.0 if (_mode == MODE_DEFENDER or _attacker_stamped) else 0.28
	_mark_settled()


func _mark_settled() -> void:
	_settled = true
	if _primary_btn != null and _primary_btn.visible and not _primary_btn.disabled:
		_primary_btn.grab_focus()


func _set_scroll_progress(v: float) -> void:
	_scroll_mat.set_shader_parameter("progress", v)


func _set_tear_glow(v: float) -> void:
	_scroll_mat.set_shader_parameter("tear_glow", v)


func _set_stamp_glint(v: float) -> void:
	_seal_mat.set_shader_parameter("sweep", v)


func _kill_tween() -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	_anim_tween = null


# ── 按钮回调 ──────────────────────────────────────────────────────────────

func _on_primary_pressed() -> void:
	if not _settled and Time.get_ticks_msec() - _opened_ms < SKIP_GUARD_MS:
		_skip_to_settled()
		return
	if _mode == MODE_DEFENDER:
		var offer_id := int(_payload.get("offer_id", 0))
		var offer_gen := int(_payload.get("offer_generation", 0))
		var locate_cell := int(_payload.get("locate_cell", -1))
		var war_id := int(_payload.get("war_id", 0))
		close_banner()
		defender_acknowledged.emit(offer_id, offer_gen, locate_cell, war_id)
		if locate_cell >= 0:
			locate_cell_requested.emit(locate_cell)
		elif war_id > 0:
			open_wars_requested.emit(war_id)
		return

	# Attacker mode (Plan A)
	if not _attacker_stamped:
		_primary_btn.disabled = true
		_secondary_btn.disabled = true
		_error_label.visible = false
		var target_handle := int(_payload.get("target_handle", 0))
		attacker_confirm_requested.emit(target_handle, _payload)
	else:
		var locate_cell := int(_payload.get("locate_cell", -1))
		var war_id := int(_payload.get("war_id", 0))
		close_banner()
		if locate_cell >= 0:
			locate_cell_requested.emit(locate_cell)
		else:
			open_wars_requested.emit(war_id)


func _on_secondary_pressed() -> void:
	if not _settled and Time.get_ticks_msec() - _opened_ms < SKIP_GUARD_MS:
		_skip_to_settled()
		return
	if _mode == MODE_DEFENDER:
		var offer_id := int(_payload.get("offer_id", 0))
		var offer_gen := int(_payload.get("offer_generation", 0))
		var war_id := int(_payload.get("war_id", 0))
		close_banner()
		defender_acknowledged.emit(offer_id, offer_gen, -1, war_id)
		return
	close_banner()
