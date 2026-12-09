extends Control

## 刻意不写 class_name（新脚本未进 global_script_class_cache 时裸类名会编译失败），
## 宿主通过场景挂载并以 Control 引用调用。
## 自绘画布的分区提示：绘制时登记 (矩形, 提示文案)，悬停时按位置返回对应提示。
## 供速览纸笺这类「固定版面、文字截断 + 提示补全」的自绘组件使用，避免为每个
## 读数单独建节点。区域在每次 _draw 前由宿主清空重登记，不做逐帧工作。

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuardScript = preload("res://scripts/ui/components/touch_tap_guard.gd")
const TouchInspectableScript = preload("res://scripts/ui/components/touch_inspectable.gd")

var _regions: Array = []
var _tap_guard := TouchTapGuardScript.new(14.0)
var _native_tooltip_suppressor: Callable = Callable()


func clear_regions() -> void:
	_regions.clear()


func set_native_tooltip_suppressor(suppressor: Callable) -> void:
	_native_tooltip_suppressor = suppressor


func add_region(rect: Rect2, text: String) -> void:
	if not text.is_empty() and rect.size.x > 0.0 and rect.size.y > 0.0:
		_regions.append([rect, text])


func region_count() -> int:
	return _regions.size()


func tooltip_at(at_position: Vector2) -> String:
	for i in range(_regions.size() - 1, -1, -1):
		var region: Array = _regions[i]
		if (region[0] as Rect2).has_point(at_position):
			return String(region[1])
	return ""


func _get_tooltip(at_position: Vector2) -> String:
	if not TouchUI.is_touch() and _native_tooltip_suppressor.is_valid() \
			and bool(_native_tooltip_suppressor.call(at_position)):
		return ""
	var text := tooltip_at(at_position)
	return text if not text.is_empty() else tooltip_text


func _gui_input(event: InputEvent) -> void:
	if not TouchUI.is_touch():
		return
	if event is InputEventMouseMotion:
		if _tap_guard.is_active():
			_tap_guard.move(get_global_transform_with_canvas() * (event as InputEventMouseMotion).position)
		return
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var gpos := get_global_transform_with_canvas() * mb.position
	if mb.pressed:
		_tap_guard.begin(gpos)
		return
	if not _tap_guard.end_tap(gpos):
		return
	var body := tooltip_at(mb.position).strip_edges()
	if body.is_empty():
		return
	var bubble := TouchInspectableScript._ensure_bubble_for(self)
	if bubble != null:
		var region_rect := Rect2(mb.position - Vector2(20.0, 14.0), Vector2(40.0, 28.0))
		for i in range(_regions.size() - 1, -1, -1):
			var region: Array = _regions[i]
			if (region[0] as Rect2).has_point(mb.position):
				region_rect = region[0] as Rect2
				break
		var xform := get_global_transform_with_canvas()
		var global_rect := Rect2(xform * region_rect.position, region_rect.size)
		bubble.call("open_near", global_rect, {"title": "详情说明", "body": body})
		accept_event()
