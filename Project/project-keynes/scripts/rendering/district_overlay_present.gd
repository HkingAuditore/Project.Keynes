extends SubViewport

## 把需要压在地图洗色之上的标注画进这张透明视口，再贴到 HUD。
## 现在只接聚落地名。相机与分辨率跟主地图视口保持一致，避免和地形错位。

var _map_viewport: SubViewport
var _image: TextureRect
var _presenting := false
var _always := false
var _needs_draw := true


func _init() -> void:
	child_entered_tree.connect(_on_layer_entered)
	child_exiting_tree.connect(_on_layer_exiting)


func _on_layer_entered(layer: Node) -> void:
	if layer is SettlementLabelLayer:
		layer.presentation_changed.connect(_request_draw)
	_request_draw()


func _on_layer_exiting(layer: Node) -> void:
	if layer is SettlementLabelLayer:
		layer.presentation_changed.disconnect(_request_draw)
	_request_draw()


func _request_draw() -> void:
	_needs_draw = true


func _enter_tree() -> void:
	transparent_bg = true
	gui_disable_input = true
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	if not RenderingServer.frame_pre_draw.is_connected(_prepare_draw):
		RenderingServer.frame_pre_draw.connect(_prepare_draw)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_prepare_draw):
		RenderingServer.frame_pre_draw.disconnect(_prepare_draw)


func configure(map_viewport: SubViewport, image: TextureRect) -> void:
	_map_viewport = map_viewport
	_image = image
	if _image == null:
		return
	_image.texture = get_texture()
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.visible = false


func set_always_presenting(on: bool) -> void:
	_always = on
	if on:
		set_presenting(true)


func set_presenting(on: bool) -> void:
	_presenting = on or _always
	_needs_draw = true
	if _image != null:
		_image.visible = _presenting
	if not _presenting:
		render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(_delta: float) -> void:
	# 地名在 _process 里按当前画布变换落位，必须比它更早抄到本帧相机。
	if _presenting:
		_sync_from_map()


func _prepare_draw() -> void:
	# MapViewport runs first. Keep its last labels while the map is covered or held.
	if not _presenting or _map_viewport == null \
			or _map_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED:
		render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_sync_from_map()
	render_target_update_mode = SubViewport.UPDATE_ONCE if _needs_draw else SubViewport.UPDATE_DISABLED
	_needs_draw = false


func _sync_from_map() -> void:
	if _map_viewport == null:
		return
	if canvas_transform != _map_viewport.canvas_transform:
		canvas_transform = _map_viewport.canvas_transform
		_needs_draw = true
	if _map_viewport.size.x > 1 and _map_viewport.size.y > 1 and size != _map_viewport.size:
		size = _map_viewport.size
		_needs_draw = true
	if _map_viewport.size_2d_override.x > 1 and size_2d_override != _map_viewport.size_2d_override:
		size_2d_override = _map_viewport.size_2d_override
		_needs_draw = true
	if size_2d_override_stretch != _map_viewport.size_2d_override_stretch:
		size_2d_override_stretch = _map_viewport.size_2d_override_stretch
		_needs_draw = true
