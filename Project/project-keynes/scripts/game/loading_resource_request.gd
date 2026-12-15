extends RefCounted

## This collector owns no world or loading gate. It joins its loader after
## completion even when the requesting screen has canceled.
static var pending_count := 0
static var _pending: Dictionary = {}
static var _web_queue: Array[RefCounted] = []
static var _web_frame := -1
const LOAD_SLICE_USEC := 40000
const _EXPANDABLE_EXTS := {"tscn": true, "scn": true, "tres": true}
var finished := false
var result: Resource
var start_error := OK
var progress := 0.0
var _tree: SceneTree
var _thread: Thread
var _type_hint: String
var _cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_REUSE
var _paths: Array[String] = []
var _expanded: Dictionary = {}
var _loaded: Dictionary = {}
var _slice_usec := LOAD_SLICE_USEC

func _init(path: String, type_hint: String = "Resource",
		cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_REUSE,
		main_thread_slice_usec: int = 0) -> void:
	_tree = Engine.get_main_loop() as SceneTree
	_cache_mode = cache_mode
	if _tree == null:
		start_error = ERR_UNAVAILABLE
	else:
		# On Web, MEMFS lives on the main thread: loading via a pthread worker
		# proxies ~75k FS syscalls across threads (~9 s for player_game.tscn).
		# Cooperative main-thread slicing reads MEMFS directly with zero proxying.
		if not OS.has_feature("web") and main_thread_slice_usec <= 0:
			# Godot's threaded-request token can leak when completion is
			# claimed while the loader is dropping its final reference.
			_thread = Thread.new()
			start_error = _thread.start(ResourceLoader.load.bind(path, type_hint, cache_mode))
		else:
			if main_thread_slice_usec > 0:
				_slice_usec = main_thread_slice_usec
			_type_hint = type_hint
			_paths.push_back(path)
			var plan_path := path + ".prefetch"
			if type_hint == "PackedScene" and not ResourceLoader.has_cached(path) and FileAccess.file_exists(plan_path):
				_queue_scene_scripts(FileAccess.get_file_as_string(plan_path).split("\n", false))
			_web_queue.push_back(self)
			_web_frame = Engine.get_process_frames()
	if start_error != OK:
		finished = true
		return
	_pending[get_instance_id()] = self
	pending_count += 1
	_tree.process_frame.connect(_poll)
	_tree.root.tree_exiting.connect(_finish_on_shutdown, CONNECT_ONE_SHOT)


func _queue_scene_scripts(plan: PackedStringArray) -> void:
	# 队尾先出。按依赖顺序先分帧加载脚本，避免首个场景脚本同步拉起整棵类型树。
	for index in range(plan.size() - 1, -1, -1):
		_paths.push_back(plan[index])


func cancel_web() -> void:
	# Web 队列只有主线程使用。原生线程仍由 _poll 收集，取消方不用等待 I/O。
	if not finished and _thread == null:
		_finish(null)


func _poll() -> void:
	if _thread != null:
		if not _thread.is_alive():
			_finish(_thread.wait_to_finish())
		return
	var frame := Engine.get_process_frames()
	if not _web_queue.is_empty() and _web_queue.front() == self and _web_frame != frame:
		_web_frame = frame
		var slice_started := Time.get_ticks_usec()
		while not _web_queue.is_empty():
			var current = _web_queue.front()
			current._load_dependency_slice(slice_started)
			if not current.finished or Time.get_ticks_usec() - slice_started >= current._slice_usec:
				break


func _load_dependency_slice(started: int = -1) -> void:
	if started < 0:
		started = Time.get_ticks_usec()
	while not _paths.is_empty():
		var path: String = _paths.back()
		var can_expand := _EXPANDABLE_EXTS.has(path.get_extension().to_lower())
		if can_expand and not _expanded.has(path) and not ResourceLoader.has_cached(path):
			_expanded[path] = true
			# Godot qualifies UID references as uid::fallback with an empty type slot.
			var dependencies := ResourceLoader.get_dependencies(path)
			for index in range(dependencies.size() - 1, -1, -1):
				var parts := dependencies[index].split("::")
				var dependency: String = parts[0]
				if parts.size() == 3:
					var uid := ResourceUID.text_to_id(parts[0])
					dependency = ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else parts[2]
				if not _expanded.has(dependency) and not _loaded.has(dependency) \
						and not ResourceLoader.has_cached(dependency) \
						and ResourceLoader.exists(dependency):
					_paths.push_back(dependency)
		else:
			_paths.pop_back()
			if _paths.is_empty():
				_finish(ResourceLoader.load(path, _type_hint, _cache_mode))
				return
			# Retain the dependencies so the scene parse can reuse the engine cache.
			if not _loaded.has(path) and not ResourceLoader.has_cached(path):
				_loaded[path] = ResourceLoader.load(path)
		if Time.get_ticks_usec() - started >= _slice_usec:
			break
	progress = maxf(progress, float(_loaded.size()) / maxi(1, _loaded.size() + _paths.size()))


func _finish_on_shutdown() -> void:
	_finish(_thread.wait_to_finish() if _thread != null else null)


func _finish(loaded: Variant) -> void:
	if finished:
		return
	result = loaded as Resource
	if _thread == null:
		_web_queue.erase(self)
		_paths.clear()
		_expanded.clear()
		_loaded.clear()
	_thread = null
	progress = 1.0
	finished = true
	pending_count -= 1
	_tree.process_frame.disconnect(_poll)
	if _tree.root.tree_exiting.is_connected(_finish_on_shutdown):
		_tree.root.tree_exiting.disconnect(_finish_on_shutdown)
	_tree = null
	_pending.erase(get_instance_id())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _thread != null and _thread.is_started():
		_thread.wait_to_finish()


static func wait_for_pending(tree: SceneTree) -> void:
	while pending_count > 0:
		await tree.process_frame
