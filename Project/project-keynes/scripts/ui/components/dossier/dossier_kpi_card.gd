extends DossierChart
class_name DossierKpiCard

## 页头 KPI 单元：纸贴图标 + 标题、Swei 大数字、差值箭头、迷你趋势线。
## 同一 KPI 条里的卡片用竖线分隔，不再各自套框。

const ICON_SIZE := 24.0
const HEIGHT := 86.0
const DENSE_HEIGHT := 54.0
const STACKED_DENSE_MAX_WIDTH := 150.0

var metric_id := ""
var title := ""
var caption := ""
var kind := "count"
var positive_good := true
var icon_key: StringName = &""
var show_divider := true
## 单行模式：只画“图标 标题 …… 数值”，说明与差值移到悬停提示里，用于矮视口。
var dense := false:
	set(value):
		if dense == value:
			return
		dense = value
		custom_minimum_size.y = DENSE_HEIGHT if dense else HEIGHT
		queue_redraw()

var text_value := ""
var delta_kind := ""
var ratio_meter := false
var spark_min := NAN
var spark_max := NAN
var show_money_coin := false
## 货币口径的小数位（-1 = 交给统一格式化）。GDP 这类大额只要整数：
## 「520.42」加金币在 100px 卡里会被截成「520.…」，整数才读得完。
var decimals := -1
## "risk" 让数值与说明转为朱砂色，"warn" 转为黄铜色；空串为常规墨色。
var tone := ""
var _snap_value := false
var _value := 0.0
var _from_value := 0.0
var _delta := NAN
var _spark := PackedFloat32Array()


