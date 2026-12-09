extends Node
## 经济仪表盘服务：把各玩法模块的数据采样成逐日历史，喂给游戏原生图表面板。
##
## 纯观测、零存档、可关闭：
## - 不认识任何模块的内部账本，只读它们的 status() 公开快照；
## - 模块没接时为那条曲线喂空数组，不报错；
## - 删掉本节点与 player_game 的挂载点，主线行为完全不变。
##
## 接线方在 world_ready 调 bind(generator, ui_layer, controllers)；
## 之后由 world_clock 的 day_changed 驱动采样。

const DashPanel = preload("res://scripts/economy/dashboard/economy_dashboard.gd")

const HISTORY_MAX := 60

var _generator = null
var _layer: Node = null
var _clock = null
var _panel: Control = null
var _bound := false

# 诊断等级：0 正常 / 1 注意 / 2 危险
const LEVEL_OK := 0
const LEVEL_WARN := 1
const LEVEL_DANGER := 2

# 生态阈值：与 ecology_rules.gd 的 DEGRADE_BP / RECOVER_BP 对齐。
const ECO_DEGRADE_BP := 4000.0
const ECO_RECOVER_BP := 6000.0
# 债务阈值：与 bond_ledger.gd 的 STANDARD_CAP_BP / rating 档位对齐。
const DEBT_CAP_BP := 6000.0
const DEBT_WARN_BP := 4500.0

# 每条曲线：{"id", "title", "accent", "note", "unit", "scale", "get": Callable}
var _specs: Array = []
var _history: Dictionary = {}


func bind(generator, ui_layer: Node, refs: Dictionary) -> void:
	_generator = generator
	_layer = ui_layer
	_clock = refs.get("clock", null)
	_build_specs(refs)
	_build_panel()
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	_bound = true
	_sample()


func is_ready() -> bool:
	return _bound


func _build_specs(refs: Dictionary) -> void:
	_specs.clear()
	var bonds = refs.get("bonds", null)
	if bonds != null:
		_specs.append(_spec("debt", "国债 · 未偿本金", UITokens.CHRONICLE_RED,
			"每 90 日付息；违约推高票息。", bonds, "outstanding", 10000.0, "万"))
	var stab = refs.get("stabilization", null)
	if stab != null:
		_specs.append(_spec("stab", "平准仓 · 累计净支出", UITokens.CHRONICLE_PENCIL_BLUE,
			"高抛低吸，同价来回必亏。", stab, "net_spend", 10000.0, "万"))
	var equity = refs.get("equity", null)
	if equity != null:
		_specs.append(_spec("nav", "凭证 · 平均 NAV", UITokens.FAMILY_BRASS,
			"5 日重估，单次 ±8%、下限 1。", equity, "nav", 1.0, ""))
	var ecology = refs.get("ecology", null)
	if ecology != null:
		_specs.append(_spec("eco", "生态 · 平均存量", UITokens.FAMILY_GREEN,
			"开采致退化，修复留回头路。", ecology, "stock", 1.0, ""))
	var orders = refs.get("orders", null)
	if orders != null:
		_specs.append(_spec("orders", "国家订单 · 累计支出", UITokens.CHRONICLE_BRASS,
			"固定周期采购，到期走 POD。", orders, "total_spent", 10000.0, "万"))
	var events = refs.get("events", null)
	if events != null:
		_specs.append(_spec("events", "事件 · 累计触发", UITokens.CHRONICLE_PENCIL_GOLD,
			"三档难度，标签门控。", events, "events", 1.0, ""))


func _spec(id: String, title: String, accent: Color, note: String,
		service: Node, key: String, scale: float, unit: String) -> Dictionary:
	return {"id": id, "title": title, "accent": accent, "note": note,
		"service": service, "key": key, "scale": scale, "unit": unit}


