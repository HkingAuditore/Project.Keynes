extends HBoxContainer
class_name HudAlertStrip

## 主屏可点击告警与待办旗帜条：把危机、瓶颈与可推进事项直接提到主屏，
## 最多平铺 4 枚，超出收入末尾「+N」；点任意旗帜直达对应页面。
## 所有节点由 hud_alert_strip.tscn 预置，运行期不新建节点、不每日拆树。

signal alert_activated(alert_key: String, payload: Dictionary)

const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const MobileDirectoryDrawerScene := preload("res://scenes/ui/mobile/mobile_directory_drawer.tscn")
const MAX_VISIBLE_FLAGS := 4
const STRIP_HEIGHT := 38.0
const FLAG_FONT_SIZE := 15
const FLAG_TEXT_SLACK := 8.0

var _flags: Array[Button] = []
var _overflow: Button
var _all_items: Array = []
var _bound_items: Array[Dictionary] = []
var _overflow_items: Array[Dictionary] = []
var _last_keys: Dictionary = {}
var _signature := ""
var _overflow_drawer: Control


func _ready() -> void:
	if not _flags.is_empty():
		return
	name = "HudAlertStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(MAX_VISIBLE_FLAGS):
		var flag := get_node_or_null("Flag%d" % i) as Button
		if flag == null:
			continue
		flag.focus_mode = Control.FOCUS_NONE
		flag.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var title := flag.get_node_or_null("Margin/Row/Title") as Label
		if title != null:
			title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
			title.add_theme_font_size_override("font_size", FLAG_FONT_SIZE)
			title.add_theme_color_override("font_color", UITokens.HUD_INK)
			title.autowrap_mode = TextServer.AUTOWRAP_OFF
		UIAnimation.bind_tactile_button(flag)
		var slot_index := i
		flag.pressed.connect(func() -> void: _on_flag_pressed(slot_index))
		_flags.append(flag)
	_overflow = get_node_or_null("%Overflow") as Button
	if _overflow != null:
		_overflow.focus_mode = Control.FOCUS_NONE
		_overflow.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_overflow.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
		_overflow.add_theme_font_size_override("font_size", FLAG_FONT_SIZE)
		_overflow.add_theme_color_override("font_color", UITokens.HUD_INK)
		UIAnimation.bind_tactile_button(_overflow)
		_overflow.pressed.connect(_on_overflow_pressed)
	resized.connect(_relayout_for_width)
	visible = false


