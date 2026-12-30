class_name NarrativeEventDialog
extends Control

const OptionCard = preload("res://scripts/ui/components/narrative_option_card.gd")
const ChapterStyle = preload("res://scripts/ui/components/narrative_chapter_style.gd")
const DialogLayout = preload("res://scripts/ui/components/narrative_dialog_layout.gd")
const EnvoyHeader = preload("res://scripts/ui/components/diplomacy/envoy_header.gd")

## Hand-drawn / papercut / torn-paper archival narrative event folio.
## Uses the project's authentic torn_note_v1 / cut_tag_v1 / chronicle_pencil_*
## textures, ink-bleed & cover-wash shaders, and Muyao/Swei typography.
## Most options are deterministic (clean single-outcome layout); only high-risk
## gamble options display multi-branch probability splits.

signal option_selected(offer_id: int, offer_generation: int, option_index: int)
signal outcome_acknowledged()
signal locate_cell_requested(cell_idx: int)
signal chronicle_requested()
signal country_requested(handle: int)
signal peace_negotiation_requested(war_id: int)

const UITokensScript = preload("res://scripts/ui/ui_tokens.gd")
const UIAnimationScript = preload("res://scripts/ui/ui_animation.gd")
const IconCatalogScript = preload("res://scripts/ui/icon_catalog.gd")
const NarrativeAiClientScript = preload("res://scripts/narrative/ai/narrative_ai_client.gd")

const PlayerSessionTheme: Theme = preload("res://assets/themes/player_session_theme.tres")
const EraNoteStyle: StyleBoxTexture = preload("res://assets/ui/era/era_note_style.tres")
const TornNoteTexture: Texture2D = preload("res://assets/ui/paper_aux_v1/torn_note_v1.tres")
const CutTagTexture = ChapterStyle.CutTagTexture
const SealBadgeTexture: Texture2D = preload("res://assets/ui/annual_chronicle/chronicle_pencil_badge.png")
const ChapterEmblemsTexture = ChapterStyle.ChapterEmblemsTexture

const UIShaders := preload("res://scripts/ui/ui_shader_variants.gd")
const DeskVignetteShader: Shader = preload("res://shaders/ui/ui_paper_overlay.gdshader")

const EraArt = preload("res://scripts/ui/components/narrative_era_art.gd")

const TAG_TO_EMBLEM_INDEX = ChapterStyle.TAG_TO_EMBLEM_INDEX

const TAG_CN_LABELS := {
	"climate": "气候",
	"drought": "干旱",
	"cold": "寒潮",
	"winter": "冬季",
	"ocean": "海洋",
	"maritime": "海运",
	"prosperity": "繁荣",
	"harvest": "丰收",
	"geography": "地理",
	"flood": "洪水",
	"agriculture": "农业",
	"market": "市场",
	"commerce": "贸易",
	"unrest": "动荡",
	"crisis": "危机",
	"industry": "工业",
	"innovation": "创新",
	"society": "社会",
	"livelihood": "民生",
	"chain": "事件链",
	"prospecting": "勘探",
	"discovery": "发现",
	"extractive": "采掘",
	"ai": "AI",
}

var _offer: Dictionary = {}
var _offer_open: bool = false
var _showing_outcome: bool = false
var _offer_id: int = 0
var _offer_generation: int = 0
var _cell_idx: int = -1

var _backdrop: ColorRect
var _sheet_wrap: Control
var _underlay_shadow: NinePatchRect
var _underlay_page: NinePatchRect
var _main_sheet: PanelContainer
var _art_clip: Control
var _art_rect: TextureRect
var _art_material: ShaderMaterial
var _wash_rect: ColorRect
var _emblem_badge: TextureRect
var _kicker_label: Label
var _title_label: Label
var _tags_row: HBoxContainer
var _locate_button: Button
var _chronicle_button: Button
var _envoy_header: HBoxContainer
var _content_scroll: ScrollContainer
var _content_col: VBoxContainer
var _body_label: Label
var _quote_block: HBoxContainer
var _quote_speaker_label: Label
var _quote_text_label: Label
var _trigger_slip: PanelContainer
var _trigger_notes_label: Label
var _options_vbox: VBoxContainer
var _outcome_panel: PanelContainer
var _outcome_seal: TextureRect
var _outcome_kicker_label: Label
var _outcome_title_label: Label
var _outcome_narrative_label: Label
var _outcome_effects_vbox: VBoxContainer
var _ack_row: HBoxContainer
var _ack_button: Button
var _error_label: Label
var _open_tween: Tween
var _locate_pill: Control = null