func _build_panel() -> void:
	if _layer == null:
		return
	_panel = DashPanel.new()
	_panel.name = "EconomyDashboard"
	_layer.add_child(_panel)
	_panel.configure_layout()
	_panel.set_title("国家经济仪表盘")
	_panel.set_subtitle("国债 · 平准仓 · 凭证 · 生态 · 订单 · 事件 — 逐日变化一览")


func _on_day_changed(_day_idx: int) -> void:
	_sample()


func _sample() -> void:
	if _panel == null:
		return
	var series: Array = []
	var worst := LEVEL_OK
	var alerts: Array = []
	for raw in _specs:
		var s: Dictionary = raw
		var svc: Node = s.get("service", null)
		var key := String(s.get("key", ""))
		var st: Dictionary = {}
		if svc != null and svc.has_method("status"):
			st = svc.status()
		var value := _extract(st, key)
		var id := String(s.get("id", ""))
		var arr: Array = _history.get(id, [])
		arr.append(value)
		if arr.size() > HISTORY_MAX:
			arr.pop_front()
		_history[id] = arr

		# 一句话诊断：问题是什么 + 现在该怎么办。没玩过也能看懂。
		var diag: Dictionary = _diagnose(id, st, value)
		var level := int(diag.get("level", LEVEL_OK))
		worst = maxi(worst, level)
		if level >= LEVEL_WARN:
			alerts.append(String(diag.get("finding", "")))

		series.append({
			"id": id, "title": s.get("title", ""),
			"values": arr.duplicate(), "accent": s.get("accent", UITokens.ACCENT),
			"note": s.get("note", ""),
			"value_text": _fmt(value, String(s.get("unit", ""))),
			"window_size": maxi(arr.size(), 2),
			"level": level,
			"badge": _level_badge(level),
			"finding": diag.get("finding", ""),
			"action": diag.get("action", ""),
			"warning_value": diag.get("warning_value", NAN),
			"warning_below": diag.get("warning_below", true),
			"climate_ref": _climate_ref(id, st),
		})
	_panel.set_series(series)
	_panel.set_verdict(worst, alerts)


## 把每个模块的状态翻译成"外行也能懂"的一句话诊断。
## 只依赖 status() 公开快照，数值阈值与对应玩法模块保持一致。
func _diagnose(id: String, st: Dictionary, value: float) -> Dictionary:
	match id:
		"debt":
			return _diag_debt(st, value)
		"stab":
			return _diag_stab(st, value)
		"nav":
			return _diag_nav(st, value)
		"eco":
			return _diag_eco(st, value)
		"orders":
			return _diag_orders(st, value)
		"events":
			return _diag_events(st, value)
	return {"level": LEVEL_OK, "finding": "暂无诊断规则。", "action": ""}


func _result(level: int, finding: String, action: String,
		warning_value: float = NAN, warning_below: bool = true) -> Dictionary:
	return {"level": level, "finding": finding, "action": action,
		"warning_value": warning_value, "warning_below": warning_below}


func _diag_debt(st: Dictionary, value: float) -> Dictionary:
	var ratio := float(st.get("debt_ratio_bp", 0))
	var defaults := int(st.get("defaults", 0))
	var misses := int(st.get("misses", 0))
	var cap := float(st.get("debt_cap", 0))
	if defaults > 0:
		return _result(LEVEL_DANGER,
			"已经违约 %d 次：票息上浮，且全国产出 -10%%、满意度 -10 点（12 个月）。" % defaults,
			"尽快偿还本金解除负面效果；每 90 日要留足付息现金。", cap, false)
	if ratio >= DEBT_CAP_BP:
		return _result(LEVEL_DANGER,
			"债务已到发债上限，再发会被直接拒绝。",
			"偿还一笔本金，或等财政收入增长后再发。", cap, false)
	if ratio >= DEBT_WARN_BP:
		return _result(LEVEL_WARN,
			"债务接近上限（%.0f%%），利息开始吃掉财政。" % (ratio / 100.0),
			"收紧发债节奏，优先偿还高息批次。", cap, false)
	if misses > 0:
		return _result(LEVEL_WARN,
			"有 %d 次付息展期：国库现金不够付利息。" % misses,
			"留足现金，或降低未偿本金规模。", cap, false)
	return _result(LEVEL_OK,
		"债务安全（%.0f%%），可以稳定发债。" % (ratio / 100.0),
		"维持每 90 日付息即可。", cap, false)


