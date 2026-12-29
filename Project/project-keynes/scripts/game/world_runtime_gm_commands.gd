extends RefCounted

## Stateless validation and per-call command assembly; host owns admission and sequence.
const HostValueHelpers = preload("res://scripts/game/world_runtime_host_values.gd")
const GmSandbox = preload("res://scripts/game/world_runtime_gm_sandbox.gd")
const GM_SPEED_PRESETS: Array[float] = [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]
const GM_CASH_SCALE: int = 10000
const GM_GOODS_SCALE: int = 1000
const GM_MAX_ERA: int = 10
const GM_MAX_SETTLEMENT_TIER: int = 7
const GM_EXPANSION_CELLS_PER_COUNTRY: int = 6
const GM_BUILDING_TARGET_COUNT: int = 5
const GM_BUILDING_TYPES_PER_CELL: int = 24
const GM_MAX_BUILDING_COMMANDS: int = 3000
const GM_PROSPER_PENDING_META: StringName = &"_gm_pending_prosper"
const GM_QUEUE_FULL_CODES: PackedStringArray = [
	"country_worker_command_queue_capacity_exceeded",
	"economy_pod_command_queue_full",
	"command_queue_capacity_exceeded",
	"country_shadow_command_mirror_failed",
	"era_command_queue_full",
	"economy_command_queue_full",
]

# Public entry points for split adapters. Keeping the implementation helpers
# private avoids exposing their internal naming while allowing a preloaded
# GDScript resource to dispatch these calls reliably at runtime.
func command_specs(technologies: PackedStringArray = PackedStringArray(),
		goods: PackedStringArray = PackedStringArray(),
		buildings: PackedStringArray = PackedStringArray()) -> Array:
	return _gm_command_specs(technologies, goods, buildings)

func validate_args(spec: Dictionary, raw_args: Dictionary) -> Dictionary:
	return _gm_validate_args(spec, raw_args)

func convert_arg(value, spec: Dictionary) -> Dictionary:
	return _gm_convert_arg(value, spec)

func scaled_positive(value, scale: int) -> int:
	return _gm_scaled_positive(value, scale)

func execute_country_command(command_id: String, args: Dictionary,
		effective_day: int, sequence: int, generator: Object,
		selected_country: Callable, resolve_cell: Callable,
		player_country: Callable = Callable()) -> Dictionary:
	return _gm_execute_country_command(command_id, args, effective_day, sequence,
		generator, selected_country, resolve_cell, player_country)

func execute_economy_command(command_id: String, args: Dictionary,
		effective_day: int, sequence: int, generator: Object,
		resolve_country: Callable, resolve_start: Callable, resolve_cell: Callable,
		host: Object = null) -> Dictionary:
	return _gm_execute_economy_command(command_id, args, effective_day, sequence,
		generator, resolve_country, resolve_start, resolve_cell, host)

