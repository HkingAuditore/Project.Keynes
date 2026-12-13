extends SceneTree

## 悬停卡：几何、放置、密度档、抑制与 payload 渲染的冒烟测试。
## 不加载 player_game.tscn，只验证组件自身契约。

const CARD_SCENE := "res://scenes/ui/cell_hover_card.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	# SceneTree._initialize 早于首帧：Control 的 _ready / @onready 还没跑，
	# 所以把断言放到第一帧之后。
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	_test_placement()
	_test_pin_clearance()
	_test_density_bands()
	_test_card_contract()
	_test_cell_availability()
	_test_lost_visibility()
	_test_camera_accessors()
	if _failures.is_empty():
		print("[cell-hover-card] PASS")
		quit(0)
	else:
		for message in _failures:
			printerr("[cell-hover-card] FAIL: %s" % message)
		quit(1)


func _test_placement() -> void:
	var safe := Rect2(0, 0, 1920, 1080)
	var top_left := CellHoverCard.placement_rect(Vector2(20, 20), Vector2(1920, 1080), safe)
	if top_left.position != Vector2(36, 38):
		_failures.append("默认应右下偏移 (16,18)，实际 %s" % top_left.position)
	if top_left.size != CellHoverCard.CARD_SIZE:
		_failures.append("卡片矩形尺寸应恒为 CARD_SIZE")

	var bottom_right := CellHoverCard.placement_rect(
		Vector2(1900, 1060), Vector2(1920, 1080), safe)
	if bottom_right.end.x > safe.end.x or bottom_right.end.y > safe.end.y:
		_failures.append("右下角卡片越出安全区: %s" % bottom_right)
	if bottom_right.position.x >= 1900.0 or bottom_right.position.y >= 1060.0:
		_failures.append("右下角应同时向左上翻转: %s" % bottom_right.position)

	var inset := Rect2(200, 100, 1200, 700)
	var clamped := CellHoverCard.placement_rect(Vector2(1390, 790), Vector2(1920, 1080), inset)
	if clamped.position.x < inset.position.x + CellHoverCard.EDGE_MARGIN - 0.01 \
			or clamped.end.x > inset.end.x - CellHoverCard.EDGE_MARGIN + 0.01:
		_failures.append("水平未夹进安全区: %s" % clamped)

	var tiny := CellHoverCard.placement_rect(
		Vector2(10, 10), Vector2(300, 200), Rect2(0, 0, 300, 200))
	if tiny.size != Vector2.ZERO:
		_failures.append("安全区小于卡片时应不出卡")


func _test_pin_clearance() -> void:
	var card := (load(CARD_SCENE) as PackedScene).instantiate() as CellHoverCard
	root.add_child(card)
	var pins := Control.new()
	root.add_child(pins)
	pins.position = Vector2(955, 94)
	pins.size = Vector2(310, 320)
	var safe := Rect2(640, 80, 640, 550)
	card.bind_pin_board(pins)
	for touch in [false, true]:
		var pointer := Vector2(885, 346 if touch else 110)
		var rect: Rect2 = card._placement(pointer, safe, touch)
		if not rect.has_area() or not safe.encloses(rect) or rect.intersects(pins.get_global_rect()) or rect.has_point(pointer):
			_failures.append("钉选区和指针都应避让：%s %s" % [touch, rect])
	pins.hide()
	var mouse := Vector2(865, 115)
	var plain: Rect2 = card._placement(mouse, safe, false)
	if plain != CellHoverCard.placement_rect(mouse, root.get_visible_rect().size, safe):
		_failures.append("隐藏的钉选区不应占位")
	pins.show()
	card.set_avoid_rect(Rect2(640, 80, 280, 345))
	var below: Rect2 = card._placement(mouse, safe, false)
	if not below.has_area() or below.position.y < 425 or not safe.encloses(below):
		_failures.append("两侧均有浮层时应利用下方空间")
	pins.size.y = 530
	var blocked: Rect2 = card._placement(mouse, safe, false)
	if blocked.has_area(): _failures.append("没有空间时不能遮挡纸签")
	card.apply_payload(_payload("pins", 42, false), false)
	card._move_to(mouse, safe)
	if card.get_node("Paper").visible or card.get_node("Shadow").visible or card.current_cell_index() != 42:
		_failures.append("空间不足时只收纸卡，区位比较仍保留当前格")
	pins.hide()
	card.set_avoid_rect(Rect2())
	card._move_to(mouse, safe)
	if not card.get_node("Paper").visible or not card.get_node("Shadow").visible:
		_failures.append("腾出空间后原地恢复悬停卡")
	pins.free()
	card.free()


func _test_density_bands() -> void:
	var cases := {0.01: 1, 0.10: 2, 0.40: 3, 0.70: 4, 0.95: 5}
	for ratio in cases:
		var level := CellInspectorViewModel.resource_density_level(float(ratio))
		if level != int(cases[ratio]):
			_failures.append("密度 %.2f 应为 %d 档，实际 %d" % [
				float(ratio), int(cases[ratio]), level])
	var names := ["贫乏", "稀少", "可采", "富集", "丰饶"]
	for i in names.size():
		var band := CellInspectorViewModel.resource_density_band(float(i) * 0.2 + 0.01)
		if band != names[i]:
			_failures.append("第 %d 档文案应为 %s，实际 %s" % [i + 1, names[i], band])


