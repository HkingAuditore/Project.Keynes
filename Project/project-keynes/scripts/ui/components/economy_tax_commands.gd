extends RefCounted

## Submits tax requests and tracks the displayed receipts.


static func _on_rate_confirmed(owner: EconomyWorkspace, text: String, key: String, kind: String,
		mode_override: int = -1) -> void:
	var card: Dictionary = owner._rows.get(key, {})
	var prev_mode := owner._card_mode(card, kind) if not card.is_empty() else EconomyWorkspace.TAX_MODE_PERCENT_BP
	var prev_rate := int((card.rates as Dictionary).get(kind, 0)) if not card.is_empty() else 0
	if not card.is_empty() and (card.spins as Dictionary).has(kind):
		var spin := (card.spins as Dictionary)[kind] as SpinBox
		if mode_override >= 0 and mode_override != prev_mode:
			# 玩家在键盘上换了口径：先把下拉与解析口径对齐，再按新量纲解析，
			# 最后只落一条命令 —— 不必先发一条「归零」再发真正的税率。
			owner._apply_tax_mode(card, kind, spin, mode_override)
		var mode := owner._card_mode(card, kind)
		var fallback_value := TaxLaneEditor.currency_to_absolute_amount(float(spin.value)) \
			if mode == EconomyWorkspace.TAX_MODE_ABSOLUTE else TaxLaneEditor.percent_to_basis_points(float(spin.value))
		var fallback := prev_rate if mode == prev_mode else fallback_value
		var rate := TaxLaneEditor.parse_value_text(text, fallback, mode)
		if rate != fallback:
			owner._set_spin_basis_points(spin, rate, mode)
	owner._confirm_spin(key, kind, prev_mode, prev_rate)



static func _on_rate_text_changed(owner: EconomyWorkspace, text: String, key: String, kind: String) -> void:
	var card: Dictionary = owner._rows.get(key, {})
	if card.is_empty() or not (card.spins as Dictionary).has(kind):
		return
	var mode := owner._card_mode(card, kind)
	if mode != EconomyWorkspace.TAX_MODE_ABSOLUTE or text.strip_edges() in ["", "-", "+", ".", "-.", "+."]:
		return
	var spin := (card.spins as Dictionary)[kind] as SpinBox
	var line := spin.get_line_edit()
	if line != null and line.has_focus():
		return
	var fallback := int((card.rates as Dictionary).get(kind,
		TaxLaneEditor.currency_to_absolute_amount(float(spin.value))))
	var rate := TaxLaneEditor.parse_value_text(text, fallback, mode)
	if rate == fallback:
		return
	var shown := TaxLaneEditor._format_value(rate, mode, false)
	if line.text == shown:
		return
	line.set_block_signals(true)
	line.text = shown
	line.set_block_signals(false)



static func _on_rate_focus_entered(owner: EconomyWorkspace, key: String, kind: String) -> void:
	if owner._state.draft_commit_key == key and owner._state.draft_commit_kind == kind:
		owner._stop_draft_timer()



static func _on_rate_focus_exited(owner: EconomyWorkspace, key: String, kind: String) -> void:
	owner._confirm_spin(key, kind)



static func _on_rate_preview(owner: EconomyWorkspace, value: float, key: String, kind: String) -> void:
	var card: Dictionary = owner._rows.get(key, {})
	if card.is_empty():
		return
	var mode := owner._card_mode(card, kind)
	var rate := TaxLaneEditor.currency_to_absolute_amount(value) \
		if mode == EconomyWorkspace.TAX_MODE_ABSOLUTE else TaxLaneEditor.percent_to_basis_points(value)
	if bool(card.is_default):
		var authoritative := int((card.rates as Dictionary).get(kind, 0))
		if rate == authoritative and not owner._has_pending_default(kind):
			owner._preview_defaults.erase(kind)
		else:
			owner._preview_defaults[kind] = rate
		# Preview changes only presentation. The command remains confirmed on
		# Enter/focus loss and retains its next-day authoritative boundary.
		owner._refresh_page()
		return
	var item_id := String(card.item_id)
	if owner._pending.has("%s:%s" % [kind, item_id]):
		return
	var current := int((card.rates as Dictionary).get(kind, 0))
	var draft_key := owner._item_draft_key(kind, item_id)
	if rate == current:
		owner._draft_overrides.erase(draft_key)
		if owner._state.draft_commit_key == key and owner._state.draft_commit_kind == kind:
			owner._stop_draft_timer()
		return
	owner._draft_overrides[draft_key] = rate
	var spin := (card.spins as Dictionary)[kind] as SpinBox
	if spin.get_line_edit().has_focus():
		if owner._state.draft_commit_key == key and owner._state.draft_commit_kind == kind:
			owner._stop_draft_timer()
		return
	owner._schedule_draft_commit(key, kind)



