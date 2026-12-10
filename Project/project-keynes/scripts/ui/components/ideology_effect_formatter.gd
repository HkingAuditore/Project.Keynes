class_name IdeologyEffectFormatter
extends RefCounted

## Pure presentation helper for ideology effect ordering, structure splitting,
## next-level diffing, and selective BBCode emphasis. Preserves every authored
## fact verbatim while placing the core effect first and bolding key clauses.

const CardFaceText = preload("res://scripts/ideology/ideology_card_face_text.gd")

const COLOR_COST := "#a82617"
const COLOR_BENEFIT := "#1f4d3b"
const COLOR_RULE := "#7a5216"
const COLOR_MUTED := "#5c452e"
const COLOR_SHOCK := "#944018"

static var _re_stat_clause: RegEx
static var _re_source_aura: RegEx
static var _re_national_ramp: RegEx
static var _re_inline_ramp: RegEx
static var _re_number: RegEx
static var _re_duration: RegEx


static func _ensure_regexes() -> void:
	if _re_stat_clause != null:
		return
	_re_stat_clause = RegEx.new()
	_re_stat_clause.compile(
		"([^，；：。（）()、]*?(?:提高|降低|增加|减少|缩短|加快|减慢|[+\\-−])\\s*[0-9]+(?:\\.[0-9]+)?(?:%|％|\\s*点|\\s*个百分点)?)")
	_re_source_aura = RegEx.new()
	_re_source_aura.compile("^(周围\\s*[0-9]+\\s*格内每有\\s*1\\s*个.+?)，该目标地块的(.+)$")
	_re_national_ramp = RegEx.new()
	_re_national_ramp.compile("^((?:国库储备率[^，]+|全国每有\\s*1\\s*个[^，]+))，(.+)$")
	_re_inline_ramp = RegEx.new()
	_re_inline_ramp.compile(
		"^((?:失业率每提高[^，]+|全国每有\\s*1\\s*个[^，]+|全国专精地块[^，]+|当地每有\\s*1\\s*座[^，]+))，(.+)$")
	_re_number = RegEx.new()
	_re_number.compile("[+-]?[0-9]+(?:\\.[0-9]+)?(?:%|％|\\s*点|\\s*个百分点)?")
	_re_duration = RegEx.new()
	_re_duration.compile("，(持续\\s*[0-9]+\\s*[日天](?:，最多\\s*[0-9]+\\s*层)?)$")


static func sort_lines(lines: PackedStringArray) -> PackedStringArray:
	return CardFaceText.sort_effect_lines(lines)


static func classify(line: String) -> String:
	return CardFaceText.classify_effect_line(line)


