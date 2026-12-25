extends SceneTree

const StrategySelector := preload("res://scripts/ui/components/colonization_strategy_selector.gd")

var _failures := 0


func _init() -> void:
	_test_transparent_strategies()
	_test_safety_guard_refuses_draining_low_pop_city()
	print("=== population flow strategy: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_transparent_strategies() -> void:
	var quotes := [
		{"source_cell": 10, "family_handle": 1, "eligible": true, "route_days": 8, "total_cost": 500, "source_population": 2000, "max_population": 1500},
		{"source_cell": 11, "family_handle": 2, "eligible": true, "route_days": 3, "total_cost": 900, "source_population": 900, "max_population": 600},
		{"source_cell": 12, "family_handle": 3, "eligible": true, "route_days": 6, "total_cost": 200, "source_population": 1200, "max_population": 800},
	]
	var fastest := StrategySelector.pick_recommended(quotes, StrategySelector.STRATEGY_FASTEST, 100)
	_expect("fastest picks shortest route (cell 11)", bool(fastest.found) and int(fastest.quote.source_cell) == 11)
	_expect("fastest reason cites days", String(fastest.reason).contains("3天到达"))

	var surplus := StrategySelector.pick_recommended(quotes, StrategySelector.STRATEGY_SURPLUS, 100)
	_expect("surplus picks largest safe surplus (cell 10)", bool(surplus.found) and int(surplus.quote.source_cell) == 10)

	var cheapest := StrategySelector.pick_recommended(quotes, StrategySelector.STRATEGY_CHEAPEST, 100)
	_expect("cheapest picks lowest cost (cell 12)", bool(cheapest.found) and int(cheapest.quote.source_cell) == 12)


func _test_safety_guard_refuses_draining_low_pop_city() -> void:
	var quotes := [
		# Even though cell 20 is fastest (1 day), source_population=250 with floor=200 leaves only 50 safe surplus < 100.
		{"source_cell": 20, "family_handle": 1, "eligible": true, "route_days": 1, "total_cost": 50, "source_population": 250, "max_population": 200},
		{"source_cell": 21, "family_handle": 2, "eligible": true, "route_days": 5, "total_cost": 300, "source_population": 800, "max_population": 500},
	]
	var pick := StrategySelector.pick_recommended(quotes, StrategySelector.STRATEGY_FASTEST, 100, 200)
	_expect("safety guard skips low-pop cell 20 and picks cell 21", bool(pick.found) and int(pick.quote.source_cell) == 21)

	# When all candidates violate safety floor, must refuse auto-selection (found == false) with clear reason.
	var blocked := StrategySelector.pick_recommended([quotes[0]], StrategySelector.STRATEGY_FASTEST, 100, 200)
	_expect("all candidates below safety floor refuses auto-pick", not bool(blocked.found) and String(blocked.reason).contains("安全维持人口护栏"))


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: %s" % label)
	else:
		print("PASS: %s" % label)
