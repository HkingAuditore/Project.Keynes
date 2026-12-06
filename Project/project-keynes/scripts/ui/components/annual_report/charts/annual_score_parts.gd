extends AnnualChartBase
class_name AnnualScoreParts

## 发展考核的十项分解。
## 每一行把"得分"画成实心段、"权重满分"画成铜金竖刻度——两者的差就是丢分。
## 因为十项满分并不相同（20 到 3 分），所有长度都按最大权重归一，
## 这样行与行之间可以直接比大小，而不是每行各自撑满。

var _parts := PackedInt64Array()
var _labels := PackedStringArray()
var _weights := PackedFloat32Array()

const ROW_HEIGHT := 30.0


func set_data(parts: PackedInt64Array, labels: PackedStringArray, weights: PackedFloat32Array) -> bool:
	if parts.is_empty() or weights.is_empty():
		return false
	_parts = parts
	_labels = labels
	_weights = weights
	custom_minimum_size.y = ROW_HEIGHT * maxf(1.0, mini(parts.size(), labels.size())) + 68.0
	_start_reveal()
	return true


func _draw() -> void:
	if _parts.is_empty():
		return
	var w: float = size.x
	var label_width: float = clampf(w * 0.26, 84.0, 168.0)
	var value_width: float = 96.0
	var track_left: float = label_width + 10.0
	var track_right: float = maxf(track_left + 32.0, w - value_width - 10.0)
	var track_len: float = track_right - track_left

	# 只画有指标名的分项；没有名字的分项不拿「第 N 项」占位名冒充真实指标。
	var count: int = mini(_parts.size(), _labels.size())
	# 口径说明：每行右侧是「得分 / 满分」，条长按本页最大权重统一缩放。
	_caption(Vector2(0.0, 14.0), "得分 / 满分")

	var max_weight: float = 1.0
	for weight in _weights:
		max_weight = maxf(max_weight, weight)

	var total: float = 0.0
	for i in count:
		var weight: float = _weights[i] if i < _weights.size() else 0.0
		var score: float = float(_parts[i]) / 100.0
		total += score
		var y: float = ROW_HEIGHT * i + 36.0
		var label: String = _fit_text(_labels[i], 14, label_width, "label")
		_caption(Vector2(0.0, y), label)
		# 轨道只有一条极淡的底线，不是"进度条底槽"。
		draw_line(Vector2(track_left, y - 3.0), Vector2(track_right, y - 3.0), Color(_ink.r, _ink.g, _ink.b, 0.09), 1.0, true)
		var achieved: float = track_len * clampf(score / max_weight, 0.0, 1.0) * _grow
		if achieved > 0.6:
			var tone: Color = [UITokens.CHRONICLE_PENCIL_RED, UITokens.CHRONICLE_PENCIL_GOLD,
				UITokens.CHRONICLE_PENCIL_BLUE, UITokens.CHRONICLE_PENCIL_GREEN][i % 4]
			draw_rect(Rect2(track_left, y - 7.0, achieved, 9.0), tone, true)
			var hatch_x := track_left + 4.0
			while hatch_x < track_left + achieved - 2.0:
				draw_line(Vector2(hatch_x, y - 6.0), Vector2(maxf(track_left, hatch_x - 8.0), y + 1.0),
					Color(1.0, 0.96, 0.84, 0.27), 1.0, true)
				hatch_x += 9.0
			draw_line(Vector2(track_left, y - 7.0), Vector2(track_left + achieved, y - 7.0),
				Color(_ink.r, _ink.g, _ink.b, 0.66), 1.5, true)
		var full: float = track_len * clampf(weight / max_weight, 0.0, 1.0)
		draw_line(Vector2(track_left + full, y - 8.0), Vector2(track_left + full, y + 2.0), Color(_brass.r, _brass.g, _brass.b, 0.85), 1.0, true)
		var text := "%.1f" % score
		var max_text := "/ %.0f" % weight
		var max_w := _text_width(max_text, 15, "label")
		_right_text(w, y, max_text, 15, Color(_muted.r, _muted.g, _muted.b, 0.85), "label")
		_right_text(w - max_w - 6.0, y, text, 18, _ink)

	_baseline(ROW_HEIGHT * count + 42.0, 0.0, w)
	_caption(Vector2(0.0, ROW_HEIGHT * count + 62.0), "综合得分")
	_right_text(w, ROW_HEIGHT * count + 62.0, "%.2f / 100" % total, 24, _accent)
