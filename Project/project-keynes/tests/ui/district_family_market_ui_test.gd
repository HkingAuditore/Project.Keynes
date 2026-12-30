extends "res://tests/ui/admin_district_ui_flow_test.gd"

class PreviewController extends MockController:
	var current := {"ok": true, "can_create": true, "impact": {"read_view_pending": true}}

	func preview_admin_district(cell: int, district: int) -> Dictionary:
		return current if cell == -2 and district == 2 else {"ok": false}


class PublishedRegistry extends MockMarketFacade:
	var scope := 0
	var pending := ""

	func country_economy_overview(_handle: int, _section: String, _cell: int, _district: int, _offset: int, _limit: int) -> Dictionary:
		return {"ok":false, "read_view_pending":pending == "settlements"}

	func country_family_registry(_country: int) -> Dictionary:
		if pending == "registry": return {"ok":false, "read_view_pending":true}
		var rows := []
		for i in range(6):
			rows.append({"family_handle": i + 1, "cell": 10, "district_id": 1, "district_branches": 2,
				"name": "河谷第%d氏" % (i + 1), "prestige": 3, "dominant_sector": 1})
		return {"ok": true, "market_scope": scope, "family_count": 7, "branches": rows,
			"districts": {1: {"family_count": 6, "family_limit": 4, "family_remaining": 0,
				"family_reserved": 0, "family_founding_reason": "district_full"},
				2: {"family_count": 2, "family_limit": 4, "family_remaining": 1,
				"family_reserved": 1, "family_founding_reason": ""}}}


func _run() -> void:
	var footprints: Array[Rect2] = []
	for offset in [0.0, 45.0, 90.0]:
		var candidate := Rect2(offset, 25.0, 135.0, 46.0)
		var placed := DataOverlayDistrictBorders.place_banner(candidate, footprints)
		for previous in footprints:
			_check(not previous.intersects(placed), "adjacent district banners do not overlap")
		footprints.append(placed)
	_check(footprints[0].position.y == 25.0, "an isolated district banner retains its position")
	var source := preload("res://scripts/ui/components/district_dossier_source.gd")
	var preview := source.impact_text({"ok": true, "districts": [
		{"id": 2, "before": 3, "after": 5, "over_limit": true}], "limit": 4,
		"families": ["王", "林氏"], "settlements": 1, "population": 12,
		"market_scope": 1, "market_cells_changed": 2, "market_count_before": 3,
		"market_count_after": 2, "market_splits": 1, "market_merges": 1}, {2: "河谷区"})
	_check(preview.contains("河谷区") and preview.contains("3/4 → 5/4") and preview.contains("王氏、林氏")
		and preview.contains("暂停新立族") and preview.contains("区域市场调整 2 格")
		and preview.ends_with("\n区域市场调整 2 格（3→2 个市场） · 拆分 1 · 合并 1"),
		"boundary impact names families, excess and the true change in market membership")
	var published := PublishedRegistry.new()
	var probe := _sample_model()
	for wait_for in ["registry", "settlements", ""]:
		published.pending = wait_for
		var view := AdminDistrictViewModelScript.build(1, null, published, null, probe.districts, probe.tax_policy, {}, PackedStringArray())
		_check(CountryViewModel.is_economy_pending(view) == (wait_for != ""), "propagate pending registry or settlements only while necessary: " + wait_for)
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440)]:
		var vp := SubViewport.new()
		vp.size = resolution
		root.add_child(vp)
		var panel: CountryPanel = CountryPanelScene.instantiate()
		vp.add_child(panel)
		var model := _sample_model()
		var ctrl := PreviewController.new()
		ctrl.districts_snapshot = model.districts
		panel.set_player_controller(ctrl)
		await process_frame
		for scope in [1, 0]:
			published.scope = scope
			model.districts_dossier = AdminDistrictViewModelScript.build(1, null, published, null,
				model.districts, model.tax_policy, {}, PackedStringArray())
			model.politics.districts_dossier = model.districts_dossier
			var district: Dictionary = model.districts_dossier.districts[0]
			_check(district.market_scope == scope and district.families.size() == 6, "registry preserves excess families")
			panel.show_section("politics", model)
			panel.focus_politics_chapter("districts", 1)
			await process_frame
			await process_frame
			var ws: AdminDistrictsWorkspace = panel.get_node("Center/Dialog/Main/PageSurface/PageArea/SectionHost/PoliticsWorkspace/Root/Pages/Districts")
			var label: RichTextLabel = ws._district_families
			var output := label.get_parsed_text()
			_check(output.contains("6/4") and output.contains("全国 7 家") and output.contains("河谷第6氏")
				and output.contains("暂停新立族"), "real over-limit count, national deduplication and sixth link")
			var scroll := ws.get_node("MainSplit/DetailPanel/DetailScroll") as ScrollContainer
			scroll.ensure_control_visible(label)
			await process_frame
			var bounds := label.get_global_rect()
			_check(bounds.position.y >= 0 and bounds.end.y <= resolution.y + 1,
				"all six links reachable after scrolling at %s, rect %s" % [resolution, bounds])
			_check(label.is_visible_in_tree() and bounds.has_area() and bounds.position.x >= 0 and bounds.end.x <= resolution.x + 1,
				"family list stays within %s, scope %d, rect %s" % [resolution, scope, bounds])
			ws.select_district(ws.UNCOVERED_ID)
			await process_frame
			var market := "全国共同市场" if scope == WorldDifficulty.MarketScope.NATIONAL else "单格本地市场"
			_check(ws._kpi_sat.is_visible_in_tree() and ws._detail_tag.text == market and ws._kpi_sat.caption == market,
				"unassigned settlement has the same market in heading and caption at %s, scope %d" % [resolution, scope])
			panel.focus_politics_chapter("districts", 2)
			await process_frame
			_check(label.get_parsed_text().contains("剩余 1 个名额") and label.get_parsed_text().contains("待立族 1"),
				"reservation appears in district detail")
			if scope == 0:
				var button := ws.get_node("%BtnRemove") as Button
				button.pressed.emit()
				var timer := ws.get_node("%RemovalPreviewTimer") as Timer
				ws._on_reset_tax_pressed()
				timer.timeout.emit()
				_check(timer.is_stopped() and ws._armed_remove_id == -1 and ws._armed_reset_tax_id == 2
					and ws._status_banner_text.text.contains("税率"), "late removal refresh preserves tax confirmation")
				button.pressed.emit()
				_check(ws._armed_reset_tax_id == -1, "removal disarms tax confirmation")
				button.pressed.emit()
				_check(ctrl.commands.is_empty(), "unpublished impact cannot confirm a removal")
				ctrl.current.impact = {"ok": true, "limit": 4, "settlements": 1, "population": 250,
					"families": ["林氏"], "market_scope": 0, "market_cells_changed": 0,
					"districts": [{"id": 2, "before": 2, "after": 0, "over_limit": false}]}
				(ws.get_node("%RemovalPreviewTimer") as Timer).timeout.emit()
				_check(ws._status_banner_text.text.contains("林氏") and ws._status_banner_text.text.contains("全国市场不变"),
					"refresh shows names and unchanged national market")
				ctrl.current.impact.population = 251
				button.pressed.emit()
				_check(ctrl.commands.is_empty() and ws._status_banner_text.text.contains("251 人"),
					"changed preview must be shown before accepting another click")
				button.pressed.emit()
				_check(ctrl.commands.size() == 1, "confirmation submits once")
		vp.queue_free()
		await process_frame
	print("district family market ui: %d failures" % _failures.size())
	quit(int(not _failures.is_empty()))
