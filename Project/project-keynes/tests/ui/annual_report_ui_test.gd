extends SceneTree

const Model = preload("res://scripts/ui/annual_report_view_model.gd")
const Fixture = preload("res://tests/ui/annual_report_test.gd")
const Flow = preload("res://scripts/annual/annual_report_flow.gd")
const OPEN_FAILURE_FIXTURE := "--annual-open-failure"
const OPEN_FAILURE_ERROR := "ERROR: [annual] report workspace failed to open for id=1"
var failures := 0

class ClockStub:
	var paused := false
	var speed_multiplier := 50.0
	func pause(value: bool) -> void: paused = value
	func set_speed(value: float) -> void: speed_multiplier = value

class ControllerStub:
	var reason := "annual_report_confirmation_required"
	var synced := 0
	func player_confirmation_reason() -> String: return reason
	func sync_ui() -> void: synced += 1

class HostStub:
	signal annual_report_ready(id: int)
	var country := "河湾共同体"
	var ready := true
	var refuse := false
	var marked := 0
	var marked_ids: Array[int] = []
	func annual_report_status() -> Dictionary: return {"ok": ready}
	func annual_report_snapshot(id: int) -> Dictionary:
		var report := Fixture.fixture()
		report["id"] = id
		report.year = id - 1
		report.country_name = country
		return report
	func annual_report_history(_offset: int, _limit: int) -> Dictionary: return {"reports": [{"id": 1, "year": 0, "grade": "S"}]}
	func annual_report_catalogs() -> Dictionary: return {}
	func mark_annual_report_presented(id: int) -> Dictionary:
		if refuse:
			return {"ok": false, "admitted": false, "code": "annual_report_reward_pending"}
		marked = id
		marked_ids.append(id)
		return {"ok": true, "admitted": true, "code": "queued"}

class UiStub:
	signal annual_report_workspace_available()
	signal annual_history_requested()
	signal annual_report_closed(id: int)
	signal annual_report_selected(id: int)
	signal annual_history_page_requested(offset: int)
	var current := {}
	var opened := 0
	var open := false
	var available := true
	var fail_next_open := false
	func can_open_annual_report() -> bool: return available
	func show_annual_report(_model: Dictionary, _ceremonial: bool) -> void:
		current = _model
		opened += 1
		if fail_next_open:
			available = false
			fail_next_open = false
		open = available
	func is_annual_report_open() -> bool: return open
	func set_annual_history(_rows: Array, _offset: int, _has_more: bool) -> void: pass

func _init() -> void:
	call_deferred("_run")

# 压缩图集必须先解压再裁切，避免 AtlasTexture 在压缩数据上执行 blit_rect。
func _read_pixels(texture: Texture2D) -> Image:
	var slice := texture as AtlasTexture
	var source := slice.atlas if slice != null else texture
	var image := source.get_image()
	if image.is_compressed():
		_expect("GPU texture can be decoded for pixel checks", image.decompress() == OK)
	if slice != null:
		return image.get_region(Rect2i(slice.region))
	return image


func _expect(label: String, passed: bool) -> void:
	print("[%s] %s" % ["PASS" if passed else "FAIL", label])
	if not passed: failures += 1