static func _gm_command_specs(technologies: PackedStringArray = PackedStringArray(),
		goods: PackedStringArray = PackedStringArray(),
		buildings: PackedStringArray = PackedStringArray()) -> Array:
	return [
		{"id": "diagnostics.dump_atlas_river_probe", "label": "Export Atlas river probe", "category": "diagnostics", "destructive": false, "args": []},
		{"id": "time.pause", "label": "暂停/继续模拟", "category": "时间", "destructive": false,
			"args": [{"name": "state", "type": "enum", "required": false,
				"default": "toggle", "choices": PackedStringArray(["toggle", "on", "off"])}]},
		{"id": "time.speed", "label": "设置模拟速度", "category": "时间", "destructive": false,
			"args": [{"name": "value", "type": "float", "required": true,
				"choices": PackedFloat32Array(GM_SPEED_PRESETS)}]},
		{"id": "country.rename", "label": "重命名国家", "category": "国家", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_arg("name", "string", true), _gm_day_arg()]},
		{"id": "country.grant_technology", "label": "授予科技", "category": "国家", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_choice_arg("technology_id", technologies), _gm_day_arg()]},
		{"id": "country.reveal_all_technologies", "label": "揭示全部未来科技", "category": "国家", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_day_arg()]},
		{"id": "country.transfer_territory", "label": "转移领土", "category": "国家", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_arg("country_handle", "int", true), _gm_day_arg()]},
		{"id": "economy.add_stock", "label": "增加所属市场库存", "category": "经济", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_choice_arg("good_id", goods), _gm_positive_arg("quantity"), _gm_day_arg()]},
		{"id": "economy.mint_to_cohort", "label": "向阶层铸币", "category": "经济", "destructive": true,
			"args": [_gm_arg("cohort_handle", "int", true), _gm_positive_arg("amount"), _gm_day_arg()]},
		{"id": "economy.mint_to_treasury", "label": "刷钱到玩家国库", "category": "经济", "destructive": true,
			"args": [_gm_positive_arg("amount"), _gm_day_arg()]},
		{"id": "economy.burn_from_cohort", "label": "从阶层销毁货币", "category": "经济", "destructive": true,
			"args": [_gm_arg("cohort_handle", "int", true), _gm_positive_arg("amount"), _gm_day_arg()]},
		{"id": "economy.add_population", "label": "增加阶层人口", "category": "经济", "destructive": true,
			"args": [_gm_arg("cohort_handle", "int", true), _gm_positive_arg("amount", "int"), _gm_day_arg()]},
		{"id": "economy.build", "label": "建造建筑", "category": "经济", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_choice_arg("building_id", buildings),
				_gm_positive_arg("count", "int"), _gm_arg("owner_handle", "int", true), _gm_day_arg()]},
		{"id": "economy.demolish", "label": "拆除建筑", "category": "经济", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_choice_arg("building_id", buildings),
				_gm_positive_arg("count", "int"), _gm_arg("owner_handle", "int", true), _gm_day_arg()]},
		{"id": "country.set_era", "label": "切换国家时代（含前置科技）", "category": "国家", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false),
				{"name": "era", "type": "int", "required": true, "min": 0, "max": GM_MAX_ERA},
				{"name": "include_current_era", "type": "enum", "required": false,
					"default": "false", "choices": PackedStringArray(["false", "true"])},
				_gm_day_arg()]},
		{"id": "economy.treasury_cash", "label": "修改国库资金", "category": "财政", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_arg("amount", "float", true),
				{"name": "mode", "type": "enum", "required": false,
					"default": "delta", "choices": PackedStringArray(["delta", "set"])},
				_gm_day_arg()]},
		{"id": "economy.treasury_good", "label": "修改国库物资", "category": "物资", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_choice_arg("good_id", goods),
				_gm_arg("quantity", "float", true),
				{"name": "mode", "type": "enum", "required": false,
					"default": "delta", "choices": PackedStringArray(["delta", "set"])},
				_gm_day_arg()]},
		{"id": "economy.fill_era_procurement", "label": "补齐时代晋升收购物资", "category": "物资", "destructive": true,
			"args": [_gm_arg("country_handle", "int", false), _gm_day_arg()]},
		{"id": "economy.market_stock", "label": "修改所属市场库存", "category": "物资", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_choice_arg("good_id", goods),
				_gm_arg("quantity", "float", true),
				{"name": "mode", "type": "enum", "required": false,
					"default": "delta", "choices": PackedStringArray(["delta", "set"])},
				_gm_day_arg()]},
		{"id": "economy.set_settlement_tier", "label": "设置城市规模档位", "category": "城市", "destructive": true,
			"args": [_gm_arg("cell", "int", false),
				{"name": "tier", "type": "int", "required": true, "min": 0, "max": GM_MAX_SETTLEMENT_TIER},
				_gm_day_arg()]},
		{"id": "economy.set_cell_population", "label": "修改地块人口", "category": "城市", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_arg("amount", "int", true),
				{"name": "mode", "type": "enum", "required": false,
					"default": "set", "choices": PackedStringArray(["set", "delta"])},
				_gm_day_arg()]},
		{"id": "economy.prosper_all_countries", "label": "一键繁荣所有国家", "category": "世界", "destructive": true,
			"args": [{"name": "target_era", "type": "int", "required": false,
				"default": 6, "min": 0, "max": GM_MAX_ERA},
				{"name": "era_spread", "type": "int", "required": false,
				"default": 2, "min": 0, "max": GM_MAX_ERA},
				{"name": "target_population", "type": "int", "required": false,
				"default": 3000, "min": 0, "max": 1000000},
				{"name": "population_spread", "type": "int", "required": false,
				"default": 1500, "min": 0, "max": 1000000}]},
		{"id": "economy.adjust_building", "label": "修改当地建筑", "category": "城市", "destructive": true,
			"args": [_gm_arg("cell", "int", false), _gm_choice_arg("building_id", buildings),
				_gm_arg("count", "int", true),
				{"name": "mode", "type": "enum", "required": false,
					"default": "delta", "choices": PackedStringArray(["delta", "set"])},
				_gm_day_arg()]},
	]


static func _gm_validate_args(spec: Dictionary, raw_args: Dictionary) -> Dictionary:
	var parsed := {}
	for raw_spec in spec.get("args", []):
		var arg: Dictionary = raw_spec
		var name := String(arg.get("name", ""))
		var has_value := raw_args.has(name)
		if not has_value and arg.has("default"):
			parsed[name] = arg.default
			continue
		if not has_value:
			if bool(arg.get("required", false)):
				return _gm_error("missing_argument", "缺少参数：%s" % name)
			continue
		var converted := _gm_convert_arg(raw_args[name], arg)
		if not bool(converted.get("ok", false)):
			return _gm_error("invalid_argument", "参数 %s：%s" % [name, converted.get("message", "格式错误")])
		parsed[name] = converted.value
	for key in raw_args.keys():
		var known := false
		for raw_spec in spec.get("args", []):
			if String((raw_spec as Dictionary).get("name", "")) == String(key):
				known = true
				break
		if not known:
			return _gm_error("unknown_argument", "未知参数：%s" % String(key))
	return {"ok": true, "args": parsed}


