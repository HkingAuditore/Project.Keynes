extends Node

## 触摸端 UI「点得到 / 滚得动 / 关得掉」的**唯一**实现（与 mobile_ui_scaling.gd 配对）。
##
## 背景（真机反馈）
##   经济面板的页签是一排 34 设计像素高的纸签，440dpi 上 1 设计像素 = 0.5dp，
##   于是物理命中区只有 17dp（约 3mm），手指必然点错/点不中。同类尺寸散布在科技、
##   家族、国家、市场、暂停菜单、GM 面板里，所以这里做一次统一的树遍历，而不是在
##   几十个 .tscn 里写死数值。
##
## 口径（全部由 mobile_ui_scaling.dp_per_unit() 换算，不写死像素）
##   1 设计像素 = dp_per_unit() dp。440dpi + 总缩放 1.375 → 0.5dp/单位。
##   TOUCH_MIN_DP = 44 → 88 设计像素（Material 最小触摸目标，与 Apple 44pt 同口径）。
##   SCROLLBAR_MIN_DP = 32 → 64 设计像素（原滚动条 6~8px，几乎点不到）。
##
## 桌面档（is_touch_profile() == false）**全程 no-op**：本文件所有入口第一件事就是
## 判断触摸档，桌面 1600×960 的排版、尺寸、截图逐像素不变。
##
## 为什么不整屏放大：上一版把总缩放拉到 2.34 倍，真机反馈「按钮太大、面板被裁、
## 比改之前更难用」。这里只抬命中区（custom_minimum_size）与间距，字号/卡片比例不动。
##
## 用法（工作区根节点 _ready 一行）：
##   const TouchUI := preload("res://scripts/ui/touch_ui.gd")
##   TouchUI.watch(self)          # 覆盖现有子树 + 之后动态加入的控件
##   TouchUI.watch(self, {"min_dp": 44.0})
##
## 刻意不写 class_name：新脚本未进 global_script_class_cache 时裸类名会编译失败
## （同 mobile_ui_scaling.gd 的注释），统一 preload。

## 命中区目标（dp）。Material Design 最小触摸目标 44~48dp。
## [touch-size-rebalance 2026-11-02] 把 44dp 套到**所有**按钮上，在 2670×1200@520dpi
## 的真机上等于每个按钮 12% 屏高，整个界面被撑成平板 —— 玩家反馈「按钮异常地大」。
## 命中区不必靠视觉尺寸撑：touch_hit_button.gd 的 _has_point 已经把点击带扩到 44dp。
## 所以视觉下限回到 34dp，只有主菜单/暂停菜单这类主操作显式传 {"min_dp": 44}。
const TOUCH_MIN_DP := 34.0
## 密集数据区（热力网格方格、自绘台账表行）用的设计像素高度目标。
const TOUCH_DENSE_UNITS := 38.0
const TOUCH_DENSE_DP := 28.0
const TOUCH_GAP_DP := 2.0
## 滚动条宽度目标（dp）：手指主要靠内容区直接拖拽滚动，细滑块仅作位置指示，不抢纸面视觉。
const SCROLLBAR_MIN_DP := 8.0
const FORM_DESKTOP := "desktop"
const FORM_TABLET := "tablet"
const FORM_PHONE_LANDSCAPE := "phone_landscape"
const FORM_PHONE_PORTRAIT := "phone_portrait"
const SHORT_LOGICAL_HEIGHT := 860.0
## 节点首次安装 child_entered_tree 监听时的选项。
const META_WATCH := &"pk_touch_watch"
## 记在 ScrollContainer 上：已经把它的内容控件改成触摸事件可向上交给滚动容器。
const META_SCROLL_TOUCH_PREPARED := &"pk_touch_scroll_touch_prepared"
## 记在控件上的元数据键：原始 custom_minimum_size（before/after 报告用）。
const META_BASE_MIN := &"pk_touch_base_min"


## ---------------------------------------------------------------- 设备口径

## 触摸档判定。桌面/Web 上恒为 false → 所有调用都是 no-op。
static func is_touch() -> bool:
	var scaling := _scaling()
	if scaling == null or not scaling.has_method("is_touch_profile"):
		return false
	return bool(scaling.call("is_touch_profile"))