## Parses one authored effect line into a headline-first presentation struct:
## {raw, kind, headline, headline_bbcode, subtext}.
static func parse_entry(raw_line: String, muted_mode := false) -> Dictionary:
	_ensure_regexes()
	var line := raw_line.strip_edges()
	var kind := classify(line)
	if line.is_empty():
		return {"raw": "", "kind": "benefit", "headline": "", "headline_bbcode": "", "subtext": ""}

	# 1. Special slot rewrite rules ("置于理念槽时：...")
	if line.begins_with("置于理念槽时："):
		var body := line.trim_prefix("置于理念槽时：").strip_edges()
		var parts := _split_non_empty(body, "；")
		var main_rule := String(parts[0]) if not parts.is_empty() else body
		var sub_parts := PackedStringArray(["置于理念槽时"])
		for i in range(1, parts.size()):
			sub_parts.append(String(parts[i]))
		return {
			"raw": line,
			"kind": "rule",
			"headline": main_rule,
			"headline_bbcode": _emphasize_rule(main_rule, muted_mode),
			"subtext": " · ".join(sub_parts),
		}

	# 2. Copy-left legendary rule ("复制同一区域内左邻槽位...")
	if line.begins_with("复制同一区域内左邻槽位"):
		var parts := _split_non_empty(line, "；")
		var main_rule := String(parts[0]) if not parts.is_empty() else line
		var sub_parts := PackedStringArray()
		for i in range(1, parts.size()):
			sub_parts.append(String(parts[i]))
		return {
			"raw": line,
			"kind": "rule",
			"headline": main_rule,
			"headline_bbcode": _emphasize_copy_rule(main_rule, muted_mode),
			"subtext": "限制：%s" % "；".join(sub_parts) if not sub_parts.is_empty() else "",
		}

	# 3. One-shot milestone / first-entry effects ("首次达到化育等级时：..." / "首次推行...")
	if line.begins_with("首次达到") or line.begins_with("首次推行"):
		var colon := line.find("：")
		if colon >= 0:
			var trigger := line.left(colon).strip_edges()
			var rest := line.substr(colon + 1).strip_edges()
			var sentences := _split_non_empty(rest, "。")
			var main_text := String(sentences[0]) if not sentences.is_empty() else rest
			var sub_parts := PackedStringArray([trigger])
			for i in range(1, sentences.size()):
				sub_parts.append(String(sentences[i]))
			return {
				"raw": line,
				"kind": kind,
				"headline": main_text,
				"headline_bbcode": _emphasize_effect_clauses(main_text, kind, muted_mode),
				"subtext": " · ".join(sub_parts),
			}

	# 4. Source-count aura ("周围 N 格内每有 1 个...，该目标地块的...")
	var aura := _re_source_aura.search(line)
	if aura != null:
		var source_cond := aura.get_string(1).strip_edges()
		var tail := aura.get_string(2).strip_edges()
		var segments := _split_non_empty(tail, "；")
		var main_effect := String(segments[0]) if not segments.is_empty() else tail
		var ceiling := ""
		var source_cap := ""
		var extra_caps := PackedStringArray()
		for i in range(1, segments.size()):
			var seg := String(segments[i])
			if seg.contains("最高提高") or seg.contains("最高降低"):
				var comma := seg.find("，")
				if comma >= 0:
					source_cap = seg.left(comma).strip_edges()
					ceiling = seg.substr(comma + 1).strip_edges()
				else:
					ceiling = seg
			elif seg.begins_with("每个目标地块最多"):
				source_cap = seg
			else:
				extra_caps.append(seg)
		var headline := main_effect
		if not ceiling.is_empty():
			headline = "%s（%s）" % [main_effect, ceiling]
		var cond_text := "条件：%s" % source_cond
		if not source_cap.is_empty():
			cond_text += "（%s）" % source_cap
		var sub_parts := PackedStringArray([cond_text])
		for cap in extra_caps:
			sub_parts.append(String(cap))
		return {
			"raw": line,
			"kind": kind,
			"headline": headline,
			"headline_bbcode": _emphasize_effect_clauses(headline, kind, muted_mode),
			"subtext": " · ".join(sub_parts),
		}

	# 5. Condition-prefixed lines ("<条件>：<效果>[；<上限>]")
	var colon_pos := line.find("：")
	if colon_pos >= 0:
		var condition := line.left(colon_pos).strip_edges()
		var rest := line.substr(colon_pos + 1).strip_edges()
		var segments := _split_non_empty(rest, "；")
		var effect_parts := PackedStringArray()
		var cap_parts := PackedStringArray()
		for seg in segments:
			var s := String(seg)
			if _is_cap_or_footnote(s):
				cap_parts.append(s)
			else:
				effect_parts.append(s)
		var main_body := "；".join(effect_parts) if not effect_parts.is_empty() else rest
		var ramp := _re_inline_ramp.search(main_body)
		if ramp != null:
			condition = "%s，%s" % [condition, ramp.get_string(1).strip_edges()]
			main_body = ramp.get_string(2).strip_edges()
		var dur := _re_duration.search(main_body)
		var duration_note := ""
		if dur != null:
			duration_note = dur.get_string(1).strip_edges()
			main_body = main_body.left(dur.get_start()).strip_edges()
		var cond_prefix := "触发：" if condition.begins_with("每") else "适用："
		var sub_parts := PackedStringArray(["%s%s" % [cond_prefix, condition]])
		if not duration_note.is_empty():
			sub_parts.append(duration_note)
		for cap in cap_parts:
			sub_parts.append(String(cap))
		return {
			"raw": line,
			"kind": kind,
			"headline": main_body,
			"headline_bbcode": _emphasize_effect_clauses(main_body, kind, muted_mode),
			"subtext": " · ".join(sub_parts),
		}

	# 6. National ramp without colon ("国库储备率...每提高 1 个百分点，..." / "全国每有 1 个...，...")
	var nat_ramp := _re_national_ramp.search(line)
	if nat_ramp != null:
		var cond := nat_ramp.get_string(1).strip_edges()
		var effect_body := nat_ramp.get_string(2).strip_edges()
		return {
			"raw": line,
			"kind": kind,
			"headline": effect_body,
			"headline_bbcode": _emphasize_effect_clauses(effect_body, kind, muted_mode),
			"subtext": "条件：%s" % cond,
		}

	# 7. Direct / simple stat lines (e.g. "社会研究速度提高 5%", "三角洲·农业产出提高 8%")
	return {
		"raw": line,
		"kind": kind,
		"headline": line,
		"headline_bbcode": _emphasize_simple_stat(line, kind, muted_mode),
		"subtext": "",
	}


