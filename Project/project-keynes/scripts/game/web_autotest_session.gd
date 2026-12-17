extends Node

## Web 自动测试（autotest）入口：用 URL 查询参数驱动一次无人值守 soak，
## 取代"在画布上点 开始游戏"这种脆弱流程（点会 miss，且失败时没有任何错误细节）。
##
## 只在 `autotest=1` 时生效；没有该参数时本文件的每个入口都立刻返回，
## 主菜单 / 玩家场景的行为与今天完全一致（严格增量、普通玩家零影响）。
##
## 用法（Web 导出 + tools/serve_web.py）：
##   http://127.0.0.1:8060/?autotest=1&days=365&speed=10&seed=20260101&size=60x40
##
## 里程碑全部走 WebTelemetry（页面 POST /_log → tmp/web_events.jsonl）：
##   autotest_start / autotest_ready / autotest_progress / autotest_pass / autotest_fail
##   autotest_modal_dismissed（年鉴 / 纪元奖励 / 理念抽取 / 家族创立被 autotest 关掉或代选）
##
## 这些选择弹窗会硬暂停会话（无人值守的 365 天 soak 就停在这里）。autotest 只对
## 这几种"已知弹窗"做定向关闭，且每次都发 autotest_modal_dismissed —— 协调者据此
## 统计"这一轮跳过了多少玩家决策"，pass 事件本身不会掩盖这一点。
##
## 实测（headless, 40x28, seed 20260101, 10x）：年鉴在跨年时开卷并暂停时钟，而且
## 会挡住后续国家事务命令（"请先合卷，再处理国家事务"）；家族创立邀请在 day~1300
## 出现。两者都在下面处理；纪元奖励需要玩家自己排研究才会触发，无人值守一般不会出现。
##
## 本文件同时是"跟车节点"：player_game 把它 add_child 进场景，它每 100ms 轮询
## WorldClock 的天数 / 暂停态，不订阅任何别人的信号 —— 因此不会和
## WorldRuntimeHost 的并发编辑冲突，也不会改变既有信号时序。

const DEFAULT_DAYS: int = 365
const DEFAULT_SPEED: float = 10.0
const DEFAULT_SEED: int = 20260101
const DEFAULT_WIDTH: int = 60
const DEFAULT_HEIGHT: int = 40
# 每 30 个游戏日回报一次进度（需求固定值）。
const PROGRESS_STEP_DAYS: int = 30
# 轮询节流：看门狗阈值是 20s，100ms 采样精度绰绰有余，且几乎不吃帧预算。
const POLL_INTERVAL_MSEC: int = 100
# 暂停看门狗。取值理由：web 自动存档会 pause(true) 几秒（GameSaveCoordinator._save），
# 阈值必须远大于它才不会误报；同时又远小于"卡死 30 分钟才发现"的容忍度。
const PAUSE_FAIL_MSEC: int = 15000
# 日推进看门狗（需求：>20 墙钟秒天数不动即判失败）。
const STALL_FAIL_MSEC: int = 20000
# 建世界本身没有心跳：生成失败/卡在建图时只有超时能兜住，否则 soak 会静默挂住。
const WORLD_READY_FAIL_MSEC: int = 180000
# 弹窗关闭失败的重试上限与间隔。8 次 × 1s = 8s，必须小于 PAUSE_FAIL_MSEC(15s)：
# 这样"关不掉"会稳定报 modal_undismissable，而不是被暂停看门狗先报成 clock_paused。
const MODAL_ATTEMPT_CAP: int = 8
const MODAL_ATTEMPT_GAP_MSEC: int = 1000

# 无人值守性能录制：与 GM 面板同一个 PerfRecorder、同一份 CSV schema，但由
# user://pk_debug.cfg 的 [perf] 段驱动（真机上点不了三指双击 GM 手势）。
# 没有该段时一行代码都不会执行，普通玩家零影响。
const PerfRecorderScript = preload("res://scripts/ui/perf_recorder.gd")
# 逐帧渲染遥测（render_trace_*.csv）：GPU/CPU 侧分段的渲染耗时，见 render_perf_probe.gd。
const RenderPerfProbeScript = preload("res://scripts/game/render_perf_probe.gd")

# 参数只解析一次：主菜单读它来开局、player_game 里的跟车节点读它来跑 soak，
# 两处必须看到同一份值（同一页面生命周期内 URL 不会变）。
static var _params: Dictionary = {}
static var _params_parsed: bool = false
# autotest 起点（进程启动毫秒数）。跨场景保留，所以 autotest_ready 的 elapsed_ms
# 含建世界时间，而不是只算"进世界之后"。
static var _started_msec: int = 0
# 当前在树上的跟车节点。生成失败时 player_game 用它回报精确原因码。
static var _active_soak: Node = null


