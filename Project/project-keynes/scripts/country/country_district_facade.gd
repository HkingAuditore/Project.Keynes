class_name CountryDistrictFacade
extends RefCounted

static func add_command(
	opcode: int,
	handle: int,
	center_cell: int,
	effective_day: int,
	display_name: String = "",
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"cell": center_cell,
		"display_name": display_name,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func remove_command(
	opcode: int,
	handle: int,
	district_id: int,
	effective_day: int,
	center_cell: int = -1,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"cell": center_cell,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func tax_default_command(
	opcode: int,
	handle: int,
	district_id: int,
	kind: int,
	rate_bp: int,
	effective_day: int,
	assessment_mode: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"tax_kind": kind,
		"tax_rate_basis_points": rate_bp,
		"tax_assessment_mode": assessment_mode,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func tax_override_command(
	opcode: int,
	handle: int,
	district_id: int,
	kind: int,
	item_idx: int,
	rate_bp: int,
	effective_day: int,
	assessment_mode: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"tax_kind": kind,
		"tax_item": item_idx,
		"tax_rate_basis_points": rate_bp,
		"tax_assessment_mode": assessment_mode,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func tax_clear_override_command(
	opcode: int,
	handle: int,
	district_id: int,
	kind: int,
	item_idx: int,
	effective_day: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"tax_kind": kind,
		"tax_item": item_idx,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func tax_clear_policy_command(
	opcode: int,
	handle: int,
	district_id: int,
	effective_day: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func move_command(
	opcode: int,
	handle: int,
	district_id: int,
	center_cell: int,
	effective_day: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"cell": center_cell,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func rename_command(
	opcode: int,
	handle: int,
	district_id: int,
	display_name: String,
	effective_day: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"display_name": display_name,
		"effective_day": effective_day,
		"sequence": sequence,
	}


static func tax_clear_default_command(
	opcode: int,
	handle: int,
	district_id: int,
	kind: int,
	effective_day: int,
	sequence: int = 0
) -> Dictionary:
	return {
		"opcode": opcode,
		"target_handle": handle,
		"technology": district_id,
		"tax_kind": kind,
		"effective_day": effective_day,
		"sequence": sequence,
	}
