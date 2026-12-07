class_name TaxProfileStore
extends RefCounted

## 地块税制剪贴板与命名特区方案存储（纯前端配置，不触碰模拟状态与存档）。
##
## Profile 结构：
## {
##   "id": String,
##   "name": String,
##   "builtin": bool,
##   "clear_existing": bool, # 默认 true：套用时先清空目标格旧覆写，再写入本方案
##   "defaults": [{kind: String, rate: int, mode: int}],
##   "overrides": [{kind: String, item_id: String, rate: int, mode: int}],
## }

const STORE_PATH := "user://tax_profiles.json"
const TAX_KINDS := ["income", "consumption", "business", "import", "export"]
const TAX_KIND_LABELS := {
	"income": "所得税",
	"consumption": "交易税",
	"business": "营业税",
	"import": "进口税",
	"export": "出口税",
}

static var _clipboard: Dictionary = {}
static var _saved_profiles: Array[Dictionary] = []
static var _loaded := false


static func builtin_profiles() -> Array[Dictionary]:
	return [
		{
			"id": "builtin:clear_all",
			"name": "沿用国家默认（清空）",
			"builtin": true,
			"clear_existing": true,
			"defaults": [],
			"overrides": [],
		},
		{
			"id": "builtin:tax_free_zone",
			"name": "免税特区（全税种 0%）",
			"builtin": true,
			"clear_existing": true,
			"defaults": [
				{"kind": "income", "rate": 0, "mode": 0},
				{"kind": "consumption", "rate": 0, "mode": 0},
				{"kind": "business", "rate": 0, "mode": 0},
				{"kind": "import", "rate": 0, "mode": 0},
				{"kind": "export", "rate": 0, "mode": 0},
			],
			"overrides": [],
		},
		{
			"id": "builtin:free_port",
			"name": "自由港（进出口 0%）",
			"builtin": true,
			"clear_existing": false,
			"defaults": [
				{"kind": "import", "rate": 0, "mode": 0},
				{"kind": "export", "rate": 0, "mode": 0},
			],
			"overrides": [],
		},
	]


static func extract_from_policy(policy: Dictionary, profile_name: String = "复制的税制") -> Dictionary:
	var defaults: Array = []
	var overrides: Array = []
	if not bool(policy.get("ok", false)):
		return {}
	var local_flags: PackedByteArray = policy.get("has_local_default", PackedByteArray())
	var local_rates: PackedInt32Array = policy.get("local_default_rates_basis_points", PackedInt32Array())
	var local_modes: PackedInt32Array = policy.get("local_default_assessment_modes", PackedInt32Array())
	for kind_id in range(TAX_KINDS.size()):
		var kind: String = String(TAX_KINDS[kind_id])
		if kind_id < local_flags.size() and local_flags[kind_id] != 0:
			var rate := int(local_rates[kind_id]) if kind_id < local_rates.size() else 0
			var mode := int(local_modes[kind_id]) if kind_id < local_modes.size() else 0
			defaults.append({"kind": kind, "rate": rate, "mode": mode})
		var group: Dictionary = policy.get(kind, {})
		var item_ids: PackedStringArray = group.get("item_ids", PackedStringArray())
		var item_flags: PackedByteArray = group.get("has_local_item", PackedByteArray())
		var item_rates: PackedInt32Array = group.get("local_item_rates_basis_points", PackedInt32Array())
		var item_modes: PackedInt32Array = group.get("local_item_assessment_modes", PackedInt32Array())
		var count := mini(item_ids.size(), item_flags.size())
		for i in range(count):
			if item_flags[i] == 0:
				continue
			overrides.append({
				"kind": kind,
				"item_id": String(item_ids[i]),
				"rate": int(item_rates[i]) if i < item_rates.size() else 0,
				"mode": int(item_modes[i]) if i < item_modes.size() else 0,
			})
	return {
		"id": "custom:%d" % Time.get_ticks_usec(),
		"name": profile_name,
		"builtin": false,
		"clear_existing": true,
		"defaults": defaults,
		"overrides": overrides,
	}


static func set_clipboard(profile: Dictionary) -> void:
	_clipboard = sanitize_profile(profile)


static func get_clipboard() -> Dictionary:
	return _clipboard.duplicate(true)


static func has_clipboard() -> bool:
	return not _clipboard.is_empty()


static func clear_clipboard() -> void:
	_clipboard = {}


