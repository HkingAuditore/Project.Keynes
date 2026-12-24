extends "res://tests/family/family_full_pool_test.gd"
## Interactive counterpart of the full-pool regression. Run with --script,
## never from a live campaign. The stage sends only choices and explicit steps.
const Queries = preload("res://scripts/economy/economy_facade_queries.gd")
const TrialRunner = preload("res://tests/family/family_build_trial_worker.gd")
const TrialStage = preload("res://tests/family/family_build_playground.tscn")
const TrialDialog = preload("res://scenes/ui/family/family_founding_dialog.tscn")
const Copy = preload("res://scripts/family/family_build_copy.gd")
const CHAPTER := ["商路织造  ·  两市之间的工坊", "联渠共耕  ·  河谷两岸", "同乡远拓  ·  母城与新城"]
const HINT := ["同城先选「六衢商驿」，再选「以贸促工」。观察商驿起效前后，每次到货带来多少进度。",
	"上游选「共用水利」，邻接的下游选「河谷农法」。第 96 日仅上游降雨，比较前后三日的联动贡献。",
	"同城先选「拓荒反哺」，再选「扩张主义」。比较晋升前后的期限，再亲自确认开拓，观察母城何时获得反哺。"]
const PLACES := [["", "锦城"], ["上游", "下游"], ["故城"]]
var _runner := TrialRunner.new()
var _stage: Control
var _dialog: FamilyFoundingDialog
var _facade := EconomyFacade.new()
var _nav: Array[Button] = []
var _next: Button
var _view := {}
var _busy := false

func _run_all() -> void:
	await process_frame
	root.title = "家族构筑  ·  三局试演"
	root.min_size = Vector2i(1100, 680)
	root.get_node("GameSettings/MobileUIScaling").call("configure", 100)
	_stage = TrialStage.instantiate()
	root.add_child(_stage)
	_stage.get_node("%Notice").text = "正在载入家族名录……"
	_stage.get_node("%Leave").pressed.connect(func(): quit())
	for i in 3:
		var b := _stage.get_node("%Route" + str(i)) as Button
		_nav.append(b)
		b.pressed.connect(_open_route.bind(i))
	_stage.get_node("%Restart").pressed.connect(func(): _open_route(_view.route))
	_stage.get_node("%Day").pressed.connect(func(): _request({"action":"advance", "target":_view.day + 1}))
	_next = _stage.get_node("%Forward")
	_next.pressed.connect(_forward)
	_facade._building_display_names = {"gathering_ground":"采集营地", "hide_scraping_shelter":"原始制衣棚"}
	_facade._profession_display_names = {"forager":"采集者"}
	_facade._load_family_effect_displays()
	_new_dialog()
	_compile_pool()
	if _failures or _runner.start(self) != OK:
		push_error("家族试演无法初始化")
		quit(1)
		return
	_stage.get_node("%Scene").texture = _art(0)
	_stage.get_node("%Chapter").text = "择一卷，试一局"
	_stage.get_node("%Hint").text = "每一局都从正式名录中抽取三张牌。可以按提示搭配，也可选其他家族，再重开同一种子比较。"
	_stage.get_node("%Date").text = "三局试演"
	_stage.get_node("%Headline").text = "点击上方的任一路线开始。"
	_stage.get_node("%Entries").text = "商路织造  ·  贸易到货与制造叠层\n\n联渠共耕  ·  相邻地块与降雨\n\n同乡远拓  ·  开拓落户与反哺"
	_stage.get_node("%Notice").text = "独立小地图  ·  地形、初始供求和天气固定，不读写战役存档。"
	_stage.get_node("%Restart").disabled = true
	_stage.get_node("%Day").disabled = true
	_next.text = "从商路织造开始"
	for i in 2: _stage.get_node("%House" + str(i)).hide()

func _finalize() -> void:
	_runner.stop()

func _new_dialog() -> void:
	if is_instance_valid(_dialog):
		_dialog.hide()
		_dialog.queue_free()
	_dialog = TrialDialog.instantiate()
	_stage.add_child(_dialog)
	_dialog.choice_requested.connect(func(id: int, generation: int, slot: int):
		_request({"action":"pick", "id":id, "generation":generation, "slot":slot}))
	_dialog._locate_button.hide()
	_dialog._collapse_button.text = "收起名帖"

func _open_route(route: int) -> void:
	if _busy: return
	_new_dialog()
	_request({"action":"open", "route":route})

func _request(command: Dictionary) -> void:
	if _busy: return
	_busy = true
	command.revision = _view.get("revision", 0)
	_next.disabled = true
	_stage.get_node("%Day").disabled = true
	_stage.get_node("%Restart").disabled = true
	for b in _nav: b.disabled = true
	_stage.get_node("%Notice").text = "后台结算中……"
	_runner.send(command)

func _art(route: int) -> Texture2D:
	return load("res://assets/ui/family_folio/scene_%02d.webp" % [2, 0, 8][route])

func _card(pick: Dictionary) -> Dictionary:
	var card: Dictionary = pick.card.duplicate(true)
	_facade._decorate_family_founding_card(card, PLACES[_view.route][pick.cell])
	return card

