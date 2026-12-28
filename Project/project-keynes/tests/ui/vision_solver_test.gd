# vision_solver_test.gd
# VisionSolver 的地形感知、单调 explored 与三态门控。
#
#   godot --headless --script tests/vision_solver_test.gd --quit
extends SceneTree

const WIDTH := 15
const HEIGHT := 11
const LF = LandformType.LF
const VEG = VegetationType.VEG

var _checks := 0
var _failures := 0


func _init() -> void:
	_test_flat_terrain_radius()
	_test_military_source_is_smaller_than_city()
	_test_terrain_awareness()
	_test_source_probe_matches_solve()
	_test_explored_is_monotonic()
	_test_territory_ring_always_visible()
	_test_fog_state_and_disabled_path()
	_test_native_vision_research_boundary()
	_test_save_restore_resolves_pending_player_context()
	_test_save_restore_without_start_cell_refuses_load()
	print("vision solver: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_source_probe_matches_solve() -> void:
	var map := _make_map(LF.HILL, VEG.TEMPERATE_GRASSLAND)
	var world := WorldData.new()
	var src := _center_index(map)
	var probe := VisionSolver.compute_visible_for_sources(
		map, world, PackedInt32Array([src]))
	map.country_slot_arr[src] = 0
	VisionSolver.solve(map, world, 0)
	_expect("startup probe matches formal vision solve",
		bool(probe.get("ok", false)) and probe.visible == map.visible_arr)


func _test_native_vision_research_boundary() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		return
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var world := WorldData.new()
	VisionSolver.bake_static_fields(map, world)
	var n := map.cell_count()
	var source := _center_index(map)
	var foreign := int(map.neighbor_indices_packed()[source * 6])
	var distant := 0
	map.country_slot_arr[source] = 0
	map.explored_arr[distant] = 1
	var offsets := PackedInt32Array()
	offsets.resize(n + 1)
	var static_ids := PackedInt32Array()
	for cell in n:
		if cell == source:
			static_ids.append(10)
		if cell == foreign:
			static_ids.append(11)
		if cell == distant:
			static_ids.append(12)
		offsets[cell + 1] = static_ids.size()
	var occupancy := PackedInt32Array()
	occupancy.resize(n)
	occupancy[foreign] = 1
	occupancy[distant] = 1
	var ext := DCWorldExt.new()
	var configured: Dictionary = ext.configure_vision_research({
		"cell_count": n,
		"neighbor_indices": map.neighbor_indices_packed(),
		"view_height": world.cell_view_height,
		"view_block": world.cell_view_block,
		"signal_offsets": offsets,
		"signal_ids": static_ids,
		"bio_bits": PackedInt32Array([0]),
		"bio_signals": PackedInt32Array([20]),
	})
	_expect("native vision config succeeds", bool(configured.get("ok", false)))
	var owned_only: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "remote_observation": false,
		"country_slots": map.country_slot_arr, "visible": PackedByteArray(),
		"explored": map.explored_arr, "fog_k": map.fog_k_arr,
		"bio_occupancy_bits": occupancy,
	})
	_expect("native vision solve succeeds", bool(owned_only.get("ok", false)))
	_expect("own territory and explored wilderness do not unlock diplomacy",
		owned_only.get("discovered_foreign_country") == false)
	var owned_cells: PackedInt32Array = owned_only.get("observation_cells", PackedInt32Array())
	_expect("owned territory provides evidence by default",
		owned_cells.has(source) and owned_only.observation_signals.has(10))
	_expect("visible wilderness reveals species but not static resources before navigation",
		owned_cells.has(foreign) and owned_only.observation_signals.has(20)
		and not owned_only.observation_signals.has(11))
	_expect("explored-only species remain unknown", not owned_cells.has(distant))
	var growth: Dictionary = ext.filter_bio_research_observations(
		PackedInt32Array([foreign, distant]), PackedInt32Array([20, 20]))
	_expect("new growth is sampled only in current sight",
		growth.observation_cells == PackedInt32Array([foreign]) and growth.observation_signals == PackedInt32Array([20]))
	var reference := _make_map(LF.PLAIN, VEG.NONE)
	reference.country_slot_arr[source] = 0
	reference.explored_arr[distant] = 1
	var reference_world := WorldData.new()
	VisionSolver.solve(reference, reference_world, 0)
	_expect("native visible matches GDScript fallback",
		PackedByteArray(owned_only.physical_visible) == reference.visible_arr)
	var expected_revealed := PackedInt32Array()
	for cell in n:
		if owned_only.physical_visible[cell] != 0:
			expected_revealed.append(cell)
	_expect("native resource notification includes every newly visible cell",
		PackedInt32Array(owned_only.get("resource_visual_visible_cells", PackedInt32Array())) == expected_revealed)
	map.country_slot_arr[foreign] = 1
	var repeated: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "remote_observation": false,
		"country_slots": map.country_slot_arr, "visible": owned_only.physical_visible,
		"explored": owned_only.explored_arr, "fog_k": owned_only.fog_k_arr,
		"bio_occupancy_bits": occupancy,
	})
	_expect("explored foreign territory unlocks diplomacy", repeated.get("discovered_foreign_country") == true)
	_expect("unchanged sight does not resubmit species", repeated.observation_signals.is_empty())
	var visit: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "remote_observation": false,
		"country_slots": map.country_slot_arr, "explored": owned_only.explored_arr,
		"bio_occupancy_bits": occupancy, "trail_cells": PackedInt32Array([foreign, foreign]),
	})
	_expect("a physical visit observes species once without granting foreign resource evidence",
		visit.observation_cells == PackedInt32Array([foreign]) and visit.observation_signals == PackedInt32Array([20]))
	var invalid: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "country_slots": map.country_slot_arr, "explored": owned_only.explored_arr,
		"bio_occupancy_bits": occupancy, "trail_cells": PackedInt32Array([n]),
	})
	_expect("invalid visit is rejected", not invalid.get("ok", false))
	map.country_slot_arr[foreign] = -1
	_expect("unchanged native visibility does not repeat resource observations",
		bool(repeated.get("ok", false)) and PackedInt32Array(repeated.get("resource_visual_visible_cells", PackedInt32Array())).is_empty())
	_expect("native fog blur matches GDScript fallback",
		PackedByteArray(owned_only.fog_k_arr) == reference.fog_k_arr)
	# The native pass requires the full owner/explored shapes; use a separate
	# all-unowned map for the mobile-source parity check.
	var mobile_map := _make_map(LF.PLAIN, VEG.NONE)
	var lost: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "country_slots": mobile_map.country_slot_arr,
		"explored": owned_only.explored_arr, "bio_occupancy_bits": occupancy,
	})
	_expect("lost sight does not sample explored cells", lost.observation_signals.is_empty())
	_expect("growth after losing sight is hidden", ext.filter_bio_research_observations(
		PackedInt32Array([foreign]), PackedInt32Array([20])).observation_cells.is_empty())
	var mobile_reference := VisionSolver.solve(mobile_map, WorldData.new(), 0,
		PackedInt32Array([source]))
	var mobile_native: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "remote_observation": false,
		"country_slots": mobile_map.country_slot_arr,
		"military_source_cells": PackedInt32Array([source]),
		"visible": PackedByteArray(), "explored": mobile_map.explored_arr,
		"fog_k": mobile_map.fog_k_arr, "bio_occupancy_bits": occupancy,
	})
	_expect("native military vision source succeeds", bool(mobile_native.get("ok", false)))
	_expect("scout sight alone samples species without surveying resources",
		mobile_native.observation_cells == PackedInt32Array([foreign])
		and mobile_native.observation_signals == PackedInt32Array([20]))
	_expect("native military vision matches fallback",
		PackedByteArray(mobile_native.get("physical_visible", PackedByteArray())) ==
		mobile_map.visible_arr)
	var remote: Dictionary = ext.run_vision_research_pass({
		"player_slot": 0, "remote_observation": true,
		"country_slots": map.country_slot_arr,
		"visible": owned_only.physical_visible,
		"explored": owned_only.explored_arr,
		"fog_k": owned_only.fog_k_arr,
		"bio_occupancy_bits": occupancy,
	})
	var remote_cells: PackedInt32Array = remote.get("observation_cells", PackedInt32Array())
	var remote_signals: PackedInt32Array = remote.get("observation_signals", PackedInt32Array())
	_expect("capability backfills current visible foreign evidence",
		remote_cells.has(foreign) and remote_signals.has(11) and not remote_signals.has(20))
	_expect("historical exploration is not remote evidence",
		not remote_cells.has(distant) or int((remote.physical_visible as PackedByteArray)[distant]) != 0)