## 安全区边距（逻辑设计像素）：优先取 MobileUIScaling.safe_insets()，桌面回退全 0。
static func safe_insets() -> Dictionary:
	var scaling := _scaling()
	if scaling != null and scaling.has_method("safe_insets"):
		var raw = scaling.call("safe_insets")
		if raw is Dictionary:
			return raw
	return {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}


## 空间形态枚举：区分桌面、平板（>= 560dp 短边）、手机横屏与手机竖屏。
static func form_factor(height: float = -1.0, width: float = -1.0) -> String:
	if not is_touch():
		return FORM_DESKTOP
	var w := width
	var h := height
	if w < 0.0 or h < 0.0:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			var rect_size := tree.root.get_visible_rect().size
			if w < 0.0:
				w = rect_size.x
			if h < 0.0:
				h = rect_size.y
	var portrait := h > w and w > 0.0
	if OS.get_environment("PK_UI_FORCE_COMPACT") == "1":
		return FORM_PHONE_PORTRAIT if portrait else FORM_PHONE_LANDSCAPE
	var scaling := _scaling()
	if scaling != null:
		if scaling.has_method("is_phone_portrait") and bool(scaling.call("is_phone_portrait")):
			return FORM_PHONE_PORTRAIT
		if scaling.has_method("is_phone_landscape") and bool(scaling.call("is_phone_landscape")):
			return FORM_PHONE_LANDSCAPE
		if scaling.has_method("is_phone") and bool(scaling.call("is_phone")):
			return FORM_PHONE_PORTRAIT if portrait else FORM_PHONE_LANDSCAPE
	if portrait and w > 0.0 and w < 860.0:
		return FORM_PHONE_PORTRAIT
	if not portrait and h > 0.0 and h < SHORT_LOGICAL_HEIGHT:
		return FORM_PHONE_LANDSCAPE
	return FORM_TABLET


static func is_phone_landscape(height: float = -1.0, width: float = -1.0) -> bool:
	return form_factor(height, width) == FORM_PHONE_LANDSCAPE


static func is_phone_portrait(height: float = -1.0, width: float = -1.0) -> bool:
	return form_factor(height, width) == FORM_PHONE_PORTRAIT


static func is_phone(height: float = -1.0, width: float = -1.0) -> bool:
	var ff := form_factor(height, width)
	return ff == FORM_PHONE_LANDSCAPE or ff == FORM_PHONE_PORTRAIT


## 1 设计像素 = 多少 dp。
static func dp_per_unit() -> float:
	var scaling := _scaling()
	if scaling != null and scaling.has_method("dp_per_unit"):
		return maxf(float(scaling.call("dp_per_unit")), 0.01)
	return 1.0


## dp → 设计像素。触摸档之外一律返回 0，调用方据此天然 no-op。
static func units(dp: float) -> float:
	if not is_touch():
		return 0.0
	return dp / dp_per_unit()


## 视觉尺寸下限（设计像素）：主布局控件不盲目全局撑高，保持排版比例稳定。
static func min_units(_options: Dictionary = {}) -> float:
	return 0.0


## 滚动条目标宽度（设计像素）。触摸档之外返回 0。
static func scrollbar_units(options: Dictionary = {}) -> float:
	return units(float(options.get("scrollbar_dp", SCROLLBAR_MIN_DP)))


## 密集自绘表格/条形列表的行高下限（设计像素）。桌面档返回 0（维持原 28~30px），
## 触摸档提升至 38 设计像素，配合宽屏黄金画布（1.5x 缩放）使单行易于点选且不撑爆列表。
static func dense_units(_options: Dictionary = {}) -> float:
	return TOUCH_DENSE_UNITS if is_touch() else 0.0


## 命中区间距（设计像素）。恒返回 0，保持容器 separation 与 PC 一致。
static func gap_units(_options: Dictionary = {}) -> float:
	return 0.0


## 手机横屏或矮逻辑视口判定：激活各工作区的紧凑头部与响应式收折。
## 解耦桌面小窗与手机横屏：任意形态有效逻辑高 ∈ (100, 620)（如 600p/480p/360p）或显式 PK_UI_FORCE_COMPACT=1 皆进入矮视口紧凑态；
## 20:9 宽屏手机（1600×720）与桌面 720p 不再被一刀切隐藏经济 KPI 与双栏明细。
static func is_short_viewport(height: float = -1.0) -> bool:
	if OS.get_environment("PK_UI_FORCE_COMPACT") == "1":
		return true
	var h := height
	if h < 0.0:
		var tree := Engine.get_main_loop() as SceneTree
		if tree == null or tree.root == null:
			return false
		h = tree.root.get_visible_rect().size.y
	return h > 100.0 and h < 620.0