func _diag_stab(st: Dictionary, value: float) -> Dictionary:
	# 净支出为正通常是建仓成本，不等于亏损：库存还在，卖出后会回笼。
	# 只有"花了钱却没库存"才是真的空转，必须警告。
	var held := 0
	for raw in (st.get("sites", []) as Array):
		held += int((raw as Dictionary).get("held", 0))
	if value > 0.0 and held <= 0:
		return _result(LEVEL_WARN,
			"平准仓花了 %s 却没留下库存：可能在同价位空转。" % _fmt(value, "万"),
			"拉大买卖价差，别在同一价位反复买卖。", 0.0, false)
	if value > 0.0:
		return _result(LEVEL_OK,
			"累计净支出 %s 是建仓成本，库存仍有 %d 单位。" % [_fmt(value, "万"), held],
			"等价格到卖点再抛出，成本会回笼。", 0.0, false)
	return _result(LEVEL_OK,
		"平准仓净支出为 0 或为负，价差操作没有净亏。",
		"保持买点 60%% / 卖点 95%% 的死区。", 0.0, false)


func _diag_nav(_st: Dictionary, value: float) -> Dictionary:
	# 规则写死 NAV 下限 1、不违约不退市，所以"跌破面值"永远不会发生。
	# 真正值得提醒的是净值长期贴着面值、认购收益有限。
	if value < 1.02:
		return _result(LEVEL_WARN,
			"净值贴着面值（%.2f），认购后几乎不增值。" % value,
			"看重估后的净值再决定；分红守恒，别指望短期翻倍。", 1.0, true)
	return _result(LEVEL_OK,
		"净值 %.2f 高于面值，凭证在增值。" % value,
		"可继续认购；单次重估上限 ±8%%。", 1.0, true)


func _diag_eco(st: Dictionary, value: float) -> Dictionary:
	var season := _season_label()
	var climate_note := _climate_hint(st)
	if value < ECO_DEGRADE_BP:
		return _result(LEVEL_DANGER,
			"%s生态已退化（%.0f%%）：真实储量下降、当地再生被压低。%s" % [season, value / 100.0, climate_note],
			"投修复工程，把存量拉回 60%% 才脱退化标签。", ECO_DEGRADE_BP, true)
	if value < ECO_RECOVER_BP:
		return _result(LEVEL_WARN,
			"%s生态在修复路上（%.0f%%），还没脱标签。%s" % [season, value / 100.0, climate_note],
			"继续修复到 60%%，中途停下会前功尽弃。", ECO_DEGRADE_BP, true)
	return _result(LEVEL_OK,
		"%s生态存量健康（%.0f%%），产量不受影响。%s" % [season, value / 100.0, climate_note],
		"开采后记得补种，别一次采空。", ECO_DEGRADE_BP, true)


## 生态卡片上的常驻气候参照行（非空才渲染）：始终显示当期温度/湿度读数，
## 让"环境动没动"和曲线在同一张卡片上对照。其他模块留空。
func _climate_ref(id: String, st: Dictionary) -> String:
	if id != "eco":
		return ""
	var climate: Dictionary = st.get("climate", {})
	if not bool(climate.get("linked", false)):
		return ""
	var band := int(climate.get("band", 0))
	var label := ["适宜", "偏紧", "恶劣"][clampi(band, 0, 2)]
	return "天时参照：温度 %.2f · 湿度 %.2f（%s）" % [
		float(climate.get("temp", 0.5)), float(climate.get("moisture", 0.5)), label]