func _test_save_restore_resolves_pending_player_context() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var start_cell := _center_index(map)
	# 镜像故意给一个错值：现契约下 slot 由玩家 country_handle 的低 32 位推出
	# （adapter `_resolve_player_country_slot`），不再回落读 `country_slot_arr[start_cell]`。
	# 断言拿到 3 就同时证明了「用了存档 handle」和「没有读镜像」。
	map.country_slot_arr[start_cell] = 7
	var host := WorldRuntimeHost.new()
	host._current_map = map
	host._pending_load_bundle = {
		"sections": {
			"player_context": {
				"start_cell": start_cell,
				"player_country_handle": 3,
			},
		},
	}
	_expect("load resolves player slot from the saved handle before providers",
		host._resolve_player_country_slot() == 3)
	_expect("load enables fog from pending player_context before providers",
		host._resolve_fog_of_war_enabled())
	host.free()


class NoSavedPlayerContext extends WorldRuntimeHost:
	func _game_flow_service() -> Node:
		return null


func _test_save_restore_without_start_cell_refuses_load() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var host := NoSavedPlayerContext.new()
	host._current_map = map
	host.fog_of_war_enabled = true
	host._pending_load_bundle = {"sections": {"player_context": {}}}
	_expect("unresolved player start cell is -1",
		int(host._resolve_player_start_cell()) < 0)
	_expect("fog stays on when the player start is unresolved",
		host.fog_of_war_enabled and host._resolve_fog_of_war_enabled())
	var finalized: Dictionary = host.finalize_save_restore_visuals()
	var vision: Dictionary = finalized.get("vision", {})
	_expect("load without a resolvable start cell is refused",
		not bool(vision.get("ok", true)))
	_expect("refusal reports player_country_unbound",
		String(vision.get("code", "")) == "player_country_unbound")
	host.free()