func _test_card_contract() -> void:
	var packed := load(CARD_SCENE) as PackedScene
	if packed == null:
		_failures.append("无法加载 cell_hover_card.tscn")
		return
	var card := packed.instantiate() as CellHoverCard
	if card == null:
		_failures.append("cell_hover_card.tscn 根节点不是 CellHoverCard")
		return
	root.add_child(card)

	if card.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_failures.append("卡片必须 MOUSE_FILTER_IGNORE，否则会吃掉地图点击")
	if card.size != CellHoverCard.CARD_SIZE:
		_failures.append("卡片初始尺寸应为 %s，实际 %s" % [CellHoverCard.CARD_SIZE, card.size])
	if card.visible:
		_failures.append("卡片初始必须隐藏")

	var emitted: Array[int] = []
	card.payload_applied.connect(func(idx: int) -> void: emitted.append(idx))
	card.apply_payload(_payload("1:1:0", 7, true), false)
	if not card.visible:
		_failures.append("apply_payload 后应显示")
	if card.current_cell_index() != 7:
		_failures.append("current_cell_index 应为 7")
	if emitted.size() != 1:
		_failures.append("首次 apply_payload 应发一次 payload_applied")
	card.apply_payload(_payload("2:1:0", 8, true), false)
	if emitted.size() != 2:
		_failures.append("换格应再发 payload_applied")

	var title := card.get_node("Paper/Body/Header/Text/Title") as Label
	if title.text != "长安":
		_failures.append("标题未写入: %s" % title.text)
	var value := card.get_node("Paper/Body/PopRow/Value") as Label
	if value.text != "1.2万":
		_failures.append("人口数值未写入: %s" % value.text)
	var tag3 := card.get_node("Paper/Body/TagRow/Tag3") as Label
	if tag3.text != "温带 · 温和":
		_failures.append("气候签未写入: %s" % tag3.text)
	var chip1 := card.get_node("Paper/Body/ResourceRow/Chip1") as PanelContainer
	if not chip1.visible:
		_failures.append("有资源时 Chip1 应可见")
	var pips := chip1.get_node("Line/Info/DensityRow/Pips") as HBoxContainer
	var lit := 0
	for child in pips.get_children():
		if (child as ColorRect).color == UITokens.DOSSIER_BRASS:
			lit += 1
	if lit != 4:
		_failures.append("4 档资源应点亮 4 枚密度方块，实际 %d" % lit)

	card.apply_payload(_payload("3:1:0", 9, false), false)
	var note := card.get_node("Paper/Body/ResourceRow/Note") as Label
	if not note.visible or note.text != "此地无明显自然资源":
		_failures.append("无资源时应显示空态说明")
	if chip1.visible:
		_failures.append("无资源时 Chip1 应隐藏")

	var boosted := _payload("4:1:0", 10, true)
	boosted["efficiency"] = [
		{"label": "农业", "percent": "+12%", "positive": true, "lead": true},
		{"label": "采掘", "percent": "-8%", "positive": false},
	]
	card.apply_payload(boosted, false)
	var efficiency := card.get_node("Paper/Body/EfficiencyRow") as HBoxContainer
	var items := card.get_node_or_null("Paper/Body/EfficiencyRow/Items") as HFlowContainer
	var indent := card.get_node_or_null("Paper/Body/EfficiencyRow/Indent") as Control
	var pop_label := card.get_node("Paper/Body/PopRow/PopLabel") as Label
	if efficiency == null or items == null or not efficiency.visible or items.get_child_count() < 2:
		_failures.append("有加成时应显示部门行")
	elif indent == null or indent.custom_minimum_size.x + 0.5 < pop_label.get_combined_minimum_size().x:
		_failures.append("加成应缩进到人口数字下方，而不是另起一行标题")
	else:
		var up_name := items.get_child(0).get_node("Name") as Label
		var up_value := items.get_child(0).get_node("Value") as Label
		var down_name := items.get_child(1).get_node("Name") as Label
		var down_value := items.get_child(1).get_node("Value") as Label
		if up_name.text != "农业" or up_value.text != "+12%" \
				or down_name.text != "采掘" or down_value.text != "-8%":
			_failures.append("加成应拆成部门名和百分数")
		if up_value.get_theme_color("font_color") != UITokens.DOSSIER_VERDIGRIS:
			_failures.append("正加成应用增益色")
		if down_value.get_theme_color("font_color") != UITokens.DOSSIER_OXBLOOD:
			_failures.append("负加成应用减益色")
		if up_name.get_theme_color("font_color") == up_value.get_theme_color("font_color"):
			_failures.append("部门名不应与百分数同色")
		if up_value.get_theme_font_size("font_size") <= down_value.get_theme_font_size("font_size"):
			_failures.append("最大加成的百分数应大于其余项")
	if card.size.y <= CellHoverCard.CARD_SIZE.y:
		_failures.append("加成行应把卡片加高")
	card.apply_payload(_payload("5:1:0", 11, true), false)
	if efficiency.visible:
		_failures.append("没有加成时部门行应隐藏")
	if card.size != CellHoverCard.CARD_SIZE:
		_failures.append("加成消失后应回到默认尺寸，实际 %s" % card.size)

	card.set_suppressed(true)
	if card.visible:
		_failures.append("set_suppressed(true) 应立即隐藏")
	card.set_suppressed(false)
	card.queue_free()


