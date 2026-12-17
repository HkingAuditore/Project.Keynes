extends RefCounted

## Stateless validation and per-call command assembly; host owns admission and sequence.
const HostValueHelpers = preload("res://scripts/game/world_runtime_host_values.gd")
const GmSandbox = preload("res://scripts/game/world_runtime_gm_sandbox.gd")
const GM_SPEED_PRESETS: Array[float] = [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]
const GM_CASH_SCALE: int = 10000
const GM_GOODS_SCALE: int = 1000
const GM_MAX_ERA: int = 10
const GM_MAX_SETTLEMENT_TIER: int = 7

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
	if command_id.begins_with("country."):
		result = host._gm_execute_country_command(command_id, args, effective_day, sequence)
	else:
		result = host._gm_execute_economy_command(command_id, args, effective_day, sequence)
	if not bool(result.get("ok", false)):
		var msg := String(result.get("message", ""))
		if msg.is_empty():
			msg = "指令被运行时拒绝：%s" % String(result.get("reason", "unknown"))
		return host._gm_error(String(result.get("reason", "command_rejected")), msg, result)
	if command_id == "economy.fill_era_procurement":
		var extra := maxi(0, int(result.get("accepted", 1)) - 1)
		host._gm_sequence += extra
	var admitted_day := int(result.get("effective_day", effective_day))
	var ok_msg := "指令已排入第 %d 日的权威命令队列。" % admitted_day
	if bool(result.get("already_satisfied", false)):
		ok_msg = "目标状态已满足，无需新增指令。"
	elif command_id == "country.set_era":
		ok_msg = "已排入切换至「%s」（含前置时代共 %d 项科技），第 %d 日生效。" % [
			String(result.get("era_name", "")), int(result.get("granted_count", 0)), admitted_day]
	var response = host._gm_ok(ok_msg, not bool(result.get("already_satisfied", false)), admitted_day)
	response["data"] = result
	return response