func _run() -> void:
	if OPEN_FAILURE_FIXTURE in OS.get_cmdline_user_args():
		await _check_failed_open()
		print("annual_report_open_failure: %d failures" % failures)
		quit(0 if failures == 0 else 1)
		return
	root.size = Vector2i(1280,720)
	root.content_scale_factor = 1.0
	var top = load("res://scenes/ui/player_top_bar.tscn").instantiate()
	root.add_child(top)
	var clicked := [0]
	top.annual_history_requested.connect(func() -> void: clicked[0] += 1)
	var date = top.get_node("Margin/Row/DateBlock")
	_expect("date is an accessible button", date is Button and date.focus_mode == Control.FOCUS_ALL)
	top.update_time_state(999,12,31,false,50)
	date.pressed.emit()
	_expect("date opens chronicle intent once", clicked[0] == 1)
	_expect("date tooltip explains annual history",
		date.tooltip_text == "查阅历年政府工作报告")
	var bar = load("res://scenes/ui/country_action_bar.tscn").instantiate()
	root.add_child(bar)
	_expect("bottom affairs has five original entries", bar.get("_buttons").size() == 5 and not bar.get("_buttons").has("annual"))
	var workspace = load("res://scenes/ui/annual_report_workspace.tscn").instantiate()
	root.add_child(workspace)
	workspace.present(Model.build(Fixture.fixture()), true)
	workspace.finish_opening()
	await process_frame
	await process_frame
	# 封面是"那张纸"的第一屏：宽度等于纸宽（≈视口 46%），高度等于纸的可见高度
	# （整屏减去卷首那段桌面），版心与正文同一列。
	var cover = workspace.cover()
	var empty_layers := 0
	for child in cover.get_children():
		if child is ColorRect and child.material is ShaderMaterial and not child.get_rect().has_area():
			empty_layers += 1
	_expect("cover shader layers have a drawable area", empty_layers == 0)
	var art: TextureRect = workspace.get("_art")
	var viewport: Vector2 = root.get_visible_rect().size
	var column: Rect2 = AnnualReportTokens.paper_column(viewport)
	var head_gap: float = AnnualReportTokens.sheet_head_gap(viewport)
	var cap: float = AnnualReportTokens.cap_pad(viewport)
	_expect("cover art carries a real alpha cutout", _read_pixels(art.texture).detect_alpha() != Image.ALPHA_NONE)
	_expect("cover sits inside the sheet",
		absf(cover.size.x - column.size.x) <= 1.0
		and absf(cover.position.y - head_gap) <= 1.0
		and absf(cover.size.y - (viewport.y - head_gap)) <= 1.0)
	# 纸层四边各留一圈撕口余量：余量里 alpha 归零，桌面从缺口透出来。
	var paper_layer: ColorRect = workspace.get("_paper_layer")
	var paper := paper_layer.material as ShaderMaterial
	var masked := paper.shader
	var original_mask: Texture2D = workspace.get("_paper_mask")
	var tone: Variant = paper.get_shader_parameter("paper_light")
	_expect("loaded paper mask skips procedural tear compilation", original_mask != null
		and masked.code.begins_with("#define PK_ANNUAL_MASK_ONLY"))
	var web_paper := Shader.new()
	web_paper.code = workspace._masked_paper_code(true)
	_expect("Web paper shares noise coordinates only with the tear mask",
		web_paper.code.begins_with("#define PK_ANNUAL_MASK_ONLY\n#define PK_WEB_PAPER_GRID\n")
		and not web_paper.get_shader_uniform_list().is_empty())
	_expect("native paper retains original hash evaluation",
		not workspace._masked_paper_code(false).contains("#define PK_WEB_PAPER_GRID"))
	_expect("paper selects the platform variant", masked.code == workspace._masked_paper_code(OS.has_feature("web")))
	workspace.set("_paper_mask", null)
	workspace.call("_bind_mask")
	_expect("missing mask restores procedural shader", paper.shader != masked
		and not paper.shader.code.begins_with("#define PK_ANNUAL_MASK_ONLY")
		and not paper.shader.code.contains("#define PK_WEB_PAPER_GRID")
		and paper.get_shader_parameter("has_mask") == 0.0)
	workspace.set("_paper_mask", original_mask)
	workspace.call("_bind_mask")
	_expect("mask recovery reuses shader and preserves paper tone", paper.shader == masked
		and paper.get_shader_parameter("paper_mask_tex") == original_mask
		and paper.get_shader_parameter("paper_light") == tone)
	var tear: float = column.position.x - paper_layer.position.x
	_expect("paper keeps a torn margin on every edge",
		absf(tear - clampf(column.size.x * 0.04, 16.0, 38.0)) <= 0.01
		and absf(paper_layer.size.x - (column.size.x + tear * 2.0)) <= 1.0
		and absf(paper_layer.position.x + paper_layer.size.x - column.end.x - tear) <= 1.0
		and absf(paper_layer.position.y - (head_gap - cap)) <= 1.0)
	# 卷首：纸的上沿在画面里，上面露出一段桌面。旧版把纸上下出血出屏，
	# 玩家永远看不到"这张纸从哪里开始" —— 这一条就是那道伤疤的哨兵。
	_expect("sheet top edge is on screen at the head",
		head_gap > AnnualReportTokens.RUNNING_HEAD_HEIGHT
		and paper_layer.position.y >= -1.0
		and AnnualReportTokens.sheet_head_gap(viewport) < viewport.y * 0.16)
	# 撕口轮廓来自蒙版位图：纸、投影、页眉、页脚共用同一张，轮廓只有一个权威来源。
	# mask_uv_rect 是纸层在蒙版里的子矩形 —— 这两个比例与分辨率无关（只要钳位没咬住），
	# 所以可以直接断言，不必跟着视口换算。
	var paper_material: ShaderMaterial = workspace.paper_material()
	var mask_tex: Texture2D = paper_material.get_shader_parameter("paper_mask_tex")
	var mask_uv: Vector4 = paper_material.get_shader_parameter("mask_uv_rect")
	var shadow_material: ShaderMaterial = workspace.get("_shadow_material")
	_expect("paper and shadow share the torn-edge mask",
		mask_tex != null
		and float(paper_material.get_shader_parameter("has_mask")) > 0.5
		and float(shadow_material.get_shader_parameter("has_mask")) > 0.5
		and shadow_material.get_shader_parameter("paper_mask_tex") != null
		and mask_uv.z > 0.85 and mask_uv.z < 0.96
		and mask_uv.x > 0.02 and mask_uv.x < 0.10)
	# 像素级哨兵。A 是轮廓、G 是纸外侧的距离场：纹理最左列在纸外，必须 G 饱和、A 归零。
	# 这条专门抓 process/fix_alpha_border = true —— 它会把不透明邻居的颜色涂满透明像素，
	# 距离场被填平后投影在外面直接塌成硬边，而所有几何断言依然全绿。
	var mask_image: Image = mask_tex.get_image()
	var mask_mid: int = mask_image.get_height() / 2
	var outside: Color = mask_image.get_pixel(0, mask_mid)
	var inside: Color = mask_image.get_pixel(mask_image.get_width() / 2, mask_mid)
	_expect("tear mask keeps its distance field",
		outside.a < 0.02 and outside.g > 0.9 and inside.a > 0.98)
	# 沿 y 采样 96 行求左缘：既不能贴到纹理边（蒙版没地方衰减投影），
	# 也不能是一条直边（那就退回"机器裁的"了），更不能超过咬入预算。
	# 只采中段：蒙版上下两端是纸头纸尾的真实撕口，那几张行在左缘之外还有
	# 纸外的空白行，混进来量的就不是"侧边撕口有多毛"了。
	var cap_rows: int = int(AnnualReportTokens.MASK_CAP_ROWS)
	var band_from: int = cap_rows
	var band_to: int = mask_image.get_height() - cap_rows - 1
	var left_edges: Array[float] = []
	for sample in 96:
		var y: int = int(round(float(band_from)
				+ float(sample) * float(band_to - band_from) / 95.0))
		for x in mask_image.get_width():
			if mask_image.get_pixel(x, y).a > 0.5:
				left_edges.append(float(x))
				break
	left_edges.sort()
	var reach: float = left_edges[left_edges.size() - 1] - left_edges[0]
	_expect("tear mask edge wanders instead of cutting straight",
		left_edges.size() == 96 and left_edges[0] > 8.0 and reach >= 3.0 and reach <= 34.0)
	# 纸头纸尾的撕口。这四条就是"四条边全走位图"的哨兵 —— 曾经构建脚本把源图上下
	# 当圆角裁掉（VERTICAL_BAND = 0.62），纸变成实物之后那两条边直接以机切直边的
	# 样子出现在读者眼前。中段 40% 的列反推：纸面名义上沿（中位数）必须落在
	# MASK_EDGE_ROWS 行，最深咬口必须整个留在 1:1 段（MASK_CAP_ROWS）以内，
	# 而且必须真的在咬（游走 >= 3px），不能是一条直线。
	var mid_from: int = int(mask_image.get_width() * 0.3)
	var mid_to: int = int(mask_image.get_width() * 0.7)
	var top_rows: Array[float] = []
	var bottom_rows: Array[float] = []
	for x in range(mid_from, mid_to):
		for y in mask_image.get_height():
			if mask_image.get_pixel(x, y).a > 0.5:
				top_rows.append(float(y))
				break
		for y in range(mask_image.get_height() - 1, -1, -1):
			if mask_image.get_pixel(x, y).a > 0.5:
				bottom_rows.append(float(y))
				break
	top_rows.sort()
	bottom_rows.sort()
	var columns: int = mid_to - mid_from
	var top_edge: float = top_rows[top_rows.size() / 2]
	var bottom_edge: float = bottom_rows[bottom_rows.size() / 2]
	_expect("mask geometry contract matches the build script",
		top_rows.size() == columns and bottom_rows.size() == columns
		and absf(top_edge - AnnualReportTokens.MASK_EDGE_ROWS) <= 4.0
		and absf(bottom_edge - float(mask_image.get_height() - 1)
				+ AnnualReportTokens.MASK_EDGE_ROWS) <= 4.0)
	_expect("sheet head and tail are torn, not guillotined",
		top_rows[top_rows.size() - 1] - top_rows[0] >= 3.0
		and top_rows[top_rows.size() - 1] < AnnualReportTokens.MASK_CAP_ROWS
		and bottom_rows[0] > float(mask_image.get_height()) - AnnualReportTokens.MASK_CAP_ROWS
		and bottom_rows[bottom_rows.size() - 1] - bottom_rows[0] >= 3.0)
	# 硬规则：同一屏必须同时存在 ≥80px 与 ≤13px，比值至少 6 倍。
	# 只统计真正可见的标签 —— 封面为放不下的元素预留了节点，隐藏的那些不算数。
	var label_sizes: Array[int] = []
	for node in cover.find_children("*", "Label", true, false):
		if node.is_visible_in_tree():
			label_sizes.append(node.get_theme_font_size("font_size"))
	label_sizes.sort()
	_expect("cover keeps display-scale contrast",
		label_sizes.size() > 3 and label_sizes[label_sizes.size() - 1] >= 80
		and float(label_sizes[label_sizes.size() - 1]) / maxf(1.0, float(label_sizes[0])) >= 6.0)
	_expect("footer stays compact", workspace.get("_footer").size.y <= 48)
	var cover_reader = workspace.reader()
	for section_index in cover_reader.sections().size():
		var section: AnnualSection = cover_reader.sections()[section_index]
		var emblem := section.find_child("ChapterEmblem", true, false)
		_expect("chapter %d carries its generated emblem" % (section_index + 1),
			emblem != null and emblem.atlas != null and emblem.index == [0, 7, 0, 1, 2, 3, 4, 5, 6, 7, 8][section_index])
	# 切片契约：每一格只许切自己那九分之一，格边长由纹理宽度推出。
	# 2026-11-17 图集从 1536 降到 1152（每格 384）后，写死 512 的切图把右邻的麦穗
	# 和下邻的尖顶一起画进了章首徽记 —— 画面上像一枚被撕坏的图标。
	var emblem_atlas: Texture2D = cover_reader.sections()[0].find_child(
		"ChapterEmblem", true, false).atlas
	var atlas_w: float = float(emblem_atlas.get_width())
	var atlas_h: float = float(emblem_atlas.get_height())
	var cell: float = atlas_w / 3.0
	var slice_ok: bool = absf(atlas_w - atlas_h) <= 0.5
	for section_index in cover_reader.sections().size():
		var region: Rect2 = cover_reader.sections()[section_index].find_child(
			"ChapterEmblem", true, false).source_region()
		slice_ok = slice_ok and absf(region.size.x - cell) <= 0.5 \
			and absf(region.size.y - cell) <= 0.5 and region.position.x >= -0.5 \
			and region.position.y >= -0.5 and region.end.x <= atlas_w + 0.5 \
			and region.end.y <= atlas_h + 0.5
	_expect("chapter emblems slice only their own cell", slice_ok)
	# 资产契约：格右缘与下缘全透明，进画面的一定只有自己那一枚徽记。
	var atlas_image := _read_pixels(emblem_atlas)
	_expect("chapter emblems use a complete transparent 3x3 atlas",
		atlas_image.detect_alpha() != Image.ALPHA_NONE)
	var side: int = int(cell)
	var bleed := false
	for cell_index in 9:
		var origin := Vector2i(int(cell_index % 3) * side,
			int(floorf(float(cell_index) / 3.0)) * side)
		for step in range(0, side, 4):
			if atlas_image.get_pixel(origin.x + side - 1, origin.y + step).a > 0.0 \
				or atlas_image.get_pixel(origin.x + step, origin.y + side - 1).a > 0.0:
				bleed = true
	_expect("chapter emblem cells stay isolated from their neighbours", not bleed)
	var badge: TextureRect = cover_reader.cover().get("_seal_art")
	_expect("cover keeps the generated rosette colours",
		float(badge.material.get_shader_parameter("grit")) == 0.0
		and float(badge.material.get_shader_parameter("density")) == 1.0)
	workspace.call("_show_page", 6, false)
	await process_frame
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	var reader = workspace.reader()
	var sections: Array = reader.sections()
	var jump_delta: float = absf(sections[6].position.y - AnnualReportTokens.RUNNING_HEAD_HEIGHT - float(workspace.get("_scroll").scroll_vertical))
	_expect("chapter six is scrolled into place",
		reader.current_chapter() == 6 and jump_delta <= 12.0
		and sections.size() >= 7
		and workspace.get("_paper_layer").visible)
	# 纸是实物：它跟着滚动位移一起走，不是钉在视口上的背景板。
	# 位移量必须与 scroll_vertical 一分不差，否则纸会"滑"在正文下面。
	var rode: float = head_gap - cap - paper_layer.position.y
	_expect("paper rides the scroll offset",
		rode > 200.0 and absf(rode - float(workspace.get("_scroll").scroll_vertical)) <= 1.0)
	var paragraphs = workspace.get("_body").find_children("*", "RichTextLabel", true, false)
	_expect("body supports native text selection", paragraphs.size() > 0 and paragraphs[0].selection_enabled)
	workspace.call("_show_page", 0, false)
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	_expect("page zero scrolls back to the cover",
		workspace.get("_scroll").scroll_vertical == 0 and reader.current_chapter() == -1)
	# 卷末：滚到底时纸的下沿必须落在画面里，下面露出一段桌面 ——
	# 读者才知道这份报告读完了，而不是"文字到此为止了"。
	var scroll: ScrollContainer = workspace.get("_scroll")
	workspace.flush_build()
	await process_frame
	await process_frame
	_expect("complete report retains every chapter and spacer",
		workspace.get("_body").get_child_count() == 24)
	var foot_gap: float = AnnualReportTokens.sheet_foot_gap(viewport)
	scroll.scroll_vertical = int(maxf(0.0, reader.body().size.y - scroll.size.y))
	await process_frame
	await process_frame
	_expect("sheet bottom edge is on screen at the tail",
		foot_gap > AnnualReportTokens.FOOTER_HEIGHT
		and absf(reader.sheet_bottom() - (viewport.y - foot_gap)) <= 1.5
		and paper_layer.position.y + paper_layer.size.y <= viewport.y + 1.0)
	_check_polish(workspace)
	var clock := ClockStub.new()
	var host := HostStub.new()
	var controller := ControllerStub.new()
	var ui := UiStub.new()
	var flow = Flow.new()
	flow.configure(controller, host, ui)
	controller.reason = "era_reward_choice_required"
	flow.queue_report(1)
	_expect("annual waits for the executor to select it", ui.opened == 0 and not clock.paused)
	controller.reason = "annual_report_confirmation_required"
	flow.try_present()
	_expect("published annual stop opens the report", ui.opened == 1 and not clock.paused)
	_expect("annual presentation sends no clock update", controller.synced == 0)
	var state: Dictionary = flow.capture()
	ui.annual_report_closed.emit(1)
	_expect("close acknowledges the report and keeps 50x", not clock.paused and clock.speed_multiplier == 50.0 and host.marked == 1)
	host.ready = false
	flow.restore(state)
	flow.try_present()
	_expect("load waits for native report facade", ui.opened == 1)
	host.ready = true
	flow.try_present()
	_expect("load reopens the published report without pausing the clock", ui.opened == 2 and not clock.paused)
	ui.annual_report_closed.emit(1)
	_expect("loaded report keeps the user's original clock", not clock.paused and clock.speed_multiplier == 50.0)
	var second_host := HostStub.new()
	var second_ui := UiStub.new()
	var second_flow = Flow.new()
	second_flow.configure(ControllerStub.new(), second_host, second_ui)
	second_flow.queue_report(1)
	second_ui.annual_report_selected.emit(2)
	second_flow.queue_report(1)
	second_ui.annual_report_closed.emit(2)
	second_flow.try_present()
	_expect("history navigation acknowledges all viewed years without duplicate popup", second_host.marked_ids == [1, 2] and second_ui.opened == 2 and not second_flow.is_open())
	var denied_host := HostStub.new()
	denied_host.refuse = true
	var denied_ui := UiStub.new()
	var denied_flow := Flow.new()
	denied_flow.configure(ControllerStub.new(), denied_host, denied_ui)
	denied_flow.queue_report(1)
	denied_ui.annual_report_closed.emit(1)
	var denied: Dictionary = denied_flow.capture()
	print("REVIEW_ANNUAL_REFUSAL=", denied)
	_expect("a rejected native acknowledgment preserves the viewed report",
		denied.get("viewed", []).has(1) and denied_host.marked_ids.is_empty())
	workspace.queue_free()
	top.queue_free()
	bar.queue_free()
	await process_frame
	await _check_workspace_availability()
	_check_open_failure_fixture()
	print("annual_report_ui_test: %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _check_workspace_availability() -> void:
	# Mount the actual player UI without starting world generation.
	var game := (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	var ui := game.get_node("UI") as GameUIManager
	game.remove_child(ui)
	game.free()
	root.add_child(ui)
	ui.set_all_ui_suppressed(true)
	var host := HostStub.new()
	var flow = Flow.new()
	flow.configure(ControllerStub.new(), host, ui)
	host.annual_report_ready.emit(1)
	flow.try_present()
	_expect("a hidden modal layer leaves the report awaiting presentation",
		not flow.is_open() and not ui.is_annual_report_open() and host.marked_ids.is_empty())
	ui.set_all_ui_suppressed(false)
	await process_frame
	_expect("restoring the modal layer opens the report without a new simulation update",
		flow.is_open() and ui.is_annual_report_open() and host.marked_ids.is_empty())
	ui.close_annual_report()
	_expect("closing the visible report acknowledges the executor stop once",
		not flow.is_open() and host.marked_ids == [1])
	var workspace := ui.get("_annual_report_workspace") as Control
	var modal_layer := workspace.get_parent()
	modal_layer.remove_child(workspace)
	host.annual_report_ready.emit(2)
	_expect("a detached workspace leaves the second report pending",
		not flow.is_open() and host.marked_ids == [1])
	modal_layer.add_child(workspace)
	await process_frame
	_expect("reattaching the workspace presents the second report",
		flow.is_open() and ui.is_annual_report_open() and host.marked_ids == [1])
	ui.close_annual_report()
	_expect("closing the reattached workspace confirms only the second report",
		not flow.is_open() and host.marked_ids == [1, 2])
	ui.queue_free()
	await process_frame


func _check_open_failure_fixture() -> void:
	# Capture the deliberate error so the regression runner still flags every
	# unexpected diagnostic.
	var log_path := "user://annual-open-failure-%d.log" % OS.get_process_id()
	var output: Array = []
	var status := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--log-file", ProjectSettings.globalize_path(log_path),
		"--script", get_script().resource_path, "--", OPEN_FAILURE_FIXTURE,
	]), output, true)
	if FileAccess.file_exists(log_path):
		DirAccess.remove_absolute(log_path)
	var child_log := String(output[0]) if not output.is_empty() else ""
	var lines := child_log.replace("\r\n", "\n").split("\n")
	_expect("the open-failure fixture completes",
		status == 0 and lines.has("annual_report_open_failure: 0 failures"))
	_expect("failed report opening logs exactly one error", lines.count(OPEN_FAILURE_ERROR) == 1)
	for line in lines:
		if line != OPEN_FAILURE_ERROR and not line.is_empty():
			print(line)


