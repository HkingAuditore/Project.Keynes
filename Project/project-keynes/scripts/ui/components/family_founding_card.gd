extends PanelContainer
class_name FamilyFoundingCard

const CardSummary = preload("res://scripts/ui/components/family_founding_card_summary.gd")
const CardStage = preload("res://scripts/ui/components/family_founding_card_stage.gd")
const FoundingFx = preload("res://scripts/ui/components/family_founding_fx.gd")
const FamilyBuffCopyScript = preload("res://scripts/family/family_buff_copy.gd")
const IconScene = preload("res://scenes/ui/icon_badge.tscn")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")

signal selected()
signal details_requested()
signal hover_state_changed(hovered: bool)

@onready var _margin: MarginContainer = $Margin
@onready var _icon: IconBadge = %Icon
@onready var _title: Label = %Title
@onready var _origin: Label = %Origin
@onready var _population: Label = %Population
@onready var _population_icon: IconBadge = %PopulationIcon
@onready var _trait_icon: IconBadge = %TraitIcon
@onready var _effect_kicker_icon: IconBadge = %EffectKickerIcon
@onready var _trait_summary: Label = %TraitSummary
@onready var _trait_badges: BadgeRow = get_node_or_null("%TraitBadges") as BadgeRow
@onready var _effect_preview: RichTextLabel = %EffectPreview
@onready var _tier_strip: Label = get_node_or_null("%TierStrip") as Label
@onready var _meta: Label = %Meta
@onready var _badges: BadgeRow = %Badges
@onready var _details_toggle: Button = %DetailsToggle
@onready var _choose: Button = %Choose

var _candidate := {}
var _candidate_empty := true
var _card_index := 0
var _lineage_accent := UITokens.DOSSIER_OXBLOOD
var _details_expanded := false
var _compact := false
var _bold_font: FontVariation
var _accent_backdrop: FoundingFx.CardAccentBackdrop
var _effects_layer: Control
var _sheen_clip: Control
var _sheen: FoundingFx.SheenSweep
var _card_back: PanelContainer
var _confirm_seal: FoundingFx.ConfirmationSeal
var _stage_tween: Tween
var _hover_tween: Tween
var _sheen_tween: Tween
var _stage_locked := false
var _is_hovered := false


func _ready() -> void:
	_bold_font = UITokens.font_with_weight(760)
	_bold_font.variation_embolden = 0.6
	CardStage.install_chrome(self)
	_style_copy(_effect_preview)
	%Population.tooltip_text = "初始家族人口"
	%TraitSummary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%EffectPreview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	%Meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_population_icon.set_semantic(&"family.metric.population", UITokens.DOSSIER_OXBLOOD)
	_trait_icon.set_semantic(&"family.workspace.preferences", UITokens.DOSSIER_OXBLOOD)
	_effect_kicker_icon.set_semantic(&"family.workspace.effects", UITokens.DOSSIER_VERDIGRIS)
	_choose.pressed.connect(func() -> void: selected.emit())
	_details_toggle.pressed.connect(func() -> void: details_requested.emit())
	_apply_details_toggle_label(false)
	for button in [_details_toggle, _choose]:
		button.focus_entered.connect(func() -> void: _on_card_focus_changed(true))
		button.focus_exited.connect(func() -> void: _on_card_focus_changed(false))
		button.mouse_entered.connect(func() -> void: _set_hovered(true))
		button.mouse_exited.connect(_sync_hover_from_pointer)
		UIAnimation.bind_hover_glow(button)
	mouse_entered.connect(func() -> void: _set_hovered(true))
	mouse_exited.connect(_sync_hover_from_pointer)
	resized.connect(_on_card_resized)
	_details_toggle.add_theme_color_override("font_focus_color", UITokens.ARCHIVE_INK)
	_apply_readability_overrides()


func _on_card_resized() -> void:
	CardStage.layout_chrome(self)


func _apply_details_toggle_label(expanded: bool) -> void:
	_details_toggle.text = "收起" if expanded else "详情"
	var icon_key := &"action.close" if expanded else &"action.chevron_down"
	_details_toggle.icon = IconCatalog.texture_for_key(icon_key)
	_details_toggle.add_theme_constant_override("icon_max_width", 14)
	_details_toggle.tooltip_text = "收起底部家族档案" if expanded else "在下方展开完整家族档案"


