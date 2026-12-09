extends SceneTree

## A profession is one cohort per cell. It may own buildings or fill employee
## seats, never both. State buildings share the state_office sentinel owner and
## keep soldier as their only employee.


func _init() -> void:
	var owners := {}
	var employees := {}
	var state_owner := ""
	var state_count := 0
	var building_dir := DirAccess.open("res://data/economy/buildings")
	assert(building_dir != null)
	for filename in building_dir.get_files():
		if not filename.ends_with(".tres"):
			continue
		var profile := ResourceLoader.load(
			"res://data/economy/buildings/" + filename) as BuildingProfile
		assert(profile != null, filename)
		var building_id := String(profile.id)
		var owner := String(profile.owner_profession_id)
		assert(not owner.is_empty(), building_id)
		var roles: PackedStringArray = profile.employee_profession_ids
		var slots: PackedInt64Array = profile.employee_slots_per_building
		var wages: PackedStringArray = profile.employee_wage_policy_ids
		assert(roles.size() == slots.size(), building_id)
		assert(wages.is_empty() or wages.size() == roles.size(), building_id)
		var seen := {}
		for index in roles.size():
			var profession := String(roles[index])
			assert(not seen.has(profession),
				"%s repeats employee %s" % [building_id, profession])
			seen[profession] = true
			assert(profession != owner,
				"%s owner %s is also an employee" % [building_id, owner])
			assert(int(slots[index]) > 0, building_id)
			if not employees.has(profession):
				employees[profession] = building_id
		if not owners.has(owner):
			owners[owner] = building_id
		if String(profile.building_kind) == "state":
			state_count += 1
			assert(owner == "state_office", building_id)
			assert(roles == PackedStringArray(["soldier"]), building_id)
			assert(wages == PackedStringArray(["state_payroll"]), building_id)
			if state_owner.is_empty():
				state_owner = owner
			else:
				assert(state_owner == owner, building_id)
	assert(state_count == 17)
	for profession in owners:
		assert(not employees.has(profession),
			"%s owns %s and works at %s" % [
				profession, owners[profession], employees.get(profession, "")])
	var office := ResourceLoader.load(
		"res://data/economy/professions/state_office.tres") as ProfessionProfile
	assert(office != null)
	assert(String(office.id) == "state_office")
	assert(office.state_service_only)
	assert(office.state_supplied_need_ids.is_empty())
	var soldier := ResourceLoader.load(
		"res://data/economy/professions/soldier.tres") as ProfessionProfile
	assert(soldier != null and soldier.state_service_only)
	assert(not owners.has("soldier"))
	assert(employees.get("soldier", "") != "")
	print("building_role_exclusivity_test: PASS")
	quit()