static func _schedule_draft_commit(owner: EconomyWorkspace, key: String, kind: String) -> void:
	owner._state.draft_commit_key = key
	owner._state.draft_commit_kind = kind
	if owner._state.draft_timer != null:
		owner._state.draft_timer.start()



static func _stop_draft_timer(owner: EconomyWorkspace) -> void:
	if owner._state.draft_timer != null:
		owner._state.draft_timer.stop()
	owner._state.draft_commit_key = ""
	owner._state.draft_commit_kind = ""



static func _on_draft_commit_timeout(owner: EconomyWorkspace) -> void:
	var key := owner._state.draft_commit_key
	var kind := owner._state.draft_commit_kind
	owner._state.draft_commit_key = ""
	owner._state.draft_commit_kind = ""
	if key.is_empty() or kind.is_empty():
		return
	owner._confirm_spin(key, kind)



static func _item_draft_key(owner: EconomyWorkspace, kind: String, item_id: String) -> String:
	return "%s:%s" % [kind, item_id]


# Typing a rate is the override: a value equal to the inherited default clears
# the override instead, so no separate override toggle exists anywhere.
static func _confirm_spin(owner: EconomyWorkspace, key: String, kind: String,
		prev_mode: int = -1, prev_rate: int = 0) -> void:
	var card: Dictionary = owner._rows.get(key, {})
	if card.is_empty():
		return
	var spin := (card.spins as Dictionary)[kind] as SpinBox
	var mode := owner._card_mode(card, kind)
	var fallback := prev_rate if (prev_mode >= 0 and mode != prev_mode) \
		else int((card.rates as Dictionary).get(kind, 0))
	var rate := fallback
	if mode == EconomyWorkspace.TAX_MODE_ABSOLUTE:
		rate = TaxLaneEditor.parse_value_text(
			spin.get_line_edit().text, fallback, mode)
	else:
		rate = TaxLaneEditor.parse_rate_text(spin.get_line_edit().text, fallback)
	if rate != fallback:
		owner._set_spin_basis_points(spin, rate, mode)
	var current := int((card.rates as Dictionary).get(kind, 0))
	var mode_changed := prev_mode >= 0 and mode != prev_mode
	var overridden := bool((card.overridden as Dictionary).get(kind, false))
	var item_id := String(card.item_id)
	owner._draft_overrides.erase(owner._item_draft_key(kind, item_id))
	if owner._state.draft_commit_key == key and owner._state.draft_commit_kind == kind:
		owner._stop_draft_timer()
	if bool(card.is_default):
		if rate != current or mode_changed or owner._preview_defaults.has(kind):
			owner._submit_rate(kind, String(card.item_id), rate, true, mode, prev_mode, prev_rate)
		else:
			owner._preview_defaults.erase(kind)
			owner._refresh_page()
		return
	if not overridden and rate == owner._default_rate(kind) and mode == owner._default_mode(kind):
		if mode_changed:
			_restore_card_lane(owner, card, kind, prev_mode, prev_rate)
			owner._refresh_page()
		return
	if rate == current and not mode_changed and not overridden:
		return
	var default_rate := owner._default_rate(kind)
	if rate == default_rate and overridden and mode == owner._default_mode(kind):
		owner._clear_override(kind, String(card.item_id))
	elif rate != current or mode_changed:
		owner._submit_rate(kind, String(card.item_id), rate, false, mode, prev_mode, prev_rate)


