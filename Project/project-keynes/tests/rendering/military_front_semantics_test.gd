extends SceneTree

var _map = self
var token_layer = self
var _lod_mode := 1
var _wrap := 0.0
var _feed: Dictionary
var _errors := 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_errors += 1
		push_error(reason)


func front_edge_anchor_world(_edge: int) -> Vector2:
	return root.get_visible_rect().get_center()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var layer := preload("res://scripts/rendering/military_strategy_layer.gd").new()
	root.add_child(layer)
	_check(not layer.z_as_relative and layer.z_index < 12 and not layer._paper_layer.z_as_relative
		and layer._paper_layer.z_index > 12, "paper above FogBlit, world geometry below it")
	var g := {"name": PackedStringArray(), "offsets": PackedInt32Array([0])}
	for key in ["id", "members", "front", "target", "heads"]:
		g[key] = PackedInt64Array()
	for key in ["cell", "activity", "organization_q16", "supply_q16"]:
		g[key] = PackedInt32Array()
	var goods := PackedInt64Array()
	goods.resize(6)
	var f := {"id": PackedInt64Array([31]), "heads": PackedInt64Array([0]), "need": goods,
		"gap": goods, "classes": 6, "objective": PackedInt32Array([-1]), "staff_alert": PackedInt32Array([2])}
	for key in ["war", "edge", "order", "priority", "assigned", "supply_alert"]:
		f[key] = PackedInt32Array([0])
	_feed = {"ok": true, "player_slot": 0, "revision": 1, "strategy_cells": {}, "corps_map": g,
		"front_map": f, "front_ids": f.id, "front_edge_key": f.edge, "front_wars": PackedInt32Array([0]), "logistics_map": {}}
	f.focus_class = PackedInt32Array([-1])
	f.daily = goods
	f.fulfilled = goods
	for key in ["cell", "from_cell", "to_cell", "depot", "warnings"]:
		_feed.logistics_map[key] = PackedInt32Array()
	for key in ["storage", "handling", "receiving", "capacity", "allocated"]:
		_feed.logistics_map[key] = PackedInt64Array()
	layer.sync(self, true, true, false)
	_check(layer.labels.size() == 1 and layer.labels[0].uncovered and layer.text_measures == 2, "empty front needs a gap")
	layer.hide()
	_check(not layer._paper_layer.is_visible_in_tree() and layer.pick_at(layer.labels[0].rect.get_center()).is_empty(),
		"paper and its hit box must hide together")
	layer.show()
	for i in range(1, 9):
		f.priority[0] = i
		_feed.revision += 1
		layer.sync(self, true, true, false)
	_check(layer.layouts == 9 and layer.text_measures == 2, "changed columns must rebind without remeasuring unchanged strings")
	f.assigned[0] = 1
	f.staff_alert[0] = 1
	_feed.revision += 1
	layer.sync(self, true, true, false)
	_check(layer.labels.size() == 1 and not layer.labels[0].uncovered and layer.labels[0].detail == "等待兵员"
		and layer.text_measures == 3, "assigned but waiting is not an uncovered front; only detail changes")
	f.assigned[0] = 0
	f.staff_alert[0] = 2
	_feed.revision += 1
	layer.sync(self, true, true, true)
	_check(layer.labels.size() == 1 and layer.labels[0].uncovered and layer.labels[0].supply_badge == 0
		and layer.pick_at(layer.labels[0].rect.get_center()) == {"kind": "supply_front", "edge": 0}, "same gap and logistics pick")
	f.staff_alert[0] = 3
	_feed.revision += 1
	layer.sync(self, true, true, true)
	_check(layer.labels.is_empty(), "unknown alert cannot reuse a cached marker")
	for i in 500:
		layer._measure("line %d" % i, "flow %d" % i, 1)
	_check(layer._titles.size() + layer._details.size() <= layer.CAP * 4, "bounded text cache")
	layer.reset()
	_check(layer._titles.is_empty() and layer._details.is_empty(), "release previous world text")
	layer.free()
	quit(int(_errors > 0))
