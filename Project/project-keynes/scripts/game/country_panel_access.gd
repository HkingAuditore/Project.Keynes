extends RefCounted

## Only presentation history lives here. Gameplay permissions belong to Country.
signal changed(unlocked: Array)

const REQUIREMENTS := {
	"politics": "成功开拓一块新领土后解锁",
	"military": "完成「战团组织」研究后解锁",
	"diplomacy": "首次发现其他国家后解锁",
}

var _opened := {}
var _war_bands := -1


func bind_country(owner) -> void:
	_war_bands = -1
	var country = owner._country_facade
	if country != null and country.has_method("native_catalog"):
		var ids: PackedStringArray = country.native_catalog().get("technology_ids", PackedStringArray())
		_war_bands = ids.find("tech.military.war_bands")
	refresh(owner, false)


func lock_reason(section: String) -> String:
	var key := "politics" if section == "ideology" else section
	return "" if _opened.has(key) else String(REQUIREMENTS.get(key, ""))


func observe_receipt(player: int, receipt: Dictionary) -> void:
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
	var country = owner._country_facade
	if not _opened.has("military") and _war_bands >= 0 and country != null \
			and country.has_completed_technology(player, _war_bands):
		_opened.military = true
		unlocked.append("military")
	if not _opened.has("diplomacy") and owner._runtime_host != null and owner._runtime_host.has_method("current_map"):
		var map = owner._runtime_host.current_map()
		if map is MapData and map.discovered_foreign_country:
			_opened.diplomacy = true
			unlocked.append("diplomacy")
	if not unlocked.is_empty() or not announce:
		changed.emit(unlocked if announce else [])


func capture() -> Dictionary:
	return {"version": 1, "opened": _opened.duplicate()}


func restore(owner, view: Dictionary) -> void:
	var saved = view.get("country_panel_access")
	var restored := {}
	if saved is Dictionary and saved.get("version") == 1 and saved.get("opened") is Dictionary:
		for key in REQUIREMENTS:
			if is_same(saved.opened.get(key), true):
				restored[key] = true
	elif not view.has("country_panel_access") and owner._country_facade != null \
			and owner._player_country_handle != 0 and owner._country_facade.has_method("snapshot"):
		# Legacy saves predate claim history. Preserve access for established realms.
		var summary: Dictionary = owner._country_facade.snapshot(owner._player_country_handle)
		if int(summary.get("territory_count", 0)) > 1:
			restored.politics = true
	_opened = restored
	refresh(owner, false)