static func _restore_card_lane(owner: EconomyWorkspace, card: Dictionary, kind: String,
		restore_mode: int, restore_rate: int) -> void:
	if card.is_empty():
		return
	(card.assessment_modes as Dictionary)[kind] = restore_mode
	(card.rates as Dictionary)[kind] = restore_rate
	var mode_button := (card.modes as Dictionary).get(kind) as OptionButton
	if mode_button != null:
		var select_index := mode_button.get_item_index(restore_mode)
		if select_index >= 0 and mode_button.selected != select_index:
			mode_button.select(select_index)
	if (card.spins as Dictionary).has(kind):
		owner._set_spin_basis_points((card.spins as Dictionary)[kind] as SpinBox,
			restore_rate, restore_mode)
	card["signature"] = ""



static func _default_mode(owner: EconomyWorkspace, kind: String) -> int:
	var kind_id := int(EconomyWorkspace.TAX_KIND.get(kind, -1))
	if owner._state.selected_district_id > 0 and kind_id >= 0:
		var entry := EconomyWorkspace.WorkspacePage.selected_district_entry(owner)
		var tp: Dictionary = entry.get("tax_policy", {})
		var d_defaults: PackedInt32Array = tp.get("defaults", PackedInt32Array())
		var d_modes: PackedInt32Array = tp.get("default_modes", PackedInt32Array())
		if kind_id < d_defaults.size() and int(d_defaults[kind_id]) != EconomyWorkspace.WorkspacePage.TAX_INHERIT \
				and kind_id < d_modes.size() and int(d_modes[kind_id]) != EconomyWorkspace.WorkspacePage.TAX_MODE_INHERIT:
			return int(d_modes[kind_id])
	var policy: Dictionary = owner._model.get("tax_policy", {})
	var modes: PackedInt32Array = policy.get(
		"default_assessment_modes", PackedInt32Array())
	if kind_id < 0 or kind_id >= modes.size():
		return EconomyWorkspace.TAX_MODE_PERCENT_BP
	return int(modes[kind_id])



static func _default_rate(owner: EconomyWorkspace, kind: String) -> int:
	if owner._preview_defaults.has(kind):
		return int(owner._preview_defaults[kind])
	var pending_default: Dictionary = owner._pending.get("%s:__default__" % kind, {})
	if pending_default.has("rate"):
		return int(pending_default.rate)
	var kind_id := int(EconomyWorkspace.TAX_KIND[kind])
	if owner._state.selected_district_id > 0:
		var entry := EconomyWorkspace.WorkspacePage.selected_district_entry(owner)
		var tp: Dictionary = entry.get("tax_policy", {})
		var d_defaults: PackedInt32Array = tp.get("defaults", PackedInt32Array())
		if kind_id < d_defaults.size() and int(d_defaults[kind_id]) != EconomyWorkspace.WorkspacePage.TAX_INHERIT:
			return int(d_defaults[kind_id])
	var policy: Dictionary = owner._model.get("tax_policy", {})
	var defaults := owner._basis_points_array(policy.get("default_rates_basis_points", PackedInt32Array()),
		policy.get("default_rates", PackedInt32Array()))
	return int(defaults[kind_id]) if kind_id < defaults.size() else 0



static func _on_reset_pressed(owner: EconomyWorkspace, key: String, kind: String) -> void:
	var card: Dictionary = owner._rows.get(key, {})
	if card.is_empty():
		return
	owner._clear_override(kind, String(card.item_id))



static func _clear_override(owner: EconomyWorkspace, kind: String, item_id: String) -> void:
	if owner._player_controller == null:
		return
	owner._draft_overrides.erase(owner._item_draft_key(kind, item_id))
	var district_id := owner._state.selected_district_id
	var result: Dictionary
	if district_id > 0:
		result = owner._player_controller.request_command(
			&"country.admin.district.tax.clear_override", {
				"district_id": district_id,
				"kind": int(EconomyWorkspace.TAX_KIND[kind]),
				"item_id": StringName(item_id),
			})
	else:
		result = owner._player_controller.request_command(
			&"country.tax.clear_override", {
				"kind": int(EconomyWorkspace.TAX_KIND[kind]), "item_id": StringName(item_id)})
	if bool(result.get("ok", false)):
		var default_rate := owner._default_rate(kind)
		var default_mode := owner._default_mode(kind)
		owner._mark_pending(kind, item_id, default_rate, "clear", default_mode)
		owner._submitted_tax["%s:%s" % [kind, item_id]] = {
			"rate": default_rate,
			"mode": default_mode,
			"has_override": false,
		}
		var card: Dictionary = owner._rows.get("%s:%s" % [owner._kind_page(kind), item_id], {})
		if not card.is_empty():
			var spin := (card.spins as Dictionary)[kind] as SpinBox
			owner._set_spin_basis_points(spin, default_rate, default_mode)
			spin.get_line_edit().add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
			(card.rates as Dictionary)[kind] = default_rate
			(card.assessment_modes as Dictionary)[kind] = default_mode
			var mode_button := (card.modes as Dictionary).get(kind) as OptionButton
			if mode_button != null:
				var select_index := mode_button.get_item_index(default_mode)
				if select_index >= 0 and mode_button.selected != select_index:
					mode_button.select(select_index)
			(card.overridden as Dictionary)[kind] = false
			((card.resets as Dictionary)[kind] as Button).visible = false
			owner._refresh_override_frame(card)
		if owner._tax_groups != null:
			owner._tax_groups.refresh_active_headers(owner._page, owner._rows)
	else:
		owner._set_status(String(result.get("message", result.get("reason", "无法恢复默认税率"))), true)