func _check_failed_open() -> void:
	var failed_open_host := HostStub.new()
	var failed_open_ui := UiStub.new()
	failed_open_ui.fail_next_open = true
	var failed_open_flow := Flow.new()
	failed_open_flow.configure(ControllerStub.new(), failed_open_host, failed_open_ui)
	failed_open_flow.queue_report(1)
	var failed_open_state: Dictionary = failed_open_flow.capture()
	_expect("failed report opening preserves the pending report without marking it viewed",
		not failed_open_flow.is_open() and failed_open_state.get("open", false)
		and failed_open_state.get("report_id", 0) == 1
		and failed_open_state.get("viewed", []).is_empty()
		and failed_open_host.marked_ids.is_empty())
	failed_open_flow.try_present()
	_expect("the report waits while the workspace is unavailable", failed_open_ui.opened == 1)
	failed_open_ui.available = true
	failed_open_ui.annual_report_workspace_available.emit()
	await process_frame
	_expect("workspace availability reopens the failed report without a simulation update",
		failed_open_flow.is_open() and failed_open_ui.opened == 2
		and failed_open_host.marked_ids.is_empty())
	failed_open_ui.annual_report_closed.emit(1)
	_expect("closing the reopened report acknowledges the executor stop",
		failed_open_host.marked_ids == [1])


