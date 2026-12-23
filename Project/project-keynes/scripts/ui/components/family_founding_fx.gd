extends RefCounted

## Lightweight papercut gacha stage visuals for the family founding / split offer:
## card-face paper crest wash, gold-leaf sheen sweep, hover aura, crimson wax seal
## stamp ("立族" / "立风"), and celebratory paper confetti burst on reveal / confirm.

const RED_SEAL_PATH := "res://assets/ui/ideology_v2/fx_red_seal.png"
const INK_RING_PATH := "res://assets/ui/ideology_v2/fx_ink_ring.png"
const PAPER_BURST_PATH := "res://assets/ui/ideology_v2/fx_paper_burst.png"
const HANDWRITTEN_FONT: Font = preload("res://assets/fonts/muyao/display_handwritten.tres")

static var _textures: Dictionary = {}


static func _tex(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path] as Texture2D


## Soft archival wash & corner filigree at the top of a founding card, tinted by
## the candidate's industry/school lineage so three houses feel visually distinct.
class CardAccentBackdrop:
	extends Control
	var accent := Color(0.55, 0.19, 0.13)
	var rank_index := 0
	var glow := 0.0

	func configure(p_accent: Color, p_rank: int) -> void:
		accent = p_accent
		rank_index = p_rank
		queue_redraw()

	func set_glow(value: float) -> void:
		glow = clampf(value, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 16.0:
			return
		var header_h := minf(84.0, size.y * 0.30)
		# Torn-edge watercolour wash band behind the house title & crest.
		var w := size.x
		var notch := 4.0
		var poly := PackedVector2Array([
			Vector2(2.0, 2.0),
			Vector2(w - 2.0, 2.0),
			Vector2(w - 2.0, header_h - notch),
			Vector2(w * 0.78, header_h + 1.5),
			Vector2(w * 0.56, header_h - 2.0),
			Vector2(w * 0.34, header_h + 1.0),
			Vector2(w * 0.16, header_h - 1.5),
			Vector2(2.0, header_h - notch * 0.6),
		])
		var wash_alpha := 0.10 + glow * 0.08
		draw_colored_polygon(poly, Color(accent, wash_alpha))
		# Thin ink-brass accent rail along the top edge.
		draw_rect(Rect2(Vector2(6.0, 2.0), Vector2(maxf(0.0, w - 12.0), 3.0)),
			Color(accent, 0.78 + glow * 0.20))
		# Subtle radial sun-rays around the crest spot.
		var center := Vector2(36.0, 36.0)
		var outer := 34.0
		var inner := 14.0
		var ray_col := Color(accent, 0.11 + glow * 0.12)
		for i in 10:
			var angle := TAU * float(i) / 10.0 + float(rank_index) * 0.21
			draw_line(
				center + Vector2(cos(angle), sin(angle)) * inner,
				center + Vector2(cos(angle), sin(angle)) * outer,
				ray_col, 1.0, true)
		# Corner registration marks for collectible dossier-card framing.
		var corner_col := Color(accent, 0.45 + glow * 0.40)
		var c := 9.0
		var pad := 6.0
		draw_line(Vector2(pad, pad), Vector2(pad + c, pad), corner_col, 1.5, true)
		draw_line(Vector2(pad, pad), Vector2(pad, pad + c), corner_col, 1.5, true)
		draw_line(Vector2(w - pad, pad), Vector2(w - pad - c, pad), corner_col, 1.5, true)
		draw_line(Vector2(w - pad, pad), Vector2(w - pad, pad + c), corner_col, 1.5, true)
		draw_line(Vector2(pad, size.y - pad), Vector2(pad + c, size.y - pad), corner_col, 1.5, true)
		draw_line(Vector2(pad, size.y - pad), Vector2(pad, size.y - pad - c), corner_col, 1.5, true)
		draw_line(Vector2(w - pad, size.y - pad), Vector2(w - pad - c, size.y - pad), corner_col, 1.5, true)
		draw_line(Vector2(w - pad, size.y - pad), Vector2(w - pad, size.y - pad - c), corner_col, 1.5, true)
		# Soft warm rim when hovered or focused.
		if glow > 0.01:
			draw_rect(Rect2(Vector2(1.5, 1.5), size - Vector2(3.0, 3.0)),
				Color(accent, 0.42 * glow), false, 2.0)


## Diagonal gold-leaf sheen that sweeps across a revealed or hovered card.
class SheenSweep:
	extends Control
	var tint := Color(1.0, 0.91, 0.64, 0.55)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.0

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0:
			return
		var w := size.x
		var h := size.y
		draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(w, h)), Color(tint, tint.a * 0.35))
		draw_rect(Rect2(Vector2(w * 0.24, 0.0), Vector2(w * 0.52, h)), Color(tint, tint.a * 0.72))
		draw_rect(Rect2(Vector2(w * 0.40, 0.0), Vector2(w * 0.20, h)), Color(1.0, 0.98, 0.90, tint.a))