static func _submit_rate(owner: EconomyWorkspace, kind: String, item_id: String, rate: int, is_default: bool,
		mode: int = EconomyWorkspace.TAX_MODE_PERCENT_BP,
		rollback_mode: int = -1, rollback_rate: int = 0) -> void:
	if owner._player_controller == null:
		return
	var district_id := owner._state.selected_district_id
	var result: Dictionary
	if district_id > 0:
		if is_default:
			result = owner._player_controller.request_command(
				&"country.admin.district.tax.set_default", {
					"district_id": district_id,
					"kind": int(EconomyWorkspace.TAX_KIND[kind]),
					"rate_basis_points": rate,
					"tax_assessment_mode": mode,
				})
		else:
			result = owner._player_controller.request_command(
				&"country.admin.district.tax.set_override", {
					"district_id": district_id,
					"kind": int(EconomyWorkspace.TAX_KIND[kind]),
					"item_id": StringName(item_id),
					"rate_basis_points": rate,
					"tax_assessment_mode": mode,
				})
	elif is_default:
		result = owner._player_controller.request_command(&"country.tax.set_default", {
			"kind": int(EconomyWorkspace.TAX_KIND[kind]), "rate_basis_points": rate,
			"tax_assessment_mode": mode})
	else:
		result = owner._player_controller.request_command(&"country.tax.set_override", {
			"kind": int(EconomyWorkspace.TAX_KIND[kind]), "item_id": StringName(item_id),
			"rate_basis_points": rate, "tax_assessment_mode": mode})
	if bool(result.get("ok", false)):
		if is_default:
			owner._preview_defaults.erase(kind)
		owner._mark_pending(kind, item_id, rate, "set", mode)
		owner._submitted_tax["%s:%s" % [kind, item_id]] = {
			"rate": rate,
			"mode": mode,
			"has_override": not is_default,
		}
		var card: Dictionary = owner._rows.get("%s:%s" % [owner._kind_page(kind), item_id], {})
		if not card.is_empty():
			var spin := (card.spins as Dictionary)[kind] as SpinBox
			owner._set_spin_basis_points(spin, rate, mode)
			spin.get_line_edit().add_theme_color_override("font_color",
				UITokens.BRASS_HIGHLIGHT)
			(card.rates as Dictionary)[kind] = rate
			(card.assessment_modes as Dictionary)[kind] = mode
			if not is_default:
				(card.overridden as Dictionary)[kind] = true
				((card.resets as Dictionary)[kind] as Button).visible = true
			owner._refresh_override_frame(card)
		if is_default:
			owner._refresh_page()
		elif owner._tax_groups != null:
			owner._tax_groups.refresh_active_headers(owner._page, owner._rows)
	else:
		if is_default:
			owner._preview_defaults.erase(kind)
		var failed_card: Dictionary = owner._rows.get(
			"%s:%s" % [owner._kind_page(kind), "__default__" if is_default else item_id], {})
		if not failed_card.is_empty():
			var restore_mode := rollback_mode if rollback_mode >= 0 else owner._card_mode(failed_card, kind)
			var restore_rate := rollback_rate if rollback_mode >= 0 \
				else int((failed_card.rates as Dictionary).get(kind, 0))
			_restore_card_lane(owner, failed_card, kind, restore_mode, restore_rate)
		owner._refresh_page()
		if not is_default and owner._tax_groups != null:
			owner._tax_groups.refresh_active_headers(owner._page, owner._rows)
		owner._set_status(String(result.get("message", result.get("reason", "无法调整税率"))), true)



