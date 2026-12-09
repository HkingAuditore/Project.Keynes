## 玩家侧的模组设置：关掉哪些包、按什么顺序装。
##
## 存 `user://mods.cfg`（ConfigFile，纯文本，玩家能直接改也能删）：
##
##     [mods]
##     disabled=PackedStringArray("acme.broken")
##     order=PackedStringArray("acme.core", "acme.more")
##
## 为什么要有这个文件：没有它，玩家遇到坏包唯一的办法是去删目录——
## 删掉又会让带状态的存档读不回来。关掉（disabled）与移除是不同的语义。
extends RefCounted

## 设置文件路径。做成 static var 而不是 const，是为了让自检能把路径指到临时文件，
## 不去改玩家真实的 mods.cfg。
static var config_path := "user://mods.cfg"
const SECTION := "mods"


## 读设置。文件不存在 / 坏了都返回空设置，不阻断启动。
static func load_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(config_path) != OK:
		return {"disabled": [], "order": []}
	return {
		"disabled": _strings(cfg.get_value(SECTION, "disabled", [])),
		"order": _strings(cfg.get_value(SECTION, "order", [])),
	}


static func save_settings(settings: Dictionary) -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "disabled", PackedStringArray(_strings(settings.get("disabled", []))))
	cfg.set_value(SECTION, "order", PackedStringArray(_strings(settings.get("order", []))))
	return cfg.save(config_path) == OK


static func is_disabled(settings: Dictionary, pid: String) -> bool:
	return _strings(settings.get("disabled", [])).has(pid)


## 返回新的设置字典，调用方负责 save_settings。
## 关掉一个包时，把它从手动顺序里摘掉，免得顺序表越积越脏。
static func with_disabled(settings: Dictionary, pid: String, disabled: bool) -> Dictionary:
	var list := _strings(settings.get("disabled", []))
	if disabled:
		if not list.has(pid):
			list.append(pid)
	else:
		list.erase(pid)
	list.sort()
	var order := _strings(settings.get("order", []))
	if disabled:
		order.erase(pid)
	return {"disabled": list, "order": order}


## 手动顺序：把 pid 上移/下移一位。只影响玩家列出过的包之间的相对顺序。
static func with_moved(settings: Dictionary, pid: String, delta: int,
		known: Array) -> Dictionary:
	var order := _strings(settings.get("order", []))
	for raw in known:
		var kid := str(raw)
		if not order.has(kid):
			order.append(kid)
	var at := order.find(pid)
	if at < 0:
		return {"disabled": _strings(settings.get("disabled", [])), "order": order}
	var target := clampi(at + delta, 0, order.size() - 1)
	if target == at:
		return {"disabled": _strings(settings.get("disabled", [])), "order": order}
	order.remove_at(at)
	order.insert(target, pid)
	return {"disabled": _strings(settings.get("disabled", [])), "order": order}


static func _strings(raw) -> Array:
	var out: Array = []
	if not (raw is Array or raw is PackedStringArray):
		return out
	for item in raw:
		var text := str(item)
		if not text.is_empty() and not out.has(text):
			out.append(text)
	return out