## Physical crimson wax/ink seal stamped onto the chosen house card.
class ConfirmationSeal:
	extends Control
	var _seal_tex: TextureRect
	var _ring_tex: TextureRect
	var _label: Label
	var _tween: Tween

	func _init() -> void:
		name = "ConfirmationSeal"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		custom_minimum_size = Vector2(92.0, 92.0)
		size = Vector2(92.0, 92.0)
		_ring_tex = UIControlParts.texture_rect()
		_ring_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ring_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_ring_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_ring_tex.texture = load(INK_RING_PATH) if ResourceLoader.exists(INK_RING_PATH) else null
		_ring_tex.modulate = Color(0.85, 0.62, 0.24, 0.0)
		_ring_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_ring_tex.offset_left = -16.0
		_ring_tex.offset_top = -16.0
		_ring_tex.offset_right = 16.0
		_ring_tex.offset_bottom = 16.0
		add_child(_ring_tex)

		_seal_tex = UIControlParts.texture_rect()
		_seal_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_seal_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_seal_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_seal_tex.texture = load(RED_SEAL_PATH) if ResourceLoader.exists(RED_SEAL_PATH) else null
		_seal_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_seal_tex)

		_label = UIControlParts.label()
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.text = "立族"
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.add_theme_font_override("font", HANDWRITTEN_FONT)
		_label.add_theme_font_size_override("font_size", 24)
		_label.add_theme_color_override("font_color", Color(0.99, 0.94, 0.82, 1.0))
		_label.add_theme_color_override("font_outline_color", Color(0.32, 0.06, 0.03, 0.9))
		_label.add_theme_constant_override("outline_size", 2)
		_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_label)

	func reset() -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		visible = false
		scale = Vector2.ONE
		modulate.a = 1.0
		_ring_tex.modulate.a = 0.0

	func stamp(stamp_text: String = "") -> void:
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_label.text = stamp_text
		_label.visible = not stamp_text.is_empty()
		visible = true
		pivot_offset = size * 0.5
		_ring_tex.pivot_offset = _ring_tex.size * 0.5
		rotation = deg_to_rad(-11.0)
		if UIAnimation.reduced_motion():
			scale = Vector2.ONE
			modulate.a = 1.0
			_ring_tex.modulate.a = 0.0
			return
		scale = Vector2(2.15, 2.15)
		modulate.a = 0.0
		_ring_tex.scale = Vector2(0.55, 0.55)
		_ring_tex.modulate.a = 0.85
		_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.set_parallel(true)
		_tween.tween_property(self, "modulate:a", 1.0, 0.07)
		_tween.tween_property(self, "scale", Vector2(0.92, 0.92), 0.12) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_tween.tween_property(_ring_tex, "scale", Vector2(1.45, 1.45), 0.34) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(_ring_tex, "modulate:a", 0.0, 0.34) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_tween.set_parallel(false)
		_tween.tween_property(self, "scale", Vector2.ONE, 0.14) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## One-shot paper confetti & gold mote burst drawn directly on CanvasItem.
