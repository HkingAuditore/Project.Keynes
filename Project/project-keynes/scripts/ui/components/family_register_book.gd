extends VBoxContainer
## Local to the register. Avoid mutating the campaign theme shared with the HUD.
const ARCHIVE := preload("res://assets/themes/player_session_theme.tres")
const HAND := preload("res://assets/fonts/muyao/display_handwritten.tres")
const COUNTRY := preload("res://assets/ui/family_folio/register_countryside.webp")
const SLIP := preload("res://assets/ui/family_folio/register_slip.webp")
var turn: Tween
var slips: Array[StyleBoxTexture] = []

func _ready() -> void:
	var local := ARCHIVE.duplicate() as Theme
	for kind in ["PKHUDButton", "PKPrimaryButton"]:
		var variant := "Register" + str(kind)
		local.set_type_variation(variant, kind)
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var paper := ARCHIVE.get_stylebox(state, kind).duplicate() as StyleBox
			paper.content_margin_left = 11
			paper.content_margin_right = 10
			local.set_stylebox(state, variant, paper)
	theme = local
	var cover := ARCHIVE.get_stylebox("panel", "PKArchivePanel").duplicate() as StyleBoxTexture
	for side in 4: cover.set_expand_margin(side, 0)
	cover.set_content_margin_all(36)
	cover.content_margin_top = 30
	cover.content_margin_bottom = 43
	get_parent().add_theme_stylebox_override("panel", cover)
	for tint: Color in [Color.WHITE, Color("f9f0df"), Color("ffebc5")]:
		var slip := StyleBoxTexture.new()
		slip.texture = SLIP
		slip.modulate_color = tint
		slip.texture_margin_left = 92
		slip.texture_margin_right = 42
		slip.texture_margin_top = 14
		slip.texture_margin_bottom = 28
		slip.content_margin_left = 23
		slip.content_margin_right = 30
		slip.content_margin_top = 12
		slip.content_margin_bottom = 14
		slips.append(slip)
	$Top/Title.add_theme_font_override("font", HAND)
	$Top/Badge.texture = IconCatalog.texture_for_key(&"family.workspace.crest")
	$Top/Count.add_theme_font_size_override("font_size", 16)
	$Top/Count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	$Top/Count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	$Top.add_theme_constant_override("separation", 14)
	$Filters.add_theme_constant_override("h_separation", 10)
	$Filters.add_theme_constant_override("v_separation", 6)
	$Filters/Query.add_theme_stylebox_override("normal", ARCHIVE.get_stylebox("normal", "Button"))
	var focus := ARCHIVE.get_stylebox("hover", "Button").duplicate() as StyleBoxTexture
	focus.modulate_color = Color("fff2d6")
	$Filters/Query.add_theme_stylebox_override("focus", focus)
	$Filters/Query.add_theme_color_override("clear_button_color", Color("763c26"))
	for field in [$Filters/Query, $Filters/Direction, $Filters/State]:
		field.custom_minimum_size.y = 35
		field.add_theme_font_size_override("font_size", 16)
	for btn in [$Top/Close, $Bar/Next, $Bar/Previous]:
		btn.custom_minimum_size = Vector2(88, 35)
		btn.add_theme_font_size_override("font_size", 16)
	$Top/Close.custom_minimum_size = Vector2(36, 36)
	$Top/Close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	$Top/Close.add_theme_font_size_override("font_size", 23)
	$Bar.add_theme_constant_override("separation", 10)
	$Bar/Footer.add_theme_font_size_override("font_size", 15)
	$Scroll/Entries.add_theme_constant_override("separation", 0)
	$History.theme_type_variation = &"PKPaperTag"
	$History.add_theme_font_size_override("font_size", 15)
	$Empty.add_theme_color_override("font_color", Color("68402a"))
	$Empty.add_theme_font_size_override("font_size", 18)
	resized.connect(queue_redraw)
	$Scroll/Entries.minimum_size_changed.connect(queue_redraw)
	$Scroll.resized.connect(queue_redraw)
	$Bar.visibility_changed.connect(queue_redraw)
	$History.visibility_changed.connect(queue_redraw)