static func list_all_profiles() -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	if has_clipboard():
		var clip := _clipboard.duplicate(true)
		clip["id"] = "clipboard"
		if String(clip.get("name", "")).is_empty():
			clip["name"] = "剪贴板税制"
		out.append(clip)
	for entry in _saved_profiles:
		out.append(entry.duplicate(true))
	for entry in builtin_profiles():
		out.append(entry.duplicate(true))
	return out


static func list_saved_profiles() -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for entry in _saved_profiles:
		out.append(entry.duplicate(true))
	return out


static func save_profile(profile: Dictionary, persist: bool = true) -> Dictionary:
	_ensure_loaded()
	var clean := sanitize_profile(profile)
	if clean.is_empty():
		return {}
	clean["builtin"] = false
	var id := String(clean.get("id", ""))
	if id.is_empty() or id == "clipboard" or id.begins_with("builtin:"):
		id = "custom:%d_%d" % [Time.get_unix_time_from_system(), _saved_profiles.size()]
		clean["id"] = id
	var replaced := false
	for i in range(_saved_profiles.size()):
		if String(_saved_profiles[i].get("id", "")) == id:
			_saved_profiles[i] = clean
			replaced = true
			break
	if not replaced:
		_saved_profiles.append(clean)
	if persist:
		_persist_to_disk()
	return clean.duplicate(true)


static func delete_profile(profile_id: String, persist: bool = true) -> bool:
	_ensure_loaded()
	for i in range(_saved_profiles.size()):
		if String(_saved_profiles[i].get("id", "")) == profile_id:
			_saved_profiles.remove_at(i)
			if persist:
				_persist_to_disk()
			return true
	return false


static func reset_for_test() -> void:
	_clipboard = {}
	_saved_profiles.clear()
	_loaded = true


static func summarize_profile(profile: Dictionary) -> String:
	var defaults: Array = profile.get("defaults", [])
	var overrides: Array = profile.get("overrides", [])
	if defaults.is_empty() and overrides.is_empty():
		return "清空本地覆写，沿用国家"
	var parts := PackedStringArray()
	for entry_value in defaults:
		var entry: Dictionary = entry_value
		var kind := String(entry.get("kind", ""))
		parts.append("%s %s" % [
			String(TAX_KIND_LABELS.get(kind, kind)),
			TaxLaneEditor._format_value(int(entry.get("rate", 0)), int(entry.get("mode", 0))),
		])
		if parts.size() >= 3:
			break
	if defaults.size() > 3:
		parts.append("等 %d 税种" % defaults.size())
	if not overrides.is_empty():
		parts.append("单项 %d 条" % overrides.size())
	return " · ".join(parts)


static func sanitize_profile(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	var defaults: Array = []
	for entry_value in raw.get("defaults", []):
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var kind := String(entry.get("kind", ""))
		if not TAX_KINDS.has(kind):
			continue
		defaults.append({
			"kind": kind,
			"rate": int(entry.get("rate", 0)),
			"mode": 1 if int(entry.get("mode", 0)) == 1 else 0,
		})
	var overrides: Array = []
	for entry_value in raw.get("overrides", []):
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var kind := String(entry.get("kind", ""))
		var item_id := String(entry.get("item_id", "")).strip_edges()
		if not TAX_KINDS.has(kind) or item_id.is_empty():
			continue
		overrides.append({
			"kind": kind,
			"item_id": item_id,
			"rate": int(entry.get("rate", 0)),
			"mode": 1 if int(entry.get("mode", 0)) == 1 else 0,
		})
	return {
		"id": String(raw.get("id", "")),
		"name": String(raw.get("name", "未命名方案")).strip_edges(),
		"builtin": bool(raw.get("builtin", false)),
		"clear_existing": bool(raw.get("clear_existing", true)),
		"defaults": defaults,
		"overrides": overrides,
	}


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(STORE_PATH):
		return
	var text := FileAccess.get_file_as_string(STORE_PATH)
	if text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Array):
		return
	_saved_profiles.clear()
	for entry_value in parsed:
		if entry_value is Dictionary:
			var clean := sanitize_profile(entry_value)
			if not clean.is_empty():
				clean["builtin"] = false
				_saved_profiles.append(clean)


static func _persist_to_disk() -> void:
	var file := FileAccess.open(STORE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(_saved_profiles, "\t"))
	file.close()
