extends Control

## Our strength grows from the left, theirs from the right. The only bar chart on
## the page. An enemy nobody can see is hatched, never drawn as an even match.
const Kit := preload("res://scripts/ui/components/military/military_kit.gd")
var ours := 0
var theirs := 0
var known := "none"


func _init() -> void:
	custom_minimum_size.y = 16
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func display(own: int, enemy: int, sight: String) -> void:
	if [own, enemy, sight] == [ours, theirs, known]:
		return
	ours = own
	theirs = enemy
	known = sight
	queue_redraw()


func _draw() -> void:
	if known == "none" or ours + theirs <= 0:
		draw_rect(Rect2(0, 4, size.x, 8), Color(Kit.INK, 0.09))
		if known == "none":
			for x in range(0, int(size.x) - 6, 12):
				draw_line(Vector2(x, 12), Vector2(x + 6, 4), Color(Kit.MUTED, 0.5), 2, true)
		return
	var share := clampf(float(ours) / float(ours + theirs), 0.0, 1.0)
	var cut := floorf(size.x * share)
	MilitaryPaperStyle.paper_bar(self, Rect2(0, 2, maxf(0.0, cut - 2), 12), Kit.OURS, 3, 2)
	if known == "full":
		MilitaryPaperStyle.paper_bar(self, Rect2(cut + 2, 2, maxf(0.0, size.x - cut - 2), 12), Kit.FOE, 7, 2)
	else:
		if known == "partial":
			MilitaryPaperStyle.paper_bar(self, Rect2(cut + 2, 2, maxf(0.0, size.x - cut - 2), 12), Color(Kit.FOE, 0.6), 7, 2)
		for x in range(int(cut) + 6, int(size.x) - 6, 12):
			draw_line(Vector2(x, 12), Vector2(x + 6, 4), Color(Kit.PAPER if known == "partial" else Kit.FOE, 0.55), 2.0, true)
	draw_line(Vector2(size.x * 0.5, 0), Vector2(size.x * 0.5, 16), Kit.INK, 2.0)