func _apply_readability_overrides() -> void:
	_title.add_theme_color_override("font_color", UITokens.ARCHIVE_INK)
	_origin.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
	_population.add_theme_color_override("font_color", UITokens.ARCHIVE_OXBLOOD)
	_trait_summary.add_theme_color_override("font_color", UITokens.ARCHIVE_INK)
	_effect_preview.add_theme_color_override("default_color", UITokens.ARCHIVE_INK_MUTED)
	_meta.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
	if _tier_strip != null:
		_tier_strip.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)


func _set_hovered(hovered: bool) -> void:
	if hovered and TouchUI.is_touch():
		return
	if _is_hovered == hovered:
		return
	_is_hovered = hovered
	_update_highlight(hovered)
	if not _candidate_empty:
		hover_state_changed.emit(hovered)


func _sync_hover_from_pointer() -> void:
	if not is_inside_tree():
		_set_hovered(false)
		return
	var inside := Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position())
	_set_hovered(inside)


func _on_card_focus_changed(focused: bool) -> void:
	_update_highlight(focused or _is_hovered)


func _update_highlight(hovered: bool) -> void:
	CardStage.update_highlight(self, hovered)


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	if _margin != null:
		var h_pad := 9 if compact else 11
		var v_pad := 9 if compact else 11
		_margin.add_theme_constant_override("margin_left", h_pad)
		_margin.add_theme_constant_override("margin_right", h_pad)
		_margin.add_theme_constant_override("margin_top", v_pad)
		_margin.add_theme_constant_override("margin_bottom", 8 if compact else 10)
	_title.add_theme_font_size_override("font_size", 18 if compact else 20)
	_population.add_theme_font_size_override("font_size", 20 if compact else 22)
	_effect_preview.add_theme_font_size_override("normal_font_size", 14 if compact else 15)
	_effect_preview.add_theme_font_size_override("bold_font_size", 14 if compact else 15)
	_details_toggle.custom_minimum_size = Vector2(58.0, 36.0) if compact else Vector2(68.0, 36.0)
	_details_toggle.add_theme_font_size_override("font_size", 15)
	_choose.custom_minimum_size = Vector2(96.0, 36.0) if compact else Vector2(116.0, 36.0)
	_choose.add_theme_font_size_override("font_size", 15 if compact else 16)
	if _trait_badges != null:
		_trait_badges.max_badge_width = 148.0 if compact else 180.0


func set_stage_dimmed(dimmed: bool) -> void:
	CardStage.set_stage_dimmed(self, dimmed)


func prepare_deal_reveal() -> void:
	CardStage.prepare_deal_reveal(self)


func play_deal_reveal(delay: float, index: int) -> void:
	CardStage.play_deal_reveal(self, delay, index)


func play_sheen() -> void:
	CardStage.play_sheen(self)


func play_confirm_stamp(stamp_text: String = "立族") -> void:
	CardStage.play_confirm_stamp(self, stamp_text)


func play_fold_away() -> void:
	CardStage.play_fold_away(self)


func reset_stage_motion() -> void:
	CardStage.reset_motion(self)


