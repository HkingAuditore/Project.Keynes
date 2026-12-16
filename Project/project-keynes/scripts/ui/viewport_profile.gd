extends RefCounted
class_name ViewportProfile

## 三轴正交响应式视口剖面：横宽档 × 纵高档 × 输入模式 → 外壳形态。
##
## 彻底解耦「桌面小屏不紧凑」与「20:9 宽屏手机被 720<960 一刀切压成单列」：
##   - WidthTier 控制列数、侧栏、超宽限宽；
##   - HeightTier 控制页眉压缩、吸底操作栏与滚动；
##   - InputMode (is_touch) 控制 44dp 命中带、抬手确认、Hover 转点击气泡；
##   - ShellMode 决定使用桌面多栏（DESKTOP_MULTI_PANE）还是多级钻取目录（MOBILE_HIERARCHICAL）。

enum WidthTier {
	NARROW,     # < 900
	MEDIUM,     # 900 .. 1211
	WIDE,       # 1212 .. 1919
	ULTRAWIDE,  # >= 1920
}

enum HeightTier {
	CRAMPED,    # < 540
	SHORT,      # 540 .. 739
	REGULAR,    # >= 740
}

enum ShellMode {
	DESKTOP_MULTI_PANE,
	MOBILE_HIERARCHICAL,
}

enum Orientation {
	LANDSCAPE,
	PORTRAIT,
}

const WIDTH_NARROW_MAX := 900.0
const WIDTH_MEDIUM_MAX := 1212.0
const WIDTH_ULTRAWIDE_MIN := 1920.0
const HEIGHT_CRAMPED_MAX := 540.0
const HEIGHT_SHORT_MAX := 740.0
const MIN_SPLIT_SAFE_WIDTH := 720.0
const PORTRAIT_NARROW_MAX := 640.0
const ULTRAWIDE_CONTENT_MAX := 1360.0

const TouchUI = preload("res://scripts/ui/touch_ui.gd")


static func from_size(logical_size: Vector2, is_touch: bool = false,
		shell_pref: String = "auto") -> Dictionary:
	var w := maxf(logical_size.x, 1.0)
	var h := maxf(logical_size.y, 1.0)
	var width_tier := WidthTier.WIDE
	if w < WIDTH_NARROW_MAX:
		width_tier = WidthTier.NARROW
	elif w < WIDTH_MEDIUM_MAX:
		width_tier = WidthTier.MEDIUM
	elif w >= WIDTH_ULTRAWIDE_MIN:
		width_tier = WidthTier.ULTRAWIDE

	var height_tier := HeightTier.REGULAR
	if h < HEIGHT_CRAMPED_MAX:
		height_tier = HeightTier.CRAMPED
	elif h < HEIGHT_SHORT_MAX:
		height_tier = HeightTier.SHORT

	var portrait := h > w
	var orientation := Orientation.PORTRAIT if portrait else Orientation.LANDSCAPE

	var normalized_pref := shell_pref.strip_edges().to_lower()
	var shell_mode := ShellMode.DESKTOP_MULTI_PANE
	if normalized_pref == "hierarchical":
		shell_mode = ShellMode.MOBILE_HIERARCHICAL
	elif normalized_pref == "split":
		shell_mode = ShellMode.MOBILE_HIERARCHICAL if (portrait or w < MIN_SPLIT_SAFE_WIDTH) else ShellMode.DESKTOP_MULTI_PANE
	else:
		# 仅竖屏或极窄宽度进入单列层级钻取；20:9 横屏手机（WIDE）保留双栏与左书脊，
		# 彻底避免宽屏横屏被强压成单列拉伸。
		if portrait or width_tier == WidthTier.NARROW:
			shell_mode = ShellMode.MOBILE_HIERARCHICAL

	var compact_chrome := is_touch or portrait or width_tier == WidthTier.NARROW \
		or height_tier == HeightTier.CRAMPED

	return {
		"size": Vector2(w, h),
		"width": w,
		"height": h,
		"aspect_ratio": w / h,
		"orientation": orientation,
		"portrait": portrait,
		"portrait_narrow": portrait and w < PORTRAIT_NARROW_MAX,
		"width_tier": width_tier,
		"height_tier": height_tier,
		"is_touch": is_touch,
		"shell_mode": shell_mode,
		"hierarchical": shell_mode == ShellMode.MOBILE_HIERARCHICAL,
		"compact_chrome": compact_chrome,
		"compact_header": height_tier != HeightTier.REGULAR or width_tier == WidthTier.NARROW,
		"cramped_height": height_tier == HeightTier.CRAMPED,
		"narrow_width": width_tier == WidthTier.NARROW,
		"ultrawide": width_tier == WidthTier.ULTRAWIDE,
	}