func _init() -> void:
	super()
	custom_minimum_size = Vector2(150.0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	var target_h := DENSE_HEIGHT if dense else HEIGHT
	if custom_minimum_size.y < target_h:
		custom_minimum_size.y = target_h


func set_metric(data: Dictionary) -> void:
	metric_id = String(data.get("id", metric_id))
	title = String(data.get("title", ""))
	caption = String(data.get("caption", ""))
	kind = String(data.get("kind", "count"))
	positive_good = bool(data.get("positive_good", true))
	icon_key = StringName(data.get("icon", &""))
	_from_value = _displayed_value()
	_value = float(data.get("value", 0.0))
	_snap_value = bool(data.get("snap_value", false))
	if is_nan(_from_value) or is_nan(_value):
		_from_value = _value
	_delta = float(data.get("delta", NAN))
	_spark = data.get("spark", PackedFloat32Array())
	delta_kind = String(data.get("delta_kind", ""))
	ratio_meter = bool(data.get("ratio_meter", false))
	spark_min = float(data.get("spark_min", NAN))
	spark_max = float(data.get("spark_max", NAN))
	text_value = String(data.get("text", ""))
	show_money_coin = bool(data.get("money", false))
	decimals = int(data.get("decimals", -1))
	tone = String(data.get("tone", ""))
	tooltip_text = String(data.get("tooltip",
		("%s：%s\n%s" % [title, value_text(), caption]).strip_edges()))
	_start_animation()


func value_text() -> String:
	return _reading_text(_value)


## 读数字符串。货币口径允许用 decimals 指定小数位，其余口径沿用统一格式化。
func _reading_text(shown: float) -> String:
	if kind == "text":
		return text_value
	if decimals >= 0 and kind == "money":
		return UITokens.format_compact_number_cn(shown, decimals)
	return EconomyDossierViewModel.format_value(shown, kind)


## 货币口径的读数要配金币图标，其它口径（人数、百分比、指数、纯文本）只画数字。
func _reading_is_money() -> bool:
	return kind == "money" or show_money_coin


## 读数（可能带金币）的实际宽度：排版前先量，决定要不要降字号。
func _reading_width(text: String, size_px: int, kind_hint: String = "numeral") -> float:
	if _reading_is_money():
		return _money_width(text, size_px, kind_hint)
	return _text_width(text, size_px, kind_hint)


## 画一个读数：货币口径自动在数字左边补一枚金币，其余口径走原来的纯文字路径。
func _draw_reading(origin: Vector2, text: String, size_px: int, color: Color,
		max_width: float, kind_hint: String = "numeral") -> void:
	if not _reading_is_money():
		_text(origin, _fit_text(text, size_px, max_width, kind_hint), size_px, color, kind_hint)
		return
	_money_text(origin, _fit_text(text, size_px,
		max_width - MoneyDisplay.slot_width(size_px), kind_hint), size_px, color, kind_hint)


func _displayed_value() -> float:
	if _snap_value or not _has_grown:
		return _value
	return lerpf(_from_value, _value, _blend)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if show_divider:
		draw_line(Vector2(w - 0.5, 8.0), Vector2(w - 0.5, h - 8.0), UITokens.DOSSIER_RULE, 1.0)
	if dense:
		_draw_dense(w, h)
		return
	var narrow_card := w < 96.0
	var pad_x := 6.0 if narrow_card else 10.0
	var x := pad_x
	var has_footer := not caption.is_empty() or (not is_nan(_delta) and absf(_delta) > 1e-6) or ratio_meter
	var dy := 0.0 if has_footer else 7.0
	var compact_card := w < 135.0
	var icon_sz := 20.0 if narrow_card else ICON_SIZE
	if icon_key != &"":
		_icon(icon_key, Rect2(Vector2(x, (9.0 if narrow_card else 7.0) + dy), Vector2(icon_sz, icon_sz)),
			UITokens.DOSSIER_INK_SOFT)
		x += icon_sz + (3.0 if narrow_card else 5.0)
	# 标签永远画：地块档案四格并排只有 100px 左右，原先「窄卡不画标题」的结果是
	# 玩家只看到图标和数字，根本不知道这四格在说什么。窄卡降一档字号，仍然够放 2~3 字。
	if not title.is_empty():
		var title_size := 12 if narrow_card else (13 if compact_card else 15)
		_text(Vector2(x, 25.0 + dy), _fit_text(title, title_size, w - x - (4.0 if narrow_card else 8.0)), title_size,
			UITokens.DOSSIER_INK_MUTED)
	var shown := lerpf(_from_value, _value, _blend) if _has_grown else _value
	var value_string := _reading_text(shown)
	var foot_size := 12 if narrow_card else (13 if compact_card else 15)
	var spark_width := (clampf(w * 0.28, 0.0, 28.0) if compact_card else clampf(w * 0.34, 0.0, 86.0)) \
		if _spark.size() >= 2 else 0.0
	var value_size := 26 if w >= 170.0 else (22 if w >= 135.0 else 20)
	var avail_value_w := w - spark_width - (10.0 if narrow_card else (14.0 if compact_card else 18.0))
	if value_size > 20 and _reading_width(value_string, value_size) > avail_value_w:
		value_size = 20
	_draw_reading(Vector2(pad_x, 57.0 + dy), value_string, value_size, _value_color(),
		avail_value_w)
	var delta_line := caption
	var delta_color := UITokens.DOSSIER_INK_MUTED if tone.is_empty() else _value_color()
	if not is_nan(_delta) and absf(_delta) > 1e-6:
		var up := _delta > 0.0
		var good := up == positive_good
		delta_color = UITokens.DOSSIER_VERDIGRIS if good else UITokens.DOSSIER_OXBLOOD
		var arrow_x := 10.0
		var arrow_y := h - 9.0
		var tri := PackedVector2Array([
			Vector2(arrow_x, arrow_y - (1.0 if up else 7.0)),
			Vector2(arrow_x + 8.0, arrow_y - (1.0 if up else 7.0)),
			Vector2(arrow_x + 4.0, arrow_y - (8.0 if up else 0.0))])
		draw_colored_polygon(tri, delta_color)
		var effective_delta_kind := delta_kind if not delta_kind.is_empty() else kind
		var delta_text := EconomyDossierViewModel.format_value(absf(_delta), effective_delta_kind)
		if effective_delta_kind == "percent":
			delta_text = "%.1f 百分点" % (absf(_delta) * 100.0)
		# 没有副行时不要留下「0.02 · 」这样的空分隔符。
		var delta_line_text := delta_text if caption.is_empty() \
			else "%s · %s" % [delta_text, caption]
		# 差值也是同一个货币口径：箭头后面先补金币，再跟数字与说明。
		var delta_x := arrow_x + 12.0
		var delta_room := w - spark_width - 34.0
		if _reading_is_money():
			var money_offset := MoneyDisplay.draw_on_baseline(self,
				Vector2(delta_x, h - 8.0), foot_size, _font("sans"))
			_text(Vector2(delta_x + money_offset, h - 8.0),
				_fit_text(delta_line_text, foot_size, delta_room - money_offset), foot_size,
				delta_color)
		else:
			_text(Vector2(delta_x, h - 8.0), _fit_text(delta_line_text, foot_size, delta_room),
				foot_size, delta_color)
	else:
		if ratio_meter and delta_line.is_empty():
			var meter_w := maxf(24.0, w - spark_width - pad_x - 10.0)
			var meter_rect := Rect2(Vector2(pad_x, h - 14.0), Vector2(meter_w, 5.0))
			_rounded_bar(meter_rect, UITokens.DOSSIER_TRACK, 2.0)
			var meter_ratio := clampf(shown, 0.0, 1.0) * _grow
			var meter_color := UITokens.DOSSIER_VERDIGRIS if tone.is_empty() else _value_color()
			_rounded_bar(Rect2(meter_rect.position, Vector2(meter_w * meter_ratio, 5.0)),
				meter_color, 2.0)
		else:
			_text(Vector2(pad_x, h - 8.0), _fit_text(delta_line, foot_size, w - spark_width - (pad_x + 6.0)),
				foot_size, delta_color)
	if spark_width > 0.0:
		_draw_spark(Rect2(Vector2(w - spark_width - 10.0, 28.0), Vector2(spark_width, h - 40.0)))


func _draw_dense(w: float, h: float) -> void:
	if w < STACKED_DENSE_MAX_WIDTH:
		_draw_dense_stacked(w)
		return
	var mid := h * 0.5
	var x := 10.0
	if icon_key != &"":
		_icon(icon_key, Rect2(Vector2(x, mid - ICON_SIZE * 0.5), Vector2(ICON_SIZE, ICON_SIZE)),
			UITokens.DOSSIER_INK_SOFT)
		x += ICON_SIZE + 5.0
	var shown := lerpf(_from_value, _value, _blend) if _has_grown else _value
	var value_string := _reading_text(shown)
	var value_width := minf(_reading_width(value_string, 22), (w - x) * 0.62)
	_text(Vector2(x, mid + 6.0), _fit_text(title, 15, w - x - value_width - 18.0), 15,
		UITokens.DOSSIER_INK_MUTED)
	_draw_reading(Vector2(w - 10.0 - value_width, mid + 8.0), value_string, 22,
		_value_color(), value_width)


## 窄卡（地块档案四格并排约 100px）单行放不下“标题……数值”，改成上标题、下数值。
func _draw_dense_stacked(w: float) -> void:
	var x := 8.0
	if icon_key != &"":
		_icon(icon_key, Rect2(Vector2(x, 3.0), Vector2(24.0, 24.0)), UITokens.DOSSIER_INK_SOFT)
		x += 28.0
	# 稠密单行档同样必须带标签，否则矮视口下又退回「只有图标和数字」。
	if not title.is_empty():
		_text(Vector2(x, 20.0), _fit_text(title, 13, w - x - 6.0), 13,
			UITokens.DOSSIER_INK_MUTED)
	var shown := lerpf(_from_value, _value, _blend) if _has_grown else _value
	var value_string := _reading_text(shown)
	_draw_reading(Vector2(8.0, 48.0), value_string, 20, _value_color(), w - 14.0)


func _value_color() -> Color:
	match tone:
		"risk":
			return UITokens.DOSSIER_OXBLOOD
		"warn":
			return UITokens.DOSSIER_BRASS
	return UITokens.DOSSIER_INK


func _draw_spark(rect: Rect2) -> void:
	var fixed_range := not is_nan(spark_min) and not is_nan(spark_max) and spark_max > spark_min
	var lo := spark_min if fixed_range else INF
	var hi := spark_max if fixed_range else -INF
	if not fixed_range:
		for v in _spark:
			if is_nan(v):
				continue
			lo = minf(lo, v)
			hi = maxf(hi, v)
		if lo == INF:
			return
	var span := maxf(hi - lo, absf(hi) * 0.02 + 1e-6)
	var points := PackedVector2Array()
	var count := _spark.size()
	var visible_count := maxi(2, int(ceil(float(count) * _grow)))
	for i in range(mini(count, visible_count)):
		if is_nan(_spark[i]):
			continue
		var x := rect.position.x + rect.size.x * float(i) / float(count - 1)
		var norm := clampf((_spark[i] - lo) / span, 0.0, 1.0)
		var y := rect.end.y - rect.size.y * norm
		points.append(Vector2(x, y))
	if points.size() < 2:
		return
	if fixed_range:
		draw_line(Vector2(rect.position.x, rect.position.y), Vector2(rect.end.x, rect.position.y),
			Color(UITokens.DOSSIER_RULE, 0.35), 1.0)
	draw_line(Vector2(rect.position.x, rect.end.y + 0.5), Vector2(rect.end.x, rect.end.y + 0.5),
		UITokens.DOSSIER_RULE, 1.0)
	draw_polyline(points, Color(UITokens.DOSSIER_INK_SOFT, 0.85), 1.4, true)
	draw_circle(points[points.size() - 1], 2.4, UITokens.DOSSIER_OXBLOOD)
