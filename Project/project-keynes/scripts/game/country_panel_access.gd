extends RefCounted

## Only presentation history lives here. Gameplay permissions belong to Country.
signal changed(unlocked: Array)

const REQUIREMENTS := {
	"politics": "成功开拓一块新领土后解锁",
	"military": "先在科研中推进已揭示的研究，具备条件后可查看军事所需科技。",
	"diplomacy": "首次发现其他国家后解锁",
}

var _opened := {}
var council := preload("res://scripts/country/council_session.gd").new()
var _war_bands := -1
var _last_military_hint := ""


func bind_country(owner) -> void:
	_war_bands = -1
	var country = owner._country_facade
	council.bind(country, owner._player_country_handle)
	if country != null and country.has_method("native_catalog"):
		var ids: PackedStringArray = country.native_catalog().get("technology_ids", PackedStringArray())
		_war_bands = ids.find("tech.military.war_bands")
	refresh(owner, false)


func lock_reason(section: String) -> String:
	var key := "politics" if section == "ideology" else section
	if _opened.has(key): return ""
	if key == "military":
		# The catalog also contains undiscovered technology. Only the published
		# research hint tells us whether the player may see this prerequisite.
		match council.frame.get("war_status", ""):
			"available": return "已可研究「战团组织」，掌握后开放军事。"
			"queued": return "「战团组织」已在科研队列中，掌握后开放军事。"
			"activating": return "「战团组织」已研究完成，等待生效。"
	return String(REQUIREMENTS.get(key, ""))


func observe_receipt(player: int, receipt: Dictionary) -> void:
	# A bound campaign waits for the same published unlock as the overview.
	# The legacy branch is used only before the first council frame exists.
	if not council.frame.is_empty(): return
	if player != 0 and int(receipt.get("country_handle", 0)) == player \
			and receipt.get("code") == "CLAIMED" and receipt.get("ok", false) \
			and not _opened.has("politics"):
		_opened.politics = true
		changed.emit(["politics"])


func refresh(owner, announce := true) -> void:
	var player := int(owner._player_country_handle)
	if player == 0:
		return
	var unlocked := []
	for key in REQUIREMENTS:
		if not _opened.has(key) and council.frame.get(key, false):
			_opened[key] = true
			unlocked.append(key)
	var country = owner._country_facade
	if council.frame.is_empty() and not _opened.has("military") and _war_bands >= 0 and country != null \
			and country.has_completed_technology(player, _war_bands):
		_opened.military = true
		unlocked.append("military")
	if council.frame.is_empty() and not _opened.has("diplomacy") and owner._runtime_host != null and owner._runtime_host.has_method("current_map"):
		var map = owner._runtime_host.current_map()
		if map is MapData and map.discovered_foreign_country:
			_opened.diplomacy = true
			unlocked.append("diplomacy")
	var hint := lock_reason("military")
	if not unlocked.is_empty() or not announce or hint != _last_military_hint:
		_last_military_hint = hint
		changed.emit(unlocked if announce else [])


func capture() -> Dictionary:
	return {
		"version": 1,
		"opened": _opened.duplicate(),
		"advisor_muted": council.muted,
		"advisor_dismissed": council.dismissed.keys(),
	}


func restore(owner, view: Dictionary) -> void:
	var saved = view.get("country_panel_access")
	var restored := {}
	council.muted = false
	council.dismissed.clear()
	if saved is Dictionary and saved.get("version") == 1 and saved.get("opened") is Dictionary:
		council.muted = bool(saved.get("advisor_muted", false))
		var dismissed = saved.get("advisor_dismissed", [])
		if dismissed is Array:
			for id in dismissed:
				if id is String and not id.is_empty():
					council.dismissed[id] = true
		if council.frame.is_empty():
			for key in REQUIREMENTS:
				if is_same(saved.opened.get(key), true):
					restored[key] = true
	elif council.frame.is_empty() and not view.has("country_panel_access") and owner._country_facade != null \
			and owner._player_country_handle != 0 and owner._country_facade.has_method("snapshot"):
		# Legacy saves predate claim history. Preserve access for established realms.
		var summary: Dictionary = owner._country_facade.snapshot(owner._player_country_handle)
		if int(summary.get("territory_count", 0)) > 1:
			restored.politics = true
	_opened = restored
	refresh(owner, false)
	council.published.emit(council.frame)
