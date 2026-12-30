extends "res://scripts/game/save_modules/state_adapter.gd"

## Owns journal, annual, narrative and council persistence.
const Council = preload("res://scripts/country/council_session.gd")
const ArchiveContract = preload("res://scripts/game/save_archive_contract.gd")

func configure_provider(provider: RuntimeStateProvider) -> void:
	if provider.provider_id() == &"pkad":
		provider.configure_decoder(_decode_council)

func _decode_council(archive: Dictionary) -> Dictionary:
	if not archive.has("pkad"):
		return {"ok": true, "sections": {"pkad": {}}}
	var bytes = archive.pkad
	if not bytes is PackedByteArray or bytes.is_empty():
		return _result(false, "council_decode_failed", "施政记录缺失。")
	var state = bytes_to_var(bytes)
	if not state is Dictionary or not state.get("version") is int or state.version not in ArchiveContract.COUNCIL_SCHEMAS \
			or not state.get("records") is Array or (state.version >= 2 and not is_same(state.get("birth_rule"), 1)):
		return _result(false, "council_decode_failed", "施政记录版本或内容无效。")
	return {"ok": true, "sections": {"pkad": state}}

func _can_council_provider(context: Dictionary) -> Dictionary:
	if context.get("council") == null:
		return _result(false, "council_provider_missing", "顾问记录服务不可用。")
	return _result(true, "ok", "")

func _write_council_provider(context: Dictionary) -> Dictionary:
	var state := Council.capture(context.council)
	if not is_same(state.get("version"), ArchiveContract.COUNCIL_SCHEMAS.back()):
		return _result(false, "council_capture_failed", "施政记录保存失败，请检查游戏扩展版本。")
	return {"ok": true, "sections": {"pkad": state}}

func _restore_council_provider(sections: Dictionary, context: Dictionary) -> Dictionary:
	var access = sections.get("player_view", {}).get("country_panel_access", {})
	if not access is Dictionary or not sections.get("pkad") is Dictionary:
		return _result(false, "council_restore_failed", "施政记录格式错误。")
	var state: Dictionary = sections.pkad
	if state.is_empty():
		if access.has("council_seen"):
			return _result(false, "council_restore_failed", "存档缺少对应的施政记录。")
		# A legacy campaign can prove access, never the identity of the expedition or its speaker.
		state = Council.capture(context.council)
		if state.get("day") != -1: return _result(false, "council_restore_failed", "旧档初始化失败。")
		var opened = access.get("opened", {})
		if opened is Dictionary:
			for key in ["politics", "military", "diplomacy"]:
				state[key] = is_same(opened.get(key), true)
	var seen = access.get("council_seen", 0)
	var player := int(sections.get("player_context", {}).get("player_country_handle", 0))
	if (not seen is int or seen < 0 or not state.get("serial") is int or seen > state.serial
		or (player > 0 and state.get("country", 0) not in [0, player]) or not Council.restore(context.council, state)):
		return _result(false, "council_restore_failed", "施政记录无效或与本局不符。")
	return {"ok": true}

func _can_journal_provider(context: Dictionary) -> Dictionary:
	var event_bus = context.get("event_bus")
	return _result(event_bus != null, "ok" if event_bus != null else "save_provider_missing",
		"" if event_bus != null else "事件 journal provider 不可用。")

func _write_journal_provider(context: Dictionary) -> Dictionary:
	var journal: Dictionary = context.event_bus.snapshot_journal()
	if bool(journal.get("fallback", false)):
		return _result(false, "journal_provider_missing", "事件 journal provider 不可用。")
	return {"ok": true, "sections": {"journal": journal}}

func _restore_journal_provider(sections: Dictionary, context: Dictionary) -> Dictionary:
	var result: Dictionary = context.event_bus.restore_journal(sections.journal)
	if not bool(result.get("ok", false)) and not bool(result.get("fallback", false)):
		return _result(false, "journal_restore_failed",
			"事件 journal 恢复失败：%s" % String(result.get("reason", "unknown")))
	return _result(true, "ok", "")

func _can_annual_provider(context: Dictionary) -> Dictionary:
	var ext = context.get("annual")
	return _result(ext != null,
		"ok" if ext != null else "annual_provider_missing", "")

func _write_annual_provider(context: Dictionary) -> Dictionary:
	var facade = context.annual
	var bytes: PackedByteArray = facade.capture_annual_state()
	if bytes.is_empty() and bool(facade.annual_status().get("ok", false)):
		return _result(false, "annual_capture_failed", "年度报告存档失败。")
	return {"ok": true, "sections": {"pkar": bytes}}

func _restore_annual_provider(sections: Dictionary, context: Dictionary) -> Dictionary:
	var bytes: PackedByteArray = sections.get("pkar", PackedByteArray())
	if bytes.is_empty():
		return {"ok": true}
	var facade = context.annual
	return facade.restore_annual_state(bytes)

func _can_narrative_provider(context: Dictionary) -> Dictionary:
	if context.get("event_bus") == null:
		return _result(false, "narrative_provider_missing", "剧情存档服务不可用。")
	return _result(true, "ok", "")

func _write_narrative_provider(context: Dictionary) -> Dictionary:
	var bytes: PackedByteArray = context.get("native_pknr", PackedByteArray())
	if bytes.is_empty():
		return _result(false, "narrative_capture_failed", "剧情状态不在原生提交包中。")
	return {"ok": true, "sections": {"pknr": bytes}}


func _restore_narrative_provider(sections: Dictionary, context: Dictionary) -> Dictionary:
	if not sections.has("pknr"):
		return _result(true, "ok", "")
	var raw_state = sections["pknr"]
	if not raw_state is Dictionary:
		return _result(false, "narrative_archive_invalid", "剧情存档片段不是字典。")
	if raw_state.is_empty():
		push_warning("narrative_archive_empty: 剧情存档片段为空。")
		return _result(true, "ok", "")
	var bus = context.get("event_bus")
	if bus == null:
		return _can_narrative_provider(context)
	return bus.restore_story(raw_state)


func section_codecs(id: StringName, _sections: PackedStringArray) -> Dictionary:
	return {String(id): "variant"} if id in [&"journal", &"pknr", &"pkad"] else {}