## 按紧急度排序（红 > 琥珀 > 金），只展示高优项，不写公式或警戒线脚注。
static func build_alerts(
	economy: Dictionary,
	cash_valid: bool,
	cash_coins: float,
	net_daily: float,
	net_valid: bool,
	unrest_count: int,
	research: Dictionary,
	era_snapshot: Dictionary,
	era_offer: Dictionary,
	active_wars: Array = []
) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	if not active_wars.is_empty():
		var first_war: Dictionary = active_wars[0] if active_wars[0] is Dictionary else {}
		var enemy_name := String(first_war.get("enemy_name", "")).strip_edges()
		var war_label := ("交战 · %s" % enemy_name) if (active_wars.size() == 1 and not enemy_name.is_empty()) \
			else ("交战 %d 场" % active_wars.size())
		var war_tip := ("正与 %s 交战\n点击查看战争" % enemy_name) if (active_wars.size() == 1 and not enemy_name.is_empty()) \
			else ("当前卷入 %d 场战争\n点击查看战争" % active_wars.size())
		items.append({
			"key": "active_war",
			"tone": "risk",
			"icon": "military.war.front",
			"label": war_label,
			"tooltip": war_tip,
			"route": "diplomacy",
			"chapter": "wars",
		})
	if unrest_count > 0:
		var tip := "%d 处领土出现示威或叛乱\n%s" % [
			unrest_count,
			"点击依次定位到对应地块" if unrest_count > 1 else "点击定位到对应地块",
		]
		items.append({
			"key": "unrest",
			"tone": "risk",
			"icon": "population.heart",
			"label": "离心 %d" % unrest_count,
			"tooltip": tip,
			"route": "unrest_cell",
			"chapter": "strata",
		})
	var population := int(economy.get("population", 0))
	if bool(economy.get("ok", false)) and population > 0:
		var survival_q16 := int(economy.get("survival_satisfaction_q16", -1))
		if survival_q16 >= 0 and survival_q16 <= 49152:
			var pct := roundi(float(survival_q16) / 65536.0 * 100.0)
			items.append({
				"key": "survival",
				"tone": "risk",
				"icon": "situation.food_shortage",
				"label": "生计 %d%%" % pct,
				"tooltip": "居民基本生存满足偏低（%d%%）\n点击查看阶层民生" % pct,
				"route": "economy",
				"chapter": "strata",
			})
	if cash_valid and net_valid and net_daily < -0.5 \
			and (cash_coins <= 0.0 or cash_coins < absf(net_daily) * 45.0):
		var deficit := UITokens.format_compact_number_cn(absf(net_daily), 0)
		items.append({
			"key": "deficit",
			"tone": "risk",
			"icon": "metric.treasury",
			"label": "赤字 -%s" % deficit,
			"tooltip": "国库日均净亏 %s\n点击查看财政收支" % deficit,
			"route": "economy",
			"chapter": "overview",
		})
	if bool(economy.get("ok", false)):
		if bool(economy.get("consumer_shortage_valid", false)):
			var shortage := int(economy.get("consumer_shortage_q16", 0))
			if shortage >= 16384:
				var pct := roundi(float(shortage) / 65536.0 * 100.0)
				items.append({
					"key": "consumer_shortage",
					"tone": "warn",
					"icon": "situation.consumer_shortage",
					"label": "消费短缺",
					"tooltip": "日用与消费品缺口 %d%%\n点击查看市场供应" % pct,
					"route": "economy",
					"chapter": "market",
				})
		if bool(economy.get("industrial_shortage_valid", false)):
			var ind := int(economy.get("industrial_shortage_q16", 0))
			if ind >= 16384:
				var pct := roundi(float(ind) / 65536.0 * 100.0)
				items.append({
					"key": "industrial_shortage",
					"tone": "warn",
					"icon": "situation.industry_shortage",
					"label": "工业短缺",
					"tooltip": "工业原料与建材缺口 %d%%\n点击查看市场供应" % pct,
					"route": "economy",
					"chapter": "market",
				})
		var unemployed := int(economy.get("unemployed", 0))
		if population > 0 and unemployed * 10 >= population:
			var pct := roundi(float(unemployed) / float(population) * 100.0)
			items.append({
				"key": "unemployment",
				"tone": "warn",
				"icon": "situation.unemployment",
				"label": "失业 %d%%" % pct,
				"tooltip": "全国失业率 %d%%\n点击查看产业与就业" % pct,
				"route": "economy",
				"chapter": "industry",
			})
		var job_cap := int(economy.get("job_capacity", 0))
		var job_open := int(economy.get("job_openings", 0))
		if job_cap > 0 and job_open * 10 >= job_cap:
			var pct := roundi(float(job_open) / float(job_cap) * 100.0)
			items.append({
				"key": "vacancies",
				"tone": "warn",
				"icon": "situation.vacant_jobs",
				"label": "缺岗 %d%%" % pct,
				"tooltip": "建筑岗位空缺 %d%%\n点击查看产业分布" % pct,
				"route": "economy",
				"chapter": "industry",
			})
	if String(era_offer.get("status", "NONE")) in ["OPEN", "ERROR"]:
		items.append({
			"key": "era_reward",
			"tone": "action",
			"icon": "technology.milestone",
			"label": "时代奖励",
			"tooltip": "有一项时代奖励待领取\n点击选择奖励",
			"route": "era_reward",
		})
	var era_status := String(era_snapshot.get("status", ""))
	if bool(era_snapshot.get("ok", false)) and era_status in ["ready", "completing"]:
		items.append({
			"key": "era_ready",
			"tone": "action",
			"icon": "technology.milestone",
			"label": "可晋升时代",
			"tooltip": "时代晋升条件已齐备\n点击查看晋升详情",
			"route": "era_panel",
		})
	if _is_research_idle(research):
		items.append({
			"key": "research_idle",
			"tone": "action",
			"icon": "country.technology",
			"label": "研究空闲",
			"tooltip": "当前没有正在研究的科技\n点击安排研究",
			"route": "technology",
		})
	return items


static func _is_research_idle(research: Dictionary) -> bool:
	if research.is_empty() or not bool(research.get("ok", false)):
		return false
	var queue = research.get("queue", [])
	if queue is Array and not (queue as Array).is_empty():
		return false
	var active_tech := int(research.get("active_technology_index", -1))
	if active_tech >= 0:
		return false
	var states: PackedInt32Array = research.get("technology_states", PackedInt32Array())
	for state in states:
		# state 2 = 可研究，state 3 = 研究中
		if int(state) == 3:
			return false
	for state in states:
		if int(state) == 2:
			return true
	return false


func _max_flags_for_width(avail_w: float, fallback: int) -> int:
	if avail_w <= 1.0:
		return clampi(fallback, 0, _flags.size())
	if avail_w >= 460.0:
		return mini(4, _flags.size())
	if avail_w >= 340.0:
		return mini(3, _flags.size())
	if avail_w >= 230.0:
		return mini(2, _flags.size())
	return mini(1, _flags.size())


func _relayout_for_width() -> void:
	if _all_items.is_empty():
		return
	var cap := _max_flags_for_width(size.x, MAX_VISIBLE_FLAGS)
	set_alerts(_all_items, cap)


