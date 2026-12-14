extends RefCounted
class_name MilitaryPaperStyle

## 军务档案的手绘/剪纸绘制工具。只画，不持有节点、不读写模拟状态。
##
## 规律：所有线条都带一点**确定性抖动**（同一帧重绘结果一致，不会闪），
## 两端收敛到锚点，读起来像铅笔起笔—行笔—收笔，而不是矢量直线。
## 抖动幅度按像素给，调用方决定强弱。

## 确定性抖动：-1..1。seed 相同、index 相同 → 值相同。
static func jitter(seed_value: int, index: int) -> float:
	var h: int = (seed_value * 1103515245 + index * 12345 + 0x9E3779B9) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return float(h % 2001) / 1000.0 - 1.0


## 手绘线：中间抖动、两端收敛。
static func wobble_line(canvas: CanvasItem, from: Vector2, to: Vector2,
		color: Color, width: float = 1.0, seed_value: int = 0,
		amplitude: float = 0.8, steps: int = 0) -> void:
	var length := from.distance_to(to)
	if length < 0.5:
		return
	var count := steps if steps > 0 else clampi(int(length / 16.0), 2, 24)
	var direction := (to - from) / length
	var normal := Vector2(-direction.y, direction.x)
	var points := PackedVector2Array()
	points.resize(count + 1)
	for i in count + 1:
		var t := float(i) / float(count)
		var offset := jitter(seed_value, i) * amplitude * sin(t * PI)
		points[i] = from.lerp(to, t) + normal * offset
	canvas.draw_polyline(points, color, width, true)


## 一条纸边：底色块 + 上沿一道深一点的墨线，像剪纸贴上去的厚度。
## StyleBoxFlat 在 draw 时立即生成几何，复用同一实例是安全的（也免掉每帧分配）。
static var _bar_style: StyleBoxFlat

static func paper_bar(canvas: CanvasItem, rect: Rect2, color: Color,
		seed_value: int = 0, radius: float = 1.5) -> void:
	if rect.size.x <= 0.5 or rect.size.y <= 0.5:
		return
	if _bar_style == null:
		_bar_style = StyleBoxFlat.new()
		_bar_style.anti_aliasing = true
	_bar_style.bg_color = color
	_bar_style.set_corner_radius_all(int(minf(radius, rect.size.y * 0.5)))
	canvas.draw_style_box(_bar_style, rect)
	wobble_line(canvas, Vector2(rect.position.x, rect.position.y + 0.5),
		Vector2(rect.end.x, rect.position.y + 0.5),
		Color(0.20, 0.12, 0.06, color.a * 0.35), 1.0, seed_value, 0.35, 3)


const NOTE := preload("res://assets/ui/paper_aux_v1/torn_note_v1.tres")


# Use the imported paper grain and alpha fringe, not a scaled rectangle. The
# four corners retain their original curl regardless of the available width.
static func leaf(tint: Color = Color.WHITE, patch := 28) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = NOTE
	style.modulate_color = tint
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, patch)
		style.set_content_margin(side, 0)
	return style


static func title(label: Label, height := 24) -> void:
	label.add_theme_font_override("font", UITokens.UI_DISPLAY_FONT)
	label.add_theme_font_size_override("font_size", height)
	label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)


static func sticker(key: String, pixels: int) -> IconBadge:
	var icon := IconBadge.new()
	icon.custom_minimum_size = Vector2.ONE * pixels
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon(key)
	return icon


static func style_workspace(workspace: Control, band: PanelContainer) -> void:
	for label in workspace.find_children("*Kicker", "Label", true, false):
		title(label, 21)
	var strip := leaf(Color("f7e8c9"), 18)
	strip.content_margin_left = 8
	strip.content_margin_right = 8
	band.add_theme_stylebox_override("panel", strip)


static func ink_link(button: Button) -> void:
	button.flat = true
	button.add_theme_color_override("font_color", UITokens.DOSSIER_SLATE)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	button.add_theme_color_override("font_hover_pressed_color", UITokens.DOSSIER_OXBLOOD)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var paper := StyleBoxEmpty.new()
		paper.content_margin_left = 8
		paper.content_margin_right = 8
		button.add_theme_stylebox_override(state, paper)
	button.draw.connect(func():
		var ink := UITokens.DOSSIER_OXBLOOD if button.button_pressed or button.is_hovered() else UITokens.DOSSIER_SLATE
		var base := button.size.y - 3
		var font := button.get_theme_font("font")
		var font_size := button.get_theme_font_size("font_size")
		var text_w := font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x if font != null else button.size.x
		var end_x := minf(button.size.x - 8.0, 8.0 + text_w + 2.0)
		if end_x > 10.0:
			wobble_line(button, Vector2(8, base), Vector2(end_x, base), ink, 1.3, 17, 0.45))


## 格式化以 GOODS_SCALE (1000) 为基数的物资数量，彻底隐藏底层千分之一单位。
static func format_goods(raw: int) -> String:
	if raw == 0:
		return "0"
	var units := float(raw) / 1000.0
	if absf(units) >= 100.0:
		return UITokens.format_compact_number_cn(units, 1)
	if absf(units) >= 10.0:
		return ("%.1f" % units).trim_suffix(".0")
	if absf(units) >= 0.1:
		var text := ("%.2f" % units)
		while text.ends_with("0"):
			text = text.left(text.length() - 1)
		return text.trim_suffix(".")
	return ("%.3f" % units).trim_suffix("0").trim_suffix("0").trim_suffix(".")


## 百分比语义色：健康青绿、紧张黄铜、告急朱红。
static func ratio_ink(ratio: float) -> Color:
	if ratio < 0.5:
		return UITokens.DOSSIER_OXBLOOD
	if ratio < 0.8:
		return UITokens.DOSSIER_BRASS
	return UITokens.DOSSIER_VERDIGRIS


## 负荷/占用语义色：宽松青绿/板岩、偏高黄铜、满载朱红。
static func load_ink(ratio: float, base_ink: Color = UITokens.DOSSIER_SLATE) -> Color:
	if ratio >= 0.9:
		return UITokens.DOSSIER_OXBLOOD
	if ratio >= 0.7:
		return UITokens.DOSSIER_BRASS
	return base_ink
