extends SceneTree

## 与 narrative_window_deferral_test.gd 对齐：望族兴起 / 分支立族不再强关面板、
## 不抢镜头、也不停表。后台发布 offer 后只装饰一次并发一次变更信号，地图上浮出
## 位图提示；玩家点击提示才展开原有面板。后台解除确认后收起提示与面板。

const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")
const ProgressionScript = preload("res://scripts/game/player_controller/progression.gd")
const OverlaysScript = preload("res://scripts/ui/game_ui/overlays.gd")
const CountryPanelScene = preload("res://scenes/ui/country_panel.tscn")
const ColonizationRoutesScript = preload("res://scripts/ui/game_ui/colonization_routes.gd")


class RightPanelProbe extends RefCounted:
	var visible := false
	var building_open := true

	func building_workspace_open() -> bool:
		return building_open

	func family_workspace_open() -> bool:
		return false

	func military_dossier_open() -> bool:
		return false


class WorkspaceHostProbe extends RefCounted:
	var _country_panel = null
	var _colonization_panel = null
	var _gm_console = null
	var _right_panel = null
	var _player_controller = null
	var _colonization_targeting: Dictionary = {}
	var _cell_hover_card = null
	var _dispatch_ui_suppressed := false
	var notify_count := 0

	func is_peace_window_open() -> bool:
		return false

	func is_era_panel_open() -> bool:
		return false

	func is_narrative_chronicle_open() -> bool:
		return false

	func is_annual_report_open() -> bool:
		return false

	func notify_workspace_closed() -> void:
		notify_count += 1


class RuntimeHostProbe extends RefCounted:
	var view: Dictionary = {}

	func player_confirmation_view() -> Dictionary:
		return view

	func current_map():
		return null


class EconomyFacadeProbe extends RefCounted:
	var decorated: Array[int] = []

	func decorate_family_founding_offer(offer: Dictionary) -> void:
		decorated.append(int(offer.get("offer_id", 0)))


class UiProbe extends RefCounted:
	var workspace_open := true
	var ceremony_playing := false
	var displayed: Array[Dictionary] = []
	var closed_count := 0

	func is_player_workspace_open() -> bool:
		return workspace_open

	func is_era_ceremony_playing() -> bool:
		return ceremony_playing

	func show_family_founding_offer(offer: Dictionary) -> void:
		displayed.append(offer)

	func close_family_founding_offer() -> void:
		closed_count += 1


