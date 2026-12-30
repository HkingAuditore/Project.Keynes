extends RefCounted

const Dawn := preload("res://scripts/game/dawn_chapters.gd")
const ChapterCardScene := preload("res://scenes/ui/dawn_chapter_card.tscn")
const SaveEntryScene := preload("res://scenes/ui/dawn_save_entry.tscn")

var _host: Control
var _chapter_cards: Array = []
var _selected_chapter: int = -1
var _has_campaign_progress: bool = false
var _has_incompatible_campaign: bool = false
var _primary_campaign_target: Dictionary = {}
var _checkpoint_available: Array[bool] = []
var _preview_initialized: bool = false
var _pending_confirm: Dictionary = {}


func attach(host: Control) -> void:
	_host = host
	var select_campaign := _host.get_node_or_null("%DawnCampaignSelectButton") as Button
	if select_campaign != null:
		select_campaign.pressed.connect(func() -> void: _select_campaign())
	var restart_btn := _host.get_node_or_null("%DawnRestartButton") as Button
	if restart_btn != null:
		restart_btn.pressed.connect(func() -> void: _confirm_dawn("campaign", "", ""))
	var primary_btn := _host.get_node_or_null("%DawnPrimaryActionButton") as Button
	if primary_btn != null:
		primary_btn.pressed.connect(_on_primary_action_pressed)
	var checkpoint_btn := _host.get_node_or_null("%DawnCheckpointButton") as Button
	if checkpoint_btn != null:
		checkpoint_btn.pressed.connect(_on_checkpoint_action_pressed)
	var cancel_btn := _host.get_node_or_null("%DawnConfirmCancelButton") as Button
	if cancel_btn != null:
		cancel_btn.pressed.connect(dismiss_confirm)
	var ok_btn := _host.get_node_or_null("%DawnConfirmOkButton") as Button
	if ok_btn != null:
		ok_btn.pressed.connect(_on_confirm_ok)


func dismiss_confirm() -> bool:
	if _host == null:
		return false
	var overlay := _host.get_node_or_null("%DawnConfirmOverlay") as Control
	if overlay == null or not overlay.visible:
		return false
	overlay.visible = false
	_pending_confirm.clear()
	return true


func refresh_mode_status() -> void:
	if _host == null:
		return
	var status_label := _host.get_node_or_null("%ModeDawnStatus") as Label
	if status_label == null:
		return
	var saves := _host.get_node_or_null("/root/GameSave")
	if saves == null or not saves.has_method("dawn_slots"):
		status_label.text = "未开始"
		return
	var summary := _inspect_saves(saves)
	var primary: Dictionary = summary.get("primary_resume", {})
	if primary.is_empty():
		status_label.text = "未开始"
	else:
		status_label.text = String(primary.get("badge", "进行中"))


func open(animate_preview: bool = true) -> void:
	if _host == null:
		return
	var saves := _host.get_node_or_null("/root/GameSave")
	var summary := _inspect_saves(saves) if (saves != null and saves.has_method("dawn_slots")) else {
		"primary_resume": {},
		"entries": [],
		"checkpoints": [],
	}
	_primary_campaign_target = summary.get("primary_resume", {})
	_has_campaign_progress = not _primary_campaign_target.is_empty()
	_has_incompatible_campaign = bool(summary.get("has_incompatible_campaign", false))
	_checkpoint_available.clear()
	var cp_list: Array = summary.get("checkpoints", [])
	for i in range(Dawn.TITLES.size()):
		_checkpoint_available.append(i < cp_list.size() and bool(cp_list[i]))
	_rebuild_campaign_section(summary)
	_rebuild_chapter_cards()
	_sync_dawn_map_preview(animate_preview or not _preview_initialized)
	_preview_initialized = true
	_select_campaign()


