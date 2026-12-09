extends SceneTree

## 日历纸页内国名水印回归：
##   1) 顶栏不再挂载独立的左上角 CountryNamePlate；
##   2) 国名以淡赭 Muyao 手写水印绘制在 DateBlock 内部、DateRow 下层，并开启 clip_contents；
##   3) 设置/变更/超长国名均不改变日历纸框宽度，空名自动收起；
##   4) 国库与人口纸签不与顶部中央时代徽章重叠。

const BAR_SCENE := "res://scenes/ui/player_top_bar.tscn"
const THEME_PATH := "res://assets/themes/player_session_theme.tres"

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var bar := _mount(Vector2i(1280, 720))
	if bar == null:
		_check("顶栏能实例化", false)
		_finish()
		return
	var date_block := bar.get_node("Margin/Row/DateBlock") as Button
	var date_row := bar.get_node("Margin/Row/DateBlock/DateRow") as Control
	var clip := bar.get_node_or_null("%CountryWatermarkClip") as Control
	var watermark := bar.get_node_or_null("%CountryWatermark") as Label
	_check("顶栏不再挂载独立左上角国名纸签",
		bar.get_node_or_null("%CountryNamePlate") == null
		and bar.get_node_or_null("%CountryName") == null)
	_check("日历内水印默认隐藏且位于 DateRow 下层并开启裁切",
		clip != null and watermark != null
		and not clip.visible
		and clip.clip_contents
		and clip.get_parent() == date_block
		and clip.get_index() < date_row.get_index()
		and watermark.get_theme_font(&"font") == UITokens.UI_DISPLAY_FONT)

	bar.update_time_state(0, 1, 18, false, 1.0)
	bar.set_era_name("石器时代")
	bar.set_country_status(101000000.0, true, 40, true)
	bar.set_country_status_direction(5.0, true)
	await process_frame
	var width_before := date_block.size.x

	bar.set_country_name("阿克苏姆王国")
	await process_frame
	_check("设置国名后水印显现且不撑宽日历纸框",
		clip.visible and watermark.text == "阿克苏姆王国"
		and is_equal_approx(date_block.size.x, width_before))

	bar.set_country_name("非常长的帝国名称测试不会撑破日历纸页")
	await process_frame
	_check("超长国名仍保持日历纸框原宽度",
		clip.visible and is_equal_approx(date_block.size.x, width_before))

	var pop_btn := bar.get_node("%PopulationButton") as Control
	var era_left := 1280.0 * 0.5 - UITokens.ERA_BADGE_SIZE * 0.5
	_check("日期从最左侧起始且人口纸签不与时代徽章重叠",
		date_block.get_global_rect().position.x <= 24.0
		and pop_btn != null and pop_btn.get_global_rect().end.x < era_left)

	bar.set_country_name("")
	await process_frame
	_check("空国名自动隐藏水印", not clip.visible and watermark.text.is_empty())
	_finish()


func _mount(dimensions: Vector2i) -> PlayerTopBar:
	root.content_scale_size = Vector2i.ZERO
	root.size = dimensions
	var page := Control.new()
	page.name = "Page"
	page.theme = load(THEME_PATH)
	page.size = Vector2(dimensions)
	root.add_child(page)
	var bar := (load(BAR_SCENE) as PackedScene).instantiate() as PlayerTopBar
	page.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = PlayerTopBar.BAR_HEIGHT
	return bar


func _check(label: String, ok: bool) -> void:
	if ok:
		print("[PASS] " + label)
	else:
		failures += 1
		push_error("[FAIL] " + label)


func _finish() -> void:
	print("country_nameplate_test: %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)