## 面板版面是否该走紧凑档：解耦横宽与纵高，桌面小窗与移动端统一生效。
static func wants_compact(width: float, height: float = -1.0) -> bool:
	if is_short_viewport(height):
		return true
	return width > 0.0 and width < 900.0


## 返回触摸命中区最小设计像素目标（默认 44dp）；桌面档返回 0。
static func hit_target_units(dp: float = 44.0) -> float:
	return units(dp)


## ---------------------------------------------------------------- 应用入口

## 立即对现有子树套用触摸命中区，并监听之后动态加入的控件。
## 同一棵子树重复调用是安全的（全部走 maxf，只会变大不会缩回）。
static func watch(root: Node, options: Dictionary = {}) -> void:
	if root == null or not is_touch():
		return
	apply_tree(root, options)
	_watch_subtree(root, options)


## 只套用一次，不装监听（给「一次性构建、之后不再增删」的子树用）。
## options.skip_names: 名字命中的子树整棵跳过（例如 HUD 顶栏/主操作栏的高度是
## 由 anchor + offset 写死的 80/86 设计像素，内部按钮若抬到 88 会溢出栏外，交给
## 各自的 apply_touch_metrics() 处理）。
static func apply_tree(root: Node, options: Dictionary = {}) -> int:
	if root == null or not is_touch():
		return 0
	# 注意：这里不再用 min_units 提前 return —— 即使不再抬任何尺寸，
	# 滚动条加宽（widen_scrollbars）仍要遍历整棵树。
	var skip := _skip_names(options)
	var applied := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if not skip.is_empty() and skip.has(String(node.name)):
			continue
		if node is ScrollContainer:
			widen_scrollbars(node as ScrollContainer, options)
		if _apply_touch_control(node):
			applied += 1
		for child in node.get_children():
			stack.append(child)
	return applied


## 单个控件套用命中区。返回是否真的动过尺寸（给 QA 计数用）。
##
## [pc-fit 2026-11-17] 触摸档**不再抬高任何控件的视觉尺寸**。
## 旧行为把 34dp ÷ 0.5 = 68 设计像素塞进 custom_minimum_size，而 PC 的按钮只有 32~40；
## 玩家的原话是「按钮变得特别离奇地高、布局和 PC 对不上」。视觉尺寸一动，版式就不再是
## PC 版式的等比缩放，而是另一套 —— 这才是「丑」的来源。
## 可点性改由**不占布局**的命中带承担：页签/整行按钮在 .tscn 里挂 touch_hit_button
## （_has_point 外扩，视觉不变）。需要更大命中区的地方应当显式挂，不做全局抬高。
static func apply_control(node: Node, _options: Dictionary = {}) -> bool:
	if node == null or not is_touch():
		return false
	return _apply_touch_control(node)


static func _apply_touch_control(node: Node) -> bool:
	if node is Label and (node as Control).theme_type_variation == &"PKDossierHeading":
		var font := UITokens.dossier_font("sans_strong")
		if not node.has_theme_font_override("font") or node.get_theme_font("font") != font:
			node.add_theme_font_override("font", font)
		return true
	if node is OptionButton:
		raise_popup_items((node as OptionButton).get_popup(), units(44.0))
		return true
	if node is MenuButton:
		raise_popup_items((node as MenuButton).get_popup(), units(44.0))
		return true
	return false


## 抬高控件的最小尺寸（设计像素），并记录原始值供 before/after 报告。
static func raise_min_size(control: Control, height: float, width: float = 0.0) -> void:
	if control == null:
		return
	if not control.has_meta(META_BASE_MIN):
		control.set_meta(META_BASE_MIN, control.custom_minimum_size)
	var current := control.custom_minimum_size
	var wanted := current
	if height > 0.0:
		wanted.y = maxf(wanted.y, height)
	if width > 0.0:
		wanted.x = maxf(wanted.x, width)
	if wanted != current:
		control.custom_minimum_size = wanted