func _exit_tree() -> void:
	if _locate_pill != null and is_instance_valid(_locate_pill):
		_locate_pill.queue_free()
		_locate_pill = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = PlayerSessionTheme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()
	resized.connect(_layout_sheet)


func _build_ui() -> void:
	if _main_sheet != null:
		return

	# 1. Atmospheric vignette desk backdrop
	_backdrop = UIControlParts.color_rect()
	_backdrop.name = "Backdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.08, 0.065, 0.05, 0.72)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	var desk_mat := ShaderMaterial.new()
	desk_mat.shader = DeskVignetteShader
	desk_mat.set_shader_parameter("grain", 0.04)
	desk_mat.set_shader_parameter("vignette", 0.32)
	desk_mat.set_shader_parameter("shade_color", Color(0.03, 0.022, 0.016, 0.82))
	_backdrop.material = desk_mat
	add_child(_backdrop)

	# 2. Centered floating multi-layered torn paper folio
	var center := UIControlParts.center_container()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(center)

	_main_sheet = UIControlParts.panel_container()
	_main_sheet.name = "MainSheet"
	_main_sheet.custom_minimum_size = Vector2(300.0, 320.0)
	var sheet_style := EraNoteStyle.duplicate() as StyleBoxTexture
	sheet_style.content_margin_left = 30.0
	sheet_style.content_margin_right = 30.0
	sheet_style.content_margin_top = 20.0
	sheet_style.content_margin_bottom = 22.0
	_main_sheet.add_theme_stylebox_override("panel", sheet_style)
	center.add_child(_main_sheet)
	_sheet_wrap = _main_sheet

	var underlay := UIControlParts.control()
	underlay.name = "Underlay"
	underlay.show_behind_parent = true
	underlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_sheet.add_child(underlay)

	# Soft ambient contact shadow
	_underlay_shadow = NinePatchRect.new()
	_underlay_shadow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_underlay_shadow.offset_left = 6.0
	_underlay_shadow.offset_top = 10.0
	_underlay_shadow.offset_right = 8.0
	_underlay_shadow.offset_bottom = 12.0
	_underlay_shadow.texture = TornNoteTexture
	_underlay_shadow.patch_margin_left = 32
	_underlay_shadow.patch_margin_top = 32
	_underlay_shadow.patch_margin_right = 32
	_underlay_shadow.patch_margin_bottom = 32
	_underlay_shadow.self_modulate = Color(0.05, 0.03, 0.015, 0.44)
	_underlay_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	underlay.add_child(_underlay_shadow)

	# Slightly rotated underneath loose paper sheet for authentic stacked folio feel
	_underlay_page = NinePatchRect.new()
	_underlay_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_underlay_page.offset_left = -3.0
	_underlay_page.offset_top = 3.0
	_underlay_page.offset_right = 4.0
	_underlay_page.offset_bottom = 5.0
	_underlay_page.rotation = deg_to_rad(-0.75)
	_underlay_page.texture = TornNoteTexture
	_underlay_page.patch_margin_left = 32
	_underlay_page.patch_margin_top = 32
	_underlay_page.patch_margin_right = 32
	_underlay_page.patch_margin_bottom = 32
	_underlay_page.self_modulate = Color(0.91, 0.85, 0.73, 0.94)
	_underlay_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	underlay.add_child(_underlay_page)

	var col := UIControlParts.v_box_container()
	col.add_theme_constant_override("separation", 8)
	_main_sheet.add_child(col)

	# Top Bar: Kicker + Cut-Paper Tags + Action Links
	var top_bar := UIControlParts.h_box_container()
	top_bar.add_theme_constant_override("separation", 8)
	col.add_child(top_bar)

	_kicker_label = UIControlParts.label()
	_kicker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kicker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kicker_label.add_theme_font_override("font", UITokensScript.annual_font("label"))
	_kicker_label.add_theme_font_size_override("font_size", 15)
	_kicker_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
	top_bar.add_child(_kicker_label)

	_tags_row = UIControlParts.h_box_container()
	_tags_row.add_theme_constant_override("separation", 4)
	top_bar.add_child(_tags_row)

	_locate_button = _make_cut_tag_button("定位")
	_locate_button.pressed.connect(func() -> void:
		if _cell_idx >= 0:
			locate_cell_requested.emit(_cell_idx)
			DialogLayout.enter_locate_mode(self)
	)
	top_bar.add_child(_locate_button)

	_chronicle_button = _make_cut_tag_button("记录")
	_chronicle_button.pressed.connect(func() -> void:
		chronicle_requested.emit()
	)
	top_bar.add_child(_chronicle_button)

	# Title Row with Handwritten Brush Font + Coloured-Pencil Chapter Emblem
	var header_row := UIControlParts.h_box_container()
	header_row.add_theme_constant_override("separation", 12)
	col.add_child(header_row)

	_emblem_badge = UIControlParts.texture_rect()
	_emblem_badge.custom_minimum_size = Vector2(54.0, 54.0)
	_emblem_badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_emblem_badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_emblem_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(_emblem_badge)

	var title_col := UIControlParts.v_box_container()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 4)
	header_row.add_child(title_col)

	_title_label = UIControlParts.label()
	_title_label.name = "TitleLabel"
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.add_theme_font_override("font", UITokensScript.annual_font("display"))
	_title_label.add_theme_font_size_override("font_size", 34)
	_title_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK)
	title_col.add_child(_title_label)

	_envoy_header = EnvoyHeader.build(func(h: int) -> void: country_requested.emit(h), _make_cut_tag_button, func(w: int) -> void: peace_negotiation_requested.emit(w))
	title_col.add_child(_envoy_header)

	var title_rule := UIControlParts.color_rect()
	title_rule.custom_minimum_size = Vector2(0.0, 1.5)
	title_rule.color = UITokensScript.DOSSIER_RULE_STRONG
	title_col.add_child(title_rule)

	# Colored-Pencil Papercut Illustration Stage (no rectangular dark box! Blends into paper)
	_art_clip = UIControlParts.control()
	_art_clip.custom_minimum_size = Vector2(0.0, 134.0)
	_art_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_clip.clip_contents = true
	_art_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_art_clip)

	_art_rect = UIControlParts.texture_rect()
	_art_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_art_material = ShaderMaterial.new()
	_art_material.shader = UIShaders.get_shader(UIShaders.Effect.INK)
	_art_material.set_shader_parameter("bleed", 1.2)
	_art_material.set_shader_parameter("edge", 0.07)
	_art_material.set_shader_parameter("direction", Vector2(0.15, 1.0))
	_art_material.set_shader_parameter("rim", 0.12)
	_art_material.set_shader_parameter("noise_scale", 5.0)
	_art_material.set_shader_parameter("noise_amount", 0.14)
	_art_rect.material = _art_material
	_art_clip.add_child(_art_rect)

	# Feathered wash at the bottom of the illustration so it melts into the parchment
	_wash_rect = UIControlParts.color_rect()
	_wash_rect.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_wash_rect.offset_top = -54.0
	_wash_rect.offset_bottom = 0.0
	_wash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wash_mat := ShaderMaterial.new()
	wash_mat.shader = UIShaders.get_shader(UIShaders.Effect.WASH)
	wash_mat.set_shader_parameter("paper_color", UITokensScript.DOSSIER_PAPER)
	wash_mat.set_shader_parameter("axis", 1)
	wash_mat.set_shader_parameter("strength", 0.96)
	wash_mat.set_shader_parameter("feather", 0.48)
	wash_mat.set_shader_parameter("edge_taper", 0.12)
	_wash_rect.material = wash_mat
	_art_clip.add_child(_wash_rect)

	# 正文以下放进可滚动区：P 社式文本比旧规范长，矮窗口下不能让选项掉出纸面。
	# 纸面本身保持固定高度（_layout_sheet 按视口高度收敛），滚动条只在真的放不下时出现。
	_content_scroll = UIControlParts.scroll_container()
	_content_scroll.name = "ContentScroll"
	_content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_content_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_content_scroll.follow_focus = true
	col.add_child(_content_scroll)

	_content_col = UIControlParts.v_box_container()
	_content_col.name = "ContentCol"
	_content_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_col.add_theme_constant_override("separation", 8)
	_content_scroll.add_child(_content_col)

	# Narrative Story Body in classical serif/brush body font
	_body_label = UIControlParts.label()
	_body_label.name = "BodyLabel"
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.add_theme_font_override("font", UITokensScript.DOSSIER_SERIF)
	_body_label.add_theme_font_size_override("font_size", 17)
	_body_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK)
	_body_label.add_theme_constant_override("line_spacing", 5)
	_content_col.add_child(_body_label)

	# 引语块：左侧一道朱线 + 说话人 + 原话。P 社式事件的「具体的人」就在这里。
	# 不用 StyleBoxFlat 底板，保持档案纸的留白与手绘气质。
	_quote_block = UIControlParts.h_box_container()
	_quote_block.visible = false
	_quote_block.add_theme_constant_override("separation", 10)
	_content_col.add_child(_quote_block)

	var quote_rule := UIControlParts.color_rect()
	quote_rule.custom_minimum_size = Vector2(2.0, 0.0)
	quote_rule.color = Color(UITokensScript.DOSSIER_OXBLOOD.r, UITokensScript.DOSSIER_OXBLOOD.g,
		UITokensScript.DOSSIER_OXBLOOD.b, 0.65)
	_quote_block.add_child(quote_rule)

	var quote_col := UIControlParts.v_box_container()
	quote_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quote_col.add_theme_constant_override("separation", 3)
	_quote_block.add_child(quote_col)

	_quote_speaker_label = UIControlParts.label()
	_quote_speaker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote_speaker_label.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	_quote_speaker_label.add_theme_font_size_override("font_size", 14)
	_quote_speaker_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
	quote_col.add_child(_quote_speaker_label)

	_quote_text_label = UIControlParts.label()
	_quote_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote_text_label.add_theme_font_override("font", UITokensScript.DOSSIER_SERIF)
	_quote_text_label.add_theme_font_size_override("font_size", 16)
	_quote_text_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK_SOFT)
	_quote_text_label.add_theme_constant_override("line_spacing", 4)
	quote_col.add_child(_quote_text_label)

	# Optional on-trigger omen slip (cut-paper strip)
	_trigger_slip = UIControlParts.panel_container()
	_trigger_slip.visible = false
	_trigger_slip.add_theme_stylebox_override("panel", _make_cut_tag_style(Color(0.96, 0.89, 0.74, 0.95)))
	_content_col.add_child(_trigger_slip)

	_trigger_notes_label = UIControlParts.label()
	_trigger_notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_trigger_notes_label.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	_trigger_notes_label.add_theme_font_size_override("font_size", 14)
	_trigger_notes_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
	_trigger_slip.add_child(_trigger_notes_label)

	var mid_rule := UIControlParts.color_rect()
	mid_rule.custom_minimum_size = Vector2(0.0, 1.0)
	mid_rule.color = UITokensScript.DOSSIER_RULE
	_content_col.add_child(mid_rule)

	# Options Stack (each option is a tactile torn-paper decree note)
	_options_vbox = UIControlParts.v_box_container()
	_options_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options_vbox.add_theme_constant_override("separation", 10)
	_content_col.add_child(_options_vbox)

	# Outcome Resolution View (with Cinnabar Red Seal & Torn Note)
	_outcome_panel = UIControlParts.panel_container()
	_outcome_panel.visible = false
	var out_note_style := EraNoteStyle.duplicate() as StyleBoxTexture
	out_note_style.content_margin_left = 22.0
	out_note_style.content_margin_right = 22.0
	out_note_style.content_margin_top = 18.0
	out_note_style.content_margin_bottom = 18.0
	out_note_style.modulate_color = Color(0.99, 0.96, 0.89, 1.0)
	_outcome_panel.add_theme_stylebox_override("panel", out_note_style)
	_content_col.add_child(_outcome_panel)

	var out_hbox := UIControlParts.h_box_container()
	out_hbox.add_theme_constant_override("separation", 16)
	_outcome_panel.add_child(out_hbox)

	_outcome_seal = UIControlParts.texture_rect()
	_outcome_seal.texture = SealBadgeTexture
	_outcome_seal.custom_minimum_size = Vector2(68.0, 68.0)
	_outcome_seal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_outcome_seal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_outcome_seal.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	out_hbox.add_child(_outcome_seal)

	var out_vbox := UIControlParts.v_box_container()
	out_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out_vbox.add_theme_constant_override("separation", 8)
	out_hbox.add_child(out_vbox)

	_outcome_kicker_label = UIControlParts.label()
	_outcome_kicker_label.add_theme_font_override("font", UITokensScript.annual_font("label"))
	_outcome_kicker_label.add_theme_font_size_override("font_size", 14)
	_outcome_kicker_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
	out_vbox.add_child(_outcome_kicker_label)

	_outcome_title_label = UIControlParts.label()
	_outcome_title_label.add_theme_font_override("font", UITokensScript.annual_font("display"))
	_outcome_title_label.add_theme_font_size_override("font_size", 26)
	_outcome_title_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK)
	out_vbox.add_child(_outcome_title_label)

	# 结果段落：谁怎么了。P 社式事件在结算后一定会交代人的下场，而不是只给一串修正。
	_outcome_narrative_label = UIControlParts.label()
	_outcome_narrative_label.visible = false
	_outcome_narrative_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome_narrative_label.add_theme_font_override("font", UITokensScript.DOSSIER_SERIF)
	_outcome_narrative_label.add_theme_font_size_override("font_size", 16)
	_outcome_narrative_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK_SOFT)
	_outcome_narrative_label.add_theme_constant_override("line_spacing", 5)
	out_vbox.add_child(_outcome_narrative_label)

	_outcome_effects_vbox = UIControlParts.v_box_container()
	_outcome_effects_vbox.add_theme_constant_override("separation", 4)
	out_vbox.add_child(_outcome_effects_vbox)

	# 确认按钮固定在纸面底部，不进滚动区：结果再长，玩家也总能一眼看到怎么关掉它。
	_ack_row = UIControlParts.h_box_container()
	_ack_row.alignment = BoxContainer.ALIGNMENT_END
	_ack_row.visible = false
	col.add_child(_ack_row)

	_ack_button = UIControlParts.button()
	_ack_button.text = "确认"
	_ack_button.custom_minimum_size = Vector2(188.0, 38.0)
	_ack_button.theme_type_variation = &"PKSealPrimaryButton"
	_ack_button.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	_ack_button.add_theme_font_size_override("font_size", 15)
	UIAnimationScript.bind_tactile_button(_ack_button)
	_ack_button.pressed.connect(func() -> void:
		outcome_acknowledged.emit()
	)
	_ack_row.add_child(_ack_button)

	_error_label = UIControlParts.label()
	_error_label.visible = false
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	_error_label.add_theme_font_size_override("font_size", 14)
	_error_label.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
	_content_col.add_child(_error_label)