func set_candidate(candidate: Dictionary, card_index: int = 0) -> void:
	_card_index = card_index
	_candidate = candidate.duplicate(true)
	_candidate_empty = candidate.is_empty()
	reset_stage_motion()
	set_details_expanded(false, false)
	_lineage_accent = FoundingFx.lineage_accent(candidate, card_index) \
		if not _candidate_empty else UITokens.DOSSIER_UMBER
	if _accent_backdrop != null:
		_accent_backdrop.visible = not _candidate_empty
		_accent_backdrop.configure(_lineage_accent, card_index)
	_icon.set_semantic(FoundingFx.lineage_crest_icon(candidate) if not _candidate_empty else &"family.house",
		_lineage_accent if not _candidate_empty else UITokens.DOSSIER_INK_MUTED)
	if _candidate_empty:
		_title.text = "无候选"
		_origin.text = "可扶持家族：无"
		_population.text = ""
		_trait_summary.text = ""
		if _trait_badges != null:
			_trait_badges.visible = false
		_effect_preview.text = ""
		if _tier_strip != null:
			_tier_strip.visible = false
		_meta.text = ""
		_badges.visible = false
		_choose.disabled = true
		_details_toggle.disabled = true
		_update_highlight(false)
		return

	_title.text = String(candidate.get("family_name", "未命名家族"))
	_origin.text = _origin_text(candidate)
	_origin.tooltip_text = _origin.text
	_population.text = UITokens.format_compact_number_cn(
		float(candidate.get("founders", 0)), 0)
	_population.tooltip_text = "初始家族人口"
	_trait_summary.text = _trait_names_text(candidate)
	if _trait_badges != null:
		var t_badges := CardSummary._trait_badges(self, candidate)
		_trait_badges.visible = not t_badges.is_empty()
		if _trait_badges.visible:
			_trait_badges.set_badges(t_badges)
		_trait_summary.visible = not _trait_badges.visible
	_effect_preview.text = _effect_summary_bbcode(candidate, true)
	if _tier_strip != null:
		var tier_text := CardSummary._effect_tier_strip(self, candidate)
		_tier_strip.text = tier_text
		_tier_strip.visible = not tier_text.is_empty()
	_meta.text = _meta_text(candidate)
	var meta_badges := _meta_badges(candidate)
	_badges.visible = not meta_badges.is_empty()
	if _badges.visible:
		_badges.set_badges(meta_badges)
	_choose.disabled = _candidate_empty
	_details_toggle.disabled = _candidate_empty
	_choose.text = String(candidate.get("choice_label", "扶持此家族"))
	_choose.tooltip_text = String(candidate.get("choice_tooltip",
		"扶持「%s」在本地立族，其余两户将不再出现。" % _title.text))
	_update_highlight(false)


func candidate_data() -> Dictionary:
	return _candidate


func _origin_text(candidate: Dictionary) -> String:
	return CardSummary._origin_text(self, candidate)


func _trait_names_text(candidate: Dictionary) -> String:
	return CardSummary._trait_names_text(self, candidate)


func _effect_short_text(candidate: Dictionary) -> String:
	return CardSummary._effect_short_text(self, candidate)


func _current_effect_body(candidate: Dictionary) -> String:
	return CardSummary._current_effect_body(self, candidate)


func _meta_text(candidate: Dictionary) -> String:
	return CardSummary._meta_text(self, candidate)


func _meta_badges(candidate: Dictionary) -> Array:
	return CardSummary._meta_badges(self, candidate)


func _candidate_cash(candidate: Dictionary) -> float:
	return CardSummary._candidate_cash(self, candidate)


func _effect_summary_bbcode(candidate: Dictionary, compact: bool) -> String:
	var effect_items: Array = candidate.get("effect_items", [])
	if effect_items.size() >= 2:
		var lines := PackedStringArray()
		var level := maxi(1, int(candidate.get("prestige_level", 1)))
		for raw in effect_items:
			if not raw is Dictionary:
				continue
			var item: Dictionary = raw
			var ename := String(item.get("display_name", "")).strip_edges()
			var edesc := CardSummary._effect_item_short_text(item, level, 30 if compact else 56)
			var econd := CardSummary._effect_item_condition(item, level)
			var s_name := "[b]%s[/b]" % _escape_copy(ename) if not ename.is_empty() else ""
			var s_copy := _emphasize(edesc)
			if not econd.is_empty():
				# 有触发条件的效果：条件短语占原来效果名的位置，不额外占行。
				lines.append(_condition_line_bbcode(econd, s_copy))
			elif not s_name.is_empty() and not s_copy.is_empty():
				lines.append("%s  [color=#%s]·[/color]  %s" % [
					s_name, UITokens.DOSSIER_BRASS.to_html(false), s_copy])
			elif not s_name.is_empty():
				lines.append(s_name)
			elif not s_copy.is_empty():
				lines.append(s_copy)
		if not lines.is_empty():
			return "\n".join(lines)
	var effect_name := String(candidate.get("effect_display_name", "")).strip_edges()
	var description := _effect_short_text(candidate) if compact \
		else _current_effect_description(candidate)
	if effect_name.is_empty() and description.is_empty():
		return "[color=#%s]独特效果：无[/color]" % UITokens.ARCHIVE_INK_MUTED.to_html(false)
	var safe_name := "[b]%s[/b]" % _escape_copy(effect_name) if not effect_name.is_empty() else ""
	var safe_copy := _emphasize(description)
	var condition := CardSummary._candidate_effect_condition(candidate)
	if not condition.is_empty():
		return _condition_line_bbcode(condition, safe_copy)
	if safe_name.is_empty():
		return safe_copy
	if safe_copy.is_empty():
		return safe_name
	if compact:
		return "%s  [color=#%s]·[/color]  %s" % [
			safe_name, UITokens.DOSSIER_BRASS.to_html(false), safe_copy]
	return "%s\n%s" % [safe_name, safe_copy]