static func _refresh_override_frame(owner: EconomyWorkspace, card: Dictionary) -> void:
	var any_override := false
	for value in (card.overridden as Dictionary).values():
		any_override = any_override or bool(value)
	(card.name as Label).add_theme_color_override("font_color",
		UITokens.ARCHIVE_BRASS.lerp(UITokens.ARCHIVE_INK, 0.35) \
			if any_override else UITokens.ARCHIVE_INK)
	owner._apply_card_frame(card, any_override)



static func _mark_pending(owner: EconomyWorkspace, kind: String, item_id: String,
		optimistic_rate: int = 0, op: String = "set",
		mode: int = EconomyWorkspace.TAX_MODE_PERCENT_BP) -> void:
	var key := "%s:%s" % [kind, item_id]
	var policy: Dictionary = owner._model.get("tax_policy", {})
	owner._pending[key] = {
		"effective_day": owner._effective_day(),
		"policy_version": int(policy.get("policy_version", -1)),
		"district_id": owner._state.selected_district_id,
		"rate": optimistic_rate,
		"mode": mode,
		"op": op,
	}
	var card: Dictionary = owner._rows.get("%s:%s" % [owner._kind_page(kind), item_id], {})
	if not card.is_empty():
		((card.pendings as Dictionary)[kind] as Control).visible = true



static func _has_pending_default(owner: EconomyWorkspace, kind: String) -> bool:
	return owner._pending.has("%s:__default__" % kind)



static func _resolve_pending_commands(owner: EconomyWorkspace) -> void:
	var policy: Dictionary = owner._model.get("tax_policy", {})
	if not bool(policy.get("ok", false)):
		return
	var current_day := int(owner._model.get("current_day", -1))
	var current_version := int(policy.get("policy_version", -1))
	var resolved: Array[String] = []
	for key_value in owner._pending:
		var key := String(key_value)
		var pending: Dictionary = owner._pending[key]
		var pending_did := int(pending.get("district_id", 0))
		if pending_did > 0:
			if current_day < int(pending.get("effective_day", current_day + 1)):
				continue
		elif current_day < int(pending.get("effective_day", current_day + 1)) \
				or current_version <= int(pending.get("policy_version", current_version)):
			continue
		if not owner._policy_reflects_pending(key, pending):
			continue
		resolved.append(key)
	for key in resolved:
		owner._pending.erase(key)
		var kind := key.get_slice(":", 0)
		var card: Dictionary = owner._rows.get(
			"%s:%s" % [owner._kind_page(kind), key.get_slice(":", 1)], {})
		if not card.is_empty() and (card.pendings as Dictionary).has(kind):
			((card.pendings as Dictionary)[kind] as Control).visible = false