## Diffs next-level effects against current-level effects so the "下一境" section
## highlights what actually changes instead of duplicating unchanged paragraphs.
static func diff_next_effects(current_lines: PackedStringArray,
		next_lines: PackedStringArray) -> Dictionary:
	var curr_sorted := sort_lines(current_lines)
	var next_sorted := sort_lines(next_lines)
	var curr_set := {}
	var curr_skeletons := {}
	for line in curr_sorted:
		var text := String(line).strip_edges()
		curr_set[text] = true
		curr_skeletons[_line_skeleton(text)] = true
	var changed := PackedStringArray()
	var is_new: Array[bool] = []
	var unchanged_count := 0
	for line in next_sorted:
		var text := String(line).strip_edges()
		if text.is_empty():
			continue
		if curr_set.has(text):
			unchanged_count += 1
			continue
		changed.append(text)
		is_new.append(not curr_skeletons.has(_line_skeleton(text)))
	return {
		"identical": changed.is_empty() and not next_sorted.is_empty(),
		"changed": changed,
		"is_new": is_new,
		"unchanged_count": unchanged_count,
	}


## Formats a list of effect lines as concise BBCode for card faces & slot rows.
## Core effects come first with key points bolded; costs are tinted vermilion;
## school-wide class attitudes and enactment shocks are folded cleanly at the end.
static func format_card_bbcode(lines: PackedStringArray, subtext_font_size := 13) -> String:
	var sorted := sort_lines(lines)
	if sorted.is_empty():
		return "尚待践行"
	var rendered := PackedStringArray()
	var attitude_lines := PackedStringArray()
	var shock_lines := PackedStringArray()
	for raw in sorted:
		var text := String(raw)
		var kind := classify(text)
		if kind == "attitude":
			attitude_lines.append(text)
			continue
		if kind == "shock":
			shock_lines.append(text)
			continue
		var entry := parse_entry(text, false)
		var headline_bb := String(entry.get("headline_bbcode", ""))
		var subtext := String(entry.get("subtext", ""))
		if headline_bb.is_empty():
			continue
		var prefix := ""
		if kind == "rule":
			prefix = "[color=%s][b]规则[/b][/color] · " % COLOR_RULE
		elif kind == "milestone":
			prefix = "[color=%s][b]首次奖励[/b][/color] · " % COLOR_RULE
		elif kind == "cost":
			prefix = "[color=%s][b]代价[/b][/color] · " % COLOR_COST
		if subtext.is_empty():
			rendered.append(prefix + headline_bb)
		else:
			rendered.append("%s%s\n[font_size=%d][color=%s]%s[/color][/font_size]" % [
				prefix, headline_bb, subtext_font_size, COLOR_MUTED, _escape_bbcode(subtext)])
	if not attitude_lines.is_empty():
		rendered.append("[font_size=%d][color=%s]阶层满意度：[/color]%s[/font_size]" % [
			subtext_font_size, COLOR_MUTED, compact_attitude_bbcode(attitude_lines, false)])
	for shock in shock_lines:
		var entry := parse_entry(String(shock), false)
		var sub := String(entry.get("subtext", ""))
		var head := String(entry.get("headline_bbcode", ""))
		if not head.is_empty():
			rendered.append("[font_size=%d][color=%s]%s：[/color]%s[/font_size]" % [
				subtext_font_size, COLOR_MUTED, _escape_bbcode(sub), head])
	return "\n".join(rendered) if not rendered.is_empty() else "尚待践行"


## Compacts school-wide political-class satisfaction lines into one scannable
## inline BBCode summary (e.g. "农民阶层提高 2 点 · 科技阶层降低 0.5 点").
static func compact_attitude_bbcode(attitude_lines: PackedStringArray,
		muted_mode := false) -> String:
	var parts := PackedStringArray()
	for raw in attitude_lines:
		var text := String(raw).strip_edges()
		if text.is_empty():
			continue
		var compact := text.replace("阶层满意度", "阶层 ")
		var pol := CardFaceText.clause_polarity(text)
		var kind := "cost" if pol < 0 else "benefit"
		parts.append(_wrap_clause(compact, kind, muted_mode))
	return " · ".join(parts)


## Formats one note line in "关联与限制", bolding the category prefix and
## coloring hard restrictions (互斥理念) vermilion.
static func format_note_bbcode(note: String) -> String:
	var text := note.strip_edges()
	var colon := text.find("：")
	if colon > 0 and colon <= 8:
		var prefix := text.left(colon + 1)
		var rest := text.substr(colon + 1)
		if prefix.begins_with("互斥"):
			return "[color=%s][b]%s[/b][/color]%s" % [
				COLOR_COST, _escape_bbcode(prefix), _escape_bbcode(rest)]
		return "[b]%s[/b]%s" % [_escape_bbcode(prefix), _escape_bbcode(rest)]
	return _escape_bbcode(text)