static func _gm_convert_arg(value, spec: Dictionary) -> Dictionary:
	var type := String(spec.get("type", "string"))
	var converted = value
	if type == "int":
		var text := str(value)
		if not text.is_valid_int():
			return {"ok": false, "message": "必须是整数"}
		converted = text.to_int()
	elif type == "float":
		var text := str(value)
		if not text.is_valid_float():
			return {"ok": false, "message": "必须是数字"}
		converted = text.to_float()
		if not is_finite(float(converted)):
			return {"ok": false, "message": "必须是有限数字"}
	else:
		converted = String(value)
	if spec.has("min") and float(converted) < float(spec.min):
		return {"ok": false, "message": "不能小于 %s" % str(spec.min)}
	if spec.has("max") and float(converted) > float(spec.max):
		return {"ok": false, "message": "不能大于 %s" % str(spec.max)}
	var choices: Array = Array(spec.get("choices", []))
	if not choices.is_empty():
		var found := false
		for choice in choices:
			if str(choice) == str(converted):
				converted = choice
				found = true
				break
		if not found:
			var labels := PackedStringArray()
			for choice in choices:
				labels.append(str(choice))
			return {"ok": false, "message": "可选值：%s" % ", ".join(labels)}
	return {"ok": true, "value": converted}


static func _gm_scaled_positive(value, scale: int) -> int:
	var scaled := float(value) * float(scale)
	if not is_finite(scaled) or scaled > 9.22e18:
		return -1
	return int(round(scaled))


static func _gm_scaled_signed(value, scale: int) -> Dictionary:
	var scaled := float(value) * float(scale)
	if not is_finite(scaled) or absf(scaled) > 9.0e18:
		return {"ok": false, "value": 0}
	return {"ok": true, "value": int(round(scaled))}


static func _gm_execute_country_command(command_id: String, args: Dictionary,
		effective_day: int, sequence: int, _generator: Object,
		selected_country: Callable, resolve_cell: Callable,
		player_country: Callable = Callable()) -> Dictionary:
	var facade = _generator.get_country_facade() if _generator.has_method("get_country_facade") else null
	if facade == null:
		return {"ok": false, "reason": "country_facade_unavailable"}
	var scheduled := args.has("day")
	if command_id == "country.set_era":
		var era_handle := int(args.get("country_handle", 0))
		if era_handle == 0 and selected_country.is_valid():
			era_handle = int(selected_country.call())
		if era_handle == 0 and player_country.is_valid():
			era_handle = int(player_country.call())
		var include_curr := String(args.get("include_current_era", "false")) == "true"
		return GmSandbox.execute_set_era(
			facade, era_handle, int(args.era), include_curr, effective_day, sequence, scheduled)
	var handle := int(args.get("country_handle", int(selected_country.call())))
	match command_id:
		"country.rename":
			return facade.rename_country(handle, String(args.name), effective_day, sequence, scheduled)
		"country.grant_technology":
			return facade.grant_technology(handle, StringName(args.technology_id), effective_day, sequence, scheduled)
		"country.reveal_all_technologies":
			return facade.reveal_all_technologies(handle, effective_day, sequence, scheduled)
		"country.transfer_territory":
			return facade.transfer_territory(int(resolve_cell.call(args)), handle, effective_day, sequence, scheduled)
	return {"ok": false, "reason": "unsupported_country_command"}