## 读取并解析 URL 查询参数；重复调用返回同一份缓存。
static func params() -> Dictionary:
	if not _params_parsed:
		_params_parsed = true
		_params = _parse_query(_raw_query())
		if bool(_params.get("enabled", false)):
			_started_msec = Time.get_ticks_msec()
	return _params.duplicate(true)


## 是否启用自动测试。所有"会不会影响普通玩家"的分支都只问这一个函数。
static func enabled() -> bool:
	return bool(params().get("enabled", false))


## 原始查询串。优先读 PK_AUTOTEST_QUERY 环境变量：桌面 / headless 下没有
## window.location，靠它复现同一条自动测试。
static func _raw_query() -> String:
	var override := OS.get_environment("PK_AUTOTEST_QUERY").strip_edges()
	if not override.is_empty():
		return override
	# 安卓没有环境变量，也没有浏览器地址栏：用启动参数把同一套 soak 带进真机/模拟器。
	#   command_line/extra_args = "--autotest-query=autotest=1&days=60&size=40x28"
	# 这样真机跑自动化不需要点按 UI（黑屏/模拟器渲染坏掉时也能拿到仿真日志）。
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--autotest-query="):
			return arg.trim_prefix("--autotest-query=").strip_edges()
	# 真机没有环境变量，extra_args 又是打包期烘死的：允许用 user://pk_debug.cfg 的
	# [autotest] query=... 逐轮切换 soak 参数，同一份 APK 内做 A/B 不必重新导出。
	# 普通玩家没有这个文件 ⇒ 完全不生效。
	var cfg := ConfigFile.new()
	if cfg.load("user://pk_debug.cfg") == OK and cfg.has_section("autotest"):
		var query := String(cfg.get_value("autotest", "query", "")).strip_edges()
		if not query.is_empty():
			return query
	# 非 web 平台没有浏览器桥，直接当"没有参数"处理。
	if not OS.has_feature("web"):
		return ""
	if not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var bridge: Object = Engine.get_singleton("JavaScriptBridge")
	if bridge == null:
		return ""
	var raw: Variant = bridge.call("eval", "String(window.location.search || '')")
	# eval 在桥不可用 / JS 异常时返回 null，必须判空后再转字符串。
	if raw == null:
		return ""
	return String(raw)


## 解析 ?a=1&b=2 形式的查询串。非法值一律退回默认值，不抛错（soak 不该因为一个
## 拼错的参数就整场失败）。
static func _parse_query(query: String) -> Dictionary:
	var out := {
		"enabled": false,
		"days": DEFAULT_DAYS,
		"speed": DEFAULT_SPEED,
		"seed": DEFAULT_SEED,
		"tier": "",
		"fog": "on",
		"worker": "0",
		"width": DEFAULT_WIDTH,
		"height": DEFAULT_HEIGHT,
	}
	var raw := query.strip_edges()
	# 去掉前导 ? 或 &：有的页面把 search 拼成 "?..."，有的拼成 "&..."。
	while raw.begins_with("?") or raw.begins_with("&"):
		raw = raw.substr(1)
	for pair in raw.split("&", false):
		if pair.strip_edges().is_empty():
			continue
		var eq := pair.find("=")
		var key := pair.uri_decode() if eq < 0 else pair.substr(0, eq).uri_decode()
		var value := "" if eq < 0 else pair.substr(eq + 1).uri_decode()
		key = key.strip_edges().to_lower()
		value = value.strip_edges()
		match key:
			"autotest":
				out["enabled"] = value.to_lower() in ["1", "true", "yes", "on"]
			"days":
				if value.is_valid_int():
					out["days"] = maxi(1, int(value))
			"speed":
				if value.is_valid_float():
					# 下限 1.0：0 速度会让时钟永远不动，那不是 soak 而是立即假失败。
					out["speed"] = clampf(float(value), 1.0, 1000.0)
			"seed":
				if value.is_valid_int():
					out["seed"] = clampi(int(value), 1, 2147483647)
			"tier":
				out["tier"] = String(value).strip_edges().to_lower()
			"fog":
				out["fog"] = String(value).strip_edges().to_lower()
			"worker":
				out["worker"] = String(value).strip_edges().to_lower()
			"size":
				_parse_size(value, out)
	return out


## 解析 size=60x40（也接受 60*40）。越界值交给 NewGameConfig.validate() 兜底。
static func _parse_size(value: String, out: Dictionary) -> void:
	var parts := value.to_lower().replace("*", "x").split("x", false)
	if parts.size() != 2:
		return
	var width_text := parts[0].strip_edges()
	var height_text := parts[1].strip_edges()
	if not width_text.is_valid_int() or not height_text.is_valid_int():
		return
	var width := int(width_text)
	var height := int(height_text)
	if width < 10 or height < 8:
		return
	out["width"] = mini(width, DCFeatureFlags.max_map_width())
	out["height"] = mini(height, DCFeatureFlags.max_map_height())


