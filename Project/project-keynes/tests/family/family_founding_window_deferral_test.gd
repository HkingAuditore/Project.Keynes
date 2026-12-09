extends SceneTree

## 与 narrative_window_deferral_test.gd 对齐：玩家正开着自己的窗口（或大典演出中）时，
## 望族兴起 / 分支立族不再强关面板或抢镜头，改为静置并响一次提示音；
## 窗口关闭后经 notify_workspace_closed -> recheck_narrative_popup 延后一拍接上展示。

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
		"reason": "family_founding_choice_required",
		"family_offer": offer,
	}

	# 1. 工作区打开时静置：不弹窗、不装饰、不发变更信号，且提示音只响一次。
	controller._sync_family_founding_offer()
	controller._sync_family_founding_offer()
	var held_workspace := controller.is_family_founding_deferred() \
		and ui.displayed.is_empty() \
		and economy.decorated.is_empty() \
		and emitted.is_empty() \
		and cue.cues == [ProgressionScript.FAMILY_FOUNDING_DEFERRAL_CUE]

	# 2. 工作区关闭但时代大典仍在播：仍继续静置。
	ui.workspace_open = false
	ui.ceremony_playing = true
	var overlays = OverlaysScript.new()
	overlays.notify_workspace_closed({"_player_controller": controller})
	await process_frame
	var held_ceremony := controller.is_family_founding_deferred() \
		and ui.displayed.is_empty() \
		and cue.cues.size() == 1

	# 3. 大典结束后再次通知关窗：延后一拍恢复展示并清掉静置标记。
	ui.ceremony_playing = false
	overlays.notify_workspace_closed({"_player_controller": controller})
	await process_frame
	var presented := not controller.is_family_founding_deferred() \
		and ui.displayed.size() == 1 \
		and int(ui.displayed[0].get("offer_id", 0)) == 42 \
		and economy.decorated == [42] \
		and emitted.size() == 1

	# 4. 后台确认解除：关闭弹窗。
	runtime_host.view = {"reason": ""}
	controller._sync_family_founding_offer()
	var settled := not controller.is_family_founding_deferred() \
		and ui.closed_count == 1 \
		and emitted.size() == 2 and emitted[1].is_empty()

	# 5. 若静置期间确认被解除（例如隐藏弹窗或后台已自动处理），静置状态也应清空。
	ui.workspace_open = true
	runtime_host.view = {
		"reason": "family_founding_choice_required",
		"family_offer": {"offer_id": 43, "generation": 1, "cell": 7, "candidates": [{}, {}, {}]},
	}
	controller._sync_family_founding_offer()
	var deferred_second := controller.is_family_founding_deferred()
	runtime_host.view = {"reason": ""}
	controller._sync_family_founding_offer()
	var cleared_while_deferred := deferred_second and not controller.is_family_founding_deferred() \
		and ui.displayed.size() == 1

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

	controller.queue_free()
	cue.free()
	if prev_audio != null:
		prev_audio.name = "GameAudio"
	print("Family founding deferral: held_workspace=", held_workspace,
		" held_ceremony=", held_ceremony,
		" presented=", presented,
		" settled=", settled,
		" cleared_while_deferred=", cleared_while_deferred,
		" country_closing_unblocks=", country_closing_unblocks,
		" hidden_right_unblocks=", hidden_right_unblocks,
		" dispatch_notified=", dispatch_notified)
	quit(0 if (held_workspace and held_ceremony and presented and settled
		and cleared_while_deferred and country_closing_unblocks
		and hidden_right_unblocks and dispatch_notified) else 1)
