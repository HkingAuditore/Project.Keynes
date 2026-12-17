extends PanelContainer
class_name FamilyFoundingCard

const BuildCopy = preload("res://scripts/family/family_build_copy.gd")
const Crest = preload("res://scripts/ui/components/family_crest.gd")
const Dossier = preload("res://scripts/ui/components/family_founding_dossier_content.gd")
@onready var _scene_art: TextureRect = $Margin/Column/HouseLandscape
@onready var _crest := Crest.new()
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
	$Margin/Column/Top.add_child(_crest)
	$Margin/Column/Top.move_child(_crest, 0)
	_icon.hide()
	var summary := $Margin/Column/Summary
	summary.move_child(_effect_kicker_icon, 0)
	summary.move_child($Margin/Column/Summary/EffectColumn, 1)
	_trait_summary.mouse_filter = MOUSE_FILTER_PASS
	CardStage.install_chrome(self)
	_style_copy(_effect_preview)
	%Population.tooltip_text = "初始家族人口"
	%TraitSummary.mouse_filter = Control.MOUSE_FILTER_PASS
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
	if not _trait_summary.tooltip_text.is_empty():
		_details_toggle.tooltip_text += "\n" + _trait_summary.tooltip_text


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
	_tier_strip.text = ""
	_tier_strip.tooltip_text = ""
	_candidate_empty = candidate.is_empty()
	reset_stage_motion()
	set_details_expanded(false, false)
	_lineage_accent = FoundingFx.lineage_accent(candidate, card_index) \
		if not _candidate_empty else UITokens.DOSSIER_UMBER
	_scene_art.visible = not _candidate_empty
	_crest.visible = not _candidate_empty
	if not _candidate_empty:
		var key := String(candidate.get("effect_key", ""))
		var theme_id := BuildCopy.theme_index(key)
		var id := BuildCopy.identity(candidate)
		if theme_id < 0: theme_id = id % 7
		_lineage_accent = BuildCopy.COLORS[theme_id]
		_scene_art.texture = load(Crest.ROOT + "scene_%02d.webp" % [theme_id * 2 + ((id >> 8) % 2)])
		_crest.configure(candidate)
	if _accent_backdrop != null:
		_accent_backdrop.visible = not _candidate_empty
		_accent_backdrop.configure(_lineage_accent, int(candidate.get("prestige_level", 0)))
	_icon.set_semantic(FoundingFx.lineage_crest_icon(candidate) if not _candidate_empty else &"family.house",
		_lineage_accent if not _candidate_empty else UITokens.DOSSIER_INK_MUTED)
	if _candidate_empty:
		_title.text = "无候选"
		_origin.text = "可扶持家族：无"
		_population.text = ""
		_trait_summary.text = ""
		_trait_summary.tooltip_text = ""
		_apply_details_toggle_label(false)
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
	var traits := PackedStringArray()
	var full := PackedStringArray()
	for item: Dictionary in Dossier.resolve_traits(candidate):
		var name_text := String(item.get("name", ""))
		full.append(name_text + "  " + BuildCopy.trait_text(item))
		traits.append(name_text)
	var effects := Dossier._resolve_effect_items(candidate)
	var shown := mini(traits.size(), 3)
	var names := traits.slice(0, shown)
	var remainder := "  +%d" % (traits.size() - shown) if traits.size() > shown else ""
	_trait_summary.text = " · ".join(names) + remainder
	if shown > 0 and effects.size() < 2 and full[0].length() <= 32 and full[0].strip_edges() != names[0]:
		_trait_summary.text = full[0]
		if shown > 1: _trait_summary.text += "\n" + " · ".join(names.slice(1)) + remainder
	_trait_summary.tooltip_text = "\n".join(full)
	_trait_summary.visible = true
	_trait_summary.add_theme_font_size_override("font_size", 14)
	_trait_badges.hide()
	_apply_details_toggle_label(_details_expanded)
	_effect_preview.text = _effect_summary_bbcode(candidate, true)
	_tier_strip.visible = false
	if effects.size() == 1:
		var level := clampi(int(candidate.get("prestige_level", 0)), 1, BuildCopy.ROMAN.size())
		var tiers: PackedStringArray = effects[0].get("prestige_descriptions", PackedStringArray())
		if level < mini(tiers.size(), BuildCopy.ROMAN.size()):
			var current := BuildCopy.effect_text(effects[0], level)
			var following := BuildCopy.effect_text(effects[0], level + 1)
			if not current.is_empty() and not following.is_empty() and current != following:
				var start: String = BuildCopy.ROMAN[level - 1]
				var end: String = BuildCopy.ROMAN[level]
				_tier_strip.text = "威望 %s  →  %s   档位对比" % [start, end]
				_tier_strip.tooltip_text = "%s档  %s\n%s档  %s" % [start, current, end, following]
				_tier_strip.mouse_filter = MOUSE_FILTER_PASS
				_tier_strip.visible = true
	_meta.text = _meta_text(candidate)
	var meta_badges := _meta_badges(candidate)
	_badges.visible = not meta_badges.is_empty()
	if _badges.visible:
		_badges.max_badge_width = 180.0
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


func _meta_text(candidate: Dictionary) -> String:
	return CardSummary._meta_text(self, candidate)


func _meta_badges(candidate: Dictionary) -> Array:
	return CardSummary._meta_badges(self, candidate)


func trim_art(overflow: float) -> void:
	set_art_height(maxf(48.0, _scene_art.custom_minimum_size.y - overflow))


func set_art_height(height: float) -> void:
	_scene_art.custom_minimum_size.y = height
	_tier_strip.visible = height >= 135 and not _tier_strip.tooltip_text.is_empty() and not _candidate_empty and _candidate.get("effect_items", []).size() < 2


func _effect_summary_bbcode(candidate: Dictionary, _compact: bool) -> String:
	var lines := PackedStringArray()
	var prestige := int(candidate.get("prestige_level", 0))
	var level := clampi(prestige, 1, BuildCopy.ROMAN.size())
	for item: Dictionary in Dossier._resolve_effect_items(candidate):
		var name_text := _escape_copy(String(item.get("display_name", "")))
		var tiers: PackedStringArray = item.get("prestige_descriptions", PackedStringArray())
		var body := BuildCopy.effect_text(item, level)
		var badge := ""
		if level <= tiers.size() and not body.is_empty():
			var caption: String = "Ⅰ档预览" if prestige <= 0 else BuildCopy.ROMAN[level - 1] + "档"
			badge = "  [font_size=13][color=#76512d]%s[/color][/font_size]" % caption
		lines.append("[font_size=19][b][color=#%s]%s[/color][/b][/font_size]%s\n%s" % [
			_lineage_accent.to_html(false), name_text, badge, _emphasize(body)])
	return "\n".join(lines) if not lines.is_empty() else "独特效果：无"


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