func _make_cut_tag_style(tint: Color = Color.WHITE) -> StyleBoxTexture:
	return ChapterStyle._make_cut_tag_style(tint)


func _make_cut_tag_button(label_text: String) -> Button:
	var btn := UIControlParts.button()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(0.0, 36.0)
	btn.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK)
	btn.add_theme_color_override("font_hover_color", UITokensScript.DOSSIER_OXBLOOD)
	btn.add_theme_color_override("font_pressed_color", UITokensScript.DOSSIER_OXBLOOD)
	btn.add_theme_stylebox_override("normal", _make_cut_tag_style(Color(0.98, 0.94, 0.84, 1.0)))
	btn.add_theme_stylebox_override("hover", _make_cut_tag_style(Color(1.0, 0.97, 0.88, 1.0)))
	btn.add_theme_stylebox_override("pressed", _make_cut_tag_style(Color(0.91, 0.83, 0.68, 1.0)))
	UIAnimationScript.bind_tactile_button(btn)
	return btn


func _make_tag_pill(tag_raw: String) -> Label:
	var lbl := UIControlParts.label()
	var cn := String(TAG_CN_LABELS.get(tag_raw.to_lower(), tag_raw))
	lbl.text = cn
	lbl.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK_SOFT)
	var st := _make_cut_tag_style(Color(0.95, 0.89, 0.76, 0.92))
	st.content_margin_left = 9.0
	st.content_margin_right = 12.0
	st.content_margin_top = 3.0
	st.content_margin_bottom = 3.0
	lbl.add_theme_stylebox_override("normal", st)
	return lbl