static func from_control(control: Control) -> Dictionary:
	var logical_size := safe_size_for(control)
	return from_size(logical_size, TouchUI.is_touch(), shell_preference())


static func is_portrait_size(sz: Vector2) -> bool:
	return sz.y > sz.x and sz.x > 0.0 and sz.y > 0.0


static func is_portrait(control: Control) -> bool:
	return bool(from_control(control).get("portrait", false))


static func is_mobile_hierarchical(control: Control) -> bool:
	return bool(from_control(control).get("hierarchical", false))


static func safe_size_for(node: Node) -> Vector2:
	var ui_root := find_ui_root(node)
	if ui_root != null and ui_root.size.x > 1.0 and ui_root.size.y > 1.0:
		return ui_root.size
	if node is Control:
		var ctrl := node as Control
		var parent_ctrl := ctrl.get_parent() as Control
		if parent_ctrl != null and parent_ctrl.size.x > 1.0 and parent_ctrl.size.y > 1.0:
			return parent_ctrl.size
		if ctrl.is_inside_tree():
			return ctrl.get_viewport_rect().size
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_visible_rect().size
	return Vector2(1280.0, 720.0)


static func find_ui_root(node: Node) -> Control:
	var cur := node
	while cur != null:
		if cur is Control and String(cur.name) == "UIRoot":
			return cur as Control
		if cur is CanvasLayer:
			var child_root := cur.get_node_or_null("UIRoot") as Control
			if child_root != null:
				return child_root
		cur = cur.get_parent()
	return null


## 统一返回通用触控弹层（数字键盘 / 税率抽屉 / 信息气泡）的挂载点：
## 优先挂入 UIRoot/ModalLayer（继承安全区且满足 UI 仅单子节点 UIRoot 契约），
## 退而求其次挂入最近 CanvasLayer 或 SceneTree.root。
static func modal_host_for(node: Node) -> Node:
	var ui_root := find_ui_root(node)
	if ui_root != null:
		var modal_layer := ui_root.get_node_or_null("ModalLayer")
		if modal_layer != null:
			return modal_layer
		return ui_root
	var cur := node
	while cur != null:
		if cur is CanvasLayer:
			return cur
		cur = cur.get_parent()
	if node != null and node.is_inside_tree():
		return node.get_tree().root
	return null


static func shell_preference() -> String:
	var env_override := OS.get_environment("PK_UI_SHELL_MODE").strip_edges().to_lower()
	if env_override in ["auto", "hierarchical", "split"]:
		return env_override
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return "auto"
	var settings := tree.root.get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("values"):
		var vals: Dictionary = settings.call("values")
		var pref := String(vals.get("ui_shell_preference", "auto")).strip_edges().to_lower()
		if pref in ["auto", "hierarchical", "split"]:
			return pref
	return "auto"


static func max_content_width(profile: Dictionary) -> float:
	var w := float(profile.get("width", 1280.0))
	if bool(profile.get("ultrawide", false)):
		return minf(w, ULTRAWIDE_CONTENT_MAX)
	return w


static func table_density_factor(profile: Dictionary) -> float:
	if not bool(profile.get("is_touch", false)):
		return 1.0
	var w := float(profile.get("width", 1280.0))
	if bool(profile.get("portrait", false)):
		return 1.05 if w >= PORTRAIT_NARROW_MAX else 1.15
	# 宽屏横屏手机不必套用 1.68x 惩罚系数删光关键列；仅在窄宽下温和放宽列宽。
	return 1.25 if w < WIDTH_NARROW_MAX else 1.08


static func is_compact_chrome(control: Control) -> bool:
	return bool(from_control(control).get("compact_chrome", false))


## 为移动端/紧凑态复制并收紧控件的 StyleBox content_margin；
## 桌面非紧凑态移除覆写，零视觉回归。
static func apply_compact_stylebox_margins(control: Control, style_name: StringName,
		compact: bool, left: float, top: float, right: float, bottom: float) -> void:
	if control == null:
		return
	var meta_key := StringName("_pk_compact_sb_" + String(style_name))
	if not compact:
		if control.has_meta(meta_key):
			control.remove_theme_stylebox_override(style_name)
			control.remove_meta(meta_key)
		return
	if control.has_meta(meta_key):
		var cached = control.get_meta(meta_key)
		if cached is StyleBox:
			if control.get_theme_stylebox(style_name) != cached:
				control.add_theme_stylebox_override(style_name, cached)
			return
	var base := control.get_theme_stylebox(style_name)
	if base == null:
		return
	var dup := base.duplicate() as StyleBox
	if dup == null:
		return
	dup.content_margin_left = left
	dup.content_margin_top = top
	dup.content_margin_right = right
	dup.content_margin_bottom = bottom
	control.set_meta(meta_key, dup)
	control.add_theme_stylebox_override(style_name, dup)
