extends MilitaryFramePanel

## 顶部常驻「战争总览横条」：只要处于战争状态就始终显示，不随战线有无而消失。
## 展示战争切换、总战争分与三项分项拆解（会战 / 占领 / 伤亡）、双方总伤亡、开战天数与议和入口。
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")

signal war_selected(war_id: int)
signal peace_requested(war_id: int)

var _war_id := 0
var _narrow := false
var _row := UIControlParts.box_container()
var _left := Kit.hbox(8)
var _right := Kit.hbox(8)
var _gap := Kit.gap()
var _war_name := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _war_pick := Kit.select(190)
var _score := Kit.new_label("", Kit.BODY, Kit.INK, "strong")
var _losses := Kit.new_label("", Kit.NOTE, Kit.MUTED)
var _days := Kit.new_label("", Kit.NOTE, Kit.MUTED)
var _peace := Kit.button("议和")


func _init() -> void:
	super()
	content_margin = Vector4(14, 4, 14, 4)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_war_pick.custom_minimum_size.y = 30.0
	_peace.custom_minimum_size = Vector2(76, 30.0)
	_row.add_theme_constant_override("separation", 10)
	add_child(_row)
	_war_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_war_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.add_child(MilitaryPaperStyle.sticker("military.war.battle", 32))
	_left.add_child(_war_name)
	_war_pick.item_selected.connect(func(index: int):
		war_selected.emit(int(_war_pick.get_item_metadata(index))))
	_left.add_child(_war_pick)
	_left.add_child(_score)
	_row.add_child(_left)
	_row.add_child(_gap)
	_right.add_child(MilitaryPaperStyle.sticker("military.army.morale", 26))
	_losses.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_losses.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_right.add_child(_losses)
	_right.add_child(_days)
	Kit.illustrate(_peace, &"military.war.peace")
	_peace.pressed.connect(func(): peace_requested.emit(_war_id))
	_right.add_child(_peace)
	_row.add_child(_right)
	resized.connect(_layout)
	_layout()


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	_layout()


func _layout() -> void:
	var narrow := _narrow or (size.x > 0.0 and size.x < 680.0)
	_row.vertical = narrow
	_row.add_theme_constant_override("separation", 4 if narrow else 10)
	_gap.visible = not narrow
	_war_pick.custom_minimum_size.x = 150.0 if narrow else 190.0
	_losses.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL


func refresh(war: Dictionary, wars: Array, overview := false) -> void:
	_score.visible = not overview

	_war_id = int(war.get("id", 0))
	_war_name.visible = wars.size() <= 1
	_war_pick.visible = wars.size() > 1
	_war_name.text = "对%s之战" % war.enemy_name
	var entries := {}
	for row in wars:
		entries[row.id] = "对%s　%s" % [row.enemy_name, row.score_text]
	Kit.options(_war_pick, entries, _war_id)
	var sc := float(war.get("score", 0.0))
	Kit.say(_score, "战争分 " + String(war.get("score_text", "0")),
		Kit.OURS if sc >= 0.05 else (Kit.FOE if sc <= -0.05 else Kit.INK))
	var part_texts := PackedStringArray()
	for part in war.get("score_parts", []):
		part_texts.append("%s %s" % [part.label, part.text])
	_score.mouse_filter = Control.MOUSE_FILTER_PASS
	_score.tooltip_text = "（%s）" % " · ".join(part_texts) if not part_texts.is_empty() else ""
	_losses.text = "伤亡　我 %s　敌 %s" % [
		Kit.heads(war.get("our_losses", 0)),
		Kit.heads(war.get("enemy_losses", 0)),
	]
	_days.text = "第 %d 天" % (int(war.get("days", 0)) + 1)