func set_alerts(items: Array, max_visible: int = MAX_VISIBLE_FLAGS) -> void:
	if _flags.is_empty():
		_ready()
	_all_items = items.duplicate(true)
	var effective_cap := _max_flags_for_width(size.x, max_visible) if size.x > 1.0 else max_visible
	var cap := clampi(mini(max_visible, effective_cap), 0, _flags.size())
	var sig_parts := PackedStringArray()
	sig_parts.append(str(cap))
	for item in items:
		sig_parts.append("%s:%s:%s" % [String(item.get("key", "")),
			String(item.get("label", "")), String(item.get("tone", ""))])
	var next_sig := "|".join(sig_parts)
	if next_sig == _signature:
		return
	_signature = next_sig
	_bound_items.clear()
	_overflow_items.clear()

	if items.is_empty() or cap <= 0:
		for flag in _flags:
			flag.visible = false
		if _overflow != null:
			_overflow.visible = false
		visible = false
		_last_keys.clear()
		return

	var shown_count := mini(items.size(), cap)
	var next_keys := {}
	for i in range(_flags.size()):
		var flag := _flags[i]
		if i >= shown_count:
			flag.visible = false
			continue
		var item: Dictionary = items[i]
		_bound_items.append(item)
		var key := String(item.get("key", ""))
		next_keys[key] = true
		_bind_flag(flag, item)
		flag.visible = true
		if not _last_keys.has(key) and not _last_keys.is_empty():
			UIAnimation.pulse(flag)
	for i in range(shown_count, items.size()):
		_overflow_items.append(items[i])
	if _overflow != null:
		_overflow.visible = not _overflow_items.is_empty()
		if _overflow.visible:
			_overflow.text = "+%d" % _overflow_items.size()
			var tips := PackedStringArray()
			for extra in _overflow_items:
				tips.append("· %s" % String(extra.get("label", "")))
			_overflow.tooltip_text = "其余待处理事项\n" + "\n".join(tips)
	_last_keys = next_keys
	visible = true


func _bind_flag(flag: Button, item: Dictionary) -> void:
	var accent := flag.get_node_or_null("Margin/Row/Accent") as ColorRect
	var icon := flag.get_node_or_null("Margin/Row/Icon") as TextureRect
	var title := flag.get_node_or_null("Margin/Row/Title") as Label
	var tone := String(item.get("tone", "warn"))
	if accent != null:
		accent.color = _tone_color(tone)
	if icon != null:
		var tex := IconCatalog.texture_for_key(StringName(String(item.get("icon", ""))))
		icon.texture = tex
		icon.visible = tex != null
	var label_text := String(item.get("label", ""))
	if title != null:
		title.text = label_text
		var font := title.get_theme_font(&"font")
		var text_w := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, FLAG_FONT_SIZE).x if font != null else float(label_text.length() * FLAG_FONT_SIZE)
		title.custom_minimum_size.x = ceilf(text_w) + FLAG_TEXT_SLACK
		var icon_w := 26.0 if (icon != null and icon.visible) else 0.0
		flag.custom_minimum_size.x = maxf(82.0, ceilf(text_w) + FLAG_TEXT_SLACK + icon_w + 36.0)
	flag.tooltip_text = String(item.get("tooltip", label_text))


func _tone_color(tone: String) -> Color:
	match tone:
		"risk":
			return UITokens.DOSSIER_OXBLOOD
		"action":
			return UITokens.ERA_BADGE_GOLD
		_:
			return UITokens.DOSSIER_BRASS


func _on_flag_pressed(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= _bound_items.size():
		return
	var item := _bound_items[slot_index]
	alert_activated.emit(String(item.get("key", "")), item)


func _on_overflow_pressed() -> void:
	if _overflow_items.is_empty():
		return
	if _overflow_items.size() == 1:
		var single := _overflow_items[0]
		alert_activated.emit(String(single.get("key", "")), single)
		return
	var host := ViewportProfileScript.modal_host_for(self)
	if host == null:
		var fallback := _overflow_items[0]
		alert_activated.emit(String(fallback.get("key", "")), fallback)
		return
	if not is_instance_valid(_overflow_drawer):
		_overflow_drawer = MobileDirectoryDrawerScene.instantiate() as Control
		_overflow_drawer.name = "MobileDirectoryDrawer"
		_overflow_drawer.item_selected.connect(func(_id: StringName, item: Dictionary) -> void:
			var payload: Dictionary = item.get("payload", {})
			if not payload.is_empty():
				alert_activated.emit(String(payload.get("key", "")), payload))
		host.add_child(_overflow_drawer)
	var rows: Array = []
	for extra in _overflow_items:
		rows.append({
			"id": StringName(String(extra.get("key", "alert"))),
			"label": String(extra.get("label", "")),
			"badge": "处理" if String(extra.get("tone", "")) == "risk" else "",
			"icon_key": StringName(String(extra.get("icon", ""))),
			"payload": extra,
		})
	_overflow_drawer.call("open_items", "待处理事项", rows, &"", "left")
