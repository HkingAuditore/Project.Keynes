extends RefCounted

## Projects committed research and pending player receipts.


static func _configure_queues(owner: TechnologyWorkspace) -> void:
	for domain in range(mini(TechnologyWorkspace.DOMAIN_COUNT, owner._state.queue_headers.size())):
		var accent := owner._domain_accent(domain)
		var header: Dictionary = owner._state.queue_headers[domain]
		(header.icon as IconBadge).set_semantic(
			IconCatalog.technology_domain_semantic(owner._domain_id(domain)), accent)
		var name_label := header.name as Label
		name_label.text = owner._domain_name(domain)
		name_label.add_theme_color_override("font_color",
			accent.lerp(UITokens.DOSSIER_INK, 0.6))



static func _research_state_signature(owner: TechnologyWorkspace) -> int:
	return hash([
		int(owner._research.get("generation", 0)),
		int(owner._research.get("technology_points_stock", 0)),
		int(owner._research.get("country_cash", 0)),
		int(owner._research.get("purchased_total", 0)),
		int(owner._research.get("consumed_total", 0)),
		int(owner._research.get("progress_total", 0)),
		int(owner._research.get("deferred_unallocated_points", 0)),
		bool(owner._research.get("auto_purchase_enabled", false)),
		owner._research.get("technology_previews", {}),
		owner._research.get("technology_states", PackedInt32Array()),
		owner._research.get("technology_progress", PackedInt64Array()),
		owner._research.get("queue_offsets", PackedInt32Array()),
		owner._research.get("queue_technology_indices", PackedInt32Array()),
		owner._research.get("domain_weights_bp", PackedInt32Array()),
		owner._research.get("research_signal_snapshot", {}),
		owner._development.get("progress_by_signal", {}),
		owner._optimistic_queue.keys(),
		owner._current_day,
		owner._procurement,
		owner._procurement_policy(),
	])



static func _apply_research(owner: TechnologyWorkspace, force: bool = false) -> void:
	var signature := owner._research_state_signature()
	if not force and signature == owner._state.research_signature:
		if owner._overview_host != null and owner._overview_host.visible:
			_refresh_global_bonuses(owner)
		return
	owner._state.research_signature = signature
	owner._refresh_count += 1
	var research_states: PackedInt32Array = owner._research.get(
		"technology_states", PackedInt32Array()).duplicate()
	var research_progress: PackedInt64Array = owner._research.get(
		"technology_progress", PackedInt64Array())
	var offsets: PackedInt32Array = owner._research.get(
		"queue_offsets", PackedInt32Array()).duplicate()
	var technologies: PackedInt32Array = owner._research.get(
		"queue_technology_indices", PackedInt32Array()).duplicate()
	# Optimistic overlay is presentation-only. Never bake it into `_research`
	# or a COMMIT receipt that clears the queue leaves a fake 「研究中」 forever.
	owner._overlay_optimistic_into(research_states, offsets, technologies)
	var states := owner._presentation_states(research_states)
	var progress := owner._presentation_progress(research_progress)
	var relations_changed := states != owner._state.last_states
	owner._state.last_states = states
	if relations_changed or force:
		owner._detail.subjects = TechnologyWorkspace.TechnologyDetails.public_subjects(owner, states)
	if owner._state.compass != null:
		owner._state.compass.sync_states(states, owner._research.get("technology_previews", {}))
		if owner._available != null and owner._available.has_method("set_compass"):
			owner._available.set_compass(owner._state.compass, owner._state.endowment_only)
	if force or relations_changed or owner._tree.visible:
		owner._tree.patch_states(states, progress)
	# Unknown-node condition summaries depend only on the states, the signal
	# evidence and development progress. Most research days change none of them
	# (only progress points move), so reuse the last result instead of
	# re-evaluating every visible node's conditions each day.
	var snapshot: Dictionary = owner._research.get("research_signal_snapshot", {})
	var summary_key := hash([
		states,
		snapshot.get("signal_ids", PackedInt32Array()),
		snapshot.get("counts", PackedInt32Array()),
		snapshot.get("first_days", PackedInt64Array()),
		snapshot.get("first_cells", PackedInt32Array()),
		owner._development.get("progress_by_signal", {}),
	])
	var evidence_changed := summary_key != owner._state.unknown_summary_key
	if evidence_changed:
		owner._state.unknown_summary_key = summary_key
		owner._state.unknown_summaries = \
			TechnologyWorkspace.TechnologyDetails._unknown_condition_summaries(owner, states)
		owner._tree.set_unknown_condition_summaries(owner._state.unknown_summaries)
	if force or owner._available.visible:
		owner._available.set_clue_reader(owner._condition_items, summary_key)
		owner._available.patch_states(states, progress)
	if owner._overview_host != null and owner._overview_host.visible:
		owner._overview.patch_states(states)
		_refresh_global_bonuses(owner)
	var weights: PackedInt32Array = owner._research.get("domain_weights_bp",
		PackedInt32Array([2500, 2500, 2500, 2500]))
	owner._dial.set_weights(weights)
	owner._apply_budget_notice()
	owner._patch_queues(research_states, research_progress, weights,
		offsets, technologies)
	owner._sample_history()
	owner._state.schedule_inputs = {"states": research_states, "progress": research_progress,
		"offsets": offsets, "technologies": technologies}
	owner._patch_schedule(research_states, research_progress, weights, offsets, technologies)
	owner._update_kpis(research_states)
	if owner._initial_focus_pending:
		owner._apply_default_focus()
	owner._refresh_detail(relations_changed or evidence_changed or force)
	if not owner._optimistic_queue.is_empty():
		owner.set_process(true)


