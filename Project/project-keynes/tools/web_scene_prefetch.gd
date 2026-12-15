@tool
extends RefCounted

## Godot 4.6 的 GDScriptParser.get_dependencies() 返回空列表。导出前从源码
## 提取预加载提示；运行时仍由 ResourceLoader 解析所有真实依赖和资源重映射。
const COMPLETE := 0x7fffffff
const GROUP_SIZE := 12

var _classes := {}
var _index := {}
var _dependencies_by_path := {}
var _stack: Array[String] = []
var _order := PackedStringArray()

# 先匹配 preload/extends 的路径，跳过注释和字符串，再查全局脚本类引用。
# load("...") 是有意延迟的资源，不能把这些路径也放进预取表。
var _references := RegEx.create_from_string(
		"(?s)#[^\\n]*|(?:\\bpreload\\s*\\(\\s*|\\bextends\\s+)[\"'](res://[^\"']+)[\"']"
		+ "|\"\"\".*?\"\"\"|'''.*?'''|\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'|\\b([A-Z][A-Za-z0-9_]*)\\b")


func build(scene: String) -> PackedStringArray:
	_classes.clear()
	for item in ProjectSettings.get_global_class_list():
		_classes[item["class"]] = item.path
	_index.clear()
	_dependencies_by_path.clear()
	_order = PackedStringArray()
	_visit(scene)
	return _order


func prefetch_plan(scene: String) -> PackedStringArray:
	var paths := build(scene)
	# 年报在游戏进行中预取，保持逐脚本让帧。开局的千余个脚本若逐个 load，
	# Godot 会反复解析共享类型。选一组入口，让引擎在同一次 load 内解析其依赖。
	if scene != "res://scenes/player_game.tscn":
		return paths
	var groups := {}
	var scheduled := {}
	var roots := {}
	for path in paths:
		var group := {path: true}
		var children: PackedStringArray = _dependencies_by_path[path]
		for child in children:
			# 同一依赖环中尚未处理的成员由引擎加载，不能向前追溯成环。
			if groups.has(child):
				group.merge(groups[child])
		for member in group.keys():
			if scheduled.has(member):
				group.erase(member)
		while group.size() > GROUP_SIZE:
			var root := _largest_branch(children, groups, group)
			roots[root] = true
			scheduled.merge(groups[root])
			for member in groups[root]:
				group.erase(member)
		groups[path] = group
		if group.size() == GROUP_SIZE:
			roots[path] = true
			scheduled.merge(group)
	var plan := PackedStringArray()
	for path in paths:
		if roots.has(path):
			plan.append(path)
	return plan


func _largest_branch(children: PackedStringArray, groups: Dictionary, pending: Dictionary) -> String:
	var largest := ""
	var count := 0
	for child in children:
		var size := 0
		for member in groups.get(child, {}):
			if pending.has(member):
				size += 1
		if size > count or (size == count and child > largest):
			largest = child
			count = size
	return largest


func _visit(path: String) -> int:
	if _index.has(path):
		return _index[path]
	# 面板预加载的协作者常用面板类作参数。把这种环当作整体，先排完环外依赖，
	# 否则最先预取的协作者会反向同步加载面板的其余所有依赖。
	var start := _stack.size()
	_index[path] = start
	_stack.append(path)
	var first := start
	var dependencies := _dependencies(path)
	_dependencies_by_path[path] = dependencies
	for dependency in dependencies:
		first = mini(first, _visit(dependency))
	if first < start:
		return first
	for index in range(start, _stack.size()):
		var member := _stack[index]
		_index[member] = COMPLETE
		if member.begins_with("res://scripts/") and member.get_extension() == "gd":
			_order.append(member)
	_stack.resize(start)
	return COMPLETE


func _dependencies(path: String) -> PackedStringArray:
	var paths := {}
	match path.get_extension():
		"tscn", "tres":
			for entry in ResourceLoader.get_dependencies(path):
				var fields := entry.split("::")
				var dependency := fields[0]
				if fields.size() == 3:
					var uid := ResourceUID.text_to_id(dependency)
					dependency = ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else fields[2]
				paths[dependency] = true
		"gd":
			if not path.begins_with("res://scripts/") or not FileAccess.file_exists(path):
				return PackedStringArray()
			for token in _references.search_all(FileAccess.get_file_as_string(path)):
				var dependency := token.get_string(1)
				if dependency.is_empty():
					dependency = _classes.get(token.get_string(2), "")
				if not dependency.is_empty():
					paths[dependency] = true
	return PackedStringArray(paths.keys())
