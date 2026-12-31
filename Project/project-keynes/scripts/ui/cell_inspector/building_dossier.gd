extends RefCounted

const FamilyWorkspaceProjection = preload("res://scripts/ui/family_workspace_projection.gd")

static func building_dossier_model(row: Dictionary) -> Dictionary:
	var count_text = String(row.get("count", "1 栋"))
	var count_raw = maxi(1, int(row.get("count_raw", int(FamilyWorkspaceProjection._parse_leading_float(count_text, 1.0)))))
	var period_days: int = maxi(1, int(row.get("period_days", 1)))
	var unit_days: float = float(count_raw * period_days)
	var owner_raw = String(row.get("owner", "业主 · 本地产业"))
	var owner_short = owner_raw.trim_prefix("业主 · ").strip_edges()
	var status_text = String(row.get("status", "正常运转"))
	var profit_label = String(row.get("profit_label", "利润"))
	var profit_text = String(row.get("profit", "—"))
	var profit_val = float(row.get("profit_float", FamilyWorkspaceProjection._parse_leading_float(profit_text, 0.0)))

	var job_rows: Array = row.get("job_rows", [])
	var staff_actual = int(row.get("staffing_actual_raw", -1))
	var staff_req = int(row.get("staffing_required_raw", -1))
	if staff_actual < 0 or staff_req < 0:
		staff_actual = 0
		staff_req = 0
		for raw_j in job_rows:
			if not (raw_j is Dictionary):
				continue
			var jval = String((raw_j as Dictionary).get("value", ""))
			var slash = jval.find("/")
			if slash >= 0:
				staff_actual += int(FamilyWorkspaceProjection._parse_leading_float(jval.substr(0, slash), 0.0))
				staff_req += int(FamilyWorkspaceProjection._parse_leading_float(jval.substr(slash + 1), 0.0))
	var staff_ratio = float(staff_actual) / float(staff_req) if staff_req > 0 else 0.0
	var staff_text = "%d / %d" % [staff_actual, staff_req] if staff_req > 0 else "0 / 0"

	var owner_actual = int(row.get("owner_actual_raw", -1))
	var owner_required = int(row.get("owner_required_raw", -1))
	var owner_capacity = int(row.get("owner_capacity_raw", -1))
	var has_owner_capacity := owner_capacity > 0 and owner_actual >= 0
	var owner_fill_ratio = clampf(float(owner_actual) / float(owner_capacity), 0.0, 1.0) \
		if has_owner_capacity else staff_ratio

	var actual_util = float(row.get("actual_utilization_float", -1.0))
	var has_activity_sample: bool = actual_util >= 0.0
	var in_construction := status_text.begins_with("建造中")
	var planned_util = float(row.get("planned_utilization_float", 1.0))
	if actual_util < 0.0:
		var cap_pos = status_text.find("产能")
		if cap_pos >= 0:
			actual_util = clampf(FamilyWorkspaceProjection._parse_leading_float(status_text.substr(cap_pos + 2), 100.0) / 100.0, 0.0, 1.0)
		elif status_text.find("停") >= 0 or profit_text.find("停") >= 0:
			actual_util = 0.0
		else:
			actual_util = 1.0

	var state_summary: Dictionary = row.get("state_summary", {})
	var is_halted = not state_summary.is_empty() or status_text.find("停") >= 0
	var util_text = String(state_summary.get("label", "停产")) if is_halted \
		else ("%.0f%%" % (actual_util * 100.0))
	var util_caption := ""
	if in_construction:
		util_text = "未投产"
	elif is_halted:
		util_caption = String(state_summary.get("detail", "本期暂停生产"))

	var finance: Dictionary = row.get("finance", {})
	var rev_text = String(finance.get("revenue", "—"))
	var cost_text = String(finance.get("cost", "—"))
	var profit_positive = bool(finance.get("profit_positive", not profit_text.begins_with("-") and not profit_text.begins_with("−") and not is_halted))
	var cash_rev = float(finance.get("cash_revenue_float", 0.0))
	var in_kind_rev = float(finance.get("in_kind_float", 0.0))
	var subsidy_rev = float(finance.get("subsidy_float", 0.0))
	var total_rev = float(finance.get("revenue_float", FamilyWorkspaceProjection._parse_leading_float(rev_text, cash_rev + in_kind_rev + subsidy_rev)))
	var input_cost_val = float(finance.get("input_cost_float", 0.0))
	var wages_val = float(finance.get("wages_cost_float", finance.get("wages_paid_float", 0.0)))
	var maintenance_val = float(finance.get("maintenance_float", 0.0))
	var tax_val = maxf(0.0, float(finance.get("business_tax_float", 0.0)))
	var withheld_tax_val = maxf(0.0, float(finance.get("withheld_business_tax_float", tax_val)))
	var operating_cost = float(finance.get("cost_float", FamilyWorkspaceProjection._parse_leading_float(cost_text, input_cost_val + wages_val)))
	# Percentage business tax is withheld from last_revenue before publishing,
	# whereas absolute daily business tax is debited directly from owner funds
	# without reducing last_revenue. Add back only the withheld portion so
	# gross_revenue - total_cost always reconciles to profit.
	var gross_revenue = float(finance.get("gross_revenue_float", total_rev + withheld_tax_val))
	var total_cost = float(finance.get("total_cost_with_tax_float", operating_cost + tax_val))

	var profit_avg: float = profit_val / unit_days
	var gross_revenue_avg: float = gross_revenue / unit_days
	var total_cost_avg: float = total_cost / unit_days
	var is_avg_profit_kpi: bool = profit_label == "净额" and not is_halted
	var kpi_profit_title: String = "单栋日均净额" if is_avg_profit_kpi else (
		"本期%s" % profit_label if profit_label in ["利润", "亏损"] else profit_label)
	var kpi_profit_value: float = profit_avg if is_avg_profit_kpi else profit_val
	var kpi_profit_text: String = ("%s%s" % ["+" if profit_avg > 0.0 else "", _format_avg_money(profit_avg)]) \
		if is_avg_profit_kpi else profit_text
	var raw_profit_spark: PackedFloat32Array = row.get("profit_spark", PackedFloat32Array())
	var kpi_profit_spark := raw_profit_spark
	var raw_profit_delta := float(row.get("profit_delta", NAN))
	var kpi_profit_delta := raw_profit_delta
	if is_avg_profit_kpi:
		kpi_profit_spark = PackedFloat32Array()
		kpi_profit_spark.resize(raw_profit_spark.size())
		for s_idx in range(raw_profit_spark.size()):
			kpi_profit_spark[s_idx] = raw_profit_spark[s_idx] / unit_days
		if not is_nan(raw_profit_delta):
			kpi_profit_delta = raw_profit_delta / unit_days
	var profit_caption = ""
	if not finance.is_empty():
		profit_caption = "收 %s · 支 %s" % [
			_format_avg_money(gross_revenue_avg), _format_avg_money(total_cost_avg)]

	var kpis = [
		{
			"id": "building_scale",
			"title": "建筑规模",
			"value": float(count_raw),
			"kind": "text",
			"text": count_text,
			"caption": "业主：%s" % owner_short if not owner_short.is_empty() else status_text,
			"positive_good": true,
			"icon": StringName(row.get("icon", &"economy.building")),
		},
		{
			"id": "building_utilization",
			"title": "开工率",
			"value": actual_util,
			"kind": "text",
			"delta_kind": "percent",
			"text": util_text,
			"ratio_meter": has_activity_sample and not in_construction and not is_halted,
			"caption": util_caption,
			"tone": "risk" if (is_halted or actual_util < 0.25) else ("warn" if actual_util < 0.75 else ""),
			"positive_good": true,
			"spark": row.get("utilization_spark", PackedFloat32Array()),
			"spark_min": 0.0,
			"spark_max": 1.0,
			"delta": float(row.get("utilization_delta", NAN)),
			"icon": &"economy.building.factory",
		},
		{
			"id": "building_staffing",
			"title": "岗位到岗",
			"value": staff_ratio,
			"kind": "text",
			"text": staff_text,
			"caption": "",
			"tone": "risk" if (staff_req > 0 and staff_ratio < 0.5) else ("warn" if (staff_req > 0 and staff_ratio < 0.99) else ""),
			"positive_good": true,
			"icon": &"population.profession.worker",
		},
		{
			"id": "building_profit",
			"title": kpi_profit_title,
			"value": kpi_profit_value,
			"kind": "text",
			"text": kpi_profit_text,
			"caption": profit_caption,
			"tone": "risk" if (is_halted or not profit_positive) else "",
			"positive_good": true,
			"spark": kpi_profit_spark,
			"delta": kpi_profit_delta,
			"icon": &"trend.up" if (profit_positive and not is_halted) else &"trend.down",
		},
	]

	# 仅保留真实经营异常；气候减产与「正常运转」叙述性批注去掉。
	var insights = []
	if not state_summary.is_empty():
		var slabel = String(state_summary.get("label", "经营异常"))
		var sdetail = String(state_summary.get("detail", ""))
		var smeta = String(state_summary.get("meta", ""))
		var line = "%s：%s" % [slabel, sdetail] if not sdetail.is_empty() else slabel
		if not smeta.is_empty():
			line += "（%s）" % smeta
		insights.append({
			"id": "building_state_alert",
			"text": line,
			"accent": UITokens.DOSSIER_OXBLOOD,
			"icon": "status.warning",
		})

	var capacity_bars = []
	if not in_construction and not is_halted:
		var owner_icon: StringName = StringName(row.get("owner_icon", &"family.metric.wealth"))
		var has_climate := bool(row.get("has_climate_profile", false))
		var climate_cap := clampf(float(row.get("climate_capacity_float", 1.0)), 0.0, 1.0) if has_climate else 1.0
		var temp_fit := clampf(float(row.get("temperature_fit_float", 1.0)), 0.0, 1.0) if has_climate else 1.0
		var water_fit := clampf(float(row.get("water_fit_float", 1.0)), 0.0, 1.0) if has_climate else 1.0
		var has_resource := bool(row.get("has_resource_constraint", false))
		var resource_cap := clampf(float(row.get("resource_capacity_float", 1.0)), 0.0, 1.0) if has_resource else 1.0
		var has_hard_input := bool(row.get("has_hard_input", false))
		var env_factor := climate_cap * resource_cap
		var pre_env_intent := minf(owner_fill_ratio, planned_util)
		var supply_cap := 1.0
		var show_supply_cap := false
		if has_activity_sample and env_factor > 0.001:
			var pre_env_actual := clampf(actual_util / env_factor, 0.0, 1.0)
			if pre_env_actual < pre_env_intent - 0.005 and (has_hard_input or pre_env_actual < 0.995):
				supply_cap = pre_env_actual
				show_supply_cap = true

		# 1) 上限因素（参与取低上限，右侧为 %）
		if has_owner_capacity:
			capacity_bars.append({
				"id": "cap_owner",
				"label": "业主到岗",
				"icon": owner_icon,
				"group": "cap",
				"value": owner_fill_ratio,
				"text": "%.0f%%" % (owner_fill_ratio * 100.0),
				"color": _factor_color(owner_fill_ratio),
			})
		if planned_util < 0.995 or has_owner_capacity:
			capacity_bars.append({
				"id": "cap_plan",
				"label": "计划开工",
				"icon": &"economy.building.factory",
				"group": "cap",
				"value": planned_util,
				"text": "%.0f%%" % (planned_util * 100.0),
				"color": _factor_color(planned_util),
			})
		if show_supply_cap:
			capacity_bars.append({
				"id": "cap_supply",
				"label": "原料与资金",
				"icon": &"metric.goods",
				"group": "cap",
				"value": supply_cap,
				"text": "%.0f%%" % (supply_cap * 100.0),
				"color": _factor_color(supply_cap),
			})

		# 2) 环境折减因素（连乘系数，右侧为 ×%）
		if has_resource and resource_cap < 0.995:
			capacity_bars.append({
				"id": "mul_resource",
				"label": "资源承载",
				"icon": &"economy.resource",
				"group": "mul",
				"value": resource_cap,
				"text": "×%.0f%%" % (resource_cap * 100.0),
				"color": _factor_color(resource_cap),
			})
		if has_climate:
			var climate_lost_text := String(row.get("climate_lost_daily_text", "")).strip_edges()
			capacity_bars.append({
				"id": "mul_climate",
				"label": "气候出力",
				"icon": &"climate",
				"group": "mul",
				"value": climate_cap,
				"text": "×%.0f%%" % (climate_cap * 100.0),
				"color": _factor_color(climate_cap),
				"tooltip": "日减产 %s" % climate_lost_text if not climate_lost_text.is_empty() else "",
			})
			if temp_fit < 0.995 or water_fit < 0.995:
				capacity_bars.append({
					"id": "mul_temp",
					"label": "温度",
					"icon": &"climate.temperature",
					"group": "mul_sub",
					"indent": 1,
					"value": temp_fit,
					"text": "%.0f%%" % (temp_fit * 100.0),
					"color": UITokens.DOSSIER_VERDIGRIS if temp_fit >= 0.85 else UITokens.DOSSIER_BRASS,
				})
				var water_direction := String(row.get("water_fit_direction", ""))
				var water_label := "水分"
				if water_fit < 0.995:
					if water_direction == "wet":
						water_label = "水分 · 过湿"
					elif water_direction == "dry":
						water_label = "水分 · 干旱"
				capacity_bars.append({
					"id": "mul_water",
					"label": water_label,
					"icon": &"climate.humidity",
					"group": "mul_sub",
					"indent": 1,
					"value": water_fit,
					"text": "%.0f%%" % (water_fit * 100.0),
					"color": UITokens.DOSSIER_SLATE if water_fit >= 0.85 else UITokens.DOSSIER_BRASS,
					"tooltip": String(row.get("water_fit_tooltip", "")),
				})

	var utilization_chart := {
		"actual": actual_util,
		"rows": capacity_bars,
	}

	var job_bars = []
	for idx in range(job_rows.size()):
		var raw_j = job_rows[idx]
		if not (raw_j is Dictionary):
			continue
		var jdict: Dictionary = raw_j
		if not bool(jdict.get("visible", true)):
			continue
		var jname = String(jdict.get("name", "岗位"))
		var jval = String(jdict.get("value", "0 / 0"))
		var jratio = float(jdict.get("ratio", -1.0))
		if jratio < 0.0:
			var slash = jval.find("/")
			if slash >= 0:
				var f = FamilyWorkspaceProjection._parse_leading_float(jval.substr(0, slash), 0.0)
				var r = FamilyWorkspaceProjection._parse_leading_float(jval.substr(slash + 1), 0.0)
				jratio = f / r if r > 0.0 else 1.0
			else:
				jratio = 1.0
		var clamped_j = clampf(jratio, 0.0, 1.0)
		var is_owner_row = jname.begins_with("业主")
		var job_text := "%s 人" % jval.split("（")[0].strip_edges()
		var job_marker := -1.0
		if is_owner_row and not is_halted and has_owner_capacity \
				and owner_required > 0 and owner_capacity > owner_required:
			clamped_j = owner_fill_ratio
			job_marker = clampf(float(owner_required) / float(owner_capacity), 0.0, 1.0)
			job_text = "%d / %d 人" % [owner_actual, owner_capacity]
		var job_bar := {
			"id": String(jdict.get("id", "job_%d" % idx)),
			"label": jname,
			"icon": jdict.get("icon", &"family.metric.wealth" if is_owner_row else &"population.profession.worker"),
			"value": clamped_j,
			"text": job_text,
			"color": UITokens.DOSSIER_OXBLOOD if clamped_j < 0.50 else (UITokens.DOSSIER_BRASS if clamped_j < 0.99 else UITokens.DOSSIER_VERDIGRIS),
			"tooltip": "%s：%s" % [jname, jval],
		}
		if job_marker >= 0.0:
			job_bar["marker"] = job_marker
		job_bars.append(job_bar)

	var prod_rows: Array = row.get("production_rows", [])
	var production_bars = []
	var unused_input_notes = PackedStringArray()
	var has_resource_use := prod_rows.any(func(item: Dictionary) -> bool:
		return String(item.get("id", "")).begins_with("natural_input"))
	var has_resource_growth := prod_rows.any(func(item: Dictionary) -> bool:
		return String(item.get("id", "")).begins_with("natural_generation"))
	for raw_p in prod_rows:
		var item: Dictionary = raw_p
		var item_id := String(item.get("id", ""))
		if item_id in ["climate_fit", "climate_lost_output", "input_none", "output_none"]:
			continue
		if item_id == "resource_net" and not (has_resource_use and has_resource_growth):
			continue
		if bool(item.get("optional_input", false)) and float(item.get("daily_per_building_float", 0.0)) <= 0.0:
			var candidates := String(item.get("candidates_detail", ""))
			if not candidates.is_empty():
				unused_input_notes.append(candidates)
			continue
		production_bars.append({
			"name": String(item.get("short_name", item.get("name", ""))),
			"icon": StringName(item.get("icon", &"metric.goods")),
			"text": String(item.get("value", "")),
			"detail": String(item.get("detail", "")),
		})

	var unused_inputs_summary := ""
	if not unused_input_notes.is_empty():
		unused_inputs_summary = "可选增产投入（本期未用）\n%s" % "\n".join(unused_input_notes)

	# 兼容未携带细分浮点字段的旧字典（按 breakdown 解析）
	if cash_rev <= 0.0 and in_kind_rev <= 0.0 and subsidy_rev <= 0.0 and total_rev > 0.0:
		cash_rev = total_rev
	var gross_cash_rev = float(finance.get("gross_cash_revenue_float", cash_rev + withheld_tax_val))
	var revenue_segments = []
	if gross_cash_rev > 0.0001:
		var gross_cash_rev_avg: float = gross_cash_rev / unit_days
		revenue_segments.append({
			"label": "市场销售（税前）",
			"value": gross_cash_rev_avg,
			"text": _format_avg_money(gross_cash_rev_avg),
			"color": UITokens.DOSSIER_VERDIGRIS,
		})
	if in_kind_rev > 0.0001:
		var in_kind_rev_avg: float = in_kind_rev / unit_days
		revenue_segments.append({
			"label": "自用留存折算",
			"value": in_kind_rev_avg,
			"text": _format_avg_money(in_kind_rev_avg),
			"color": UITokens.DOSSIER_BRASS,
		})
	if subsidy_rev > 0.0001:
		var subsidy_rev_avg: float = subsidy_rev / unit_days
		revenue_segments.append({
			"label": "经营补贴",
			"value": subsidy_rev_avg,
			"text": _format_avg_money(subsidy_rev_avg),
			"color": UITokens.DOSSIER_SLATE,
		})

	var cost_segments = []
	if input_cost_val > 0.0001:
		var input_cost_avg: float = input_cost_val / unit_days
		cost_segments.append({
			"label": "原材料成本",
			"value": input_cost_avg,
			"text": _format_avg_money(input_cost_avg),
			"color": UITokens.DOSSIER_OXBLOOD,
		})
	if wages_val > 0.0001:
		var wages_avg: float = wages_val / unit_days
		cost_segments.append({
			"label": "工资成本",
			"value": wages_avg,
			"text": _format_avg_money(wages_avg),
			"color": UITokens.DOSSIER_BRASS,
		})
	if maintenance_val > 0.0001:
		var maintenance_avg: float = maintenance_val / unit_days
		cost_segments.append({
			"label": "维护支出",
			"value": maintenance_avg,
			"text": _format_avg_money(maintenance_avg),
			"color": UITokens.DOSSIER_SLATE,
		})
	if tax_val > 0.0001:
		var tax_avg: float = tax_val / unit_days
		cost_segments.append({
			"label": "营业税费",
			"value": tax_avg,
			"text": _format_avg_money(tax_avg),
			"color": UITokens.DOSSIER_UMBER,
		})

	var finance_note = "按单栋日均折算（%d 栋 · %d 日周期）" % [count_raw, period_days] if not finance.is_empty() else ""
	var loss_visible := profit_val < -0.0001 and not is_halted and not finance.is_empty()
	var largest_cost_label := ""
	var largest_cost_value := 0.0
	for segment in cost_segments:
		var segment_value := float(segment.get("value", 0.0))
		if segment_value > largest_cost_value:
			largest_cost_value = segment_value
			largest_cost_label = String(segment.get("label", ""))
	var loss_summary := ""
	if loss_visible:
		loss_summary = "单栋日均亏损 %s；最大支出：%s %s" % [
			_format_avg_money(absf(profit_avg)),
			largest_cost_label, _format_avg_money(largest_cost_value)]

	var total_cost_avg_text := _format_avg_money(total_cost_avg)
	var gross_revenue_avg_text := _format_avg_money(gross_revenue_avg)
	return {
		"kpis": kpis,
		"insights": insights,
		"capacity_bars": capacity_bars,
		"utilization_chart": utilization_chart,
		"construction_requirements": row.get("construction_requirements", []),
		"job_bars": job_bars,
		"production_bars": production_bars,
		"unused_inputs_summary": unused_inputs_summary,
		"finance_diverging_bar": {
			"left_label": "含税支出/栋/日",
			"left_value": total_cost_avg,
			"left_text": total_cost_avg_text,
			"right_label": "税前收入/栋/日",
			"right_value": gross_revenue_avg,
			"right_text": gross_revenue_avg_text,
		},
		"revenue_segments": revenue_segments,
		"cost_segments": cost_segments,
		"finance_note": finance_note,
		"finance_warning": String(finance.get("warning", "")),
		"loss_visible": loss_visible,
		"loss_summary": loss_summary,
		"loss_cost_segments": cost_segments,
		"loss_diverging_bar": {
			"left_label": "含税支出/栋/日",
			"left_value": total_cost_avg,
			"left_text": total_cost_avg_text,
			"right_label": "税前收入/栋/日",
			"right_value": gross_revenue_avg,
			"right_text": gross_revenue_avg_text,
		},
	}


static func _format_avg_money(value: float) -> String:
	var abs_val := absf(value)
	if abs_val > 0.000001 and abs_val < 0.01:
		return "%.4f" % value
	return UITokens.format_compact_number_cn(value, 2)


static func _factor_color(ratio: float) -> Color:
	if ratio < 0.50:
		return UITokens.DOSSIER_OXBLOOD
	if ratio < 0.90:
		return UITokens.DOSSIER_BRASS
	return UITokens.DOSSIER_VERDIGRIS
