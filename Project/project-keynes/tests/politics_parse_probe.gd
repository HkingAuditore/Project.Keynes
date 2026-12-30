extends SceneTree

## Parse probe for the new politics scripts. It compiles the scripts and their
## preloaded dependencies (not the whole game scene, which needs imported art).

const StratumRebellionContentScript = preload(
	"res://scripts/politics/stratum_rebellion_content.gd")


func _init() -> void:
	var def = StratumRebellionContentScript.build(
		1, "农户", "测试城", [0], {0: PackedInt32Array([40000, 25536])}, [50])
	var soldier = StratumRebellionContentScript.build(
		1, "军士", "测试城", [0], {0: PackedInt32Array([40000, 25536])}, [50],
		"soldier")
	var merchant = StratumRebellionContentScript.build(
		1, "商人", "测试城", [0], {0: PackedInt32Array([40000, 25536])}, [50],
		"merchant")
	# Check that profession-specific copy and the localized inputs survive
	# construction. The merchant's current grievance is trade tax and tolls.
	var ok := true
	for event in [def, soldier, merchant]:
		if event == null or event.options.size() != 1 or "测试城" not in event.body_text \
				or event.options[0].outcomes[0].probability_q16 != 40000:
			print("[FAIL] invalid unrest event or success probability")
			ok = false
		var ok_outcome = event.options[0].outcomes[0]
		var fail_outcome = event.options[0].outcomes[1]
		if ok_outcome.effect_descriptions.is_empty() or fail_outcome.effect_descriptions.is_empty() \
				or ok_outcome.costly or not fail_outcome.costly \
				or "0.5%" not in "；".join(ok_outcome.effect_descriptions) \
				or "0.5%" not in event.options[0].tooltip_hint \
				or "失败不扣国库" not in event.options[0].tooltip_hint:
			print("[FAIL] invalid unrest outcome descriptions, costly flag, or tooltip")
			ok = false
	for pair in [[def, ["农户", "税负"]], [soldier, ["军士", "营中", "欠饷"]],
			[merchant, ["商人", "商会", "商税", "通行规费"]]]:
		for term in pair[1]:
			if pair[0] == null or term not in pair[0].body_text:
				print("[FAIL] missing unrest text ", term)
				ok = false
	print("politics parse: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
