extends SceneTree

## 验证真实常规/粗体字面与完整中文字库，避免正文退回极细字或系统字体。
func _init() -> void:
	var sample := "Hamburgefontsiv 0123456789"
	var regular := UITokens.font_with_weight(500)
	var strong := UITokens.font_with_weight(800)
	var regular_width := regular.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20).x
	var strong_width := strong.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20).x
	if strong_width <= regular_width:
		push_error("[ui-font-readability] font weight has no measurable effect on glyph metrics")
		quit(1)
		return
	for path in ["player_session_theme", "family_workspace_theme", "menu_atlas_theme"]:
		var theme := load("res://assets/themes/%s.tres" % path) as Theme
		var body := theme.default_font
		if not body.get_font_name().contains("Swei"):
			push_error("[ui-font-readability] %s body is not Swei" % path)
			quit(1)
			return
	for character in "国家科技人口财政黏土铝钨镍％0123456789":
		if not UITokens.UI_FONT.has_char(character.unicode_at(0)):
			push_error("[ui-font-readability] missing body glyph: %s" % character)
			quit(1)
			return
	if not UITokens.UI_DISPLAY_FONT.get_font_name().contains("Muyao"):
		push_error("[ui-font-readability] display font is not Muyao")
		quit(1)
		return
	for kind in ["serif", "hand"]:
		var hand_font := UITokens.dossier_font(kind)
		if not hand_font.get_font_name().contains("Muyao"):
			push_error("[ui-font-readability] dossier_font(%s) is not Muyao: %s" % [kind, hand_font.get_font_name()])
			quit(1)
			return
	# First opening an annual report must not invalidate the live HUD's theme.
	var session := preload("res://assets/themes/player_session_theme.tres")
	var changes: Array[String] = []
	var watched := [UITokens.ANNUAL_PENCIL_DISPLAY, UITokens.UI_DISPLAY_FONT, session]
	var record_change := func(path: String) -> void: changes.append(path)
	for resource: Resource in watched:
		resource.changed.connect(record_change.bind(resource.resource_path))
	var heading := "年度纪事 · 铝钨镍 365"
	var reference := UITokens.UI_DISPLAY_FONT.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 92)
	var title := UITokens.annual_font("display")
	var soft := UITokens.annual_font("display_soft") as FontVariation
	var size := title.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 92)
	await process_frame
	await process_frame
	for resource: Resource in watched:
		resource.changed.disconnect(record_change.bind(resource.resource_path))
	if not changes.is_empty() or size != reference or soft == null \
			or not is_equal_approx(soft.variation_embolden, 0.08) or not soft.fallbacks.has(UITokens.UI_FONT):
		push_error("[ui-font-readability] annual heading %s vs %s, invalidated %s" % [size, reference, changes])
		quit(1)
		return
	print("[ui-font-readability] PASS: Swei regular %.1fpx / bold %.1fpx; Muyao display and full Chinese glyphs" % [regular_width, strong_width])
	quit()