func _chapter_emblem_for_tags(tags: Array) -> Texture2D:
	return ChapterStyle._chapter_emblem_for_tags(tags)


static func _safe_string(dict: Dictionary, key: String, fallback: String = "") -> String:
	var value: Variant = dict.get(key, fallback)
	return fallback if value == null else String(value)


static func _safe_bool(dict: Dictionary, key: String, fallback: bool = false) -> bool:
	var value: Variant = dict.get(key, fallback)
	return fallback if value == null else bool(value)


static func _safe_int(dict: Dictionary, key: String, fallback: int = 0) -> int:
	var value: Variant = dict.get(key, fallback)
	return fallback if value == null else int(value)


static func _safe_array(dict: Dictionary, key: String) -> Array:
	var value: Variant = dict.get(key, [])
	return value as Array if value is Array else []


static func _safe_dict(dict: Dictionary, key: String) -> Dictionary:
	var value: Variant = dict.get(key, {})
	return value as Dictionary if value is Dictionary else {}


func present_offer(offer: Dictionary) -> void:
	if _main_sheet == null:
		_build_ui()
	_offer = offer.duplicate(true)
	_offer_open = true
	_showing_outcome = false
	_offer_id = _safe_int(offer, "offer_id", 0)
	_offer_generation = _safe_int(offer, "offer_generation", 1)
	_cell_idx = _safe_int(offer, "cell_idx", -1)

	_title_label.text = _safe_string(offer, "title", "事件")
	_locate_button.visible = _cell_idx >= 0

	# 题头只留日历：第 N 年 · M 月 D 日。地名在标题里，地貌/气温不再上题头。
	var date_text := _safe_string(offer, "date_text", "").strip_edges()
	if date_text.is_empty():
		date_text = WorldClock.date_text_for_day(_safe_int(offer, "day", 1))
	_kicker_label.text = date_text

	for child in _tags_row.get_children():
		child.queue_free()
	var tags: Array = _safe_array(offer, "tags")
	# 分类标签不再上题头：气候/干旱/农业这类信息由标题与正文承担。
	# 只保留 AI 来源纸签，避免与手写事件混淆。
	if _safe_bool(offer, "is_ai_generated", false):
		_tags_row.add_child(_make_tag_pill("AI 生成"))

	_emblem_badge.texture = _chapter_emblem_for_tags(tags)
	EnvoyHeader.apply(_envoy_header, _emblem_badge, _safe_dict(offer, "meta"))
	_body_label.text = _safe_string(offer, "body_text", "").strip_edges()
	_body_label.visible = not _body_label.text.is_empty()

	var speaker_text := _safe_string(offer, "speaker", "").strip_edges()
	var quote_text := _safe_string(offer, "quote_text", "").strip_edges()
	_quote_block.visible = not quote_text.is_empty()
	_quote_speaker_label.text = speaker_text
	_quote_speaker_label.visible = not speaker_text.is_empty()
	_quote_text_label.text = quote_text

	var trig_notes: Array = _safe_array(offer, "on_trigger_summaries")
	if not trig_notes.is_empty():
		_trigger_notes_label.text = "已生效：" + "；".join(PackedStringArray(trig_notes))
		_trigger_slip.visible = true
	else:
		_trigger_slip.visible = false

	_update_illustration(offer)

	_options_vbox.visible = true
	_outcome_panel.visible = false
	_ack_row.visible = false
	_error_label.visible = false

	for child in _options_vbox.get_children():
		child.queue_free()

	var options: Array = _safe_array(offer, "options")
	for i in range(options.size()):
		if not (options[i] is Dictionary):
			continue
		var opt_card := _build_option_card(options[i] as Dictionary, i)
		_options_vbox.add_child(opt_card)

	visible = true
	DialogLayout.exit_locate_mode(self)
	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0
	_layout_sheet()
	_layout_sheet.call_deferred()
	_play_sheet_entrance()