## 按参数构造 NewGameConfig。刻意与主菜单"开始游戏"的默认表单保持一致
## （two 大陆预设 + 同一批 world_controls），这样 URL 复现出来的世界和手动点
## 出来的世界可以直接对比。
static func build_config(p: Dictionary) -> NewGameConfig:
	var config := NewGameConfig.new()
	config.country.name = "自动测试"
	config.country.foreign_count = NewGameConfig.DEFAULT_FOREIGN_COUNT
	config.base.map_width = int(p.get("width", DEFAULT_WIDTH))
	config.base.map_height = int(p.get("height", DEFAULT_HEIGHT))
	config.base.initial_seed = int(p.get("seed", DEFAULT_SEED))
	config.base.map_source = NewGameConfig.MAP_SOURCE_PROCEDURAL
	config.base.pkmap_path = ""
	config.apply_land_layout(NewGameConfig.DEFAULT_LAND_LAYOUT)
	config.world_controls = {
		"continent_spacing": 92,
		"island_amount": 38,
		"wetness": 55,
		"lake_density": 45,
		"river_density": 55,
		"volcano_amount": 40,
	}
	return config


## 主菜单入口：参数启用时直接调 GameFlow.begin_new_game（与 %StartButton 回调
## 完全同一条路径，只是配置来自 URL），从而跳过整个菜单。
## flow 由调用方以节点传入，避免本文件出现 autoload 裸标识符
## （--check-only --script 模式下 autoload 不注册，裸标识符会编译失败）。
static func start_new_game(flow: Node) -> Dictionary:
	# 诊断/截图用：?fog=off 关掉全部战争迷雾。只读 Engine meta，不新增全局单例。
	# 取值来自 URL，玩家正常入口不带这个参数，行为不变。
	Engine.set_meta("pk_fog_off", String(_parse_query(_raw_query()).get("fog", "on")) == "off")
	# ?worker=1 让同一个包能做 worker / inline 的 A/B：浏览器里没有环境变量可设，
	# 而 runtime_web_worker 是导出项。见 world_runtime_host._web_worker_requested()。
	# 只有 URL 显式带 worker= 时才覆盖默认值（默认已改成 worker）；否则留空让
	# `_web_worker_requested()` 走默认链。
	var raw_q := _raw_query()
	if raw_q.contains("worker="):
		Engine.set_meta("pk_web_worker",
			String(_parse_query(raw_q).get("worker", "1")) == "1")
	var p := params()
	if not bool(p.get("enabled", false)):
		return {}
	if flow == null or not flow.has_method("begin_new_game"):
		_report("autotest_fail", {"reason": "game_flow_missing"})
		return {"ok": false, "code": "game_flow_missing", "message": "找不到 GameFlow。"}
	var result: Dictionary = flow.call("begin_new_game", build_config(p))
	_report("autotest_start", {
		"days": int(p.get("days", DEFAULT_DAYS)),
		"speed": float(p.get("speed", DEFAULT_SPEED)),
		"seed": int(p.get("seed", DEFAULT_SEED)),
		"w": int(p.get("width", DEFAULT_WIDTH)),
		"h": int(p.get("height", DEFAULT_HEIGHT)),
		"ok": bool(result.get("ok", false)),
		"code": String(result.get("code", "")),
	})
	if not bool(result.get("ok", false)):
		_report("autotest_fail", {
			"reason": "start_new_game_failed",
			"code": String(result.get("code", "")),
			"message": String(result.get("message", "")),
		})
	return result


## 供 player_game 的失败路径调用（会话配置失败 / 世界生成失败）。
## 有跟车节点时立刻失败并带上精确原因码；没有（非 autotest 会话）时是 no-op。
static func report_failure(reason: String, fields: Dictionary = {}) -> void:
	if _active_soak == null or not is_instance_valid(_active_soak):
		return
	var payload := fields.duplicate(true)
	payload["detail_from"] = "player_game"
	_active_soak.call("fail", reason, payload)


## 里程碑统一出口：Web 上走 WebTelemetry（→ tmp/web_events.jsonl）；同时 print
## 一行，让桌面 / headless 复现也有痕迹（WebTelemetry 在非 web 上是 no-op）。
static func _report(event_name: String, fields: Dictionary = {}) -> void:
	WebTelemetry.emit(event_name, fields)
	print("[autotest] %s %s" % [event_name, JSON.stringify(fields)])