## 下拉框的弹出列表（OptionButton / MenuButton 的 PopupMenu）。
## PopupMenu 是独立 Window，不在面板的 Control 子树里，因此必须从按钮身上取；
## 行高 = 字高 + v_separation，这里把 v_separation 抬到约 0.75 倍目标，行高≈42dp。
static func raise_popup_items(popup, target: float) -> void:
	if popup == null or target <= 0.0 or not (popup is PopupMenu):
		return
	var menu := popup as PopupMenu
	var separation := int(round(target * 0.75))
	if menu.get_theme_constant("v_separation") < separation:
		menu.add_theme_constant_override("v_separation", separation)


## 滚动条加宽 + 触摸拖动。既可传单个 ScrollContainer，也可传任意容器自动遍历内部滚动区。
static func widen_scrollbars(target: Node, options: Dictionary = {}) -> void:
	if target == null:
		return
	if not (target is ScrollContainer):
		var stack: Array[Node] = [target]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			if node is ScrollContainer:
				widen_scrollbars(node as ScrollContainer, options)
			for child in node.get_children():
				stack.append(child)
		return
	var scroll := target as ScrollContainer
	if scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED \
			and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		return
	# 禁止触摸档常显滚动条：SHOW_ALWAYS 在内容未溢出时会把 100% 宽度的滑块画成一条横贯面板的棕色粗带。
	if scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_ALWAYS:
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_ALWAYS:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var width := scrollbar_units(options)
	if width <= 0.0:
		return
	var v_bar := scroll.get_v_scroll_bar()
	if v_bar != null:
		if v_bar.custom_minimum_size.x < width:
			v_bar.custom_minimum_size.x = width
		if not v_bar.has_theme_stylebox_override("scroll") or not v_bar.get_theme_stylebox("scroll") is StyleBoxEmpty:
			v_bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	var h_bar := scroll.get_h_scroll_bar()
	if h_bar != null:
		if h_bar.custom_minimum_size.y < width:
			h_bar.custom_minimum_size.y = width
		if not h_bar.has_theme_stylebox_override("scroll") or not h_bar.get_theme_stylebox("scroll") is StyleBoxEmpty:
			h_bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	if scroll.scroll_deadzone > 4.0:
		scroll.scroll_deadzone = 4.0
	_prepare_scroll_touch(scroll)