class AudioProbe extends Node:
	var cues: Array[StringName] = []

	func play_event_cue(cue: StringName) -> void:
		cues.append(cue)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var prev_audio := root.get_node_or_null("GameAudio")
	if prev_audio != null:
		prev_audio.name = "GameAudioUnderTest"
	var cue := AudioProbe.new()
	cue.name = "GameAudio"
	root.add_child(cue)

	var controller = PlayerControllerScript.new()
	var runtime_host := RuntimeHostProbe.new()
	var economy := EconomyFacadeProbe.new()
	var ui := UiProbe.new()
	controller._runtime_host = runtime_host
	controller._economy_facade = economy
	controller._ui_manager = ui
	root.add_child(controller)

	var emitted: Array[Dictionary] = []
	controller.family_founding_offer_changed.connect(func(offer: Dictionary) -> void:
		emitted.append(offer))

	var offer := {
		"offer_id": 42,
		"generation": 1,
		"cell": 7,
		"kind": "FOUNDING",
		"candidates": [{}, {}, {}],
	}
	runtime_host.view = {
		"reason": "",
		"family_offer": offer,
	}

	# 1. 发布只浮出地图提示：不弹窗、不响提示音、只装饰一次、只发一次变更信号。
	controller._sync_family_founding_offer()
	controller._sync_family_founding_offer()
	var held_workspace := ui.displayed.is_empty() \
		and cue.cues.is_empty() \
		and economy.decorated == [42] \
		and emitted.size() == 1 \
		and int(emitted[0].get("offer_id", 0)) == 42

	# 2. 玩家自己开着窗口或大典在播，都不影响提示：同一 offer 不重复发布。
	ui.workspace_open = false
	ui.ceremony_playing = true
	var overlays = OverlaysScript.new()
	overlays.notify_workspace_closed({"_player_controller": controller})
	await process_frame
	var held_ceremony := ui.displayed.is_empty() \
		and cue.cues.is_empty() \
		and emitted.size() == 1

	# 3. 玩家点击地图提示才展开面板，展开的是已装饰的那份 offer。
	ui.ceremony_playing = false
	ui.show_family_founding_offer(emitted[0])
	var presented := ui.displayed.size() == 1 \
		and int(ui.displayed[0].get("offer_id", 0)) == 42 \
		and economy.decorated == [42] \
		and emitted.size() == 1

	# 4. 后台确认解除：关闭弹窗。
	runtime_host.view = {"reason": ""}
	controller._sync_family_founding_offer()
	var settled := ui.closed_count == 1 \
		and emitted.size() == 2 and emitted[1].is_empty()

	# 5. 新 offer 到来后再次浮出提示；若队列里还有下一条，选完当前 offer 后
	#    offer_id 会直接从 43 切到 44（不经过 0），必须关闭 43 的弹窗并发布 44 的提示；
	#    随后确认解除，提示与面板一并收起。
	ui.workspace_open = true
	runtime_host.view = {
		"reason": "",
		"family_offer": {"offer_id": 43, "generation": 1, "cell": 7, "candidates": [{}, {}, {}]},
	}
	controller._sync_family_founding_offer()
	var second_published := emitted.size() == 3 \
		and int(emitted[2].get("offer_id", 0)) == 43 \
		and economy.decorated == [42, 43] \
		and ui.displayed.size() == 1
	ui.show_family_founding_offer(emitted[2])
	runtime_host.view = {
		"reason": "",
		"family_offer": {"offer_id": 44, "generation": 1, "cell": 9, "candidates": [{}, {}, {}]},
	}
	controller._sync_family_founding_offer()
	var chained_offer_closed := second_published \
		and ui.closed_count == 2 \
		and emitted.size() == 4 \
		and int(emitted[3].get("offer_id", 0)) == 44 \
		and economy.decorated == [42, 43, 44]
	runtime_host.view = {"reason": ""}
	controller._sync_family_founding_offer()
	var cleared_while_deferred := chained_offer_closed \
		and ui.closed_count == 3 \
		and emitted.size() == 5 and emitted[4].is_empty()

	# 6. 真实 CountryPanel 淡出关闭期间：is_panel_open() 必须立即为 false，
	#    否则 notify_workspace_closed() 次帧重查时会误判卷宗仍开着，导致弹窗永久卡住。
	var country_panel = CountryPanelScene.instantiate()
	root.add_child(country_panel)
	await process_frame
	country_panel.show_section("economy", {})
	var host_probe := WorkspaceHostProbe.new()
	host_probe._country_panel = country_panel
	host_probe._player_controller = controller
	var country_open_blocks: bool = overlays.is_player_workspace_open(host_probe)
	country_panel.close_panel()
	var country_closing_immediate: bool = not country_panel.is_panel_open() \
		and not overlays.is_player_workspace_open(host_probe)
	country_panel.show_section("economy", {})
	var country_reopened: bool = country_panel.is_panel_open() \
		and overlays.is_player_workspace_open(host_probe)
	country_panel.close_panel()
	await process_frame
	var country_closing_unblocks: bool = country_open_blocks \
		and country_closing_immediate \
		and country_reopened \
		and not country_panel.is_panel_open() \
		and not overlays.is_player_workspace_open(host_probe)
	country_panel.queue_free()

	# 7. 右侧面板已隐藏时，残留的详情子页可见标记不得继续阻塞弹窗。
	var right_probe := RightPanelProbe.new()
	right_probe.visible = false
	right_probe.building_open = true
	var right_host := WorkspaceHostProbe.new()
	right_host._right_panel = right_probe
	var hidden_right_unblocks: bool = not overlays.is_player_workspace_open(right_host)

	# 8. 派遣 / 议和窗口在 _dispatch_ui_suppressed == false 路径关闭时也必须通知重查。
	var dispatch_host := WorkspaceHostProbe.new()
	dispatch_host._dispatch_ui_suppressed = false
	ColonizationRoutesScript._on_dispatch_closed(dispatch_host)
	var dispatch_notified: bool = dispatch_host.notify_count == 1

	# 9. 决策提示在细胞尚未进入视野/屏幕时收到 offer，进入后必须补播入场动画，
	#    不能永久停留在 modulate.a == 0（否则点击新手引导以外的玩家看不到立族图标）。
	var marker_layer := DecisionMarkerLayer.new()
	var marker_map := MapData.new(1, 1)
	var marker_cell := HexCell.new(0, 0)
	marker_map.set_cell(marker_cell)
	marker_map._cell_array.append(marker_cell)
	var marker_frame := MapDrawnFrame.new()
	marker_frame.attach(marker_map)
	marker_frame.valid = true
	marker_frame.day = 0
	marker_frame.logical_size = root.get_visible_rect().size
	marker_frame.explored = PackedByteArray([0])
	marker_frame.visible = PackedByteArray([0])
	var marker_cam := Camera2D.new()
	root.add_child(marker_cam)
	root.add_child(marker_layer)
	marker_layer._reduces_motion = true
	marker_layer._map = marker_map
	marker_layer._camera = marker_cam
	marker_layer.set_family_offer({"offer_id": 99, "generation": 1, "cell": 0, "candidates": [{}, {}, {}]})
	var hidden_before_visible: bool = marker_layer._family_marker.shown \
		and not marker_layer._family_marker.visible \
		and is_zero_approx(marker_layer._family_marker.modulate.a)
	marker_frame.explored = PackedByteArray([1])
	marker_frame.visible = PackedByteArray([1])
	await process_frame
	await process_frame
	var revealed_after_visible: bool = marker_layer._family_marker.visible \
		and is_equal_approx(marker_layer._family_marker.modulate.a, 1.0)
	var deferred_marker_reveals: bool = hidden_before_visible and revealed_after_visible
	marker_frame.detach(marker_map)
	marker_layer.queue_free()
	marker_cam.queue_free()

	controller.queue_free()
	cue.free()
	if prev_audio != null:
		prev_audio.name = "GameAudio"
	print("Family founding marker: held_workspace=", held_workspace,
		" held_ceremony=", held_ceremony,
		" presented=", presented,
		" settled=", settled,
		" cleared_while_deferred=", cleared_while_deferred,
		" country_closing_unblocks=", country_closing_unblocks,
		" hidden_right_unblocks=", hidden_right_unblocks,
		" dispatch_notified=", dispatch_notified,
		" deferred_marker_reveals=", deferred_marker_reveals)
	quit(0 if (held_workspace and held_ceremony and presented and settled
		and cleared_while_deferred and country_closing_unblocks
		and hidden_right_unblocks and dispatch_notified
		and deferred_marker_reveals) else 1)
