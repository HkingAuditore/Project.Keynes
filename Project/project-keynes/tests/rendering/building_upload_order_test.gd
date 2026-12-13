extends SceneTree

class QueueLayer extends BuildingVisualLayer:
	var uploaded: Array[int] = []
	func _chunk_center(id: int) -> Vector2:
		return Vector2(id, 0)
	func _upload_chunk(id: int) -> void:
		uploaded.append(id)

class WindowCache extends RefCounted:
	func chunks_in_rect(_rect: Rect2, center: Vector2, limit: int) -> PackedInt32Array:
		var start := int(center.x)
		return PackedInt32Array(range(start, start + limit))


func _initialize() -> void:
	var layer := QueueLayer.new()
	var view := Rect2(-100, -100, 200, 200)
	layer.set_camera_view(view, Vector2.ZERO, 1.0)
	for id in range(-1, 10):
		layer._enqueue_upload(id)
		layer._enqueue_upload(id)
	layer._process_upload_queue()
	var first := layer.uploaded.size()
	layer.set_camera_view(view, Vector2(10, 0), 1.0)
	layer._process_upload_queue()
	var ok := first > 0 and first <= 4 and layer.uploaded.size() > first and layer.uploaded[first] == 9
	layer._enqueue_upload(0)
	for i in 12:
		layer._process_upload_queue()
	layer.uploaded.sort()
	ok = ok and layer.uploaded == [0,0,1,2,3,4,5,6,7,8,9] and layer._upload_set.is_empty()
	# Repeated jumps must not accumulate chunks that have left the resident window.
	layer._visual_cache = WindowCache.new()
	layer._map = MapData.new(10, 10)
	for x in range(0, 4096, 256):
		layer.set_camera_view(Rect2(x, 0, 128, 1), Vector2(x, 0), 1.0)
	ok = ok and layer._upload_queue.size() <= layer.MAX_RESIDENT_DESKTOP and not layer._upload_set.has(0)
	layer._process_upload_queue()
	ok = ok and layer.uploaded.back() >= 3840
	layer.free()
	print("upload ordering and deduplication: ", ok)
	quit(0 if ok else 1)