static func _policy_reflects_pending(owner: EconomyWorkspace, key: String, pending: Dictionary) -> bool:
	var kind := key.get_slice(":", 0)
	var item_id := key.substr(kind.length() + 1)
	var op := String(pending.get("op", "set"))
	var kind_id := int(EconomyWorkspace.TAX_KIND.get(kind, -1))
	var pending_did := int(pending.get("district_id", 0))
	if pending_did > 0:
		var entry := EconomyWorkspace.WorkspacePage.selected_district_entry(owner)
		if entry.is_empty() or int(entry.get("district_id", 0)) != pending_did:
			return true
		var tp: Dictionary = entry.get("tax_policy", {})
		if item_id == "__default__":
			var d_defaults: PackedInt32Array = tp.get("defaults", PackedInt32Array())
			var d_modes: PackedInt32Array = tp.get("default_modes", PackedInt32Array())
			var d_mode_matches := not pending.has("mode") or kind_id >= d_modes.size() \
				or int(d_modes[kind_id]) == EconomyWorkspace.WorkspacePage.TAX_MODE_INHERIT \
				or int(d_modes[kind_id]) == int(pending.get("mode", EconomyWorkspace.TAX_MODE_PERCENT_BP))
			return kind_id >= 0 and kind_id < d_defaults.size() and pending.has("rate") \
				and int(d_defaults[kind_id]) == int(pending.rate) and d_mode_matches
		var found_ov := false
		var ov_rate := 0
		var ov_mode := EconomyWorkspace.TAX_MODE_PERCENT_BP
		for raw_ov in tp.get("overrides", []):
			if raw_ov is Dictionary and int((raw_ov as Dictionary).get("kind", -1)) == kind_id \
					and String((raw_ov as Dictionary).get("item_id", "")) == item_id:
				found_ov = true
				ov_rate = int((raw_ov as Dictionary).get("rate", 0))
				ov_mode = int((raw_ov as Dictionary).get("mode", EconomyWorkspace.TAX_MODE_PERCENT_BP))
				break
		if op == "clear":
			return not found_ov
		var ov_mode_matches := not pending.has("mode") \
			or ov_mode == int(pending.get("mode", EconomyWorkspace.TAX_MODE_PERCENT_BP))
		return found_ov and ov_rate == int(pending.get("rate", -1)) and ov_mode_matches
	var policy: Dictionary = owner._model.get("tax_policy", {})
	if item_id == "__default__":
		var defaults := owner._basis_points_array(policy.get("default_rates_basis_points", PackedInt32Array()),
			policy.get("default_rates", PackedInt32Array()))
		var default_modes: PackedInt32Array = policy.get("default_assessment_modes", PackedInt32Array())
		var mode_matches := not pending.has("mode") or kind_id >= default_modes.size() \
			or int(default_modes[kind_id]) == int(pending.get("mode", EconomyWorkspace.TAX_MODE_PERCENT_BP))
		return kind_id >= 0 and kind_id < defaults.size() and pending.has("rate") \
			and int(defaults[kind_id]) == int(pending.rate) and mode_matches
	var group: Dictionary = policy.get(kind, {})
	var ids: PackedStringArray = PackedStringArray()
	if kind == "income":
		ids = policy.get("profession_ids", PackedStringArray())
	elif kind == "business":
		ids = policy.get("building_type_ids", PackedStringArray())
	else:
		ids = policy.get("good_ids", PackedStringArray())
	var index := ids.find(item_id)
	var rates := owner._group_basis_points(group, "rates")
	var flags: PackedByteArray = group.get("has_override", PackedByteArray())
	var modes: PackedInt32Array = group.get("assessment_modes", PackedInt32Array())
	if index < 0 or index >= rates.size():
		return false
	var overridden := index < flags.size() and flags[index] != 0
	if op == "clear":
		return not overridden
	var item_mode_matches := not pending.has("mode") or index >= modes.size() \
		or int(modes[index]) == int(pending.get("mode", EconomyWorkspace.TAX_MODE_PERCENT_BP))
	return overridden and int(rates[index]) == int(pending.get("rate", -1)) and item_mode_matches



static func _effective_day(owner: EconomyWorkspace) -> int:
	return int(owner._model.get("current_day", -1)) + 1


static func submit_district_group_command(owner: EconomyWorkspace, district_id: int,
		kind: String, target_ids: PackedStringArray, is_set: bool,
		rate_bp: int, mode: int, on_applied: Callable) -> Dictionary:
	var controller = owner._player_controller
	var cmd := &"country.admin.district.tax.set_override" if is_set \
		else &"country.admin.district.tax.clear_override"
	var chunks_total := 0
	var chunks_failed := 0
	var submitted := 0
	var first_reason := ""
	for raw_id in target_ids:
		chunks_total += 1
		var payload := {
			"district_id": district_id,
			"kind": int(EconomyWorkspace.TAX_KIND[kind]),
			"item_id": StringName(raw_id),
		}
		if is_set:
			payload["rate_basis_points"] = rate_bp
			payload["tax_assessment_mode"] = mode
		var res: Dictionary = controller.request_command(cmd, payload)
		if not bool(res.get("ok", false)):
			chunks_failed += 1
			if first_reason.is_empty():
				first_reason = String(res.get("message", res.get("reason", "被拒")))
			continue
		submitted += 1
		on_applied.call(String(raw_id))
	return {"total": chunks_total, "failed": chunks_failed,
		"submitted": submitted, "reason": first_reason}