func _draw() -> void:
	var h := minf(size.x * 0.233, size.y * 0.46)
	var free := maxf(0.0, $Scroll.size.y - $Scroll/Entries.get_combined_minimum_size().y)
	var opacity := lerpf(0.13, 1.0, smoothstep(0.0, maxf(1.0, h * 0.8), free))
	var bottom: float = $Scroll.position.y + $Scroll.size.y
	draw_texture_rect(COUNTRY, Rect2(0, bottom-h, size.x, h), false, Color(1,1,1,opacity))
	var rules := [49.0]
	if $Bar.visible: rules.append(size.y-41)
	for y in rules:
		draw_line(Vector2(0,y), Vector2(size.x,y), Color("92612caa"), 1)
		draw_line(Vector2(0,y+2), Vector2(size.x,y+2), Color("b2925755"), 1)

func apply_compact(compact: bool) -> void:
	var cover := get_parent().get_theme_stylebox("panel") as StyleBoxTexture
	if cover != null:
		var side_m := 14.0 if compact else 36.0
		cover.content_margin_left = side_m
		cover.content_margin_right = side_m
		cover.content_margin_top = 16.0 if compact else 30.0
		cover.content_margin_bottom = 18.0 if compact else 43.0
	for slip in slips:
		slip.content_margin_left = 12.0 if compact else 23.0
		slip.content_margin_right = 14.0 if compact else 30.0
	$Top/Title.custom_minimum_size.x = 104.0 if compact else 132.0
	$Top/Title.add_theme_font_size_override("font_size", 24 if compact else 30)


func bind_row(line: Container) -> void:
	line.add_theme_constant_override("h_separation", 10)
	line.add_theme_constant_override("v_separation", 6)
	line.get_node("Identity").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.get_node("Rules").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.get_node("Seal").size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.get_node("Identity/Title").add_theme_font_override("font", UITokens.font_with_weight(710))
	for button: Button in [line.get_node("Pin"), line.get_node("Locate"), line.get_node("Archive"), line.get_node("Plan")]:
		button.custom_minimum_size = Vector2(62, 38)
		button.add_theme_font_size_override("font_size", 16)
		button.theme_type_variation = &"PKPrimaryButton" if button.name == &"Plan" else &"PKHUDButton"
	line.get_node("Pin").icon = IconCatalog.texture_for_key(&"action.pin")
	line.get_node("Pin").add_theme_constant_override("icon_max_width", 16)
	line.get_node("Pin").custom_minimum_size.x = 82
	# Center alignment superimposes the pin icon over the label in Godot.
	line.get_node("Pin").icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	line.get_node("Pin").add_theme_constant_override("h_separation", 3)
	var crest := line.get_node("Seal") as Control
	line.get_parent().mouse_entered.connect(_lift_crest.bind(crest, true))
	line.get_parent().mouse_exited.connect(_lift_crest.bind(crest, false))

func _cancel_lift(crest: Control) -> void:
	if crest.has_meta("lift"):
		crest.get_meta("lift").kill()
		crest.remove_meta("lift")

func reset_crest(crest: Control) -> void:
	_cancel_lift(crest)
	crest.scale = Vector2.ONE

func _lift_crest(crest: Control, raised: bool) -> void:
	_cancel_lift(crest)
	if UIAnimation.reduced_motion() or not is_visible_in_tree():
		crest.scale = Vector2.ONE
		return
	crest.pivot_offset = crest.size * 0.5
	var lift := crest.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	crest.set_meta("lift", lift)
	lift.tween_property(crest, "scale", Vector2.ONE * (1.13 if raised else 1.0), 0.16)

func stop_turn() -> void:
	if turn: turn.kill()
	$Scroll/Entries.scale = Vector2.ONE
	$Scroll/Entries.modulate = Color.WHITE

func turn_page(direction: int) -> void:
	stop_turn()
	if UIAnimation.reduced_motion() or not is_visible_in_tree(): return
	var stack := $Scroll/Entries as VBoxContainer
	stack.pivot_offset = Vector2(stack.size.x if direction < 0 else 0.0, 0)
	stack.scale.x = 0.958
	stack.modulate = Color(0.86, 0.77, 0.65, 0.55)
	turn = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	turn.tween_property(stack, "scale:x", 1.0, 0.21)
	turn.tween_property(stack, "modulate", Color.WHITE, 0.18)
