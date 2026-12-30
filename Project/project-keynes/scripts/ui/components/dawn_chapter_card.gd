extends Button
class_name DawnChapterCard

var chapter_index: int = 0
var chapter_key: String = ""
var _has_checkpoint: bool = false

var _badge_label: Label
var _status_label: Label
var _title_label: Label
var _subtitle_label: Label


func _ready() -> void:
	_cache_nodes()
	toggled.connect(func(_pressed: bool) -> void: _refresh_visual())
	mouse_entered.connect(_refresh_visual)
	mouse_exited.connect(_refresh_visual)
	UIAnimation.bind_tactile_button(self, get_node_or_null("Margin") as Control, 0.0)
	_refresh_visual()


func _cache_nodes() -> void:
	if _badge_label == null:
		_badge_label = get_node_or_null("Margin/VBox/TopRow/ChapterBadge") as Label
	if _status_label == null:
		_status_label = get_node_or_null("Margin/VBox/TopRow/StatusBadge") as Label
	if _title_label == null:
		_title_label = get_node_or_null("Margin/VBox/TitleLabel") as Label
	if _subtitle_label == null:
		_subtitle_label = get_node_or_null("Margin/VBox/SubtitleLabel") as Label


func configure(p_index: int, p_key: String, p_badge: String, p_title: String,
		p_subtitle: String, p_has_checkpoint: bool) -> void:
	chapter_index = p_index
	chapter_key = p_key
	_has_checkpoint = p_has_checkpoint
	_cache_nodes()
	tooltip_text = "%s · %s" % [p_badge, p_title]
	if _badge_label != null:
		_badge_label.text = p_badge
	if _status_label != null:
		_status_label.text = "章首" if p_has_checkpoint else ""
	if _title_label != null:
		_title_label.text = p_title
	_refresh_visual()


func title_label() -> Label:
	_cache_nodes()
	return _title_label


func _refresh_visual() -> void:
	_cache_nodes()
	if _title_label != null:
		_title_label.add_theme_color_override(
			"font_color",
			UITokens.DOSSIER_OXBLOOD if button_pressed else UITokens.DOSSIER_INK
		)
	if _badge_label != null:
		_badge_label.add_theme_color_override(
			"font_color",
			UITokens.DOSSIER_OXBLOOD if button_pressed else UITokens.DOSSIER_INK_MUTED
		)
	if _status_label != null:
		_status_label.add_theme_color_override(
			"font_color",
			UITokens.DOSSIER_OXBLOOD if _has_checkpoint else UITokens.DOSSIER_INK_MUTED
		)