func _build_option_card(opt_dict: Dictionary, index: int) -> PanelContainer:
	var prepared := OptionCard.prepare(opt_dict, _make_cut_tag_button)
	var card: PanelContainer = prepared["card"]
	var choose_btn: Button = prepared["button"]
	var row: HBoxContainer = prepared["row"]
	var normal_paper: StyleBoxTexture = prepared["normal_paper"]
	var hover_paper: StyleBoxTexture = prepared["hover_paper"]
	choose_btn.pressed.connect(func() -> void:
		UIAnimationScript.stamp_confirm(card); preload("res://scripts/ui/ui_audio_feedback.gd").play_for(choose_btn, &"confirm")
		option_selected.emit(_offer_id, _offer_generation, index))
	choose_btn.mouse_entered.connect(func() -> void:
		card.add_theme_stylebox_override("panel", hover_paper)
	)
	choose_btn.mouse_exited.connect(func() -> void:
		card.add_theme_stylebox_override("panel", normal_paper)
	)
	row.add_child(choose_btn)
	DialogLayout.bind_whole_card_tap(card, choose_btn, normal_paper, hover_paper)
	return card


func _update_illustration(offer: Dictionary) -> void:
	var img_path := _safe_string(offer, "image_path", "").strip_edges()
	if not img_path.is_empty():
		var cached_tex := NarrativeAiClientScript.load_cached_texture(img_path)
		if cached_tex != null:
			set_illustration_texture(cached_tex)
			return
		elif ResourceLoader.exists(img_path):
			var res_tex := load(img_path) as Texture2D
			if res_tex != null:
				set_illustration_texture(res_tex)
				return

	# Use the project's authentic colored-pencil papercut era illustrations!
	var era_idx := clampi(_safe_int(offer, "era_index", 1), 0, EraArt.ERA_IDS.size() - 1)
	var tags: Array = _safe_array(offer, "tags")
	if tags.has("ocean") or tags.has("maritime"):
		era_idx = 4 # exploration maritime cutout
	elif tags.has("industry") or tags.has("prospecting") or tags.has("extractive"):
		era_idx = 2 # kingdom/workshop cutout
	elif tags.has("climate") or tags.has("drought") or tags.has("agriculture"):
		era_idx = 1 # agrarian cutout
	_art_rect.texture = EraArt.texture(era_idx)


