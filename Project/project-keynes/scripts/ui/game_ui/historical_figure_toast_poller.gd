extends RefCounted

## Polls published notable-person snapshots for player families on committed days
## and triggers a golden emergence toast whenever a new historical figure appears.

var _bootstrapped := false
var _seen_handles := {}


func reset() -> void:
	_bootstrapped = false
	_seen_handles.clear()


func poll(host) -> void:
	if host == null or host._player_controller == null:
		return
	var facade = host._player_controller.economy_facade() \
		if host._player_controller.has_method("economy_facade") else null
	if facade == null or not facade.has_method("family_country_registry") \
			or not facade.has_method("family_notable_people"):
		return
	var player_country := int(host._player_controller.player_country_handle()) \
		if host._player_controller.has_method("player_country_handle") else 0
	if player_country == 0:
		return
	var registry: Dictionary = facade.family_country_registry(player_country, 0, 64)
	if not bool(registry.get("ok", false)):
		return
	var family_handles: PackedInt64Array = registry.get("family_handles", PackedInt64Array())
	var family_names: PackedStringArray = registry.get("family_names", PackedStringArray())
	var newly_emerged: Array[Dictionary] = []
	for i in range(family_handles.size()):
		var f_handle := int(family_handles[i])
		var page: Dictionary = facade.family_notable_people(f_handle, 0, 32)
		if not bool(page.get("ok", false)):
			continue
		var p_handles: PackedInt64Array = page.get("person_handles", PackedInt64Array())
		var full_names: PackedStringArray = page.get("full_names", PackedStringArray())
		var hf_flags: PackedByteArray = page.get("historical_figure_flags", PackedByteArray())
		var f_name := String(family_names[i]) if i < family_names.size() else ""
		for j in range(p_handles.size()):
			var p_handle := int(p_handles[j])
			if _seen_handles.has(p_handle):
				continue
			_seen_handles[p_handle] = true
			if _bootstrapped and j < hf_flags.size() and int(hf_flags[j]) != 0:
				var p_name := String(full_names[j]) if j < full_names.size() else ""
				if not p_name.is_empty():
					newly_emerged.append({"name": p_name, "family_name": f_name})
	if not _bootstrapped:
		_bootstrapped = true
		return
	if newly_emerged.is_empty():
		return
	host._ensure_research_toast()
	if host._research_toast == null or not host._research_toast.has_method("show_historical_figure_emerged"):
		return
	for item in newly_emerged:
		host._research_toast.show_historical_figure_emerged(
			String(item.get("name", "")), String(item.get("family_name", "")))
