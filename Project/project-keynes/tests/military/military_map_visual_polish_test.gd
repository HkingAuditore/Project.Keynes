extends SceneTree

## Verifies military map visual polish:
##   1. Shaders compile cleanly (convoy body/shadow, paper banner, area dash, occupation hatch).
##   2. Convoy layer defaults to hidden, reveals focused army convoys only on focus,
##      reuses trade vehicle texture array + terrain lighting/shadows, and respects fog.
##   3. Army token layer creates screen-space nameplate overlay with CN formatting (no 'K').
##   4. Hover summary & CellHoverCard display concise military info and hide when empty.

const Variants := preload("res://scripts/rendering/instance_shader_variants.gd")
const PAPER_SHADER := preload("res://shaders/military_paper_sticker.gdshader")
const Overlays := preload("res://scripts/rendering/military_overlay_variants.gd")
const CARD_SCENE := preload("res://scenes/ui/cell_hover_card.tscn")
const TokenNameplate := preload("res://scripts/rendering/military_token_nameplate.gd")

var _failures := PackedStringArray()


class FakeCell:
	var q: int
	var r: int
	func _init(qv: int, rv: int) -> void:
		q = qv
		r = rv


class FakeMap:
	var width: int = 8
	var cells: Dictionary = {}
	var is_water_arr: PackedByteArray = PackedByteArray()
	var visible_arr: PackedByteArray = PackedByteArray()
	var country_slot_arr: PackedInt32Array = PackedInt32Array()

	func _init() -> void:
		cells[0] = FakeCell.new(0, 0)
		cells[1] = FakeCell.new(2, 0)
		cells[2] = FakeCell.new(4, 0)
		cells[3] = FakeCell.new(6, 0)
		is_water_arr.resize(4)
		is_water_arr.fill(0)
		visible_arr.resize(4)
		visible_arr.fill(1)
		visible_arr[3] = 0
		country_slot_arr.resize(4)
		country_slot_arr.fill(0)

	func cell_at(idx: int):
		return cells.get(idx)

	func cell_count() -> int:
		return 4

	func neighbor_indices_packed() -> PackedInt32Array:
		var out := PackedInt32Array()
		out.resize(24)
		out.fill(-1)
		return out


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_shaders()
	await _test_convoy_layer()
	await _test_battle_zoom()
	_test_nameplate_formatting()
	await _test_hover_military_summary()
	print("=== military map visual polish test: %d failures ===" % _failures.size())
	for f in _failures:
		push_error("  FAILED: " + f)
	quit(0 if _failures.is_empty() else 1)


func _test_shaders() -> void:
	var convoy_shader := Variants.get_shader(Variants.Kind.CONVOY, false, false)
	_expect(convoy_shader != null and convoy_shader.code.contains("terrain_instance_lighting.gdshaderinc"),
		"convoy shader includes shared terrain instance lighting")
	_expect(convoy_shader != null and convoy_shader.code.contains("vehicle_sprites"),
		"convoy shader samples trade vehicle sprite array")
	_expect(PAPER_SHADER != null and not PAPER_SHADER.code.contains("SEG_ON"),
		"paper banner shader retired 7-segment LED digits")
	var area := Overlays.get_shader(Overlays.Layer.AREA)
	var occupation := Overlays.get_shader(Overlays.Layer.OCCUPATION)
	_expect(area != null and area.code.contains("float dash_lod = smoothstep(2.2, 4.0"),
		"area dash shader uses non-inverted dash_lod")
	_expect(occupation != null and not occupation.code.contains("float(lut.g) / 255.0"),
		"occupation hatch shader no longer double-divides normalized lut.g")