func set_illustration_texture(tex: Texture2D) -> void:
	if _art_rect != null and tex != null:
		_art_rect.texture = tex


func show_outcome(resolution: Dictionary) -> void:
	var record: Dictionary = resolution.get("record", {})
	if not is_offer_open():
		present_offer(record)
	_showing_outcome = true
	_options_vbox.visible = false
	_error_label.visible = false
	_outcome_panel.visible = true
	_ack_row.visible = true
	# 结算页让正文与引语退场：把版面留给「谁怎么了」和效果行，长正文不再挤压结果。
	_body_label.visible = false
	_quote_block.visible = false

	var outcome: Dictionary = resolution.get("outcome", {})
	var prob_pct := int(outcome.get("probability_percent", record.get("outcome_probability_percent", 100)))
	var out_title := String(outcome.get("outcome_title", record.get("outcome_title", "已执行")))
	# 概率分支才需要标出命中比例；确定结果没有额外信息。
	_outcome_kicker_label.visible = prob_pct < 100
	_outcome_kicker_label.text = "概率 %d%%" % prob_pct
	_outcome_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome_title_label.text = out_title

	var outcome_text := String(outcome.get("outcome_narrative", record.get(
		"outcome_narrative", ""))).strip_edges()
	_outcome_narrative_label.text = outcome_text
	_outcome_narrative_label.visible = not outcome_text.is_empty()

	for child in _outcome_effects_vbox.get_children():
		child.queue_free()

	var summaries: PackedStringArray = PackedStringArray(
		resolution.get("applied_summaries", record.get("applied_effects_summary", []))
	)
	var outcome_color := UITokensScript.DOSSIER_OXBLOOD if bool(outcome.get("costly", false)) else UITokensScript.DOSSIER_VERDIGRIS
	for line in summaries:
		var chip := UIControlParts.label()
		chip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		chip.text = String(line)
		chip.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
		chip.add_theme_font_size_override("font_size", 14)
		chip.add_theme_color_override("font_color", outcome_color)
		_outcome_effects_vbox.add_child(chip)

	var crisis_results: Array = record.get("crisis_results", [])
	if not crisis_results.is_empty():
		var crisis_header := UIControlParts.label()
		crisis_header.text = "危机逐城结算"
		crisis_header.add_theme_font_override("font", UITokensScript.dossier_font("sans_strong"))
		crisis_header.add_theme_font_size_override("font_size", 14)
		crisis_header.add_theme_color_override("font_color", UITokensScript.DOSSIER_OXBLOOD)
		_outcome_effects_vbox.add_child(crisis_header)
		var action_names := {2: "平叛", 4: "招安", 5: "弃城"}
		for crisis_result in crisis_results:
			if not (crisis_result is Dictionary):
				continue
			var item := crisis_result as Dictionary
			var settlement_name := String(item.get("settlement_name", "边地"))
			var action_name := String(action_names.get(int(item.get("action", -1)), "政策"))
			var crisis_outcome_text := "成功" if bool(item.get("success", false)) else "失败"
			if bool(item.get("independence_pending", false)):
				crisis_outcome_text += "，即将独立"
			var stage := int(item.get("resulting_stage", 0))
			var result_line := UIControlParts.label()
			result_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			result_line.text = "· %s · %s：%s（阶段 %d）" % [settlement_name, action_name, crisis_outcome_text, stage]
			result_line.add_theme_font_override("font", UITokensScript.dossier_font("sans"))
			result_line.add_theme_font_size_override("font_size", 14)
			result_line.add_theme_color_override("font_color", UITokensScript.DOSSIER_INK_SOFT)
			_outcome_effects_vbox.add_child(result_line)

	if _content_scroll != null:
		_content_scroll.scroll_vertical = 0
	if _ack_button != null and not preload("res://scripts/ui/touch_ui.gd").is_touch():
		_ack_button.call_deferred("grab_focus")
	_layout_sheet.call_deferred()


