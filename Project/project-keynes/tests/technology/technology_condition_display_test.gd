extends SceneTree

const Dashboard = preload("res://scripts/ui/components/technology_research_dashboard.gd")
const Catalog = preload("res://scripts/research/development_achievement_catalog.gd")

func _init() -> void:
	var failed := false
	for row in [
		["development.ore_metal_practice_542_180d", 541, ["0.541", "0.542", "累计"]],
		["development.settlement.tier_2_180d", 1, ["最高", "2 级", "连续"]],
		["development.practice.agrarian_share_35_180d", 0, ["35%", "就业"]],
		["development.national_output.100_180d", 99000, ["99 / 100", "连续"]],
		["development.settlements.tier_2_count_2_180d", 1, ["2 级", "座"]],
	]:
		var found := false
		for d in Catalog.definitions():
			if d.signal_id != row[0]:
				continue
			found = true
			var line := Dashboard._development_value_text(null, d, row[1], d.qualifier_threshold, 0, d.duration_days)
			for part in row[2]:
				if not line.contains(part):
					push_error("%s missing %s" % [line, part])
					failed = true
		if not found:
			failed = true
	quit(1 if failed else 0)