static func _emphasize_simple_stat(line: String, kind: String, muted_mode: bool) -> String:
	var dot := line.find("·")
	if dot > 0 and dot < line.length() - 1:
		var scope := line.left(dot).strip_edges()
		var effect := line.substr(dot + 1).strip_edges()
		return "%s · %s" % [_escape_bbcode(scope), _wrap_clause(effect, kind, muted_mode)]
	var prof_split := line.find("对税负")
	if prof_split < 0:
		prof_split = line.find("满意度")
	if prof_split > 4:
		var subjects := line.left(prof_split)
		var effect := line.substr(prof_split)
		return "%s%s" % [_escape_bbcode(subjects), _wrap_clause(effect, kind, muted_mode)]
	return _emphasize_effect_clauses(line, kind, muted_mode)


static func _emphasize_effect_clauses(text: String, default_kind: String,
		muted_mode: bool) -> String:
	_ensure_regexes()
	var matches := _re_stat_clause.search_all(text)
	if matches.is_empty():
		return _wrap_clause(text, default_kind, muted_mode)
	var out := ""
	var cursor := 0
	var last_kind := default_kind
	for m in matches:
		var start := m.get_start()
		var end := m.get_end()
		if start > cursor:
			out += _escape_bbcode(text.substr(cursor, start - cursor))
		var chunk := m.get_string()
		var trimmed := chunk.strip_edges()
		var leading_ws := chunk.substr(0, chunk.find(trimmed)) if not trimmed.is_empty() else ""
		var pol := CardFaceText.clause_polarity(trimmed)
		var clause_kind := "cost" if pol < 0 else ("benefit" if pol > 0 else last_kind)
		last_kind = clause_kind
		out += leading_ws + _wrap_clause(trimmed, clause_kind, muted_mode)
		cursor = end
	if cursor < text.length():
		out += _escape_bbcode(text.substr(cursor))
	return out


static func _emphasize_rule(text: String, muted_mode: bool) -> String:
	var escaped := _escape_bbcode(text)
	var accent := COLOR_MUTED if muted_mode else COLOR_RULE
	var quote_re := RegEx.new()
	if quote_re.compile("「[^」]+」") == OK:
		var out := ""
		var cursor := 0
		var matches := quote_re.search_all(escaped)
		if not matches.is_empty():
			for m in matches:
				out += escaped.substr(cursor, m.get_start() - cursor)
				out += "[color=%s][b]%s[/b][/color]" % [accent, m.get_string()]
				cursor = m.get_end()
			return out + escaped.substr(cursor)
	var change_idx := escaped.find("改为")
	if change_idx >= 0:
		return "%s[color=%s][b]%s[/b][/color]" % [
			escaped.left(change_idx), accent, escaped.substr(change_idx)]
	return "[color=%s][b]%s[/b][/color]" % [accent, escaped]


static func _emphasize_copy_rule(text: String, muted_mode: bool) -> String:
	var accent := COLOR_MUTED if muted_mode else COLOR_RULE
	var paren := text.find("（")
	if paren > 0:
		return "[color=%s][b]%s[/b][/color]%s" % [
			accent, _escape_bbcode(text.left(paren)), _escape_bbcode(text.substr(paren))]
	return "[color=%s][b]%s[/b][/color]" % [accent, _escape_bbcode(text)]


static func _wrap_clause(text: String, kind: String, muted_mode: bool) -> String:
	var safe := _escape_bbcode(text)
	if muted_mode:
		if kind == "cost":
			return "[color=%s][b]%s[/b][/color]" % [COLOR_COST, safe]
		return "[b]%s[/b]" % safe
	match kind:
		"cost":
			return "[color=%s][b]%s[/b][/color]" % [COLOR_COST, safe]
		"rule", "milestone":
			return "[color=%s][b]%s[/b][/color]" % [COLOR_RULE, safe]
		_:
			return "[b]%s[/b]" % safe


static func _is_cap_or_footnote(segment: String) -> bool:
	return segment.begins_with("最多影响") or segment.begins_with("最多计入") \
		or segment.begins_with("每个目标地块最多") or segment.begins_with("地块本身") \
		or segment.begins_with("按来源数量")


static func _line_skeleton(line: String) -> String:
	_ensure_regexes()
	return _re_number.sub(line, "#", true)


static func _split_non_empty(text: String, delimiter: String) -> PackedStringArray:
	var out := PackedStringArray()
	for part in text.split(delimiter):
		var cleaned := String(part).strip_edges()
		if not cleaned.is_empty():
			out.append(cleaned)
	return out


static func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")