func _inspect_saves(saves: Node) -> Dictionary:
	var campaign: Array = saves.dawn_slots("campaign")
	var primary_resume: Dictionary = {}
	var entries: Array = []
	var has_incompatible_campaign := false
	for profile in ["campaign", "practice"]:
		var slots: Array = campaign if profile == "campaign" else saves.dawn_slots(profile)
		for slot in slots:
			if not bool(slot.get("loadable", false)):
				if profile == "campaign" and bool(slot.get("exists", false)):
					has_incompatible_campaign = true
				continue
			var slot_id := String(slot.get("slot_id", ""))
			var day_num := int(slot.get("day", 0))
			var title := "继续教学" if profile == "campaign" else "继续练习"
			var kind := "自动存档" if slot_id == "autosave" else "手动存档 " + slot_id.right(1)
			var item := {
				"profile": profile,
				"slot": slot_id,
				"source": "",
				"title": "%s · %s" % [title, kind],
				"meta": "第 %d 天" % day_num,
				"badge": "进行中 · 第 %d 天" % day_num,
				"button_text": "继续",
			}
			if profile == "campaign" and slot_id == "autosave":
				primary_resume = item
			else:
				entries.append(item)

	var checkpoints: Array = []
	var latest := ""
	var newest := ""
	for key in Dawn.CHECKPOINTS:
		var cp_slots: Array = saves.dawn_slots(key)
		var cp: Dictionary = cp_slots.back() if not cp_slots.is_empty() else {}
		var loadable := bool(cp.get("loadable", false))
		checkpoints.append(loadable)
		if loadable and String(cp.get("saved_at", "")) >= newest:
			latest = key
			newest = String(cp.get("saved_at", ""))

	if not latest.is_empty():
		var chapter: int = Dawn.CHECKPOINTS.find(latest)
		var chapter_title := String(Dawn.TITLES[chapter]) if chapter >= 0 else latest
		var cp_item := {
			"profile": "campaign",
			"slot": "autosave",
			"source": "checkpoint/" + latest,
			"title": "继续教学 · 章首 · " + chapter_title,
			"meta": "个人教学检查点",
			"badge": "已达章首 · " + chapter_title,
			"button_text": "继续",
		}
		if primary_resume.is_empty():
			primary_resume = cp_item
		else:
			entries.append(cp_item)

	return {
		"primary_resume": primary_resume,
		"entries": entries,
		"checkpoints": checkpoints,
		"has_incompatible_campaign": has_incompatible_campaign,
	}


func _rebuild_campaign_section(summary: Dictionary) -> void:
	var status_label := _host.get_node_or_null("%DawnCampaignStatus") as Label
	var saves_box := _host.get_node_or_null("%DawnCampaignSaves") as VBoxContainer
	var restart_btn := _host.get_node_or_null("%DawnRestartButton") as Button
	if status_label != null:
		if _has_campaign_progress:
			status_label.text = String(_primary_campaign_target.get("badge", ""))
		elif _has_incompatible_campaign:
			status_label.text = "旧版本进度已无法继续"
		else:
			status_label.text = ""
		status_label.visible = not status_label.text.is_empty()
	if restart_btn != null:
		restart_btn.visible = _has_campaign_progress
	if saves_box == null:
		return
	for child in saves_box.get_children():
		saves_box.remove_child(child)
		child.queue_free()
	var entries: Array = summary.get("entries", [])
	saves_box.visible = not entries.is_empty()
	for item in entries:
		var row := SaveEntryScene.instantiate() as Control
		var title_lbl := row.get_node("%TitleLabel") as Label
		var meta_lbl := row.get_node("%MetaLabel") as Label
		var action_btn := row.get_node("%ActionButton") as Button
		title_lbl.text = String(item.get("title", "继续"))
		meta_lbl.text = String(item.get("meta", ""))
		_host.call("_decorate_text_button", action_btn, String(item.get("button_text", "继续")), "history", 14)
		var profile := String(item.get("profile", "campaign"))
		var slot := String(item.get("slot", ""))
		var source := String(item.get("source", ""))
		action_btn.pressed.connect(func() -> void: _launch_dawn(profile, slot, source))
		saves_box.add_child(row)


