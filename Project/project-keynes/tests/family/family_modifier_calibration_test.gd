extends SceneTree
## Signed basis points by command, stat and prestige tier.
const EXPECTED := {
	"birth_plenty": [[0, "economy.city.birth_factor", [600, 1200, 1800, 2500, 3200]]],
	"birth_decline": [[0, "economy.city.birth_factor", [-600, -1200, -1800, -2500, -3200]]],
	"production_boost": [[0, "economy.city.output_factor", [300, 600, 900, 1300, 1800]]],
	"hedonism": [[0, "economy.city.need.luxury.consumption_factor", [800, 1600, 2400, 3200, 4000]], [0, "economy.city.output_factor", [-300, -600, -900, -1200, -1500]]],
	"afforestation": [[0, "economy.city.resource.timber.regen_factor", [1500, 3000, 4500, 6000, 8000]]],
	"corn_expert": [[0, "economy.city.good.grain.output_factor", [1500, 3000, 4500, 6000, 8000]]],
	"hardship": [[0, "economy.city.need.luxury.consumption_factor", [-1200, -2200, -3200, -4200, -5000]], [0, "economy.city.need.status_goods.consumption_factor", [-1200, -2200, -3200, -4200, -5000]]],
	"rain_farming": [[0, "economy.city.building.agriculture_output_factor", [1500, 2500, 3500, 5000, 7000]]],
	"heat_stress": [[0, "economy.city.birth_factor", [1200, 2200, 3200, 4200, 5500]]],
	"valley_farm": [[0, "economy.city.building.agriculture_output_factor", [1000, 1800, 2600, 3400, 4500]]],
	"tide_living": [[0, "economy.city.good.fish.output_factor", [900, 1800, 2700, 3600, 4800]], [1, "economy.city.trade_output_factor", [300, 600, 900, 1200, 1600]]],
	"mountain_vein": [[0, "economy.city.building.extractive_output_factor", [1000, 1800, 2600, 3400, 4500]]],
	"drought_stores": [[0, "economy.city.need.staple_food.consumption_factor", [-1000, -1800, -2600, -3400, -4500]]],
	"many_resources": [[0, "economy.city.output_factor", [150, 225, 300, 400, 500]]],
	"industry_cluster": [[0, "economy.city.building.manufacturing_output_factor", [800, 1300, 1800, 2400, 3200]]],
	"thrift_output": [[0, "economy.city.building.manufacturing_output_factor", [600, 1200, 1800, 2500, 3200]]],
	"market_boom": [[0, "economy.city.trade_output_factor", [800, 1300, 1800, 2400, 3200]]],
	"ancestral_precept": [[0, "economy.city.output_factor", [800, 1100, 1400, 1800, 2400]]],
	"knowledge_spread": [[0, "economy.city.building.knowledge_output_factor", [1000, 1400, 1800, 2400, 3200]]],
	"shared_water": [[0, "economy.city.building.agriculture_output_factor", [700, 1100, 1500, 2000, 2600]]],
	"branch_network": [[0, "economy.city.trade_output_factor", [700, 1000, 1400, 1900, 2600]]],
	"overfish": [[0, "economy.city.building.extractive_output_factor", [1200, 2200, 3200, 4400, 5800]], [1, "economy.city.resource.regen_factor", [-600, -1100, -1600, -2200, -2900]]],
	"many_trades": [[0, "economy.city.output_factor", [500, 800, 1200, 1600, 2200]]],
	"city_chain": [[0, "economy.city.output_factor", [1000, 1600, 2200, 3000, 4000]]],
	"trade_nation": [[0, "country.trade.capacity_factor", [200, 300, 450, 600, 800]]],
	"century_shop": [[0, "economy.city.output_factor", [150, 200, 250, 300, 400]]],
}
func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var ext := DCWorldExt.new()
	var facade := ModifierFacade.new()
	if not facade.configure(ext, 256).get("ok", false):
		quit(1)
		return
	var triggers := {}
	for trigger in preload("res://scripts/trigger/trigger_catalog.gd")._family_buff_definitions():
		triggers[String(trigger.key)] = trigger
	var checked := 0
	var failed := 0
	var seen := {}
	for effect in FamilyEffectCatalog.load_default().effects:
		var key := String(effect.key)
		if not EXPECTED.has(key): continue
		seen[key] = true
		for tier in range(1, 6):
			var commands: Array = effect.commands
			var strength := int(effect.magnitude_by_prestige_q16[tier])
			if not effect.trigger_definition_keys_by_tier.is_empty():
				var trigger: Resource = triggers[String(effect.trigger_definition_keys_by_tier[tier])]
				commands = trigger.effects
				strength = int(commands[0].value)
			for row: Array in EXPECTED[key]:
				checked += 1
				var cmd: Resource = commands[row[0]]
				var domain := int(cmd.domain)
				var scope := 2 if domain == 1 else 1
				var entity := checked if scope == 2 else 0
				var group := checked if scope == 1 else 0
				facade.queue_apply(cmd.definition_key, {"domain":domain, "scope":scope,
					"entity_handle":entity, "group_handle":group}, {"type":1,"id":checked},
					120, 1, 1, 190, strength)
				ext.run_modifier_daily(1)
				var bp := (float(ext.evaluate_modifier_stat(domain, entity, group, row[1], 1.0)) - 1.0) * 10000.0
				# Legacy drought triggers are quantized independently (up to 1.23 bp).
				var tolerance := 1.3 if key == "drought_stores" else 0.25
				if absf(bp - row[2][tier - 1]) > tolerance or cmd.command_key != cmd.definition_key:
					print(key, " tier ", tier, " ", row[1], " expected ", row[2][tier - 1], " actual ", bp)
					failed += 1
	print("[family_calibration] effects=", seen.size(), " checked=", checked, " failed=", failed)
	quit(0 if failed == 0 and seen.size() == EXPECTED.size() and checked == 150 else 1)