## 把当期真实温度/湿度翻译成一句话：让"图表为什么降"有天气层面的解释。
## 只在气候偏离适宜区时提示，适宜时留空，避免刷屏。
func _climate_hint(st: Dictionary) -> String:
	var climate: Dictionary = st.get("climate", {})
	if not bool(climate.get("linked", false)):
		return ""
	var temp := float(climate.get("temp", 0.5))
	var moist := float(climate.get("moisture", 0.5))
	var band := int(climate.get("band", 0))
	if band <= 0:
		return ""
	var causes: Array = []
	if temp > 0.75:
		causes.append("高温")
	elif temp < 0.25:
		causes.append("严寒")
	if moist < 0.40:
		causes.append("干旱")
	if causes.is_empty():
		return ""
	return "当前%s抑制了再生（温度 %.2f · 湿度 %.2f）。" % [
		"、".join(PackedStringArray(causes)), temp, moist]


func _diag_orders(st: Dictionary, _value: float) -> Dictionary:
	var count := (st.get("orders", []) as Array).size()
	var report: Dictionary = st.get("last_report", {})
	if count == 0:
		return _result(LEVEL_OK,
			"还没下达国家订单：财政没有固定采购支出。",
			"需要稳定需求时，到订单窗口下达一笔。")
	if not report.is_empty() and bool(report.get("pod_rejected", false)):
		return _result(LEVEL_WARN,
			"有 POD 采购回执被拒：订单没真正落地。",
			"检查国库现金与采购上限后重新下达。")
	return _result(LEVEL_OK,
		"已下达 %d 笔订单，按周期到期走 POD。" % count,
		"到期前留足预算，避免采购被拒。")


func _diag_events(st: Dictionary, _value: float) -> Dictionary:
	var difficulty := String(st.get("difficulty", "normal"))
	var count := int(st.get("events", 0))
	var label: String = String({"easy": "观察", "normal": "标准", "real": "真实"}.get(difficulty, difficulty))
	return _result(LEVEL_OK,
		"当前 %s 难度，已触发 %d 次事件。" % [label, count],
		"真实模式才是完整形态，可随时切换难度。")


func _season_label() -> String:
	if _clock == null or not _clock.has_method("season_index"):
		return ""
	var name_cn := String(_clock.season_name_cn(int(_clock.season_index())))
	return "%s · " % name_cn if not name_cn.is_empty() else ""


func _level_badge(level: int) -> String:
	match level:
		LEVEL_DANGER: return "危险"
		LEVEL_WARN: return "注意"
	return "正常"


## 从 status() 里稳健地取一个数值，兼容嵌套字段与别名。
func _extract(st: Dictionary, key: String) -> float:
	match key:
		"nav":
			var symbols: Array = st.get("symbols", [])
			if symbols.is_empty():
				return 0.0
			var total := 0.0
			for sym in symbols:
				total += float((sym as Dictionary).get("nav", 0))
			return total / float(symbols.size())
		"stock":
			# ecology.status() 的 cells 可能是 Dictionary 或 Array，取决于版本；两种都兼容。
			var raw = st.get("cells", null)
			if raw == null:
				return 0.0
			var rows: Array = []
			if raw is Dictionary:
				rows = (raw as Dictionary).values()
			elif raw is Array:
				rows = raw as Array
			if rows.is_empty():
				return 0.0
			var total := 0.0
			var count := 0
			for c in rows:
				if c is Dictionary:
					total += float((c as Dictionary).get("stock", 0))
					count += 1
			return total / float(maxi(count, 1))
		"net_spend":
			var totals: Dictionary = st.get("totals", {})
			return float(totals.get("net_spend", 0))
	return float(st.get(key, 0))


func _fmt(value: float, unit: String) -> String:
	if value == 0.0:
		return "—"
	if unit == "万":
		return UITokens.format_compact_number_cn(value / 10000.0, 2)
	if value >= 1000.0:
		return UITokens.format_compact_number_cn(value, 1)
	return "%.2f" % value
