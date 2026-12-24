extends RefCounted

## 事件面板的外交页头：发起国、我国对其好感、查看档案。只在来使事件里出现。

const Crest = preload("res://scripts/ui/components/diplomacy/crest.gd")
const PROPOSAL_PEACE := 5


static func build(open_country: Callable, make_button: Callable,
		open_peace: Callable = Callable()) -> HBoxContainer:
	var row := UIControlParts.h_box_container()
	row.visible = false
	row.add_theme_constant_override("separation", 10)
	var crest := Crest.new()
	crest.name = "Crest"
	crest.custom_minimum_size = Vector2(30, 34)
	row.add_child(crest)
	var caption := UIControlParts.label()
	caption.name = "Caption"
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.add_theme_font_override("font", UITokens.dossier_font("sans"))
	caption.add_theme_font_size_override("font_size", 14)
	caption.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	row.add_child(caption)
	var peace_button: Button = make_button.call("前往议和")
	peace_button.name = "OpenPeace"
	peace_button.visible = false
	peace_button.tooltip_text = "打开议和窗口审阅对方条款或提出还价"
	peace_button.pressed.connect(func() -> void:
		if open_peace.is_valid():
			open_peace.call(int(row.get_meta(&"war_id", 0))))
	row.add_child(peace_button)
	var button: Button = make_button.call("查看档案")
	button.name = "Open"
	button.pressed.connect(func() -> void: open_country.call(int(row.get_meta(&"handle", 0))))
	row.add_child(button)
	return row


static func apply(row: HBoxContainer, emblem: TextureRect, meta: Dictionary) -> void:
	row.visible = String(meta.get("kind", "")) == "diplomacy" and int(meta.get("from_handle", 0)) != 0
	emblem.visible = not row.visible
	if not row.visible:
		return
	var name := String(meta.get("from_name", ""))
	var war_id := int(meta.get("war_id", -1))
	row.set_meta(&"handle", int(meta.from_handle))
	row.set_meta(&"war_id", war_id)
	var peace_button := row.get_node_or_null("OpenPeace") as Button
	if peace_button != null:
		peace_button.visible = int(meta.get("proposal_kind", 0)) == PROPOSAL_PEACE and war_id > 0
	row.get_node("Crest").configure(name,
		CountryBorderLayer.country_color(int(meta.get("from_slot", 0)), -1, UITokens.DOSSIER_BRASS).darkened(0.28), false)
	row.get_node("Caption").text = name if not meta.has("opinion") else "%s · 我国对其 %s %s" % [name,
		DiplomacyText.tier(int(meta.opinion)), DiplomacyText.signed(int(meta.opinion))]