func _test_cell_availability() -> void:
	var map := MapData.new(2, 1)
	map.visible_arr = PackedByteArray([1, 0])
	map.explored_arr = PackedByteArray([0, 1])
	var packed := load(CARD_SCENE) as PackedScene
	var card := packed.instantiate() as CellHoverCard
	root.add_child(card)
	card.configure(map, null, 22.0, null, Callable(), Callable())
	if not card.is_cell_available(0):
		_failures.append("当前可见的格子应可出卡")
	if card.is_cell_available(1):
		_failures.append("已探索但不可见的格子不应出卡")
	if card.is_cell_available(99):
		_failures.append("越界索引不应出卡")
	card.queue_free()


func _test_lost_visibility() -> void:
	var map := MapData.new(1, 1)
	var cell := HexCell.new(0, 0)
	cell.index = 0
	map.set_cell(cell)
	map._cell_array.append(cell)
	var frame := MapDrawnFrame.new()
	frame.attach(map)
	frame.visible = PackedByteArray([1])
	frame.explored = PackedByteArray([1])
	frame.valid = true
	var view := CellHoverViewModel.new()
	view.set_context(map, null, null, null)
	var card := (load(CARD_SCENE) as PackedScene).instantiate() as CellHoverCard
	var camera := MapCamera.new()
	root.add_child(camera)
	root.add_child(card)
	card.configure(map, camera, 22, view, Callable(), Callable())
	card.set_dispatch_mode(true)
	card.apply_payload(_payload("live", 0, true), false)
	card._touch_hold = true
	card._touch_down_index = 0
	frame.visible[0] = 0
	frame.vision_revision += 1
	card._process(0)
	if card.current_cell_index() != 0 or not card.payload().get("geography_only", false) or card.get_node("Paper/Body/PopRow").visible \
		or card.get_node("Paper/Body/ResourceRow").visible or card.size.y >= CellHoverCard.CARD_SIZE.y:
		_failures.append("长按失去视野后只应留下简短地理纸签")
	frame.valid = false
	card._process(0)
	if card.visible or card.current_cell_index() != -1 or not card.payload().is_empty():
		_failures.append("绘制帧失效应立即撤下长按卡，不能保留上一个载荷")
	frame.detach(map)
	card.free()
	camera.free()


func _test_camera_accessors() -> void:
	var camera := MapCamera.new()
	root.add_child(camera)
	if camera.is_panning():
		_failures.append("静止相机不应报告平移")
	if camera.is_zooming():
		_failures.append("静止相机不应报告缩放")
	camera._pan_active = true
	if not camera.is_panning():
		_failures.append("_pan_active 时 is_panning 应为真")
	camera._pan_active = false
	camera._target_zoom = Vector2(2.0, 2.0)
	if not camera.is_zooming():
		_failures.append("目标缩放未到位时 is_zooming 应为真")
	camera._target_zoom = camera.zoom
	if camera.is_zooming():
		_failures.append("缩放到位后 is_zooming 应为假")
	camera.queue_free()


func _payload(key: String, cell_index: int, with_resources: bool) -> Dictionary:
	var resources: Array = []
	if with_resources:
		resources = [{
			"id": "timber", "name": "木材", "icon": "resource.wood",
			"density_ratio": 0.62, "density_level": 4, "density_name": "富集",
		}, {
			"id": "iron_ore", "name": "铁矿", "icon": "resource.iron",
			"density_ratio": 0.4, "density_level": 3, "density_name": "可采",
		}]
	return {
		"ok": true, "cache_key": key, "cell_index": cell_index, "day": 1,
		"title": "长安", "title_kind": "settlement", "region": "区域 12,8",
		"country_name": "大秦", "country_owned": true, "country_known": true,
		"terrain_name": "温带草原", "landform_name": "平原", "climate_zone": "温带",
		"tags": [
			{"kind": "landform", "name": "平原", "color": UITokens.DOSSIER_UMBER},
			{"kind": "terrain", "name": "温带草原", "color": UITokens.ECO},
			{"kind": "climate", "name": "温带 · 温和", "color": UITokens.CLIMATE},
		],
		"population": 12450, "population_text": "1.2万", "population_pending": false,
		"settled": true, "settlement_tier": "乡村", "tier_pending": false,
		"resources": resources,
		"resource_note": "" if with_resources else "此地无明显自然资源",
		"resource_gated": false,
	}


func _fail(message: String) -> void:
	_failures.append(message)
