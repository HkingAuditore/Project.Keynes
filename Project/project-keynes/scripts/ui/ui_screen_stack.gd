extends RefCounted
class_name UIScreenStack

## 统一全局 UI 导航与返回键栈（ESC / player_cancel / Android GO_BACK_REQUEST）。
##
## 按优先级层级 + 同层最近激活顺序（LIFO）逐层弹出，替代 overlays.gd 硬编码链。
## 拒绝无效回调与未激活层，保证永不把底层面板误关或漏掉顶层触控弹层。

const LAYER_TRANSIENT := 500
const LAYER_MODAL := 400
const LAYER_SUBVIEW := 300
const LAYER_WORKSPACE := 200
const LAYER_INSPECTOR := 100

static var _go_back_handled_frame: int = -1

var _entries: Dictionary = {}
var _seq := 0


static func consume_go_back(frame: int = -1) -> bool:
	var target := frame if frame >= 0 else Engine.get_process_frames()
	if _go_back_handled_frame == target:
		return false
	_go_back_handled_frame = target
	return true


static func reset_go_back_guard() -> void:
	_go_back_handled_frame = -1


func register(id: StringName, layer: int, is_active: Callable, dismiss: Callable) -> bool:
	if id.is_empty() or not is_active.is_valid() or not dismiss.is_valid():
		return false
	_seq += 1
	_entries[id] = {
		"id": id,
		"layer": layer,
		"seq": _seq,
		"is_active": is_active,
		"dismiss": dismiss,
	}
	return true


func touch(id: StringName) -> bool:
	if not _entries.has(id):
		return false
	_seq += 1
	(_entries[id] as Dictionary)["seq"] = _seq
	return true


func unregister(id: StringName) -> void:
	_entries.erase(id)


func clear() -> void:
	_entries.clear()
	_seq = 0


func entry_count() -> int:
	return _entries.size()


func top_active_id() -> StringName:
	var best := _pick_top_active()
	return best.get("id", &"") if not best.is_empty() else &""


func dismiss_top() -> bool:
	var top := _pick_top_active()
	if top.is_empty():
		return false
	var dismiss: Callable = top.get("dismiss", Callable())
	if not dismiss.is_valid():
		return false
	var result: Variant = dismiss.call()
	if result is bool:
		return bool(result)
	return true


func _pick_top_active() -> Dictionary:
	var best: Dictionary = {}
	var best_layer := -2147483648
	var best_seq := -1
	for key in _entries.keys():
		var entry: Dictionary = _entries[key]
		var check: Callable = entry.get("is_active", Callable())
		if not check.is_valid() or not bool(check.call()):
			continue
		var layer := int(entry.get("layer", 0))
		var seq := int(entry.get("seq", 0))
		if best.is_empty() or layer > best_layer or (layer == best_layer and seq > best_seq):
			best = entry
			best_layer = layer
			best_seq = seq
	return best
