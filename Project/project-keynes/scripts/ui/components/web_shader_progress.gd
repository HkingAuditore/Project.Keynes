extends Control

## Web 菜单期 shader 预热的常驻进度条。
##
## 只由 `main_menu.gd` 的 `_spawn_web_shader_progress()` 在 **web** 上实例化；
## 桌面上根本不存在这个节点（`OS.has_feature("web")` 之外不建任何新节点）。
##
## 为什么需要它：全新浏览器 profile 的第一次访问，驱动要在这里建一次 shader 磁盘
## 缓存（WebGL 没有 program binary 缓存），实测 16–19 s 都落在菜单期的预热里。菜单
## 本身 5–6 s 就出来了，于是玩家看到的是"能显示、但连续卡几秒"——看起来像卡死。
## 这条常驻细条只回答两件事：在等什么（预编译着色器）、还差多少（7/18）。
##
## 三条硬规矩：
##   1) 进度只用真实数据：`WebShaderWarmup.done_count()` / `total_count()`，也就是
##      **已完成张数**。没有数据就不显示（`has_plan()` 为假时整条收起来），不按时间
##      估算、不补假动画 —— 数值不动就是没动。
##   2) 不增加卡顿：每帧只做两次 int 比较，数值真的变了才 set_text / 改条子；不构造
##      节点、不换字体、不让容器重排。预热结束立刻 `set_process(false)` 并淡出。
##   3) 不挡操作：整条 `mouse_filter = IGNORE`（场景里逐节点写明），菜单全程可点。

## 文案口径：说明"在等什么"和"为什么值得等"，不承诺任何时间。
const CAPTION := "正在预编译着色器（首次进入较慢，之后会快很多）"

@onready var _caption: Label = %Caption
@onready var _count: Label = %Count
@onready var _bar: ProgressBar = %Bar

## 上一次渲染的计数。用它做"数值变化才刷新"的闸门。
var _last_done := -1
var _last_total := -1
var _fade: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _caption == null or _count == null or _bar == null:
		# 必须通过 web_shader_progress.tscn 实例化（静态节点，运行期不建控件）。
		push_error("WebShaderProgress 必须通过 web_shader_progress.tscn 实例化。")
		visible = false
		set_process(false)
		return
	_caption.text = CAPTION
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	# step=0：条子按 done/total 的连续比例走，不被 Range 的整数步进吃掉。
	_bar.step = 0.0
	_bar.value = 0.0
	show_batch()


func show_batch() -> void:
	# 可见性 = 「预热正在跑」且「清单已建好」。少了任一条就没有真实进度可显示，
	# 整条收起来，绝不画 0/0、也不做假进度。
	if not WebShaderWarmup.is_running() or not WebShaderWarmup.has_plan():
		visible = false
		set_process(false)
		return
	if _fade != null and _fade.is_valid():
		_fade.kill()
	modulate.a = 1.0
	visible = true
	set_process(true)
	set_counts(WebShaderWarmup.done_count(), WebShaderWarmup.total_count())
	WebTelemetry.emit("warmup_ui", {
		"phase": "show",
		"total": WebShaderWarmup.total_count(),
		"done": WebShaderWarmup.done_count(),
	})
	WebTelemetry.flush()


func _process(_delta: float) -> void:
	if not WebShaderWarmup.is_running():
		_finish()
		return
	set_counts(WebShaderWarmup.done_count(), WebShaderWarmup.total_count())


## 唯一的渲染入口：把两个**真实计数**画出来。数值没变就什么都不做
## —— 这是"不增加卡顿"的核心：一帧两次 int 比较，没有排版、没有字符串重建。
## done/total 只来自 `WebShaderWarmup`（真机逐张编译完才会 +1）。
func set_counts(done: int, total: int) -> void:
	if done == _last_done and total == _last_total:
		return
	_last_done = done
	_last_total = total
	_count.text = "%d/%d" % [done, total]
	_bar.value = 0.0 if total <= 0 else clampf(float(done) / float(total), 0.0, 1.0)


func _finish() -> void:
	set_process(false)
	# 最后一次把终值推上去（最后一张的 +1 和 _finished 是同一时刻发生的）。
	set_counts(WebShaderWarmup.done_count(), WebShaderWarmup.total_count())
	WebTelemetry.emit("warmup_ui", {
		"phase": "hide",
		"done": _last_done,
		"total": _last_total,
		"sum_shader_ms": WebShaderWarmup.total_ms(),
	})
	WebTelemetry.flush()
	if UIAnimation.reduced_motion() or not is_inside_tree():
		visible = false
		return
	_fade = create_tween()
	_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_property(self, "modulate:a", 0.0, UITokens.ANIM_SLOW)
	_fade.tween_callback(func() -> void: visible = false)