## 触发条件短语沿用「效果名 · 正文」的版式：青绿加粗代替黑色加粗的效果名，
## 不加底色块、不另起一行，窄卡片里上下左右都不多占空间。
func _condition_line_bbcode(condition: String, copy: String) -> String:
	var label := "[color=#%s][b]%s[/b][/color]" % [
		UITokens.DOSSIER_VERDIGRIS.to_html(false), _escape_copy(condition)]
	if copy.is_empty():
		return label
	return "%s  [color=#%s]·[/color]  %s" % [label, UITokens.DOSSIER_BRASS.to_html(false), copy]


func _current_effect_description(candidate: Dictionary) -> String:
	var tiers: PackedStringArray = candidate.get("effect_prestige_descriptions", PackedStringArray())
	var level := maxi(1, int(candidate.get("prestige_level", 1)))
	if not tiers.is_empty():
		var statement := String(FamilyBuffCopyScript.statement_for_prestige(tiers, level)).strip_edges()
		if not statement.is_empty():
			return statement
	var raw := String(candidate.get("effect_description", "")).strip_edges()
	if raw.is_empty():
		raw = FamilyBuffCopyScript.founding_effect_preview(tiers,
			String(candidate.get("effect_full_description", "")))
	if raw.begins_with("当前未达威望"):
		return ""
	var label_end := raw.find("：")
	if raw.begins_with("威望") and label_end >= 0:
		raw = raw.substr(label_end + 1)
	return raw


func _style_copy(copy: RichTextLabel) -> void:
	copy.bbcode_enabled = true
	copy.fit_content = true
	copy.scroll_active = false
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_font_override("normal_font", UITokens.dossier_font("sans"))
	copy.add_theme_font_override("bold_font", _bold_font)
	copy.add_theme_font_size_override("normal_font_size", UITokens.FONT_BODY)
	copy.add_theme_font_size_override("bold_font_size", UITokens.FONT_BODY)
	copy.add_theme_color_override("default_color", UITokens.DOSSIER_INK_SOFT)


func _escape_copy(value: String) -> String:
	return value.replace("[", "[lb]")


func _emphasize(value: String) -> String:
	var safe := _escape_copy(value)
	var regex := RegEx.new()
	regex.compile("[+-]?[0-9]+(?:\\.[0-9]+)?%?")
	var matches := regex.search_all(safe)
	for index in range(matches.size() - 1, -1, -1):
		var found := matches[index]
		var highlighted := "[b][color=#%s]%s[/color][/b]" % [
			UITokens.DOSSIER_OXBLOOD.to_html(false), found.get_string()]
		safe = safe.substr(0, found.get_start()) + highlighted + safe.substr(found.get_end())
	return safe


func _prestige_roman(level: int) -> String:
	return ["—", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"][clampi(level, 0, 5)]


func set_details_expanded(expanded: bool, _animate: bool = true) -> void:
	_details_expanded = expanded and not _candidate_empty
	_details_toggle.set_pressed_no_signal(_details_expanded)
	_apply_details_toggle_label(_details_expanded)
	_details_toggle.add_theme_color_override("font_focus_color",
		UITokens.ARCHIVE_PAPER_LIGHT if _details_expanded else UITokens.ARCHIVE_INK)
	_update_highlight(_is_hovered)


func set_stage_stretch(stretch: bool) -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL if stretch else Control.SIZE_SHRINK_BEGIN
	var spacer := get_node_or_null("Margin/Column/CardFooterSpacer") as Control
	if spacer != null:
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL if stretch else Control.SIZE_SHRINK_BEGIN


func candidate_empty() -> bool:
	return _candidate_empty


func lineage_accent() -> Color:
	return _lineage_accent


func choose_button() -> Button:
	return _choose


func details_button() -> Button:
	return _details_toggle


func is_details_expanded() -> bool:
	return _details_expanded


func hide_dossier_popup() -> void:
	pass