## 平原上：源格必可见，可见集连通且远小于全图，边界不可见。
func _test_flat_terrain_radius() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var world := WorldData.new()
	var src := _center_index(map)
	map.country_slot_arr[src] = 0
	var report: Dictionary = VisionSolver.solve(map, world, 0)
	_expect("flat solve succeeds", bool(report.get("ok", false)))
	_expect("source cell is visible", map.visible_arr[src] == 1)
	var visible := int(report.get("visible", 0))
	_expect("flat vision is bounded", visible > 6 and visible < map.cell_count())
	_expect("explored covers exactly the visible set on first solve",
		int(report.get("explored", 0)) == visible)
	_expect("k is saturated at the source", map.fog_k_arr[src] >= 200)
	_expect("k is zero far from the source", map.fog_k_arr[_far_index(map, src)] == 0)


## 移动部队也是视野源，但其预算必须低于同一格的城市/领土源。
func _test_military_source_is_smaller_than_city() -> void:
	var src := _center_index(_make_map(LF.PLAIN, VEG.NONE))
	var city_map := _make_map(LF.PLAIN, VEG.NONE)
	city_map.country_slot_arr[src] = 0
	var city := VisionSolver.solve(city_map, WorldData.new(), 0)
	var army_map := _make_map(LF.PLAIN, VEG.NONE)
	var army := VisionSolver.solve(army_map, WorldData.new(), 0,
		PackedInt32Array([src]))
	_expect("military source solve succeeds", bool(army.get("ok", false)))
	_expect("military source cell is visible", army_map.visible_arr[src] == 1)
	_expect("military source is reported", int(army.get("military_sources", 0)) == 1)
	_expect("military vision is smaller than city vision",
		int(army.get("visible", 0)) < int(city.get("visible", 0)))


## 山顶看得远、雨林里看得近。这是「地形感知」这条设计成立与否的唯一硬指标。
func _test_terrain_awareness() -> void:
	var peak_map := _make_map(LF.PLAIN, VEG.NONE)
	var peak_src := _center_index(peak_map)
	peak_map.country_slot_arr[peak_src] = 0
	peak_map.landform_arr[peak_src] = LF.PEAK
	var peak: Dictionary = VisionSolver.solve(peak_map, WorldData.new(), 0)

	var flat_map := _make_map(LF.PLAIN, VEG.NONE)
	var flat_src := _center_index(flat_map)
	flat_map.country_slot_arr[flat_src] = 0
	var flat: Dictionary = VisionSolver.solve(flat_map, WorldData.new(), 0)

	var jungle_map := _make_map(LF.PLAIN, VEG.TROPICAL_RAINFOREST)
	var jungle_src := _center_index(jungle_map)
	jungle_map.country_slot_arr[jungle_src] = 0
	var jungle: Dictionary = VisionSolver.solve(jungle_map, WorldData.new(), 0)

	_expect("a peak sees further than flat ground",
		int(peak.get("visible", 0)) > int(flat.get("visible", 0)))
	_expect("rainforest blocks more sight than open plain",
		int(jungle.get("visible", 0)) < int(flat.get("visible", 0)))