func _layout_sheet() -> void:
	if _main_sheet == null:
		return
	DialogLayout.apply_sheet_bounds(self)
	_fit_after_layout()


func _fit_after_layout() -> void:
	if not is_inside_tree():
		return
	var timer := get_tree().create_timer(0.06)
	timer.timeout.connect(_fit_content_scroll, CONNECT_ONE_SHOT)


func _fit_content_scroll() -> void:
	DialogLayout.fit_content_scroll(self)


func _play_sheet_entrance() -> void:
	if _sheet_wrap == null or UIAnimationScript.reduced_motion():
		return
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	_sheet_wrap.modulate.a = 0.0
	_sheet_wrap.scale = Vector2(0.97, 0.94)
	_sheet_wrap.rotation = deg_to_rad(-0.8)
	_art_material.set_shader_parameter("bleed", 0.15)
	_open_tween = create_tween().set_parallel(true)
	_open_tween.tween_property(_sheet_wrap, "modulate:a", 1.0, 0.16)
	_open_tween.tween_property(_sheet_wrap, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_open_tween.tween_property(_sheet_wrap, "rotation", 0.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_open_tween.tween_method(func(v: float) -> void:
		_art_material.set_shader_parameter("bleed", v), 0.15, 1.2, 0.42
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func show_error(message: String) -> void:
	if _main_sheet == null:
		_build_ui()
	_error_label.text = message
	_error_label.visible = not message.is_empty()


func close_offer() -> void:
	DialogLayout.exit_locate_mode(self)
	_offer_open = false
	_showing_outcome = false
	_offer.clear()
	visible = false
	if _ack_row != null:
		_ack_row.visible = false


func is_offer_open() -> bool:
	return _offer_open and visible
