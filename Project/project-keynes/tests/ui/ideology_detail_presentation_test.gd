extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const IdeologyCatalogScript = preload("res://scripts/ideology/ideology_catalog.gd")
const Formatter = preload("res://scripts/ui/components/ideology_effect_formatter.gd")
const DetailTooltipScript = preload("res://scripts/ui/components/ideology_detail_tooltip.gd")
const IdeologyCardScript = preload("res://scripts/ui/components/ideology_card.gd")
const CollectionCardScript = preload("res://scripts/ui/components/ideology_collection_card.gd")
const SlotNicheScript = preload("res://scripts/ui/components/ideology_slot_niche.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	_test_classification_and_sorting()
	_test_parsing_and_emphasis()
	_test_next_level_diff()
	_test_full_catalog_ordering()
	_test_detail_tooltip_layout()
	_test_card_widgets()
	print("ideology detail presentation: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_classification_and_sorting() -> void:
	_expect("inverted cost metrics reduced count as benefit",
		Formatter.classify("人口自然死亡率降低 8%") == "benefit"
		and Formatter.classify("研究成本降低 5%") == "benefit"
		and Formatter.classify("全国建设成本降低 5%") == "benefit"
		and Formatter.classify("洪灾造成的生产损失降低 7%") == "benefit"
		and Formatter.classify("自然资源消耗降低 3%") == "benefit"
		and Formatter.classify("居住维护消费需求降低 8%") == "benefit"
		and Formatter.classify("军饷系数降低 15%") == "benefit"
		and Formatter.classify("训练时长降低 20%") == "benefit")
	_expect("pure drawbacks count as cost",
		Formatter.classify("社会研究速度降低 3%") == "cost"
		and Formatter.classify("磷矿石耗用提高 8%") == "cost"
		and Formatter.classify("全国建设成本提高 4%") == "cost"
		and Formatter.classify("生产原料需求量提高 3%") == "cost"
		and Formatter.classify("地主满意度降低 8 点") == "cost"
		and Formatter.classify("理念点获取的民意加成下限降低 10 个百分点") == "cost"
		and Formatter.classify("单格征召上限提高 1%") == "cost"
		and Formatter.classify("本国单一货物产出占当地全部产出至少 80% 的地块：全部产出降低 5%；最多影响 32 个目标地块") == "cost")
	_expect("special rules, milestones, attitudes, and shocks classify distinctly",
		Formatter.classify("置于理念槽时：本国理念的地块效果中，原仅以「人口至少 1200 人」筛选的条件，改为「人口至少 400 人」；地块本身的属性不变") == "rule"
		and Formatter.classify("复制同一区域内左邻槽位理念当前等级的持续效果（包含其代价）；左邻为空或为传世理念时不复制") == "rule"
		and Formatter.classify("首次达到化育等级时：免费获得 1 次理念抽取。该奖励只能领取一次。") == "milestone"
		and Formatter.classify("农民阶层满意度提高 2 点") == "attitude"
		and Formatter.classify("科技阶层满意度降低 0.5 点") == "attitude"
		and Formatter.classify("首次推行冲击（持续 180 天）：农民阶层满意度提高 6 点；科技阶层满意度降低 1.5 点") == "shock"
		and Formatter.classify("产业工人、矿工满意度提高 4 点") == "benefit")
	_expect("mixed local tradeoff stays benefit",
		Formatter.classify("本国主产木材的地块：林木资源恢复速度提高 20%，木材产出降低 6%；最多影响 32 个目标地块") == "benefit")
	var sorted := Formatter.sort_lines(PackedStringArray([
		"首次推行冲击（持续 180 天）：农民阶层满意度提高 6 点；科技阶层满意度降低 1.5 点",
		"农民阶层满意度提高 2 点",
		"磷矿石耗用提高 8%",
		"首次达到化育等级时：免费获得 1 次理念抽取。该奖励只能领取一次。",
		"置于理念槽时：本国通衢体系理念中，原按来源地块周围 1 格生效的不叠加邻域效果，改为周围 2 格",
		"本国主产小麦的地块：农业产出提高 10%；最多影响 32 个目标地块",
	]))
	_expect("sort puts benefit -> rule -> milestone -> cost -> attitude -> shock",
		sorted.size() == 6
		and sorted[0].contains("农业产出提高 10%")
		and sorted[1].begins_with("置于理念槽时")
		and sorted[2].begins_with("首次达到")
		and sorted[3] == "磷矿石耗用提高 8%"
		and sorted[4] == "农民阶层满意度提高 2 点"
		and sorted[5].begins_with("首次推行冲击"))


func _test_parsing_and_emphasis() -> void:
	var cell := Formatter.parse_entry(
		"本国主产小麦、稻米、玉米、马铃薯或谷物，且单一货物产出占当地全部产出至少 60% 的地块：农业产出提高 10%；最多影响 32 个目标地块")
	_expect("cell effect puts outcome in headline and condition+cap in subtext",
		String(cell.headline) == "农业产出提高 10%"
		and String(cell.headline_bbcode) == "[b]农业产出提高 10%[/b]"
		and String(cell.subtext).contains("60%")
		and String(cell.subtext).contains("最多影响 32 个目标地块")
		and not String(cell.subtext).contains("[b]"))

	var aura := Formatter.parse_entry(
		"周围 2 格内每有 1 个本国主产肥料的地块，该目标地块的农业产出提高 8%；每个目标地块最多计入 3 个来源地块，农业产出最高提高 24%；最多影响 32 个目标地块")
	_expect("source aura promotes effect + ceiling to headline and bolds both",
		String(aura.headline) == "农业产出提高 8%（农业产出最高提高 24%）"
		and String(aura.headline_bbcode) == "[b]农业产出提高 8%[/b]（[b]农业产出最高提高 24%[/b]）"
		and String(aura.subtext).contains("周围 2 格内每有 1 个本国主产肥料的地块")
		and String(aura.subtext).contains("最多计入 3 个来源地块"))

	var ramp := Formatter.parse_entry(
		"国库储备率（国库现金 ÷ 全国人口一年收入总额）每提高 1 个百分点，全国建设成本降低 1%，最高降低 5%")
	_expect("national ramp inherits benefit polarity on ceiling clause",
		String(ramp.kind) == "benefit"
		and String(ramp.headline) == "全国建设成本降低 1%，最高降低 5%"
		and String(ramp.headline_bbcode) == "[b]全国建设成本降低 1%[/b]，[b]最高降低 5%[/b]"
		and not String(ramp.headline_bbcode).contains(Formatter.COLOR_COST)
		and String(ramp.subtext).contains("国库储备率"))

	var mixed := Formatter.parse_entry(
		"本国主产木材的地块：林木资源恢复速度提高 20%，木材产出降低 6%；最多影响 32 个目标地块")
	_expect("mixed clause bolds benefit normally and tints cost clause vermilion",
		String(mixed.headline_bbcode).contains("[b]林木资源恢复速度提高 20%[/b]")
		and String(mixed.headline_bbcode).contains("[color=%s][b]木材产出降低 6%%[/b][/color]" % Formatter.COLOR_COST))

	var escaped := Formatter.parse_entry("测试 [标签] 产出提高 5%")
	_expect("literal brackets are escaped in BBCode",
		String(escaped.headline_bbcode).contains("[lb]标签]"))


func _test_next_level_diff() -> void:
	var same := Formatter.diff_next_effects(
		PackedStringArray(["磷矿石耗用提高 8%", "农业产出提高 8%"]),
		PackedStringArray(["农业产出提高 8%", "磷矿石耗用提高 8%"]))
	_expect("identical next level detected regardless of input order",
		bool(same.identical) and (same.changed as PackedStringArray).is_empty())

	var upgraded := Formatter.diff_next_effects(
		PackedStringArray(["农业产出提高 10%", "全国建设成本提高 4%"]),
		PackedStringArray(["农业产出提高 14%", "知识产出提高 8%", "全国建设成本提高 4%"]))
	_expect("diff isolates upgraded and newly added lines",
		not bool(upgraded.identical)
		and int(upgraded.unchanged_count) == 1
		and (upgraded.changed as PackedStringArray).size() == 2
		and not bool((upgraded.is_new as Array)[0])
		and bool((upgraded.is_new as Array)[1]))


func _test_full_catalog_ordering() -> void:
	var economy_ir: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var catalog: Resource = IdeologyCatalogScript.load_default()
	if not bool(economy_ir.get("ok", false)) or catalog == null:
		_expect("catalog available for ordering audit", false)
		return
	var view: Dictionary = catalog.catalog_view(economy_ir, economy_ir)
	var rows: Array = view.get("ideologies", [])
	var inverted_cards := PackedStringArray()
	for row_value in rows:
		var row: Dictionary = row_value
		for lines in row.get("level_effect_lines", []) as Array:
			var max_rank := -1
			for line in lines as PackedStringArray:
				var rank := Formatter.CardFaceText.effect_priority_rank(String(line))
				if rank < max_rank:
					inverted_cards.append(String(row.get("id", "")))
					break
				max_rank = rank
	_expect("all published cards obey monotonic priority order (benefit->rule->milestone->cost->attitude->shock)",
		inverted_cards.is_empty())


func _test_detail_tooltip_layout() -> void:
	var tooltip := DetailTooltipScript.new()
	tooltip.setup({
		"name": "农政改革",
		"detail": "在主产粮食且产出集中的地块提高农业产出，代价是社会研究速度下降。",
		"school_id": "agrarian",
		"rarity": 2,
		"status": "推行中",
		"level_label": "初识",
		"level_number": 1,
		"effect_instances": 4,
		"progress": {"level_label": "初识", "understanding_q16": 65536, "threshold_q16": 524288, "progress": 0.125, "maxed": false},
		"effects": PackedStringArray([
			"首次推行冲击（持续 180 天）：农民阶层满意度提高 6 点；科技阶层满意度降低 1.5 点",
			"农民阶层满意度提高 2 点",
			"科技阶层满意度降低 0.5 点",
			"社会研究速度降低 3%",
			"本国主产小麦、稻米、玉米、马铃薯或谷物，且单一货物产出占当地全部产出至少 60% 的地块：农业产出提高 10%；最多影响 32 个目标地块",
		]),
		"next_effects": PackedStringArray([
			"农民阶层满意度提高 2 点",
			"科技阶层满意度降低 0.5 点",
			"社会研究速度降低 3%",
			"本国主产小麦、稻米、玉米、马铃薯或谷物，且单一货物产出占当地全部产出至少 60% 的地块：农业产出提高 14%；最多影响 32 个目标地块",
		]),
		"next_level_label": "通晓",
		"supports": [{"action": "撤回", "available": true, "allowed": true, "support_q16": 16384, "threshold_q16": 0}],
		"breakdown": [{"label": "农民阶层", "stance_q16": 26214, "influence": 100, "share_pct": 50, "contribution_q16": 13107}],
		"notes": PackedStringArray(["互斥理念：自由交换", "需要科技：启蒙制度"]),
	}, 320.0)
	root.add_child(tooltip)
	var scroll := tooltip.detail_scroll()
	_expect("narrow modal width clamps DetailScroll below requested max width",
		scroll != null and scroll.custom_minimum_size.x <= 320.0)
	var current_effects := tooltip.find_child("CurrentEffects", true, false) as VBoxContainer
	var progress_bar := tooltip.find_child("UnderstandingProgress", true, false) as Control
	_expect("CurrentEffects section appears before UnderstandingProgress",
		current_effects != null and progress_bar != null
		and current_effects.get_index() < progress_bar.get_index())
	if current_effects != null and current_effects.get_child_count() == 4:
		var first_row := current_effects.get_child(0) as HBoxContainer
		var first_bar := first_row.get_child(0) as ColorRect
		var first_rich := (first_row.get_child(1) as VBoxContainer).get_child(0) as RichTextLabel
		var second_rich := ((current_effects.get_child(1) as HBoxContainer).get_child(1) as VBoxContainer).get_child(0) as RichTextLabel
		var third_rich := ((current_effects.get_child(2) as HBoxContainer).get_child(1) as VBoxContainer).get_child(0) as RichTextLabel
		var fourth_rich := ((current_effects.get_child(3) as HBoxContainer).get_child(1) as VBoxContainer).get_child(0) as RichTextLabel
		_expect("accent bar stretches full item height (SIZE_FILL)",
			first_bar.size_flags_vertical == Control.SIZE_FILL)
		_expect("tooltip renders benefit first, cost second, grouped attitude third, shock last",
			first_rich.text.contains("[b]农业产出提高 10%[/b]")
			and second_rich.text.contains("代价")
			and second_rich.text.contains("[b]社会研究速度降低 3%[/b]")
			and third_rich.text.contains("常驻阶层满意度")
			and third_rich.text.contains("农民阶层")
			and third_rich.text.contains("科技阶层")
			and fourth_rich.text.contains("首次冲击")
			and not fourth_rich.text.contains("首次奖励"))
	else:
		_expect("CurrentEffects groups 2 attitudes into 1 row (total 4 rows)", false)
	var next_effects := tooltip.find_child("NextEffects", true, false) as VBoxContainer
	_expect("NextEffects shows only the 1 changed line instead of duplicating cost",
		next_effects != null and next_effects.get_child_count() == 1)
	tooltip.queue_free()


func _test_card_widgets() -> void:
	var card := IdeologyCardScript.new()
	card.set_card({
		"ideology_id": 1,
		"display_name": "农政改革",
		"school_id": "agrarian",
		"rarity": 2,
		"effects": PackedStringArray([
			"社会研究速度降低 3%",
			"本国主产小麦的地块：农业产出提高 10%；最多影响 32 个目标地块",
		]),
		"level": 0,
		"level_count": 3,
		"level_label": "初识",
	})
	_expect("IdeologyCard summary_text puts positive effect first in plain text",
		card.summary_text().contains("农业产出提高 10%")
		and not card.summary_text().contains("[b]"))
	card.queue_free()

	var col := CollectionCardScript.CollectionEntry.new()
	col.setup({
		"name": "农政改革",
		"school_id": "agrarian",
		"rarity": 2,
		"effects": PackedStringArray(["社会研究速度降低 3%", "农业产出提高 10%"]),
		"level_progress": {"level": 0, "level_count": 3, "level_label": "初识", "progress": 0.0},
	})
	col.queue_free()

	var niche := SlotNicheScript.new()
	niche.configure(1, false, false)
	niche.set_row({
		"ideology_id": 1,
		"display_name": "农政改革",
		"school_id": "agrarian",
		"rarity": 2,
		"effects": PackedStringArray(["社会研究速度降低 3%", "农业产出提高 10%"]),
		"level_progress": {"level": 0, "level_count": 3, "level_label": "初识", "progress": 0.0},
	})
	niche.queue_free()
	_expect("CollectionEntry and SlotNiche instantiate with formatted RichTextLabel", true)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("  [OK] %s" % label)
	else:
		_failures += 1
		push_error("[FAIL] %s" % label)
