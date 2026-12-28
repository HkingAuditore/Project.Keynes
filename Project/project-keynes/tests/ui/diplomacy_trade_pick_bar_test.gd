extends SceneTree

const Routes := preload("res://scripts/ui/game_ui/diplomacy_trade_pick_routes.gd")

class Host extends CanvasLayer:
	var _country_panel = null
	var _district_hover_layer = null


var failed := false


func _check(valid: bool, message: String) -> void:
	if not valid:
		failed = true
		push_error(message)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var host := Host.new()
	root.add_child(host)
	for side in [0, 1]:
		Routes.begin(host, {"side": side, "target_name": "赤原", "allowed_cells": range(17)})
		var bar := host.get_meta(Routes.META_BAR) as PanelContainer
		var status := bar.get_node("%PickStatus") as Label
		Routes.handle_map_cell(host, 99)
		_check(status.text == "已选 0 / 16 格", "invalid tile accepted")
		for cell in range(17):
			Routes.handle_map_cell(host, cell)
		_check(status.text == "已选 16 / 16 格", "selection limit")
		_check("已达上限" in bar.get_node("%Hint").text, "limit hint")
		if side == 0:
			for cell in range(2, 16):
				Routes.handle_map_cell(host, cell)
			_check(status.text == "已选 2 / 16 格", "deselect")
		for w in [1280, 360, 480, 1280]:
			root.size = Vector2i(w, 720)
			await create_timer(0.25).timeout
			_check(bar.get_node("%Layout").columns == (1 if w < 624 else 2), "wrong layout")
			_check(root.get_visible_rect().encloses(bar.get_global_rect()), "bar overflow")
			_check(bar.get_node("%Confirm").get_global_rect().end.x <= bar.get_global_rect().end.x, "button overflow")
			if DisplayServer.get_name() != "headless" and "--capture" in OS.get_cmdline_user_args():
				root.get_texture().get_image().save_png("res://tmp/pick_%d_%d.png" % [side, w])
		bar.get_node("%Cancel" if side == 0 else "%Confirm").pressed.emit()
		_check(not Routes.is_active(host) and not bar.visible, "bar remained active")
		await process_frame
	print("trade pick bar FAIL" if failed else "trade pick bar PASS")
	quit(1 if failed else 0)