static func _gm_execute_economy_command(command_id: String, args: Dictionary,
		effective_day: int, sequence: int, _generator: Object,
		resolve_country: Callable, resolve_start: Callable, resolve_cell: Callable,
		host: Object = null) -> Dictionary:
	var facade = _generator.get_economy_facade() if _generator.has_method("get_economy_facade") else null
	if facade == null:
		return {"ok": false, "reason": "economy_facade_unavailable"}
	match command_id:
		"economy.mint_to_treasury":
			var minted := _gm_scaled_positive(args.amount, GM_CASH_SCALE)
			var handle := int(resolve_country.call())
			var cell := int(resolve_start.call())
			if minted <= 0 or handle == 0 or cell < 0:
				return {"ok": false, "reason": "player_treasury_unavailable"}
			return facade.mint_to_treasury(handle, cell, minted, effective_day, sequence)
		"economy.treasury_cash":
			var mode := String(args.get("mode", "delta"))
			var scaled := _gm_scaled_signed(args.amount, GM_CASH_SCALE)
			if not bool(scaled.ok) or (mode == "set" and int(scaled.value) < 0):
				return {"ok": false, "reason": "gm_treasury_cash_amount_invalid"}
			var handle := int(args.get("country_handle", int(resolve_country.call())))
			if handle == 0:
				return {"ok": false, "reason": "country_treasury_unavailable"}
			return facade.gm_treasury_cash(handle, int(scaled.value), mode, effective_day, sequence)
		"economy.treasury_good":
			var mode := String(args.get("mode", "delta"))
			var scaled := _gm_scaled_signed(args.quantity, GM_GOODS_SCALE)
			if not bool(scaled.ok) or (mode == "set" and int(scaled.value) < 0):
				return {"ok": false, "reason": "gm_treasury_good_quantity_invalid"}
			var handle := int(args.get("country_handle", int(resolve_country.call())))
			if handle == 0:
				return {"ok": false, "reason": "country_treasury_unavailable"}
			return facade.gm_treasury_good(handle, StringName(args.good_id),
				int(scaled.value), mode, effective_day, sequence)
		"economy.fill_era_procurement":
			var handle := int(args.get("country_handle", int(resolve_country.call())))
			if handle == 0 or host == null:
				return {"ok": false, "reason": "country_treasury_unavailable"}
			return GmSandbox.execute_fill_era_procurement(host, handle, effective_day, sequence)
		"economy.market_stock":
			var mode := String(args.get("mode", "delta"))
			var scaled := _gm_scaled_signed(args.quantity, GM_GOODS_SCALE)
			if not bool(scaled.ok) or (mode == "set" and int(scaled.value) < 0):
				return {"ok": false, "reason": "gm_market_stock_quantity_invalid"}
			var cell := int(resolve_cell.call(args))
			if cell < 0:
				return {"ok": false, "reason": "no_cell_selected"}
			return facade.gm_market_stock(cell, StringName(args.good_id),
				int(scaled.value), mode, effective_day, sequence)
		"economy.set_settlement_tier":
			var cell := int(resolve_cell.call(args))
			if cell < 0:
				return {"ok": false, "reason": "no_cell_selected"}
			return facade.gm_set_settlement_tier(cell, int(args.tier), effective_day, sequence)
		"economy.set_cell_population":
			var mode := String(args.get("mode", "set"))
			var amount := int(args.amount)
			if mode == "set" and amount < 0:
				return {"ok": false, "reason": "gm_cell_population_negative"}
			var cell := int(resolve_cell.call(args))
			if cell < 0:
				return {"ok": false, "reason": "no_cell_selected"}
			return facade.gm_set_cell_population(cell, amount, mode, effective_day, sequence)
		"economy.adjust_building":
			var mode := String(args.get("mode", "delta"))
			var count := int(args.count)
			if mode == "set" and count < 0:
				return {"ok": false, "reason": "gm_building_count_negative"}
			var cell := int(resolve_cell.call(args))
			if cell < 0:
				return {"ok": false, "reason": "no_cell_selected"}
			return facade.gm_adjust_building(cell, StringName(args.building_id),
				count, mode, effective_day, sequence)
		"economy.add_stock":
			var quantity := _gm_scaled_positive(args.quantity, GM_GOODS_SCALE)
			if quantity <= 0:
				return {"ok": false, "reason": "scaled_quantity_zero"}
			return facade.add_stock(int(resolve_cell.call(args)), StringName(args.good_id),
				quantity, effective_day, sequence)
		"economy.mint_to_cohort":
			var minted := _gm_scaled_positive(args.amount, GM_CASH_SCALE)
			if minted <= 0:
				return {"ok": false, "reason": "scaled_amount_zero"}
			return facade.mint_to_cohort(int(args.cohort_handle),
				minted, effective_day, sequence)
		"economy.burn_from_cohort":
			var burned := _gm_scaled_positive(args.amount, GM_CASH_SCALE)
			if burned <= 0:
				return {"ok": false, "reason": "scaled_amount_zero"}
			return facade.burn_from_cohort(int(args.cohort_handle),
				burned, effective_day, sequence)
		"economy.add_population":
			return facade.add_population(int(args.cohort_handle), int(args.amount), effective_day, sequence)
		"economy.build":
			return facade.build(int(resolve_cell.call(args)), StringName(args.building_id), int(args.count),
				int(args.owner_handle), effective_day, sequence)
		"economy.demolish":
			return facade.demolish(int(resolve_cell.call(args)), StringName(args.building_id), int(args.count),
				int(args.owner_handle), effective_day, sequence)
	return {"ok": false, "reason": "unsupported_economy_command"}


static func _gm_result_reason(result: Dictionary, fallback: String = "rejected") -> String:
	var reason := String(result.get("reason", ""))
	if not reason.is_empty():
		return reason
	var code := String(result.get("code", ""))
	if not code.is_empty():
		return code
	return fallback


static func _gm_is_queue_full(result: Dictionary) -> bool:
	var reason := String(result.get("reason", ""))
	var code := String(result.get("code", ""))
	var mirror_code := String(result.get("shadow_mirror_code", ""))
	if reason in GM_QUEUE_FULL_CODES or code in GM_QUEUE_FULL_CODES:
		return true
	if result.has("shadow_mirror_ok") and not bool(result.get("shadow_mirror_ok", true)):
		return mirror_code in GM_QUEUE_FULL_CODES
	return false


static func _gm_country_target_era(host, handle: int, target_era: int, era_spread: int) -> int:
	var span := era_spread * 2 + 1
	if span <= 1:
		return clampi(target_era, 0, GM_MAX_ERA)
	var seed := int(host._last_seed)
	var mixed := absi((seed + handle * 1103515245) % span)
	return clampi(target_era - era_spread + mixed, 0, GM_MAX_ERA)


static func _gm_cell_target_population(host, handle: int, cell: int,
		target_population: int, population_spread: int) -> int:
	var span := population_spread * 2 + 1
	if span <= 1:
		return maxi(0, target_population)
	var seed := int(host._last_seed)
	var mixed := absi((seed + handle * 1103515245 + cell * 2654435761) % span)
	return maxi(0, target_population - population_spread + mixed)