func _test_convoy_layer() -> void:
	var layer := MilitaryConvoyLayer.new()
	get_root().add_child(layer)
	await process_frame
	var fake_map := FakeMap.new()
	layer.configure(fake_map, null, 22.0, 0.0)

	var cur := PackedInt32Array([0, 2, 3])
	var dst := PackedInt32Array([1, 0, 1])
	var slots := PackedInt32Array([0, 0, 1])
	var risk := PackedInt32Array([0, 45000, 0])
	layer.set_convoys(cur, dst, slots, risk, fake_map.visible_arr, true)

	# Default OFF (Option A) with no focus cell => nothing shown.
	var snap0 := layer.debug_snapshot()
	_expect(int(snap0.get("visible", -1)) == 0 and not bool(snap0.get("visible_layer", true)),
		"convoy layer defaults to hidden when global toggle is off and no army is focused")

	# Focusing cell 1 reveals ONLY convoy 0->1 (convoy 3->1 is fogged!).
	layer.set_focus_cell(1)
	var snap1 := layer.debug_snapshot()
	_expect(int(snap1.get("visible", 0)) == 1,
		"focusing army cell reveals only its visible supply convoy (fogged convoy refused)")
	_expect(int(snap1.get("route_arcs", 0)) == 1,
		"focused convoy emits one curved supply route arc")

	# Global toggle ON reveals all visible convoys (0->1 and 2->0), still refusing fogged 3->1.
	layer.set_focus_cell(-1)
	layer.set_enabled(true)
	var snap2 := layer.debug_snapshot()
	_expect(int(snap2.get("visible", 0)) == 2,
		"global toggle shows all visible convoys while hiding fogged enemy convoys")
	_expect(layer._batch != null and layer._shadow_batch != null
		and layer._batch.multimesh == layer._shadow_batch.multimesh,
		"convoy body and shadow share one MultiMesh")

	var repeated := PackedInt32Array([0, 0, 2, 3])
	var ends := PackedInt32Array([1, 1, 0, 1])
	var owners := PackedInt32Array([0, 0, 0, 1])
	layer.set_convoys(repeated, ends, owners, risk, fake_map.visible_arr, true)
	_expect(layer.debug_snapshot().visible == 2 and layer.debug_snapshot().route_arcs == 2,
		"mid zoom merges identical visible lanes, never fogged cargo")
	var original := root.canvas_transform
	root.canvas_transform = Transform2D(0.0, Vector2.ONE * 1.8, 0.0, Vector2.ZERO)
	layer._process(0)
	_expect(layer.debug_snapshot().visible == 3 and layer.debug_snapshot().route_arcs == 2,
		"near zoom shows each shipment without duplicating arcs")
	root.canvas_transform = Transform2D(0.0, Vector2.ONE * 0.25, 0.0, Vector2.ZERO)
	layer._process(0)
	layer._process(0)
	_expect(not layer.visible and layer.debug_snapshot().visible == 0 and layer.debug_snapshot().route_arcs == 0,
		"strategic zoom emits no hidden shipment geometry")
	root.canvas_transform = original
	layer._process(0)
	_expect(layer.debug_snapshot().visible == 2, "zoom restoration does not need a new simulation day")
	# Lighting sync smoke check (legacy world).
	var world := WorldData.new()
	world.wrap_period_x = 800.0
	world.world_bounds = Rect2(0, 0, 800, 400)
	layer.set_terrain_lighting(world, null)
	layer.set_daylight_parameters({"day_phase": 0.4, "tod_exposure": 1.0})
	_expect(bool(layer._parameters.get("terrain_instance_lighting_enabled", false)),
		"convoy layer binds terrain lighting")

	layer.queue_free()
	await process_frame


func _test_nameplate_formatting() -> void:
	_expect(TokenNameplate.format_heads_cn(25) == "25", "small headcount stays exact")
	_expect(TokenNameplate.format_heads_cn(1500) == "1500", "thousands headcount avoids English K")
	_expect(not TokenNameplate.format_heads_cn(12500).contains("K"),
		"ten-thousands headcount uses Chinese unit, never English K")
	_expect(TokenNameplate.format_heads_cn(12500).contains("万"),
		"ten-thousands headcount uses 万 unit")