## ScrollContainer 的原生触摸拖动要求按下事件先到达容器。
## Button、OptionButton 等交互控件默认使用 MOUSE_FILTER_STOP，会在内容区把事件截断，
## 结果只能拖滚动条。触摸档让内容控件使用 PASS，控件仍然处理自己的点击，拖动则继续
## 向上传给 ScrollContainer。嵌套 ScrollContainer 保留自己的边界，避免一根手指同时滚动
## 内外两层。
static func _prepare_scroll_touch(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	if not scroll.has_meta(META_SCROLL_TOUCH_PREPARED):
		scroll.set_meta(META_SCROLL_TOUCH_PREPARED, true)
	var stack: Array[Node] = [scroll]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			if child is ScrollContainer or child is ScrollBar or child is CanvasLayer:
				continue
			if child is Control:
				var control := child as Control
				if control.mouse_filter == Control.MOUSE_FILTER_STOP:
					control.mouse_filter = Control.MOUSE_FILTER_PASS
			stack.append(child)


## 让一个面板「滚得动」：把内容塞进 ScrollContainer 是不动场景结构的做法，
## 这里只做保底——面板自身高度超过可视高度时，横向/纵向滚动模式打开。
static func ensure_scrollable(scroll: ScrollContainer, vertical := true,
		horizontal := false) -> void:
	if scroll == null or not is_touch():
		return
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO \
		if vertical else ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO \
		if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	widen_scrollbars(scroll)


## ---------------------------------------------------------------- 诊断/验收

## 关键控件实测表（QA harness 用）：返回每个控件的设计像素/物理像素/dp。
static func measure(root: Node, paths: Array, dpi: float, pixel_scale: float) -> Array:
	var rows: Array = []
	if root == null:
		return rows
	for entry in paths:
		var path := String(entry)
		var human := path
		if entry is Array and (entry as Array).size() >= 2:
			path = String((entry as Array)[0])
			human = String((entry as Array)[1])
		var node := root.get_node_or_null(path) as Control
		if node == null:
			rows.append({"node": human, "exists": false})
			continue
		var rect := node.get_global_rect()
		var hit := hit_rect(node)
		rows.append({
			"node": human,
			"exists": true,
			"visible": node.is_visible_in_tree(),
			"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			"w": rect.size.x, "h": rect.size.y,
			"hit_w": hit.size.x, "hit_h": hit.size.y,
			"px_h": rect.size.y * pixel_scale,
			"dp_w": _dp(rect.size.x * pixel_scale, dpi),
			"dp_h": _dp(rect.size.y * pixel_scale, dpi),
			"hit_dp_w": _dp(hit.size.x * pixel_scale, dpi),
			"hit_dp_h": _dp(hit.size.y * pixel_scale, dpi),
			"min_size": [node.custom_minimum_size.x, node.custom_minimum_size.y],
			"base_min": _base_min(node),
		})
	return rows


## 控件真正的可点矩形：本体 + `_has_point` 扩展出来的命中边。
static func hit_rect(control: Control) -> Rect2:
	if control == null:
		return Rect2()
	var rect := Rect2(Vector2.ZERO, control.size)
	var pad := Vector2.ZERO
	if control.has_method("touch_hit_padding"):
		var value = control.call("touch_hit_padding")
		if value is Vector2:
			pad = value
	if pad == Vector2.ZERO:
		return rect
	return Rect2(rect.position - pad, rect.size + pad * 2.0)


## ---------------------------------------------------------------- 内部

static func _scaling() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var settings := tree.root.get_node_or_null("/root/GameSettings")
	if settings == null or not settings.has_method("ui_scaling"):
		return null
	return settings.call("ui_scaling")


static func _watch_subtree(node: Node, options: Dictionary) -> void:
	if node == null or node.child_entered_tree.is_connected(_on_child_entered):
		return
	_watch_node(node, options)
	for child in node.get_children():
		_watch_subtree(child, options)


static func _watch_node(node: Node, options: Dictionary) -> void:
	node.set_meta(META_WATCH, options)
	node.child_entered_tree.connect(_on_child_entered.bind(options))


static func _on_child_entered(child: Node, options: Dictionary) -> void:
	# child_entered_tree 先于该节点的子节点入树。在此接上监听，后代各处理一次。
	if not child.child_entered_tree.is_connected(_on_child_entered):
		_watch_node(child, options)
		# _enter_tree 里即时创建的子节点在监听前已入树，须补上这一支。
		for existing in child.get_children():
			if existing.is_inside_tree():
				_on_child_entered(existing, options)
	if not is_touch():
		return
	if child.get_meta(META_WATCH) != options:
		# 独立工作区重新挂到有不同选项的父层，保留原监听并叠加外层样式。
		apply_tree(child, options)
	elif not _skip_names(options).has(String(child.name)):
		if child is ScrollContainer:
			widen_scrollbars(child, options)
		_apply_touch_control(child)
	# 已加入的兄弟行已处理过。只让新控件把拖动交给最近的滚动区。
	if not child is Control or child is ScrollBar or child is ScrollContainer \
			or child.mouse_filter != Control.MOUSE_FILTER_STOP:
		return
	var branch := child
	var ancestor := child.get_parent()
	while ancestor != null:
		if ancestor is ScrollBar or ancestor is CanvasLayer:
			return
		# 和 _prepare_scroll_touch 的 get_children() 一样跳过引擎内部控件。
		if ancestor.get_child_count(true) != ancestor.get_child_count() and not ancestor.get_children().has(branch):
			return
		if ancestor is ScrollContainer:
			child.mouse_filter = Control.MOUSE_FILTER_PASS
			return
		branch = ancestor
		ancestor = ancestor.get_parent()


static func _looks_icon_only(button: Button) -> bool:
	if button == null:
		return false
	return button.text.strip_edges().is_empty() and button.icon != null


static func _skip_names(options: Dictionary) -> Array:
	var value = options.get("skip_names", [])
	if value is Array:
		return value
	return []


static func _base_min(control: Control) -> Array:
	if control == null or not control.has_meta(META_BASE_MIN):
		return []
	var base = control.get_meta(META_BASE_MIN)
	if base is Vector2:
		return [(base as Vector2).x, (base as Vector2).y]
	return []


static func _dp(physical: float, dpi: float) -> float:
	return physical * 160.0 / maxf(dpi, 1.0)