static func _gm_prosper_all_countries(host, effective_day: int,
		target_era: int = 6, era_spread: int = 2,
		target_population: int = 3000, population_spread: int = 1500) -> Dictionary:
	var generator = host._generator
	if generator == null or host._current_map == null:
		return {"ok": false, "reason": "world_not_ready"}
	var country = generator.get_country_facade() if generator.has_method("get_country_facade") else null
	var economy = generator.get_economy_facade() if generator.has_method("get_economy_facade") else null
	if country == null or economy == null:
		return {"ok": false, "reason": "facade_unavailable"}

	var handles := {}
	var owner_by_cell := {}
	for source_cell in range(host._current_map.cell_count()):
		var handle: int = int(country.country_handle_for_cell(source_cell)) \
			if country.has_method("country_handle_for_cell") else 0
		if handle != 0:
			handles[handle] = true
			owner_by_cell[source_cell] = handle
	if handles.is_empty():
		return {"ok": false, "reason": "no_countries", "message": "地图上没有可提升的国家。"}

	var handle_list: Array = handles.keys()
	handle_list.sort()
	# The player's country must receive its era command before the bulk queue is
	# occupied by other countries. Keep the remaining countries in deterministic
	# numeric order so the random era spread remains reproducible.
	var player_handle := int(host._player_country_handle)
	if player_handle != 0 and handle_list.has(player_handle):
		handle_list.erase(player_handle)
		handle_list.push_front(player_handle)
	var neighbors: PackedInt32Array = host._current_map.neighbor_indices_packed()
	var plan: Array[Dictionary] = []
	for raw_handle in handle_list:
		var handle := int(raw_handle)
		var snapshot: Dictionary = country.snapshot(handle)
		var territory: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
		var cells: Array[int] = []
		for cell_value in territory:
			cells.append(int(cell_value))
		var frontier: Array[int] = []
		for territory_cell in cells:
			var base: int = int(territory_cell) * 6
			for direction in range(6):
				var neighbor := int(neighbors[base + direction]) if base + direction < neighbors.size() else -1
				if neighbor < 0 or neighbor >= host._current_map.cell_count() \
					or owner_by_cell.has(neighbor) or neighbor in frontier:
					continue
				if neighbor < host._current_map.is_water_arr.size() \
					and host._current_map.is_water_arr[neighbor] != 0:
					continue
				frontier.append(neighbor)
				owner_by_cell[neighbor] = handle
				if frontier.size() >= GM_EXPANSION_CELLS_PER_COUNTRY:
					break
			if frontier.size() >= GM_EXPANSION_CELLS_PER_COUNTRY:
				break
		plan.append({
			"handle": handle,
			"era_target": _gm_country_target_era(host, handle, target_era, era_spread),
			"population_target": target_population,
			"population_spread": population_spread,
			"cells": cells,
			"frontier": frontier,
			"prepared_expansion": {},
			"expansion_cursor": 0,
			"era_done": false,
			"regime_done": false,
			"cell_cursor": 0,
			"building_cursor": 0,
		})

	var state := {
		"plan": plan,
		"country_cursor": 0,
		"countries_done": 0,
		"total_countries": plan.size(),
		"cells_done": 0,
		"expansion_done": 0,
		"building_commands": 0,
		"target_era": target_era,
		"era_spread": era_spread,
		"target_population": target_population,
		"population_spread": population_spread,
		"regime_deadline_day": effective_day + 30,
		"failures": [] as Array[String],
		"last_pumped_day": -1,
	}
	host.set_meta(&"_gm_prosper_auto_rewards", effective_day + 365)
	return _gm_pump_prosper_state(host, state, effective_day)


static func pump_pending_prosper(host) -> Dictionary:
	if host == null or not host.has_meta(GM_PROSPER_PENDING_META):
		return {}
	if host._runtime_worker_fault_paused:
		return {}
	var commit_day := int(host._runtime_commit_day) if host._native_environment_active \
		else (int(host._world_clock.day_index()) if host._world_clock != null else -1)
	if commit_day < 0:
		return {}
	var state: Dictionary = host.get_meta(GM_PROSPER_PENDING_META)
	_auto_resolve_gm_era_reward(host, commit_day)
	# Capacity rejections can happen before a day commits. Retry the saved
	# cursor on the next publication tick instead of waiting for another day.
	var next_day := commit_day + 1
	return _gm_pump_prosper_state(host, state, next_day)


static func auto_resolve_gm_era_reward(host, commit_day: int) -> void:
	_auto_resolve_gm_era_reward(host, commit_day)


## GM 晋升自动完成时代奖励选择，避免玩家被奖励弹窗锁住。
static func _auto_resolve_gm_era_reward(host, commit_day: int) -> void:
	if host == null or not host.has_meta(&"_gm_prosper_auto_rewards"):
		return
	var until_day := int(host.get_meta(&"_gm_prosper_auto_rewards", -1))
	if until_day >= 0 and commit_day > until_day:
		host.remove_meta(&"_gm_prosper_auto_rewards")
		return
	var generator = host._generator
	var country = generator.get_country_facade() if generator != null \
		and generator.has_method("get_country_facade") else null
	if country == null or not country.has_method("era_reward_offer"):
		return
	var offer: Dictionary = country.era_reward_offer()
	if String(offer.get("status", "NONE")) != "OPEN":
		return
	var generation := int(offer.get("offer_generation", 0))
	if generation <= 0:
		return
	var result: Dictionary = country.choose_era_reward(generation, 0,
		maxi(0, commit_day + 1), host._gm_sequence)
	if bool(result.get("ok", false)):
		host._gm_sequence += 1
		print("[gm-prosper] 已自动选择时代奖励，跳过选择界面。generation=%d" % generation)


static func _gm_exploration_era_index(country) -> int:
	if country == null or not country.has_method("native_catalog"):
		return -1
	var catalog: Dictionary = country.native_catalog()
	var era_order: PackedStringArray = catalog.get("technology_era_ids_ordered", PackedStringArray())
	return era_order.find("exploration")