func _rebuild_chapter_cards() -> void:
	var grid := _host.get_node_or_null("%DawnChaptersGrid") as GridContainer
	if grid == null:
		return
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	_chapter_cards.clear()
	for i in range(Dawn.TITLES.size()):
		var card := ChapterCardScene.instantiate() as Button
		var badge := "序章" if i == 0 else "第 %d 章" % i
		var key := String(Dawn.CHECKPOINTS[i])
		var title := String(Dawn.TITLES[i])
		var steps: Array = Dawn.STEPS[i]
		var first_step_id := String(steps[0]) if not steps.is_empty() else ""
		var first_goal := String(Dawn.CONTENT[first_step_id][0]) if Dawn.CONTENT.has(first_step_id) else ""
		var subtitle := "%d 步 · %s" % [steps.size(), first_goal] if not first_goal.is_empty() else "%d 步引导" % steps.size()
		var has_cp := i < _checkpoint_available.size() and _checkpoint_available[i]
		grid.add_child(card)
		card.call("configure", i, key, badge, title, subtitle, has_cp)
		var chapter_idx := i
		card.pressed.connect(func() -> void: _select_chapter(chapter_idx))
		_chapter_cards.append(card)


func _select_campaign() -> void:
	_selected_chapter = -1
	var select_btn := _host.get_node_or_null("%DawnCampaignSelectButton") as Button
	if select_btn != null:
		select_btn.set_pressed_no_signal(true)
	for card in _chapter_cards:
		if is_instance_valid(card):
			(card as Button).set_pressed_no_signal(false)
	_refresh_dossier()


func _select_chapter(index: int) -> void:
	_selected_chapter = clampi(index, 0, Dawn.TITLES.size() - 1)
	var select_btn := _host.get_node_or_null("%DawnCampaignSelectButton") as Button
	if select_btn != null:
		select_btn.set_pressed_no_signal(false)
	for i in range(_chapter_cards.size()):
		var card = _chapter_cards[i]
		if is_instance_valid(card):
			(card as Button).set_pressed_no_signal(i == _selected_chapter)
	_refresh_dossier()


func _refresh_dossier() -> void:
	var badge := _host.get_node_or_null("%DawnDossierBadge") as Label
	var title := _host.get_node_or_null("%DawnDossierTitle") as Label
	var body := _host.get_node_or_null("%DawnDossierBody") as Label
	var extra_row := _host.get_node_or_null("%DawnDossierExtraRow") as Control
	var primary_btn := _host.get_node_or_null("%DawnPrimaryActionButton") as Button

	if _selected_chapter < 0:
		if badge != null:
			badge.text = String(_primary_campaign_target.get("badge", "")) if _has_campaign_progress else ""
			badge.visible = not badge.text.is_empty()
		if title != null:
			title.text = "氏族的黎明"
		if body != null:
			if not _has_campaign_progress and _has_incompatible_campaign:
				body.text = "从河谷起点城市出发，按序体验全部八章教学。\n检测到旧版本教学进度，已无法继续，请重新开始或直接任选章节练习。"
			else:
				body.text = "从河谷起点城市出发，按序体验全部八章教学。"
		if extra_row != null:
			extra_row.visible = false
		if primary_btn != null:
			var label := "继续战役" if _has_campaign_progress else "开始战役"
			var icon := "history" if _has_campaign_progress else "play"
			_host.call("_decorate_text_button", primary_btn, label, icon, 16)
		return

	var i := _selected_chapter
	var prefix := "序章" if i == 0 else "第 %d 章" % i
	var has_cp := i < _checkpoint_available.size() and _checkpoint_available[i]
	if badge != null:
		badge.text = "已有章首" if has_cp else ""
		badge.visible = has_cp
	if title != null:
		title.text = "%s · %s" % [prefix, String(Dawn.TITLES[i])]
	if body != null:
		var lines := PackedStringArray()
		for step_id in Dawn.STEPS[i]:
			var entry: Array = Dawn.CONTENT.get(step_id, [])
			if not entry.is_empty():
				lines.append("• " + String(entry[0]))
		body.text = "\n".join(lines)
	if extra_row != null:
		extra_row.visible = has_cp
	if primary_btn != null:
		_host.call("_decorate_text_button", primary_btn, "开始练习", "play", 16)


func _on_primary_action_pressed() -> void:
	if _selected_chapter < 0:
		if _has_campaign_progress:
			_launch_dawn(
				String(_primary_campaign_target.get("profile", "campaign")),
				String(_primary_campaign_target.get("slot", "")),
				String(_primary_campaign_target.get("source", ""))
			)
		else:
			_launch_dawn("campaign", "", "")
		return
	var i := _selected_chapter
	_confirm_dawn("practice", "", "", i)