func _test_hover_military_summary() -> void:
	var layers := MilitaryMapLayers.new()
	get_root().add_child(layers)
	await process_frame
	var fake_map := FakeMap.new()
	layers.configure(fake_map, null, null, null, null)
	_expect(not bool(layers.layer_visibility().get("convoy", true)),
		"MilitaryMapLayers defaults convoy visibility to false")

	layers._feed.apply_synthetic({
		"ok": true,
		"revision": 7,
		"armies": {
			"handle": PackedInt64Array([101, 102]),
			"owner_slot": PackedInt32Array([0, 1]),
			"cell": PackedInt32Array([1, 3]),
			"prev_cell": PackedInt32Array([1, 3]),
			"moved_day": PackedInt32Array([0, 0]),
			"unit_class": PackedByteArray([0, 0]),
			"headcount": PackedInt64Array([25, 500]),
			"flags": PackedInt32Array([2, 0]),
		},
		"engagements": {},
		"convoys": {},
		"controller_cells": PackedInt32Array(),
		"controller_slots": PackedInt32Array(),
		"front_edges": PackedInt32Array(),
		"front_progress": PackedByteArray(),
	}, -1)
	layers._player_slot = 0
	layers._feed.player_slot = 0
	layers._feed.apply_fog(fake_map, true)

	var visible_summary := layers.hover_summary_for_cell(1)
	_expect(int(visible_summary.get("army_count", 0)) == 1
		and int(visible_summary.get("heads", 0)) == 25,
		"hover summary reports visible army on cell 1")
	var fogged_summary := layers.hover_summary_for_cell(3)
	_expect(fogged_summary.is_empty(),
		"hover summary refuses fogged enemy army on cell 3")
	var empty_summary := layers.hover_summary_for_cell(0)
	_expect(empty_summary.is_empty(),
		"hover summary returns empty dictionary when cell has no military activity")

	var card := CARD_SCENE.instantiate() as CellHoverCard
	get_root().add_child(card)
	await process_frame
	var base_payload := {
		"ok": true, "cache_key": "0:1:0", "cell_index": 0, "title": "平原",
		"region": "区域 1, 1", "country_name": "无主之地", "country_owned": false,
		"tags": [], "population": 0, "population_text": "无人定居", "settled": false,
		"settlement_tier": "", "resources": [], "species": [], "resource_note": "此地无明显自然资源",
		"military": {},
	}
	card.apply_payload(base_payload, false)
	_expect(card.size == CellHoverCard.CARD_SIZE,
		"hover card keeps default CARD_SIZE when cell has no military summary")

	var mil_payload := base_payload.duplicate(true)
	mil_payload["cache_key"] = "1:1:0:m7"
	mil_payload["cell_index"] = 1
	mil_payload["military"] = {
		"revision": 7, "text": "1 支部队 · 25 人 · 缺粮",
		"icon": &"military.banner", "tone": "risk",
	}
	card.apply_payload(mil_payload, false)
	var mil_row := card.get_node_or_null("Paper/Body/MilitaryRow") as HBoxContainer
	_expect(mil_row != null and mil_row.visible,
		"hover card displays MilitaryRow when military summary is present")
	_expect(card.size.y > CellHoverCard.CARD_SIZE.y,
		"hover card expands height cleanly for MilitaryRow")

	card.queue_free()
	layers.queue_free()
	await process_frame


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _test_battle_zoom() -> void:
	var layer := MilitaryBattleLayer.new()
	root.add_child(layer)
	await process_frame
	var map := FakeMap.new()
	layer.configure(map, null, 22, 0)
	var before := root.canvas_transform
	root.canvas_transform = Transform2D(0, Vector2.ONE * 0.25, 0, Vector2.ZERO)
	layer._process(0)
	layer.set_engagements(PackedInt32Array([0, 1, 2, 3]), PackedInt32Array([1, 2, 3, 3]),
		PackedInt32Array([200, 300, 400, 500]), PackedInt32Array([1, 1, 1, 1]), PackedByteArray([0, 1, 0, 0]),
		map.visible_arr, true, PackedInt32Array(), PackedInt64Array([8, 8, 9, 10]))
	_expect(layer.debug_snapshot().visible == 2 and layer.drawn_rows == PackedInt32Array([0, 2]),
		"far zoom draws one representative per visible front and no hidden ring")
	var uploads: int = layer.debug_snapshot().uploads
	layer._process(0.4)
	_expect(layer.debug_snapshot().uploads == uploads, "pulse animation never rebuilds battle geometry")
	root.canvas_transform = Transform2D(0, Vector2.ONE * 0.8, 0, Vector2.ZERO)
	layer._process(0)
	_expect(layer.debug_snapshot().visible == 3 and layer.drawn_rows == PackedInt32Array([0, 1, 2]),
		"mid zoom restores individual visible contacts without a new day")
	layer.clear()
	_expect(layer.drawn_rows.is_empty() and not layer.visible, "retired rings are not pickable")
	root.canvas_transform = before
	layer.queue_free()
	await process_frame