func _forward() -> void:
	if _busy: return
	if _view.is_empty(): _open_route(0)
	elif _view.done: _open_route(_view.route)
	elif _view.action == "pick":
		if _dialog.is_offer_open():
			_dialog.set_collapsed(false)
			return
		var offer: Dictionary = _view.offer.duplicate(true)
		offer.settlement_name = PLACES[_view.route][offer.cell]
		for card in offer.candidates: _facade._decorate_family_founding_card(card, offer.settlement_name)
		_stage.get_node("%Notice").text = "可收起名帖查看两家搭配提示，也可自由选择。"
		_dialog.present_offer(offer)
	elif _view.action == "dispatch": _request({"action":"dispatch"})
	else: _request({"action":"advance", "target":_view.next_day})

func _receive(update: Dictionary) -> void:
	if update.revision <= _view.get("revision", 0): return
	_view = update
	if _dialog.is_offer_open():
		if _view.error.is_empty() or _view.done: _dialog.close_offer()
		else: _dialog.show_error(_view.error)
	var route: int = update.route
	_stage.get_node("%Scene").texture = _art(route)
	_stage.get_node("%Chapter").text = CHAPTER[route]
	_stage.get_node("%Hint").text = HINT[route]
	_stage.get_node("%Date").text = "立族之前" if update.day < 0 else "第 %d 日" % update.day
	_stage.get_node("%Progress").value = maxf(0, update.day) * 100.0 / TrialRunner.STEPS[route].back()
	for i in 2: _show_house(i)
	var entries := PackedStringArray()
	for item in update.history:
		entries.insert(0, "第 %d 日   %s" % [item.day, _entry(item)])
	_stage.get_node("%Entries").text = "选择两家后，按日推进或跳至关键日。\n\n跳转仍会逐日结算，不会补发奖励。" if entries.is_empty() else "\n\n".join(entries)
	_stage.get_node("%Journal").scroll_vertical = 0
	var headline := ""
	var notice := "独立试演  ·  可重开同一局，选择其他家族对照。"
	match update.action:
		"pick":
			var city: String = PLACES[route][update.offer.cell]
			headline = "%s  ·  第 %d 户待选" % [city, update.picks.size() + 1]
			_next.text = "揭晓%s名帖" % city
			notice = "也可不按提示选牌，观察实际差异。"
		"advance":
			headline = _entry(update)
			_next.text = "推进至第 %d 日" % update.next_day
			if update.has("arrival_day") and update.day < update.arrival_day: notice = "开拓队在途  ·  预计第 %d 日抵达" % update.arrival_day
		"dispatch":
			headline = _entry(update)
			notice = "故城 → 新城  ·  报价行程 %d 日。点击右侧按钮确认派出 1 人。" % update.travel
			_next.text = "确认派遣 1 人"
		_:
			headline = "试演结束\n" + _entry(update) if update.error.is_empty() else "结算停止"
			_next.text = "重开本局"
	_stage.get_node("%Headline").text = headline
	_stage.get_node("%Notice").text = update.error if not update.error.is_empty() else notice
	_stage.get_node("%Day").disabled = update.action != "advance"
	_stage.get_node("%Restart").disabled = false
	for b in _nav: b.disabled = false
	_next.disabled = false
	_busy = false

func _show_house(i: int) -> void:
	var key := str(i)
	_stage.get_node("%House" + key).visible = i < _view.picks.size()
	if i >= _view.picks.size(): return
	var pick: Dictionary = _view.picks[i]
	var card := _card(pick)
	var item: Dictionary = _view.branches[i] if i < _view.branches.size() else {}
	var rank := int(item.get("rank", 0))
	var names := PackedStringArray()
	for effect in card.effect_items: names.append(effect.display_name)
	var seal := _stage.get_node("%Seal" + key)
	card.prestige_level = rank
	seal.configure(card)
	_stage.get_node("%Name" + key).text = "%s   %s   %s" % [card.family_name, "威望 " + Copy.ROMAN[rank - 1] if rank else "", " · ".join(names)]
	Queries._decorate_applied(_facade, item)
	var lines := Copy.build_lines(item.get("build", {}))
	if _view.row.get("provider_stable_id", 0) == card.stable_id:
		var partner := _card(_view.picks[1 - i])
		lines.insert(0, "◆ 协助%s · %s" % [partner.family_name, _view.row.combo])
	if item.is_empty():
		if _view.branches.is_empty(): lines.append("等待两家共同结算" if _view.day < 0 else "首家已获扶持，请选择同城第二家")
		else: lines.append("当前无此分支")
	if lines.is_empty(): lines.append("本日暂无已施加的持续修正")
	_stage.get_node("%Rule" + key).text = "\n".join(lines)

func _entry(item: Dictionary) -> String:
	var r: Dictionary = item.row
	if r.is_empty(): return "本日没有对应的受益分支"
	match r.rule_id:
		"loom": return "到货 %d 次  ·  %d/%d 层  ·  进度 %d/%d\n后续每次到货 +%d 进度" % [item.arrivals, r.stacks, r.cap, r.get("progress", 0), r.threshold, r.delta]
		"canals": return "邻格水利联动  +%s%%" % Copy._percent(r.water_bp)
		_: return "新城 %d 人  ·  反哺 %d 层  ·  %s" % [item.settlers, r.stacks, "到期日 %d" % r.expiry_day if r.stacks else "开拓时 %d 日" % r.duration_days]