static func _refresh_global_bonuses(owner: TechnologyWorkspace) -> void:
	if owner._bonus_list == null or not owner._bonus_list.has_method("set_groups"):
		return
	var projected := TechnologyGlobalBonuses.project(
		owner._state.bonus_generator, int(owner._research.get("country_handle", 0)))
	owner._bonus_list.set_groups(
		projected.get("groups", []), int(projected.get("signature", 0)))



static func _optimistic_domain(owner: TechnologyWorkspace, entry) -> int:
	if entry is Dictionary:
		return int((entry as Dictionary).get("domain", -1))
	return int(entry)



static func _optimistic_request_id(owner: TechnologyWorkspace, entry) -> int:
	if entry is Dictionary:
		return int((entry as Dictionary).get("request_id", 0))
	return 0



static func _overlay_optimistic_into(owner: TechnologyWorkspace, states: PackedInt32Array, offsets: PackedInt32Array,
		technologies: PackedInt32Array, erase_confirmed: bool = true) -> void:
	if owner._optimistic_queue.is_empty():
		return
	if offsets.size() < TechnologyWorkspace.DOMAIN_COUNT + 1:
		offsets.resize(TechnologyWorkspace.DOMAIN_COUNT + 1)
		offsets[0] = 0
		for domain_cursor in range(1, TechnologyWorkspace.DOMAIN_COUNT + 1):
			offsets[domain_cursor] = technologies.size()
	var confirmed: Array[int] = []
	for tech_index_value in owner._optimistic_queue.keys():
		var tech_index := int(tech_index_value)
		if tech_index < 0 or tech_index >= states.size():
			confirmed.append(tech_index)
			continue
		# Authoritative queued / pending / owned means the optimistic row is done.
		if int(states[tech_index]) >= 3:
			confirmed.append(tech_index)
			continue
		var domain := owner._optimistic_domain(owner._optimistic_queue[tech_index_value])
		if domain < 0 or domain >= TechnologyWorkspace.DOMAIN_COUNT:
			confirmed.append(tech_index)
			continue
		var already := false
		for queued_index in technologies:
			if int(queued_index) == tech_index:
				already = true
				break
		if already:
			confirmed.append(tech_index)
			continue
		states[tech_index] = 3
		var insert_at := int(offsets[domain + 1])
		technologies.insert(insert_at, tech_index)
		for domain_cursor in range(domain + 1, TechnologyWorkspace.DOMAIN_COUNT + 1):
			offsets[domain_cursor] = int(offsets[domain_cursor]) + 1
	if erase_confirmed:
		for tech_index in confirmed:
			owner._optimistic_queue.erase(tech_index)



static func _resolve_research_handle(owner: TechnologyWorkspace) -> int:
	var handle := owner._state.optimistic_country_handle
	if handle == 0:
		handle = int(owner._research.get("country_handle", 0))
	if handle == 0 and owner._player_controller != null \
			and owner._player_controller.has_method("get_player_country_handle"):
		handle = int(owner._player_controller.get_player_country_handle())
	return handle



static func _force_apply_live_research(owner: TechnologyWorkspace) -> bool:
	if owner._player_controller == null:
		return false
	var facade = null
	if owner._player_controller.has_method("get_country_facade"):
		facade = owner._player_controller.get_country_facade()
	if facade == null or not facade.has_method("research_snapshot"):
		return false
	var handle := owner._resolve_research_handle()
	if handle == 0:
		if not owner._state.optimistic_reconcile_fail_logged:
			owner._state.optimistic_reconcile_fail_logged = true
			print("[tech-ui] live research apply skipped: country_handle=0")
		return false
	var live: Dictionary = facade.research_snapshot(handle)
	if live.is_empty() or (live.has("ok") and not bool(live.get("ok", false))):
		return false
	var live_states = live.get("technology_states", null)
	if not live_states is PackedInt32Array:
		return false
	live["country_cash"] = owner._research.get("country_cash", live.get("country_cash", 0))
	owner._research = live
	owner._has_valid_research = true
	owner._apply_research()
	return true