## explored 只增不减：领土迁走之后，旧领土仍然是「已探索」，而不再「可见」。
func _test_explored_is_monotonic() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var world := WorldData.new()
	var first := _center_index(map)
	map.country_slot_arr[first] = 0
	var before: Dictionary = VisionSolver.solve(map, world, 0)
	var explored_before := int(before.get("explored", 0))

	map.country_slot_arr[first] = -1
	var second := _index_at(map, 1, 1)
	map.country_slot_arr[second] = 0
	var after: Dictionary = VisionSolver.solve(map, world, 0)

	_expect("relocated territory keeps prior exploration",
		int(after.get("explored", 0)) >= explored_before)
	_expect("abandoned homeland is explored but no longer visible",
		map.explored_arr[first] == 1 and map.visible_arr[first] == 0)
	_expect("abandoned homeland reads as FOG_EXPLORED",
		VisionSolver.fog_state(map, first) == VisionSolver.FOG_EXPLORED)
	_expect("new homeland reads as FOG_VISIBLE",
		VisionSolver.fog_state(map, second) == VisionSolver.FOG_VISIBLE)


## 共边格必须硬可见：即使 view_block 全满（扣穿 BASE_BUDGET），领土六邻接
## 也不能停在未探索——这是开拓后「贴边看得见却显示未探索」的回归锁。
func _test_territory_ring_always_visible() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var world := WorldData.new()
	VisionSolver.bake_static_fields(map, world)
	var src := _center_index(map)
	map.country_slot_arr[src] = 0
	for i in range(world.cell_view_block.size()):
		world.cell_view_block[i] = 60
	var report: Dictionary = VisionSolver.solve(map, world, 0)
	_expect("max-block solve succeeds", bool(report.get("ok", false)))
	_expect("source remains visible under max block", map.visible_arr[src] == 1)
	var neighbors: PackedInt32Array = map.neighbor_indices_packed()
	var ring := 0
	for d in range(6):
		var nb: int = neighbors[src * 6 + d]
		if nb < 0:
			continue
		ring += 1
		_expect("territory neighbor %d is hard-visible" % nb, map.visible_arr[nb] == 1)
		_expect("territory neighbor %d is explored" % nb, map.explored_arr[nb] == 1)
		_expect("territory neighbor %d is FOG_VISIBLE" % nb,
			VisionSolver.fog_state(map, nb) == VisionSolver.FOG_VISIBLE)
	_expect("source has at least one graph neighbor", ring > 0)


## 三态门控与「迷雾关闭」直通路径。UI 与 shader 都只认这三个数组，
## 所以关掉迷雾必须表现成「全图已探索且可见」，而不是各消费点自己再判一次开关。
func _test_fog_state_and_disabled_path() -> void:
	var map := _make_map(LF.PLAIN, VEG.NONE)
	var src := _center_index(map)
	map.country_slot_arr[src] = 0
	VisionSolver.solve(map, WorldData.new(), 0)
	_expect("distant cell reads as FOG_UNEXPLORED",
		VisionSolver.fog_state(map, _far_index(map, src)) == VisionSolver.FOG_UNEXPLORED)

	var disabled: Dictionary = VisionSolver.mark_all_visible(map)
	_expect("disabled fog marks every cell visible",
		int(disabled.get("visible", 0)) == map.cell_count())
	_expect("disabled fog saturates k everywhere", map.fog_k_arr[0] == 255 \
		and map.fog_k_arr[map.cell_count() - 1] == 255)

	# 数组从未解算过时必须放行，否则没接线的测试场景会被界面锁死。
	var fresh := _make_map(LF.PLAIN, VEG.NONE)
	fresh.visible_arr = PackedByteArray()
	fresh.explored_arr = PackedByteArray()
	_expect("unsolved map falls back to fully visible",
		VisionSolver.fog_state(fresh, 0) == VisionSolver.FOG_VISIBLE)


# --- 测试夹具 -------------------------------------------------

func _make_map(landform: int, vegetation: int) -> MapData:
	var map := MapData.new(WIDTH, HEIGHT)
	for row in range(HEIGHT):
		for col in range(WIDTH):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = landform
			cell.vegetation = vegetation
			map.set_cell(cell)
	map.rebuild_soa_from_cells()
	map.country_slot_arr.resize(map.cell_count())
	for i in range(map.cell_count()):
		map.country_slot_arr[i] = -1
	return map


func _index_at(map: MapData, col: int, row: int) -> int:
	var cell := map.get_cell_by_cube(HexUtils.offset_to_cube(col, row))
	return int(cell.index) if cell != null else -1


func _center_index(map: MapData) -> int:
	return _index_at(map, WIDTH / 2, HEIGHT / 2)


## 与源格隔了整整半张图的格子，保证落在任何合理视距之外。
func _far_index(map: MapData, _src: int) -> int:
	return _index_at(map, 0, 0)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