## Compatible with Web/Compatibility/headless without GPU particle requirements.
class PaperBurstOverlay:
	extends Control
	var _particles: Array[Dictionary] = []
	var _elapsed := 0.0
	var _duration := 0.65

	func _init() -> void:
		name = "PaperBurstOverlay"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(false)
		visible = false

	func burst(origin: Vector2, accent: Color, count: int = 24) -> void:
		if UIAnimation.reduced_motion():
			return
		_particles.clear()
		_elapsed = 0.0
		var palette := [
			accent,
			Color(0.93, 0.75, 0.36),
			Color(0.98, 0.93, 0.80),
			Color(0.68, 0.20, 0.13),
		]
		for i in range(count):
			var angle := (TAU * float(i) / float(maxi(count, 1))) + randf_range(-0.18, 0.18)
			var speed := randf_range(95.0, 290.0)
			_particles.append({
				"pos": origin,
				"vel": Vector2(cos(angle), sin(angle)) * speed + Vector2(0.0, -45.0),
				"rot": randf_range(0.0, TAU),
				"spin": randf_range(-9.0, 9.0),
				"w": randf_range(5.0, 10.0),
				"h": randf_range(3.0, 6.0),
				"color": palette[i % palette.size()],
				"life": randf_range(0.42, _duration),
			})
		visible = true
		set_process(true)
		queue_redraw()

	func clear() -> void:
		_particles.clear()
		set_process(false)
		visible = false

	func _process(delta: float) -> void:
		_elapsed += delta
		var alive := false
		for p in _particles:
			if _elapsed < float(p.life):
				alive = true
				p.vel = (p.vel as Vector2) * exp(-delta * 3.1) + Vector2(0.0, 240.0 * delta)
				p.pos = (p.pos as Vector2) + (p.vel as Vector2) * delta
				p.rot = float(p.rot) + float(p.spin) * delta
		if not alive:
			clear()
			return
		queue_redraw()

	func _draw() -> void:
		for p in _particles:
			var life := float(p.life)
			if _elapsed >= life:
				continue
			var t := _elapsed / life
			var alpha := clampf(1.0 - t * t, 0.0, 1.0)
			var col: Color = p.color
			draw_set_transform(p.pos as Vector2, float(p.rot), Vector2.ONE)
			draw_rect(Rect2(Vector2(-float(p.w) * 0.5, -float(p.h) * 0.5),
				Vector2(float(p.w), float(p.h))), Color(col.r, col.g, col.b, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Lineages map industry / effect flavors to distinct papercut ink accents so
## the three cards read as distinct houses at a glance.
static func lineage_accent(candidate: Dictionary, card_index: int) -> Color:
	var icon_key := String(candidate.get("building_icon_key", "")).to_lower()
	var bld := String(candidate.get("building_display_name", ""))
	if icon_key.contains("hunt") or bld.contains("猎"):
		return UITokens.DOSSIER_OXBLOOD
	if icon_key.contains("farm") or icon_key.contains("gather") \
			or bld.contains("农") or bld.contains("采") or bld.contains("田"):
		return UITokens.DOSSIER_VERDIGRIS
	if icon_key.contains("forest") or icon_key.contains("mine") \
			or icon_key.contains("workshop") or icon_key.contains("factory") \
			or bld.contains("林") or bld.contains("木") or bld.contains("矿") \
			or bld.contains("坊") or bld.contains("厂") or bld.contains("铁"):
		return UITokens.DOSSIER_BRASS
	if icon_key.contains("market") or icon_key.contains("trade") or icon_key.contains("fish") \
			or bld.contains("商") or bld.contains("市") or bld.contains("渔") or bld.contains("港"):
		return UITokens.DOSSIER_SLATE
	var fallbacks := [UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_BRASS, UITokens.DOSSIER_OXBLOOD]
	return fallbacks[card_index % fallbacks.size()]


static func lineage_crest_icon(candidate: Dictionary) -> StringName:
	var bld := String(candidate.get("building_icon_key", "")).strip_edges()
	if not bld.is_empty() and bld != "system.unknown":
		return StringName(bld)
	var prof := String(candidate.get("profession_icon_key", "")).strip_edges()
	if not prof.is_empty() and prof != "system.unknown":
		return StringName(prof)
	return &"family.workspace.crest"