static func _reconcile_optimistic_from_live_snapshot(owner: TechnologyWorkspace) -> void:
	if owner._optimistic_queue.is_empty() or owner._player_controller == null:
		return
	var facade = null
	if owner._player_controller.has_method("get_country_facade"):
		facade = owner._player_controller.get_country_facade()
	if facade == null or not facade.has_method("research_snapshot"):
		return
	var handle := owner._resolve_research_handle()
	if handle == 0:
		if not owner._state.optimistic_reconcile_fail_logged:
			owner._state.optimistic_reconcile_fail_logged = true
			print("[tech-ui] optimistic reconcile skipped: country_handle=0")
		return
	var live: Dictionary = facade.research_snapshot(handle)
	if live.is_empty() or (live.has("ok") and not bool(live.get("ok", false))):
		return
	var live_states = live.get("technology_states", null)
	if not live_states is PackedInt32Array:
		return
	var states: PackedInt32Array = live_states
	var live_stock := int(live.get("technology_points_stock", -1))
	var live_consumed := int(live.get("consumed_total", -1))
	# Starter knowledge costs the entire treasury grant. When stock/consumed move
	# after an optimistic enqueue, the worker already finished the node even if
	# our local definition index and the states array briefly disagree.
	var authority_moved := (
		(owner._state.optimistic_baseline_stock >= 0 and live_stock >= 0
			and live_stock != owner._state.optimistic_baseline_stock)
		or (owner._state.optimistic_baseline_consumed >= 0 and live_consumed >= 0
			and live_consumed != owner._state.optimistic_baseline_consumed)
		or int(live.get("generation", -1)) != int(owner._research.get("generation", -1))
	)
	var cleared := false
	var remaining: Array = owner._optimistic_queue.keys()
	for tech_index_value in remaining:
		var tech_index := int(tech_index_value)
		var entry = owner._optimistic_queue[tech_index_value]
		if owner._optimistic_request_id(entry) != 0:
			continue
		var technology_id := ""
		if entry is Dictionary:
			technology_id = String((entry as Dictionary).get("technology_id", ""))
		var resolved := tech_index
		if not technology_id.is_empty() and owner._technology_indices.has(technology_id):
			resolved = int(owner._technology_indices[technology_id])
		var authoritative_state := -1
		if resolved >= 0 and resolved < states.size():
			authoritative_state = int(states[resolved])
		elif tech_index >= 0 and tech_index < states.size():
			authoritative_state = int(states[tech_index])
		if authoritative_state >= 3 or authority_moved:
			owner._optimistic_queue.erase(tech_index)
			cleared = true
	if cleared or authority_moved:
		live["country_cash"] = owner._research.get("country_cash", live.get("country_cash", 0))
		owner._research = live
		owner._has_valid_research = true
		if owner._optimistic_queue.is_empty():
			owner._state.optimistic_baseline_stock = -1
			owner._state.optimistic_baseline_consumed = -1
			owner._state.optimistic_reconcile_fail_logged = false
		owner._apply_research()
		print("[tech-ui] optimistic reconciled gen=%d stock=%d consumed=%d queued_left=%d" % [
			int(live.get("generation", -1)), live_stock, live_consumed,
			owner._optimistic_queue.size()])



static func _poll_optimistic_receipts(owner: TechnologyWorkspace) -> void:
	if owner._optimistic_queue.is_empty() or owner._player_controller == null:
		return
	var facade = null
	if owner._player_controller.has_method("get_country_facade"):
		facade = owner._player_controller.get_country_facade()
	if facade == null or not facade.has_method("poll_worker_command_receipts"):
		return
	var pending_changed := false
	var rejected_message := ""
	for _page in range(16):
		var batch: Dictionary = facade.poll_worker_command_receipts(
			owner._receipt_cursor, 512)
		var next_cursor := int(batch.get("last_publication_sequence", owner._receipt_cursor))
		var receipts: Array = batch.get("receipts", [])
		owner._receipt_cursor = next_cursor
		for row: Dictionary in receipts:
			var request_id := int(row.get("request_id", 0))
			if request_id == 0:
				continue
			var status := String(row.get("status", ""))
			if status not in ["Committed", "RejectedAtExecution"]:
				continue
			for tech_index in owner._optimistic_queue.keys():
				if owner._optimistic_request_id(owner._optimistic_queue[tech_index]) != request_id:
					continue
				var entry = owner._optimistic_queue[tech_index]
				var tech_id := String((entry as Dictionary).get("technology_id", "")) if entry is Dictionary else ""
				var reason := String(row.get("reason", "")).strip_edges()
				print("[tech-ui] receipt id=%s request=%d status=%s reason=%s" % [
					tech_id, request_id, status, reason])
				owner._optimistic_queue.erase(tech_index)
				pending_changed = true
				if status == "RejectedAtExecution":
					var message := owner._research_command_message(reason)
					if message == "当前无法加入研究队列。" and not reason.is_empty():
						message = reason
					rejected_message = message
		if receipts.size() < 512 or owner._optimistic_queue.is_empty():
			break
	if pending_changed and not owner._force_apply_live_research():
		owner._apply_research()
	if not rejected_message.is_empty():
		owner._detail.mark_rejected(rejected_message)