static func _gm_try_apply_prosper_regime(host, country, entry: Dictionary,
		effective_day: int, regime_deadline_day: int, exploration_era_idx: int,
		failures: Array) -> String:
	## Returns: "done", "waiting", or "capacity".
	if bool(entry.get("regime_done", false)):
		return "done"
	if not bool(entry.get("era_done", false)):
		return "done"
	var handle := int(entry.get("handle", 0))
	var era_target := int(entry.get("era_target", 0))
	var snap: Dictionary = country.snapshot(handle)
	if not bool(snap.get("ok", false)):
		return "waiting"
	var politics: Dictionary = snap.get("politics", {})
	var active_keys: PackedStringArray = politics.get("active_regime_keys", PackedStringArray())
	var completed: PackedStringArray = snap.get("technology_ids", PackedStringArray())
	var targets := [
		{"law": &"free_market", "tech": "tech.private_building_rights"},
		{"law": &"non_intervention", "tech": "tech.private_investment_charter"},
		{"law": &"free_movement", "tech": "tech.free_migration_charter"},
	]
	var pending_any := false
	for item in targets:
		var law_key := String(item["law"])
		if active_keys.has(law_key):
			continue
		if not completed.has(String(item["tech"])):
			if exploration_era_idx >= 0 and era_target < exploration_era_idx:
				continue
			pending_any = true
			continue
		var regime_result: Dictionary = country.set_political_regime(handle,
			item["law"], effective_day, host._gm_sequence)
		if _gm_is_queue_full(regime_result):
			return "capacity"
		host._gm_sequence += 1
		if not bool(regime_result.get("ok", false)):
			failures.append("国家 %d 法律(%s)：%s" % [handle, law_key,
				_gm_result_reason(regime_result, "rejected")])
	if pending_any:
		if regime_deadline_day >= 0 and effective_day > regime_deadline_day:
			entry["regime_done"] = true
			failures.append("国家 %d 法律：political_regime_locked" % handle)
			return "done"
		return "waiting"
	entry["regime_done"] = true
	return "done"


