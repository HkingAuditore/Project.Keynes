extends RefCounted

static func deck(_command_card: Control, _order_draft: Control) -> void:
	if _command_card != null:
		var card_style := StyleBoxFlat.new()
		card_style.bg_color = Color(0.955, 0.915, 0.825, 0.72)
		card_style.border_color = Color(UITokens.DOSSIER_RULE, 0.55)
		card_style.set_border_width_all(1)
		card_style.set_corner_radius_all(5)
		card_style.content_margin_left = 8
		card_style.content_margin_right = 8
		card_style.content_margin_top = 7
		card_style.content_margin_bottom = 7
		_command_card.add_theme_stylebox_override("panel", card_style)
	if _order_draft != null:
		var draft_style := StyleBoxFlat.new()
		draft_style.bg_color = Color(0.975, 0.935, 0.835, 0.94)
		draft_style.border_color = Color(UITokens.DOSSIER_BRASS, 0.85)
		draft_style.set_border_width_all(1)
		draft_style.border_width_left = 3
		draft_style.set_corner_radius_all(5)
		draft_style.content_margin_left = 10
		draft_style.content_margin_right = 9
		draft_style.content_margin_top = 8
		draft_style.content_margin_bottom = 8
		_order_draft.add_theme_stylebox_override("panel", draft_style)


static func command_button(button: BaseButton, primary: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.91, 0.83, 0.67, 0.95) if primary else Color(0.965, 0.93, 0.855, 0.92)
	normal.border_color = Color(UITokens.DOSSIER_BRASS, 0.9) if primary else Color(UITokens.DOSSIER_RULE, 0.65)
	normal.set_border_width_all(1)
	normal.border_width_bottom = 2
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 9
	normal.content_margin_right = 9
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.94, 0.86, 0.70, 1.0) if primary else Color(0.985, 0.955, 0.885, 1.0)
	hover.border_color = UITokens.DOSSIER_BRASS
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.89, 0.78, 0.64, 1.0)
	pressed.border_color = UITokens.DOSSIER_OXBLOOD
	pressed.border_width_bottom = 2
	var focus := hover.duplicate() as StyleBoxFlat
	focus.border_color = UITokens.DOSSIER_BRASS
	focus.set_border_width_all(2)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.91, 0.88, 0.81, 0.55)
	disabled.border_color = Color(UITokens.DOSSIER_RULE, 0.35)
	disabled.border_width_bottom = 1
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_focus_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_hover_pressed_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_disabled_color", Color(UITokens.DOSSIER_INK_MUTED, 0.58))


static func radius_chip(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.96, 0.925, 0.85, 0.92)
	normal.border_color = Color(UITokens.DOSSIER_RULE, 0.65)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 4
	normal.content_margin_right = 4
	normal.content_margin_top = 3
	normal.content_margin_bottom = 3
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.985, 0.955, 0.885, 1.0)
	hover.border_color = UITokens.DOSSIER_BRASS
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = UITokens.DOSSIER_OXBLOOD
	pressed.border_color = UITokens.DOSSIER_OXBLOOD
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_PAPER)
	button.add_theme_color_override("font_hover_pressed_color", UITokens.DOSSIER_PAPER)
