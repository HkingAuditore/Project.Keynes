extends SceneTree

const Flow = preload("res://scripts/narrative/narrative_event_flow.gd")
const Dialog = preload("res://scripts/ui/components/narrative_event_dialog.gd")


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

	# 普通外交使节（mandatory=false）只浮出地图提示，不强制弹窗。
	dialog.displayed.clear()
	published.clear()
	var treaty_offer := {
		"offer_id": 34,
		"offer_generation": 1,
		"event_id": "evt.diplomacy.open_borders",
		"meta": {"kind": "diplomacy", "mandatory": false},
		"options": [{"text": "同意"}, {"text": "拒绝"}],
	}
	story.offer = treaty_offer
	flow.try_present()
	var treaty_marker_only: bool = not flow.is_locked() and not dialog.opened \
		and dialog.displayed.is_empty() and published == [treaty_offer]

	# 强制外交事件（如敌方求和 / 参战请求，mandatory=true）必须与后台停表一致：强制弹窗并清掉地图提示。
	var peace_offer := {
		"offer_id": 35,
		"offer_generation": 1,
		"event_id": "evt.diplomacy.peace",
		"meta": {"kind": "diplomacy", "mandatory": true, "from_name": "肃慎"},
		"options": [{"text": "接受和议"}, {"text": "拒绝求和"}],
	}
	story.offer = peace_offer
	flow.try_present()
	var peace_forced: bool = flow.is_locked() and dialog.opened \
		and dialog.displayed == [peace_offer] and published.size() == 2 \
		and published[1].is_empty()

	# 旧存档中若防御协定(7)/互惠通商(8)/双边交易(9)曾误带 mandatory=true，仍按 proposal_kind 仅浮出气泡。
	var legacy_non_war_marker_only := true
	for idx in [7, 8, 9]:
		dialog.displayed.clear()
		published.clear()
		var legacy_offer := {
			"offer_id": 30 + idx,
			"offer_generation": 1,
			"event_id": "evt.diplomacy.trade_agreement",
			"meta": {"kind": "diplomacy", "proposal_kind": idx, "mandatory": true},
			"options": [{"text": "同意"}, {"text": "婉拒"}],
		}
		story.offer = legacy_offer
		flow.try_present()
		legacy_non_war_marker_only = legacy_non_war_marker_only \
			and not flow.is_locked() and not dialog.opened \
			and dialog.displayed.is_empty() and published == [legacy_offer]

	# 求援参战(6)仍为强制外交。
	var call_to_arms_offer := {
		"offer_id": 40,
		"offer_generation": 1,
		"event_id": "evt.diplomacy.call_to_arms",
		"meta": {"kind": "diplomacy", "proposal_kind": 6, "mandatory": false},
		"options": [{"text": "参战"}, {"text": "拒绝"}],
	}
	var call_to_arms_forced: bool = Flow.is_mandatory_offer(call_to_arms_offer)

	# 结算 record 含 null 可选字段（如旧存档或外交事件 record）时，show_outcome 不得崩溃。
	var real_dialog := Dialog.new()
	root.add_child(real_dialog)
	real_dialog.show_outcome({
		"record": {
			"offer_id": 35,
			"day": 8613,
			"date_text": "第 24 年 · 8 月 6 日",
			"cell_idx": 1,
			"event_id": "evt.diplomacy.peace",
			"title": "肃慎求和",
			"body_text": "使节呈上和书。",
			"speaker": null,
			"quote_text": null,
			"image_path": null,
			"tags": null,
			"meta": null,
			"is_ai_generated": null,
			"outcome_title": "拒绝求和",
			"outcome_narrative": "战事继续。",
		}
	})
	var outcome_ok: bool = real_dialog.is_offer_open() and real_dialog.visible
	real_dialog.free()

	controller.flow = null
	controller.free()
	clock.free()
	cue.free()
	if audio != null:
		audio.name = "GameAudio"
	print("Narrative marker: held=", held, " presented=", presented, " suppressed=", suppressed,
		" soft_marker_only=", soft_marker_only, " crisis_forced=", crisis_forced,
		" treaty_marker_only=", treaty_marker_only, " peace_forced=", peace_forced,
		" legacy_non_war_marker_only=", legacy_non_war_marker_only,
		" call_to_arms_forced=", call_to_arms_forced,
		" outcome_ok=", outcome_ok)
	quit(0 if held and presented and suppressed and soft_marker_only and crisis_forced \
		and treaty_marker_only and peace_forced and legacy_non_war_marker_only \
		and call_to_arms_forced and outcome_ok else 1)