static func _gm_pump_prosper_state(host, state: Dictionary, effective_day: int) -> Dictionary:
	var generator = host._generator
	if generator == null or host._current_map == null:
		return {"ok": false, "reason": "world_not_ready"}
	var country = generator.get_country_facade() if generator.has_method("get_country_facade") else null
	var economy = generator.get_economy_facade() if generator.has_method("get_economy_facade") else null
	if country == null or economy == null:
		return {"ok": false, "reason": "facade_unavailable"}

	var plan: Array = state.get("plan", [])
	var country_cursor := int(state.get("country_cursor", 0))
	var countries_done := int(state.get("countries_done", 0))
	var total_countries := int(state.get("total_countries", plan.size()))
	var cells_done := int(state.get("cells_done", 0))
	var expansion_done := int(state.get("expansion_done", 0))
	var building_commands := int(state.get("building_commands", 0))
	var failures: Array = state.get("failures", [])
	var building_ids: PackedStringArray = economy.building_type_ids() \
		if economy.has_method("building_type_ids") else PackedStringArray()
	var building_limit := mini(GM_BUILDING_TYPES_PER_CELL, building_ids.size())
	var exploration_era_idx := _gm_exploration_era_index(country)
	var regime_deadline_day := int(state.get("regime_deadline_day", effective_day + 30))
	var paused_for_capacity := false

	while country_cursor < plan.size() and not paused_for_capacity:
		var entry: Dictionary = plan[country_cursor]
		var handle := int(entry.get("handle", 0))
		var cells: Array = entry.get("cells", [])
		var frontier: Array = entry.get("frontier", [])
		var prepared_expansion: Dictionary = entry.get("prepared_expansion", {})
		var expansion_cursor := int(entry.get("expansion_cursor", 0))
		# Prioritize the country-state commands before territory traffic fills the
		# country queue. This mirrors the working GM era button and guarantees the
		# player's era command is admitted in the same batch.
		if not bool(entry.get("era_done", false)):
			var priority_era := GmSandbox.execute_set_era(country, handle,
				int(entry.get("era_target", int(state.get("target_era", 6)))),
				true, effective_day, host._gm_sequence, false)
			if _gm_is_queue_full(priority_era):
				paused_for_capacity = true
			else:
				var priority_count := maxi(1, int(priority_era.get("granted_count", 1)))
				host._gm_sequence += priority_count
				if bool(priority_era.get("ok", false)):
					entry["era_done"] = true
				else:
					failures.append("国家 %d 时代：%s" % [handle,
						_gm_result_reason(priority_era, "rejected")])
					country_cursor += 1
					continue
		if paused_for_capacity:
			break
		while expansion_cursor < frontier.size():
			var expansion_cell := int(frontier[expansion_cursor])
			if not prepared_expansion.has(str(expansion_cell)):
				var prepare_result: Dictionary = economy.gm_set_settlement_tier(
					expansion_cell, GM_MAX_SETTLEMENT_TIER, effective_day, host._gm_sequence)
				if _gm_is_queue_full(prepare_result):
					paused_for_capacity = true
					break
				host._gm_sequence += 1
				if not bool(prepare_result.get("ok", false)):
					failures.append("地块 %d 城市规模：%s" % [expansion_cell,
						_gm_result_reason(prepare_result, "rejected")])
				prepared_expansion[str(expansion_cell)] = true
			# Country runs before Economy on a simulated day.  A newly claimed
			# empty cell is released by the country stage before the same-day
			# settlement-tier command can create its population.  Give the cell
			# population one full day to exist, then claim it on the following
			# country stage so the ownership survives the empty-territory sweep.
			var transfer_day := effective_day + 1
			var transfer: Dictionary = country.transfer_territory(expansion_cell, handle, transfer_day,
				host._gm_sequence, false)
			if _gm_is_queue_full(transfer):
				paused_for_capacity = true
				break
			host._gm_sequence += 1
			if bool(transfer.get("ok", false)):
				cells.append(expansion_cell)
				expansion_done += 1
			else:
				failures.append("国家 %d 扩张地块 %d：%s" % [
					handle, expansion_cell, _gm_result_reason(transfer, "rejected")])
			expansion_cursor += 1
		entry["expansion_cursor"] = expansion_cursor
		entry["cells"] = cells
		entry["prepared_expansion"] = prepared_expansion
		if paused_for_capacity:
			break

		# GRANT_TECHNOLOGY completes asynchronously via Effect ACK (never on the
		# same day it is queued). Submitting classical_liberalism early would fail
		# with political_regime_locked and abort the entire day's Country batch,
		# discarding both era upgrades and territory transfers. Only submit the
		# regime change once tech.global_exchange is actually completed in snapshot.
		var regime_status := _gm_try_apply_prosper_regime(host, country, entry,
			effective_day, regime_deadline_day, exploration_era_idx, failures)
		if regime_status == "capacity":
			paused_for_capacity = true
			break

		var cell_cursor := int(entry.get("cell_cursor", 0))
		var building_cursor := int(entry.get("building_cursor", 0))
		while cell_cursor < cells.size() and not paused_for_capacity:
			var target_cell := int(cells[cell_cursor])
			var is_expansion_cell := target_cell in frontier
			# Expansion cells are populated today and transferred tomorrow.  Their
			# buildings must wait one more day so construction observes the new
			# country owner instead of the neutral cell from the previous frame.
			var building_day := effective_day + 2 if is_expansion_cell else effective_day
			var building_snapshot: Dictionary = economy.building_cell_snapshot(target_cell) \
				if economy.has_method("building_cell_snapshot") else {}
			var construction_available: PackedByteArray = building_snapshot.get(
				"building_construction_available", PackedByteArray())
			if building_cursor == 0 and not (is_expansion_cell and prepared_expansion.has(str(target_cell))):
				var tier_result: Dictionary = economy.gm_set_settlement_tier(target_cell, GM_MAX_SETTLEMENT_TIER,
					effective_day, host._gm_sequence)
				if _gm_is_queue_full(tier_result):
					paused_for_capacity = true
					break
				host._gm_sequence += 1
				if bool(tier_result.get("ok", false)):
					cells_done += 1
				else:
					failures.append("地块 %d 城市规模：%s" % [target_cell,
						_gm_result_reason(tier_result, "rejected")])
			while building_cursor < building_limit:
				if building_commands >= GM_MAX_BUILDING_COMMANDS:
					building_cursor = building_limit
					break
				if not construction_available.is_empty() and \
					(building_cursor >= construction_available.size() or construction_available[building_cursor] == 0):
					building_cursor += 1
					continue
				var building_result: Dictionary = economy.gm_adjust_building(target_cell,
					StringName(building_ids[building_cursor]), GM_BUILDING_TARGET_COUNT, "set",
					building_day, host._gm_sequence)
				if _gm_is_queue_full(building_result):
					paused_for_capacity = true
					break
				host._gm_sequence += 1
				building_commands += 1
				if not bool(building_result.get("ok", false)):
					failures.append("地块 %d 建筑 %s：%s" % [
						target_cell, String(building_ids[building_cursor]),
						_gm_result_reason(building_result, "rejected")])
				building_cursor += 1
			if paused_for_capacity:
				break
			building_cursor = 0
			cell_cursor += 1
		entry["cell_cursor"] = cell_cursor
		entry["building_cursor"] = building_cursor
		if paused_for_capacity:
			break
		countries_done += 1
		country_cursor += 1

	var waiting_regime := 0
	if not paused_for_capacity:
		for i in range(mini(country_cursor, plan.size())):
			var done_entry: Dictionary = plan[i]
			if bool(done_entry.get("regime_done", false)):
				continue
			var r_status := _gm_try_apply_prosper_regime(host, country, done_entry,
				effective_day, regime_deadline_day, exploration_era_idx, failures)
			if r_status == "capacity":
				paused_for_capacity = true
				waiting_regime += 1
				break
			if r_status == "waiting":
				waiting_regime += 1

	var remaining := maxi(0, plan.size() - country_cursor)
	state["country_cursor"] = country_cursor
	state["countries_done"] = countries_done
	state["cells_done"] = cells_done
	state["expansion_done"] = expansion_done
	state["building_commands"] = building_commands
	state["failures"] = failures
	state["last_pumped_day"] = int(host._runtime_commit_day) if host._native_environment_active \
		else (int(host._world_clock.day_index()) if host._world_clock != null else effective_day - 1)

	if remaining > 0 or waiting_regime > 0:
		host.set_meta(GM_PROSPER_PENDING_META, state)
	elif host.has_meta(GM_PROSPER_PENDING_META):
		host.remove_meta(GM_PROSPER_PENDING_META)

	var result := {
		"ok": failures.is_empty(),
		"countries": countries_done,
		"total_countries": total_countries,
		"queued_remaining": remaining,
		"waiting_regime": waiting_regime,
		"pending": remaining > 0 or waiting_regime > 0,
		"cells": cells_done,
		"expanded_cells": expansion_done,
		"building_commands": building_commands,
		"effective_day": effective_day,
	}
	if remaining > 0:
		result["message"] = "已提交 %d/%d 个国家、扩张 %d 个地块并处理 %d 个地块；受命令队列容量限制，剩余 %d 个国家已加入待提交队列，继续运行游戏后会自动分批提交。" % [
			countries_done, total_countries, expansion_done, cells_done, remaining]
		if not failures.is_empty():
			result["reason"] = "prosperity_partial_failure"
			result["message"] += "（部分命令被拒绝：%s）" % "; ".join(failures)
	elif waiting_regime > 0:
		result["message"] = "已提交 %d 个国家，扩张 %d 个地块，处理 %d 个地块并提交 %d 个建筑命令（%d 个国家等待前置科技完成后切换政体）。" % [
			countries_done, expansion_done, cells_done, building_commands, waiting_regime]
		if not failures.is_empty():
			result["reason"] = "prosperity_partial_failure"
			result["message"] += "（部分命令被拒绝：%s）" % "; ".join(failures)
	elif not failures.is_empty():
		result["reason"] = "prosperity_partial_failure"
		result["message"] = "已提交 %d 个国家、扩张 %d 个地块并处理 %d 个地块，部分命令被拒绝：%s" % [
			countries_done, expansion_done, cells_done, "; ".join(failures)]
	else:
		result["message"] = "已提交 %d 个国家，扩张 %d 个地块，处理 %d 个地块并提交 %d 个建筑命令，将在 %s生效。" % [
			countries_done, expansion_done, cells_done, building_commands, WorldClock.date_text_for_day(effective_day)]
	return result


