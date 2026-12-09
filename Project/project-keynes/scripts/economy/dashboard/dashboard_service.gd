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
	for raw in _specs:
		var s: Dictionary = raw
		var svc: Node = s.get("service", null)
		var key := String(s.get("key", ""))
		var value := 0.0
		if svc != null and svc.has_method("status"):
			var st: Dictionary = svc.status()
			value = _extract(st, key)
		var arr: Array = _history.get(String(s.get("id", "")), [])
		arr.append(value)
		if arr.size() > HISTORY_MAX:
			arr.pop_front()
		_history[String(s.get("id", ""))] = arr
		series.append({
			"id": s.get("id", ""), "title": s.get("title", ""),
			"values": arr.duplicate(), "accent": s.get("accent", UITokens.ACCENT),
			"note": s.get("note", ""),
			"value_text": _fmt(value, String(s.get("unit", ""))),
			"window_size": maxi(arr.size(), 2),
		})
	_panel.set_series(series)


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
