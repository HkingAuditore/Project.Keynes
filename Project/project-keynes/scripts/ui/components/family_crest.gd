extends Control
## One stable seal for every occurrence of a house. Not keyed by list order or building.
const Copy = preload("res://scripts/family/family_build_copy.gd")
const ROOT := "res://assets/ui/family_folio/"
var shield: Texture2D
var charge: Texture2D
var prestige := 0
var _identity := -1

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(52, 52)

func configure(card: Dictionary) -> void:
	var id := Copy.identity(card)
	var rank := clampi(int(card.get("prestige_level", 0)), 0, 5)
	if _identity == id and rank == prestige: return
	if _identity != id:
		_identity = id
		shield = load(ROOT + "shield_%d_%d.png" % [id % 7, (id >> 6) % 6])
		charge = load(ROOT + "charge_%d.png" % [(id >> 12) % 12])
	prestige = rank
	queue_redraw()

func _draw() -> void:
	if not shield or not charge: return
	var w := minf(size.x, size.y)
	var center := size * 0.5
	draw_texture_rect(shield, Rect2(center - Vector2.ONE * w * 0.5, Vector2.ONE * w), false)
	draw_texture_rect(charge, Rect2(center - Vector2.ONE * w * 0.28, Vector2.ONE * w * 0.56), false)
	for n in prestige:
		draw_circle(center + Vector2((n - (prestige - 1) * 0.5) * 6, w * 0.35), 2, Color("ffe395"))