func _on_checkpoint_action_pressed() -> void:
	if _selected_chapter < 0:
		return
	var key := String(Dawn.CHECKPOINTS[_selected_chapter])
	_confirm_dawn("practice", "autosave", "checkpoint/" + key)


func _sync_dawn_map_preview(animate_reveal: bool) -> void:
	var preview := _host.get_node_or_null("%DawnMapPreview")
	if preview == null or not preview.has_method("set_preview_state"):
		return
	var title_lbl := preview.get_node_or_null("Margin/Column/HeaderRow/Title") as Label
	if title_lbl != null:
		title_lbl.text = "河谷地图"
	var seed_badge := preview.get_node_or_null("Margin/Column/HeaderRow/SeedBadge") as Control
	if seed_badge != null:
		seed_badge.visible = false
	var rule := preview.get_node_or_null("Margin/Column/Rule") as Control
	if rule != null:
		rule.visible = false
	var summary_grid := preview.get_node_or_null("Margin/Column/SummaryGrid") as Control
	if summary_grid != null:
		summary_grid.visible = false
	var peeked: Dictionary = PkmapIO.peek_pkmap(Dawn.MAP)
	var w := int(peeked.get("width", 40))
	var h := int(peeked.get("height", 28))
	preview.call("set_preview_state", {
		"country_name": "河谷氏族",
		"foreign_count": 5,
		"map_width": w,
		"map_height": h,
		"seed": 7321,
		"land_layout": "single",
		"land_layout_label": "",
		"num_continents": 1,
		"continent_size": 0.62,
		"sea_level": 0.44,
		"continent_spacing": 72,
		"island_amount": 18,
		"wetness": 62,
		"lake_density": 48,
		"river_density": 78,
		"volcano_amount": 20,
		"is_pkmap": true,
		"pkmap_file": "",
		"pkmap_meta": "",
	}, animate_reveal)


func _confirm_dawn(profile: String, slot: String, source: String, chapter: int = 0) -> void:
	var overlay := _host.get_node_or_null("%DawnConfirmOverlay") as Control
	if overlay == null:
		_launch_dawn(profile, slot, source, chapter)
		return
	_pending_confirm = {"profile": profile, "slot": slot, "source": source, "chapter": chapter}
	var title := _host.get_node_or_null("%DawnConfirmTitle") as Label
	if title != null:
		title.text = "开始分章练习" if profile == "practice" else "重新开始教学"
	var body := _host.get_node_or_null("%DawnConfirmBody") as Label
	if body != null:
		body.text = "练习将替换上次练习进度，战役进度保留。" if profile == "practice" else "重新开始将替换当前教学自动存档与检查点。"
	overlay.visible = true
	if not UIAnimation.reduced_motion():
		UIAnimation.crossfade(overlay, UITokens.ANIM_FAST)
	var ok_btn := _host.get_node_or_null("%DawnConfirmOkButton") as Button
	if ok_btn != null:
		ok_btn.grab_focus()


func _on_confirm_ok() -> void:
	var target := _pending_confirm.duplicate()
	dismiss_confirm()
	if not target.is_empty():
		_launch_dawn(
			String(target.get("profile", "campaign")),
			String(target.get("slot", "")),
			String(target.get("source", "")),
			int(target.get("chapter", 0))
		)


func _launch_dawn(profile: String, slot: String, source: String, chapter: int = 0) -> void:
	var saves := _host.get_node_or_null("/root/GameSave")
	if saves == null or not saves.use_dawn_profile(profile, source):
		_host._status_label.text = "正在存档，请稍后再试。"
		return
	var flow := _host.get_node_or_null("/root/GameFlow")
	var result: Dictionary = flow.begin_new_game(Dawn.config(chapter)) if slot.is_empty() else flow.begin_load_game(slot)
	if not bool(result.get("ok", false)):
		saves.use_dawn_profile("")
		_host._status_label.text = String(result.get("message", "无法启动新手教学。"))
