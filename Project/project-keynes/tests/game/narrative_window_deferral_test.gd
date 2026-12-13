extends SceneTree

const Flow = preload("res://scripts/narrative/narrative_event_flow.gd")


class PublishedStory extends RefCounted:
	var offer := {"offer_id": 31, "offer_generation": 4, "event_id": "evt.ages.first_seed",
		"default_option_index": 0, "options": [{"text": "继续"}]}

	func active_offer() -> Dictionary:
		return offer


class ControllerProbe extends Node:
	var requests: Array[Dictionary] = []
	var flow: NarrativeEventFlow

	func request_command(_command: StringName, args: Dictionary) -> Dictionary:
		requests.append(args)
		return {"ok": true}

	func recheck_narrative_popup() -> void:
		flow.try_present()


class DialogProbe extends RefCounted:
	var displayed: Array[Dictionary] = []
	var opened := false
	var workspace_open := true

	func is_player_workspace_open() -> bool: return workspace_open
	func is_narrative_event_modal_open() -> bool: return opened

	func show_narrative_event_offer(offer: Dictionary) -> void:
		displayed.append(offer)
		opened = true

	func close_narrative_event_offer() -> void:
		opened = false


class AudioProbe extends Node:
	var cues: Array[StringName] = []

	func play_event_cue(cue: StringName) -> void:
		cues.append(cue)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var audio := root.get_node_or_null("GameAudio")
	if audio != null:
		audio.name = "GameAudioUnderTest"
	var cue := AudioProbe.new()
	cue.name = "GameAudio"
	root.add_child(cue)

	var clock := WorldClock.new()
	clock.set_speed(5.0)
	var controller := ControllerProbe.new()
	var story := PublishedStory.new()
	var dialog := DialogProbe.new()
	var flow := Flow.new()
	controller.flow = flow
	root.add_child(controller)
	flow.configure(controller, null, clock, dialog, story)
	var published: Array[Dictionary] = []
	flow.offer_changed.connect(func(offer: Dictionary) -> void: published.append(offer))
	flow.try_present()
	flow.try_present()
	# 发布 offer 只浮出地图提示：面板不弹、不停表、不发任何命令。
	var held := not flow.is_locked() and dialog.displayed.is_empty() \
		and cue.cues.is_empty() and controller.requests.is_empty() \
		and published == [story.offer] and not clock.paused

	# 玩家点击提示才展开面板；展开本身同样不暂停模拟。
	flow.open_from_marker(story.offer)
	var presented := dialog.displayed == [story.offer] and flow.is_locked() \
		and not clock.paused and controller.requests.is_empty()

	# GM 隐藏事件界面时，提示与面板一起收起，但仍不暂停模拟。
	flow.set_popups_suppressed(true)
	flow.try_present()
	var suppressed: bool = not flow.is_open() and not dialog.opened and controller.requests.is_empty() \
		and story.active_offer().offer_id == 31 and not clock.paused \
		and clock.speed_multiplier == 5.0

	# 1-3 阶软干预事件仍只浮出地图提示，不强制弹窗。
	flow.set_popups_suppressed(false)
	dialog.displayed.clear()
	published.clear()
	var soft_offer := {
		"offer_id": 32,
		"offer_generation": 1,
		"event_id": "evt.rebellion.soft",
		"meta": {"kind": "rebellion_soft", "stage": 3},
		"options": [{"text": "安抚"}],
	}
	story.offer = soft_offer
	flow.try_present()
	var soft_marker_only: bool = not flow.is_locked() and dialog.displayed.is_empty() \
		and published == [soft_offer]

	# 第 4 阶叛乱危机必须强制弹窗，并清掉地图气泡（不落到地图提示层）。
	var crisis_offer := {
		"offer_id": 33,
		"offer_generation": 1,
		"event_id": "evt.rebellion.crisis",
		"rebellion_offer": true,
		"meta": {"kind": "rebellion_crisis"},
		"options": [{"text": "全面招安"}, {"text": "全面平叛"}],
	}
	story.offer = crisis_offer
	flow.try_present()
	var crisis_forced: bool = flow.is_locked() and dialog.opened \
		and dialog.displayed == [crisis_offer] and published.size() == 2 \
		and published[1].is_empty()

	controller.flow = null
	controller.free()
	clock.free()
	cue.free()
	if audio != null:
		audio.name = "GameAudio"
	print("Narrative marker: held=", held, " presented=", presented, " suppressed=", suppressed,
		" soft_marker_only=", soft_marker_only, " crisis_forced=", crisis_forced)
	quit(0 if held and presented and suppressed and soft_marker_only and crisis_forced else 1)