class DelayedClient:
	var callbacks := []
	var replies := []
	var active := true
	func can_polish_annual_report() -> bool:
		return active
	func request_text(messages: Array, _routing: Dictionary, _temperature: float, _timeout: float, done: Callable) -> void:
		callbacks.append(done)
		replies.append(messages[1].content.replace("年末全国总人口", "全国年末总人口"))


func _check_polish(workspace: Control) -> void:
	var Scribe = preload("res://scripts/annual/annual_chronicle_scribe.gd")
	var host := HostStub.new()
	host.country = "测试年报%d" % Time.get_ticks_usec()
	var ui := UiStub.new()
	var flow := Flow.new()
	flow.configure(ControllerStub.new(), host, ui)
	var client := DelayedClient.new()
	var scribe = Scribe.new()
	scribe.configure(client)
	scribe.finished.connect(flow._on_polished)
	flow._scribe = scribe
	flow.request_history()
	_expect("history waits for polish without draft", ui.current.get("waiting", false) and not ui.current.has("full_text"))
	workspace.present(ui.current, false)
	_expect("waiting page has one chapter", workspace.reader().total_chapters() == 1)
	ui.annual_report_selected.emit(1)
	_expect("pending request shared", client.callbacks.size() == 1)
	var path: String = Scribe.CACHE_DIR.path_join(flow._waiting_key + ".json")
	ui.annual_report_selected.emit(2)
	client.callbacks[0].call({"ok":true, "text":client.replies[0]})
	_expect("late result does not replace another year", ui.current.id == 2 and ui.current.waiting)
	client.callbacks[1].call({"ok":false, "code":"timeout"})
	_expect("timeout shows draft", ui.current.full_text.contains("年末全国总人口"))
	scribe._memory.clear()
	ui.annual_report_selected.emit(1)
	_expect("cached history and copy share polished body", client.callbacks.size() == 2 and ui.current.full_text.contains("全国年末总人口") and ui.current.chapters[0].details[1].contains("全国年末总人口"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	client.active = false
	ui.annual_report_selected.emit(1)
	_expect("disabled AI skips cached wording", ui.current.full_text.contains("年末全国总人口") and client.callbacks.size() == 2)
	client.active = true
	ui.annual_report_selected.emit(3)
	ui.annual_report_closed.emit(3)
	var count := ui.opened
	client.callbacks[2].call({"ok":true, "text":"{}"})
	_expect("closed report stays closed", ui.opened == count and not flow.is_open())
	scribe.free()
