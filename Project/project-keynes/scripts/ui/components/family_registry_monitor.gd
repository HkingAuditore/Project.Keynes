extends RefCounted
## Diff only complete, monotonic observations. Opening a book is not a simulation event.
var country := 0
var day := -2
var serial := -1
var observed := {}
var first_seen := {}

func clear() -> void:
	country = 0
	day = -2
	serial = -1
	observed.clear()
	first_seen.clear()

func observe(view: Dictionary, pinned: Dictionary, activations: Dictionary = {}) -> Array[String]:
	activations.clear()
	var news: Array[String] = []
	if not view.get("ok", false) or view.get("country_handle", 0) == 0: return news
	if country != view.country_handle: clear()
	var incoming := int(view.get("read_view_serial", 0))
	if view.day < day or (view.day == day and incoming <= serial): return news
	serial = incoming
	var baseline := country == 0
	country = view.country_handle
	day = view.day
	var current := {}
	for branch: Dictionary in view.branches:
		var location := String(branch.name)
		var city := String(branch.city)
		if not city.is_empty() and (branch.get("cell", -1) != branch.get("origin", -1) or not location.begins_with(city)):
			location += " · " + city
		var keys = branch.build.get("applied_keys", [])
		var names = branch.build.get("applied_names", [])
		var newly_active := PackedStringArray()
		for i in keys.size():
			var token := "%d/%d/ack/%s" % [branch.stable_id, branch.branch_id, keys[i]]
			if first_seen.has(token): continue
			first_seen[token] = true
			if not baseline and pinned.has(branch.stable_id) and i < names.size(): newly_active.append(names[i])
		if not newly_active.is_empty():
			activations[news.size()] = branch
			news.append("%s · %s · 已生效：%s" % [WorldClock.date_text_for_day(day), location, "、".join(newly_active)])
		for row: Dictionary in branch.build.rows:
			var key := "%d/%d/%s" % [branch.stable_id, branch.branch_id, row.rule_id]
			var linked: bool = row.provider != 0
			var stacks := int(row.get("stacks", 0))
			var full: bool = stacks > 0 and stacks == row.get("cap", 0)
			var old: Dictionary = observed.get(key, {"linked":false, "stacks":0, "full":false})
			var label := "%s · %s" % [location, row.combo]
			current[key] = {"linked":linked, "stacks":stacks, "full":full, "label":label}
			var change := ""
			var title: String = row.combo
			if linked and not first_seen.has(key):
				first_seen[key] = true
				change = "协作就绪"
				if row.get("provider_surname", "") != "": change += " · %s氏" % row.provider_surname
				if row.rule_id == "loom": change += " · 每次到货 1 → %d" % row.delta
			elif not linked and old.linked:
				change = "协作中断"
			if stacks > 0 and not first_seen.has(key + "/stack"):
				first_seen[key + "/stack"] = true
				change = "首次获得反哺" if row.rule_id == "diaspora" else "首次叠层"
			elif pinned.has(branch.stable_id) and old.stacks > 0 and stacks == 0:
				change = "增益结束"
			if full and not old.full: change = "已满层"
			# Settlement and ordinary branch promotions use the same counter.
			# The current provider does not prove which action earned the stack.
			if row.rule_id == "diaspora" and change in ["首次获得反哺", "已满层", "增益结束"]:
				title = "拓荒反哺"
			if not baseline and not change.is_empty():
				news.append("%s · %s · %s %s" % [WorldClock.date_text_for_day(day), location, title, change])
	for key in observed:
		if not current.has(key) and observed[key].linked:
			news.append("%s · %s 协作中断" % [WorldClock.date_text_for_day(day), observed[key].label])
	observed = current
	return news
