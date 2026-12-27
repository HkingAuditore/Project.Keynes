extends RefCounted

## Read-only arithmetic over the published gear catalog, for the corps screens.
## It mirrors MilitaryCore::gear_effect at full supply; the running simulation
## stays the only authority.

const SLOTS := ["武器", "护甲", "机动"]
const SLOT_REST := ["徒手", "无甲", "步行"]
const Q16 := 65536.0


static func rows(vm: MilitaryViewModel) -> Array:
	return vm.catalog().get("gear", [])


static func row(vm: MilitaryViewModel, index: int) -> Dictionary:
	var all := rows(vm)
	return all[index] if index >= 0 and index < all.size() else {}


static func unlocked(vm: MilitaryViewModel, index: int) -> bool:
	return vm.technology_unlocked(String(row(vm, index).get("tech", "")))


static func good_unlocked(vm: MilitaryViewModel, index: int) -> bool:
	var gear := row(vm, index)
	if not gear.has("good_techs"): return false
	if gear.good_techs.is_empty(): return true
	for tech in gear.good_techs:
		if vm.technology_unlocked(tech): return true
	return false


static func icon(vm: MilitaryViewModel, index: int) -> StringName:
	var id := StringName(String(row(vm, index).get("id", "")))
	return id if IconCatalog.has_icon(id) else &"military.good.melee_arms"


static func title(vm: MilitaryViewModel, index: int) -> String:
	return String(row(vm, index).get("name", row(vm, index).get("id", "—")))


## Attack and defense of the best upgrade the country has researched.
static func stats(vm: MilitaryViewModel, index: int) -> Vector2:
	var gear := row(vm, index)
	var out := Vector2(float(gear.get("attack_q16", 0)), float(gear.get("defense_q16", 0))) / Q16
	for step in gear.get("upgrades", []):
		if vm.technology_unlocked(String(step.get("tech", ""))):
			out = Vector2(float(step.attack_q16), float(step.defense_q16)) / Q16
	return out


static func describe(vm: MilitaryViewModel, index: int) -> String:
	var gear := row(vm, index)
	var value := stats(vm, index)
	if int(gear.get("slot", 0)) == 0:
		return "攻 %s · 防 %s" % [_number(value.x), _number(value.y)]
	var parts := PackedStringArray()
	if value.x != 0.0: parts.append("攻 %+d%%" % roundi(value.x * 100.0))
	if value.y != 0.0: parts.append("防 %+d%%" % roundi(value.y * 100.0))
	if int(gear.get("slot", 0)) == 2:
		parts.append("速度 %s 倍" % _number(float(gear.get("speed_q16", 65536)) / Q16))
	return " · ".join(parts)


static func need_count(heads: int, share_bp: int, gear: Dictionary) -> int:
	if heads <= 0 or share_bp <= 0: return 0
	var per_100 := float(gear.get("per_100", 0))
	if per_100 <= 0.0: return 0
	# per_100 is published in thousandths of a good.
	return maxi(1, floori(heads * (float(share_bp) / 10000.0) * per_100 / 100000.0))


## Attack, defense and speed per man against an unarmed one, plus the goods a
## body of this size needs. `quota` is unit -> heads, `mix` gear -> basis points.
static func preview(vm: MilitaryViewModel, quota: Dictionary, mix: Dictionary) -> Dictionary:
	var heads := 0
	var troop := -1
	for unit in quota:
		heads += int(quota[unit])
		if troop < 0 or int(quota[unit]) > int(quota.get(troop, 0)): troop = unit
	var skill: PackedInt32Array = vm.unit_row(troop).get("proficiency_q16", PackedInt32Array())
	var weapon := Vector2.ZERO
	var added := Vector2.ZERO
	var mobile := 0.0
	var vehicles := 0.0
	var guns := 0.0
	var speed := 0.0
	var need := {}
	for index in mix:
		var gear := row(vm, index)
		var share := float(mix[index]) / 10000.0
		if gear.is_empty() or share <= 0.0: continue
		var complexity := int(gear.get("complexity", 0))
		var learned := float(skill[complexity]) / Q16 if complexity < skill.size() else 1.0
		var value := stats(vm, index)
		if int(gear.slot) == 0:
			weapon.x += share * _learned(value.x - 1.0, learned)
			weapon.y += share * _learned(value.y - 1.0, learned)
			if bool(gear.get("gun", false)): guns += share
		else:
			added.x += share * _learned(value.x, learned)
			added.y += share * _learned(value.y, learned)
			if int(gear.slot) == 2:
				mobile += share
				if bool(gear.get("vehicle", false)): vehicles += share
				var own := float(gear.get("speed_q16", 65536)) / Q16
				speed = own if speed <= 0.0 else minf(speed, own)
		if heads > 0:
			var qty := need_count(heads, int(mix[index]), gear)
			if qty > 0: need[index] = qty
	var pace := speed if mobile >= 0.899 else 1.0
	var short_of_transport := guns >= 0.05 and vehicles < guns
	if short_of_transport: pace *= 0.7
	return {
		"attack": (1.0 + weapon.x) * maxf(0.0, 1.0 + added.x),
		"defense": (1.0 + weapon.y) * maxf(0.0, 1.0 + added.y),
		"speed": pace,
		"short_of_transport": short_of_transport,
		"need": need,
	}


static func _learned(bonus: float, skill: float) -> float:
	return bonus * skill if bonus > 0.0 else bonus


static func _number(value: float) -> String:
	return "%.1f" % value if value < 10.0 else str(roundi(value))