static func _gm_arg(name: String, type: String, required: bool) -> Dictionary:
	return HostValueHelpers._gm_arg(name, type, required)


static func _gm_choice_arg(name: String, choices) -> Dictionary:
	return HostValueHelpers._gm_choice_arg(name, choices)


static func _gm_positive_arg(name: String, type: String = "float") -> Dictionary:
	return HostValueHelpers._gm_positive_arg(name, type)


static func _gm_day_arg() -> Dictionary:
	return HostValueHelpers._gm_day_arg()


static func _gm_error(code: String, message: String, data: Dictionary = {}) -> Dictionary:
	return HostValueHelpers._gm_error(code, message, data)




static func submit_simulation_command(host, command_id: String, args: Dictionary) -> Dictionary:
	if host._generator == null or host._world_clock == null:
		return host._gm_error("world_not_ready", "世界尚未生成，无法提交该指令。")
	var first_day := int(host._runtime_commit_day) + 1 if host._native_environment_active \
		else int(host._world_clock.day_index()) + 1
	var effective_day := int(args.get("day", first_day))
	if effective_day < 0 or (not host._native_environment_active and effective_day < first_day):
		return host._gm_error("effective_day_invalid", "生效日必须晚于当前游戏日。")
	var sequence = host._gm_sequence
	host._gm_sequence += 2 if command_id == "economy.mint_to_treasury" else 1
	var result: Dictionary
	if command_id == "economy.prosper_all_countries":
		result = _gm_prosper_all_countries(host, effective_day,
			int(args.get("target_era", 6)), int(args.get("era_spread", 2)),
			int(args.get("target_population", 3000)), int(args.get("population_spread", 1500)))
	else:
		if command_id.begins_with("country."):
			result = host._gm_execute_country_command(command_id, args, effective_day, sequence)
		else:
			result = host._gm_execute_economy_command(command_id, args, effective_day, sequence)
	if not bool(result.get("ok", false)):
		var msg := String(result.get("message", ""))
		var reason := _gm_result_reason(result, "")
		if msg.is_empty():
			msg = "指令被运行时拒绝：%s" % (reason if not reason.is_empty() else "unknown")
		return host._gm_error(reason if not reason.is_empty() else "command_rejected", msg, result)
	if command_id == "economy.fill_era_procurement":
		var extra := maxi(0, int(result.get("accepted", 1)) - 1)
		host._gm_sequence += extra
	elif command_id == "country.set_era":
		var extra := maxi(0, int(result.get("granted_count", 1)) - 1)
		host._gm_sequence += extra
	var admitted_day := int(result.get("effective_day", effective_day))
	var ok_msg := "指令已排入 %s 的权威命令队列。" % WorldClock.date_text_for_day(admitted_day)
	if bool(result.get("already_satisfied", false)):
		ok_msg = "目标状态已满足，无需新增指令。"
	elif command_id == "country.set_era":
		ok_msg = "已排入切换至「%s」（含前置时代共 %d 项科技），%s生效。" % [
			String(result.get("era_name", "")), int(result.get("granted_count", 0)), WorldClock.date_text_for_day(admitted_day)]
	elif command_id == "economy.prosper_all_countries":
		ok_msg = String(result.get("message", ok_msg))
	var response = host._gm_ok(ok_msg, not bool(result.get("already_satisfied", false)), admitted_day)
	response["data"] = result
	return response

