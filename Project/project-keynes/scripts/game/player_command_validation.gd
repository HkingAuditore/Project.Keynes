extends RefCounted

## Validates allowed player command arguments through explicit read callbacks. Command sequencing and submission remain in PlayerController.

const COMMAND_RESEARCH_SET_WEIGHTS := &"research.set_weights"

const COMMAND_RESEARCH_ENQUEUE := &"research.enqueue"

const COMMAND_RESEARCH_REMOVE := &"research.remove"

const COMMAND_RESEARCH_MOVE := &"research.move"

const COMMAND_COUNTRY_TAX_SET_DEFAULT := &"country.tax.set_default"

const COMMAND_COUNTRY_TAX_SET_OVERRIDE := &"country.tax.set_override"

## 一次给一组建筑写同一个营业税税率（主粮农场那种整组调税）。
## 走命令通道而不是让 UI 循环发 N 条，这样整批准入是同生共死的。
const COMMAND_COUNTRY_TAX_SET_OVERRIDE_GROUP := &"country.tax.set_override_group"

const COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE := &"country.tax.clear_override"

const COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE_GROUP := &"country.tax.clear_override_group"

const COMMAND_CELL_TAX_SET_DEFAULT := &"country.tax.cell.set_default"

const COMMAND_CELL_TAX_CLEAR_DEFAULT := &"country.tax.cell.clear_default"

const COMMAND_CELL_TAX_SET_OVERRIDE := &"country.tax.cell.set_override"

const COMMAND_CELL_TAX_CLEAR_OVERRIDE := &"country.tax.cell.clear_override"

const COMMAND_CELL_TAX_CLEAR_ALL := &"country.tax.cell.clear_all"

const COMMAND_CELL_TAX_SET_OVERRIDE_GROUP := &"country.tax.cell.set_override_group"

const COMMAND_CELL_TAX_CLEAR_OVERRIDE_GROUP := &"country.tax.cell.clear_override_group"

const COMMAND_CELLS_TAX_APPLY_PROFILE := &"country.tax.cells.apply_profile"

const COMMAND_CELLS_TAX_CLEAR_ALL := &"country.tax.cells.clear_all"

const COMMAND_COUNTRY_RENAME := &"country.rename"

## 玩家给自己国家的聚落改名：由经济后台在生效日判定（归属、重名、聚落是否仍有名）。
const COMMAND_SETTLEMENT_RENAME := &"economy.settlement.rename"

const COMMAND_ADMIN_DISTRICT_ADD := &"country.admin.district.add"

const COMMAND_ADMIN_DISTRICT_REMOVE := &"country.admin.district.remove"

const COMMAND_ADMIN_DISTRICT_MOVE := &"country.admin.district.move"

const COMMAND_COUNTRY_MOVE_CAPITAL := &"country.capital.move"

## 手动划界:`cells` 为按点击顺序排列的地块;每格收一次行政支出。
const COMMAND_ADMIN_DISTRICT_ASSIGN_CELLS := &"country.admin.district.assign_cells"

const COMMAND_ADMIN_DISTRICT_CLEAR_CELLS := &"country.admin.district.clear_cells"

## 单次划界请求的地块上限(含划入与解除),超过按多次请求处理。
const ADMIN_DISTRICT_CELL_CHANGE_LIMIT := 256

const COMMAND_ADMIN_DISTRICT_RENAME := &"country.admin.district.rename"

const COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT := &"country.admin.district.tax.set_default"

const COMMAND_ADMIN_DISTRICT_TAX_CLEAR_DEFAULT := &"country.admin.district.tax.clear_default"

const COMMAND_ADMIN_DISTRICT_TAX_SET_OVERRIDE := &"country.admin.district.tax.set_override"

const COMMAND_ADMIN_DISTRICT_TAX_CLEAR_OVERRIDE := &"country.admin.district.tax.clear_override"

const COMMAND_ADMIN_DISTRICT_TAX_CLEAR_POLICY := &"country.admin.district.tax.clear_policy"

const CONSTRUCTION_COUNTS := [1, 10, 100, 1000]
const COMMAND_CONSTRUCTION_BUILD := &"construction.build"
const COMMAND_CONSTRUCTION_DEMOLISH := &"construction.demolish"
const COMMAND_POLITICAL_REGIME_SET := &"politics.regime.set"

const COMMAND_FAMILY_COLONIZATION_START := &"family.colonization.start"

const COMMAND_FAMILY_COLONIZATION_CANCEL := &"family.colonization.cancel"

const COMMAND_ERA_REWARD_CHOOSE := &"era_reward.choose"

const COMMAND_FAMILY_FOUNDING_CHOOSE := &"family.founding.choose"

const COMMAND_IDEOLOGY_OFFER := &"ideology.offer"

const COMMAND_IDEOLOGY_CHOOSE := &"ideology.choose"

const COMMAND_IDEOLOGY_EQUIP := &"ideology.equip"

const COMMAND_IDEOLOGY_UNEQUIP := &"ideology.unequip"

const COMMAND_IDEOLOGY_PROMOTE := &"ideology.promote"

const COMMAND_IDEOLOGY_REROLL := &"ideology.reroll"

const COMMAND_ERA_ADVANCE_START := &"era.advance.start"

const COMMAND_ERA_ADVANCE_PAUSE := &"era.advance.pause"

const COMMAND_ERA_ADVANCE_RESUME := &"era.advance.resume"

const COMMAND_PROCUREMENT_SET_POLICY := &"procurement.set_policy"

const COMMAND_NARRATIVE_CHOOSE := &"narrative.choose"

const COMMAND_MILITARY_FORCE_TARGET := &"military.force.set_target"


const COMMAND_MILITARY_QUALITY_POLICY := &"military.config.set_quality_policy"

const COMMAND_MILITARY_AUTO_RETRAIN := &"military.config.auto_retrain"

const COMMAND_MILITARY_LEVY := &"military.force.set_levy"

const COMMAND_MILITARY_AUTO_DISCHARGE := &"military.force.set_auto_discharge"

const COMMAND_MILITARY_BARRACKS := &"military.barracks.pause"

const COMMAND_MILITARY_TRAIN := &"military.train"

const COMMAND_MILITARY_STATE_BUILD := &"military.state.build"

const COMMAND_MILITARY_STATE_DEMOLISH := &"military.state.demolish"

const COMMAND_MILITARY_WAGE := &"military.policy.set_wage"

const COMMAND_MILITARY_RESERVE := &"military.policy.set_reserve"
const COMMAND_MILITARY_MOBILIZATION := &"military.set_mobilization"
const COMMAND_MILITARY_PROCUREMENT := &"military.policy.set_procurement"

const COMMAND_MILITARY_BUDGET := &"military.policy.set_budget"

const COMMAND_MILITARY_CORPS_OPEN_FRONT := &"military.corps.open_front"
const COMMAND_MILITARY_CORPS_MOVE := &"military.corps.move"
const COMMAND_MILITARY_CORPS_HOLD := &"military.corps.hold"
const COMMAND_MILITARY_CORPS_STOP := &"military.corps.stop"
const COMMAND_MILITARY_CORPS_EXPLORE := &"military.corps.explore"
const COMMAND_MILITARY_CORPS_SPLIT := &"military.corps.split"
const COMMAND_MILITARY_CORPS_MERGE := &"military.corps.merge"
const COMMAND_MILITARY_CORPS_CREATE := &"military.corps.create"
const COMMAND_MILITARY_CORPS_TEMPLATE := &"military.corps.template"
const COMMAND_MILITARY_CORPS_APPLY_TEMPLATE := &"military.corps.apply_template"
const COMMAND_MILITARY_CORPS_ASSIGN_WAR := &"military.corps.assign_war"
const COMMAND_MILITARY_WAR_STRATEGY := &"military.war.set_strategy"
const COMMAND_MILITARY_CORPS_DEPLOY_BATCH := &"military.corps.deploy_batch"
const COMMAND_MILITARY_CORPS_EDIT := &"military.corps.edit"
const COMMAND_MILITARY_CORPS_REMOVE := &"military.corps.remove"
const COMMAND_MILITARY_CORPS_ASSIGN_FRONT := &"military.corps.assign_front"
const COMMAND_MILITARY_CORPS_RECALL := &"military.corps.recall"
const COMMAND_MILITARY_FRONT_SET_ORDER := &"military.front.set_order"
const COMMAND_MILITARY_FRONT_SET_OBJECTIVE := &"military.front.set_objective"

const COMMAND_MILITARY_ARMY_STATION := &"military.army.station"

const COMMAND_MILITARY_ARMY_EXPLORE := &"military.army.explore"

const COMMAND_MILITARY_ARMY_STOP := &"military.army.stop"

const COMMAND_MILITARY_WAR_DECLARE := &"military.war.declare"
const COMMAND_MILITARY_WAR_OBJECTIVE := &"military.war.set_objective"

const COMMAND_MILITARY_PEACE_PROPOSE := &"military.peace.propose"

const COMMAND_MILITARY_PEACE_RESPOND := &"military.peace.respond"
const COMMAND_DIPLOMACY_OPEN_BORDERS := &"diplomacy.open_borders"
const COMMAND_DIPLOMACY_NON_AGGRESSION := &"diplomacy.non_aggression"
const COMMAND_DIPLOMACY_ALLIANCE := &"diplomacy.alliance"
const COMMAND_DIPLOMACY_DEFENSIVE_PACT := &"diplomacy.defensive_pact"
const COMMAND_DIPLOMACY_TRADE_AGREEMENT := &"diplomacy.trade_agreement"
const COMMAND_DIPLOMACY_TRADE_PROPOSE := &"diplomacy.propose_trade"
const COMMAND_DIPLOMACY_EMBARGO := &"diplomacy.embargo"
const COMMAND_DIPLOMACY_TARIFF_DEFAULT := &"diplomacy.tariff_default"
const COMMAND_DIPLOMACY_TARIFF_GOOD := &"diplomacy.tariff_good"
const COMMAND_DIPLOMACY_TRADE_STANCE := &"diplomacy.set_trade_stance"
const COMMAND_DIPLOMACY_GIFT := &"diplomacy.send_gift"
const DIPLOMACY_STANCES := ["favour", "normal", "restrict", "embargo"]

const EraAdvancementServiceScript = preload("res://scripts/era/era_advancement_service.gd")

static func _validate_command_args(
		_economy_facade,
		_ideology_facade,
		is_milestone_technology: Callable,
		id: StringName,
		args: Dictionary,
		facade = null) -> Dictionary:
	match id:
		COMMAND_RESEARCH_SET_WEIGHTS:
			var weights_value = args.get("weights_bp", null)
			if not weights_value is PackedInt32Array:
				return _result(false, "invalid_args", "研究权重参数类型无效。")
			var weights: PackedInt32Array = weights_value
			if weights.size() != 4:
				return _result(false, "invalid_args", "研究权重必须包含四个领域。")
			var total := 0
			for weight in weights:
				if weight < 0:
					return _result(false, "invalid_args", "研究权重不能为负。")
				total += weight
			if total != 10000:
				return _result(false, "invalid_args", "研究权重总和必须为 10000。")
		COMMAND_RESEARCH_ENQUEUE, COMMAND_RESEARCH_REMOVE, COMMAND_RESEARCH_MOVE:
			var technology_id := StringName(args.get("technology_id", &""))
			if technology_id.is_empty():
				return _result(false, "invalid_args", "缺少科技标识。")
			# Era milestones are internal era tokens granted by Era Advancement;
			# removing a stale queue entry stays allowed.
			if id != COMMAND_RESEARCH_REMOVE and is_milestone_technology.call(technology_id):
				return _result(false, "technology_milestone_retired",
					"时代里程碑不再通过研究获得，请在时代晋升面板中晋升时代。")
			if id == COMMAND_RESEARCH_ENQUEUE:
				var domain := int(args.get("domain", -1))
				if domain < 0 or domain >= 4:
					return _result(false, "invalid_args", "科技领域无效。")
			elif id == COMMAND_RESEARCH_MOVE:
				var move_domain := int(args.get("domain", -1))
				var position := int(args.get("position", -1))
				if move_domain < 0 or move_domain >= 4 or position < 0:
					return _result(false, "invalid_args", "研究队列位置无效。")
		COMMAND_COUNTRY_TAX_SET_DEFAULT, COMMAND_COUNTRY_TAX_SET_OVERRIDE, \
				COMMAND_COUNTRY_TAX_SET_OVERRIDE_GROUP, \
				COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE, \
				COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE_GROUP, COMMAND_CELL_TAX_SET_DEFAULT, \
				COMMAND_CELL_TAX_CLEAR_DEFAULT, COMMAND_CELL_TAX_SET_OVERRIDE, \
				COMMAND_CELL_TAX_CLEAR_OVERRIDE, COMMAND_CELL_TAX_SET_OVERRIDE_GROUP, \
				COMMAND_CELL_TAX_CLEAR_OVERRIDE_GROUP:
			var kind := int(args.get("kind", -1))
			if kind < 0 or kind >= 5:
				return _result(false, "invalid_tax_kind", "税种无效。")
			if id == COMMAND_CELL_TAX_SET_DEFAULT or id == COMMAND_CELL_TAX_CLEAR_DEFAULT \
					or id == COMMAND_CELL_TAX_SET_OVERRIDE or id == COMMAND_CELL_TAX_CLEAR_OVERRIDE \
					or id == COMMAND_CELL_TAX_SET_OVERRIDE_GROUP \
					or id == COMMAND_CELL_TAX_CLEAR_OVERRIDE_GROUP:
				if int(args.get("cell", -1)) < 0:
					return _result(false, "invalid_cell", "地块编号无效。")
			if id == COMMAND_COUNTRY_TAX_SET_DEFAULT or \
					id == COMMAND_CELL_TAX_SET_DEFAULT or \
					id == COMMAND_CELL_TAX_SET_OVERRIDE or \
					id == COMMAND_CELL_TAX_SET_OVERRIDE_GROUP or \
					id == COMMAND_COUNTRY_TAX_SET_OVERRIDE or \
					id == COMMAND_COUNTRY_TAX_SET_OVERRIDE_GROUP:
				var mode := _tax_assessment_mode(args)
				if mode != 0 and mode != 1:
					return _result(false, "invalid_tax_mode", "计税模式无效。")
				var rate := _tax_rate_basis_points(args)
				if mode == 1:
					if rate < -1000000000 or rate > 1000000000:
						return _result(false, "invalid_tax_rate",
							"绝对税额必须在 -1000000000 到 1000000000 之间。")
				elif rate < -100000 or rate > 10000:
					return _result(false, "invalid_tax_rate",
						"税率必须在 -1000% 到 100% 之间。")
			if id == COMMAND_COUNTRY_TAX_SET_OVERRIDE or \
					id == COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE or \
					id == COMMAND_CELL_TAX_SET_OVERRIDE or \
					id == COMMAND_CELL_TAX_CLEAR_OVERRIDE:
				var item_id := StringName(args.get("item_id", &""))
				if item_id.is_empty() or not _tax_item_exists(facade, kind, item_id):
					return _result(false, "invalid_tax_item", "税务细项目标无效。")
			if id == COMMAND_COUNTRY_TAX_SET_OVERRIDE_GROUP or \
					id == COMMAND_COUNTRY_TAX_CLEAR_OVERRIDE_GROUP or \
					id == COMMAND_CELL_TAX_SET_OVERRIDE_GROUP or \
					id == COMMAND_CELL_TAX_CLEAR_OVERRIDE_GROUP:
				var group_ids: PackedStringArray = args.get(
					"item_ids", PackedStringArray())
				if group_ids.is_empty():
					return _result(false, "invalid_tax_item", "整组调税缺少目标项。")
				for candidate_id in group_ids:
					if StringName(candidate_id).is_empty() or \
							not _tax_item_exists(facade, kind, StringName(candidate_id)):
						return _result(false, "invalid_tax_item",
							"整组调税包含无效目标：%s" % candidate_id)
		COMMAND_CELL_TAX_CLEAR_ALL:
			if int(args.get("cell", -1)) < 0:
				return _result(false, "invalid_cell", "地块编号无效。")
		COMMAND_CELLS_TAX_CLEAR_ALL:
			var clear_cells: PackedInt32Array = args.get("cells", PackedInt32Array())
			if clear_cells.is_empty():
				return _result(false, "invalid_cell", "批量清空缺少目标地块。")
			for c in clear_cells:
				if c < 0:
					return _result(false, "invalid_cell", "批量清空包含无效地块编号。")
		COMMAND_CELLS_TAX_APPLY_PROFILE:
			var target_cells: PackedInt32Array = args.get("cells", PackedInt32Array())
			if target_cells.is_empty():
				return _result(false, "invalid_cell", "批量套用税制缺少目标地块。")
			for c in target_cells:
				if c < 0:
					return _result(false, "invalid_cell", "批量套用税制包含无效地块编号。")
			var profile_value = args.get("profile", null)
			if not (profile_value is Dictionary) or (profile_value as Dictionary).is_empty():
				return _result(false, "invalid_args", "缺少有效的税制方案。")
		COMMAND_SETTLEMENT_RENAME:
			if int(args.get("cell", -1)) < 0:
				return _result(false, "invalid_cell", "地块编号无效。")
			var new_settlement_name := String(args.get("display_name", "")).strip_edges()
			if new_settlement_name.is_empty():
				return _result(false, "invalid_args", "城市名不能为空。")
			if new_settlement_name.to_utf8_buffer().size() > 63:
				return _result(false, "invalid_args", "城市名过长。")
			for name_index in range(new_settlement_name.length()):
				if new_settlement_name.unicode_at(name_index) < 0x20 or new_settlement_name.unicode_at(name_index) == 0x7f:
					return _result(false, "invalid_args", "城市名含有不可用字符。")
		COMMAND_COUNTRY_RENAME:
			var new_country_name := String(args.get("display_name", "")).strip_edges()
			if new_country_name.is_empty():
				return _result(false, "invalid_args", "国家名不能为空。")
			if new_country_name.to_utf8_buffer().size() >= 64:
				return _result(false, "invalid_args", "国家名过长。")
		COMMAND_ADMIN_DISTRICT_ADD:
			if int(args.get("center_cell", args.get("cell", -1))) < 0:
				return _result(false, "invalid_cell", "行政中心地块编号无效。")
			if String(args.get("display_name", "")).to_utf8_buffer().size() >= 64:
				return _result(false, "invalid_args", "行政区划名称过长。")
		COMMAND_ADMIN_DISTRICT_REMOVE:
			if int(args.get("district_id", 0)) <= 0 and int(args.get("center_cell", args.get("cell", -1))) < 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
		COMMAND_ADMIN_DISTRICT_MOVE:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
			if int(args.get("center_cell", args.get("cell", -1))) < 0:
				return _result(false, "invalid_cell", "新治所在地块编号无效。")
		COMMAND_COUNTRY_MOVE_CAPITAL:
			if int(args.get("cell", -1)) < 0:
				return _result(false, "invalid_cell", "迁都目标地块编号无效。")
		COMMAND_ADMIN_DISTRICT_ASSIGN_CELLS:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
			var assign_cells: PackedInt32Array = args.get("cells", PackedInt32Array())
			var assign_release_cells: PackedInt32Array = args.get("release_cells", PackedInt32Array())
			if assign_cells.is_empty() and assign_release_cells.is_empty():
				return _result(false, "invalid_cell", "划界缺少目标地块。")
			if assign_cells.size() + assign_release_cells.size() > ADMIN_DISTRICT_CELL_CHANGE_LIMIT:
				return _result(false, "invalid_args", "单次划界的地块过多。")
			for assign_cell in assign_cells:
				if assign_cell < 0:
					return _result(false, "invalid_cell", "划界包含无效地块编号。")
			for assign_release_cell in assign_release_cells:
				if assign_release_cell < 0:
					return _result(false, "invalid_cell", "划界包含无效地块编号。")
		COMMAND_ADMIN_DISTRICT_CLEAR_CELLS:
			var release_cells: PackedInt32Array = args.get("cells", PackedInt32Array())
			if release_cells.is_empty():
				return _result(false, "invalid_cell", "解除划界缺少目标地块。")
			if release_cells.size() > ADMIN_DISTRICT_CELL_CHANGE_LIMIT:
				return _result(false, "invalid_args", "单次解除划界的地块过多。")
			for release_cell in release_cells:
				if release_cell < 0:
					return _result(false, "invalid_cell", "解除划界包含无效地块编号。")
		COMMAND_ADMIN_DISTRICT_RENAME:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
			if String(args.get("display_name", "")).to_utf8_buffer().size() >= 64:
				return _result(false, "invalid_args", "行政区划名称过长。")
		COMMAND_ADMIN_DISTRICT_TAX_CLEAR_DEFAULT:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
			var clear_kind := int(args.get("kind", args.get("tax_kind", -1)))
			if clear_kind < 0 or clear_kind > 4:
				return _result(false, "invalid_tax_kind", "税种编号无效。")
		COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT, COMMAND_ADMIN_DISTRICT_TAX_SET_OVERRIDE, \
				COMMAND_ADMIN_DISTRICT_TAX_CLEAR_OVERRIDE:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
			var dkind := int(args.get("kind", args.get("tax_kind", -1)))
			if dkind < 0 or dkind > 4:
				return _result(false, "invalid_tax_kind", "税种编号无效。")
			if id != COMMAND_ADMIN_DISTRICT_TAX_SET_DEFAULT:
				var ditem := StringName(args.get("item_id", &""))
				if ditem.is_empty() or not _tax_item_exists(facade, dkind, ditem):
					return _result(false, "invalid_tax_item", "税目无效。")
			if id != COMMAND_ADMIN_DISTRICT_TAX_CLEAR_OVERRIDE:
				var dmode := int(args.get("assessment_mode", 0))
				if dmode != 0 and dmode != 1:
					return _result(false, "invalid_tax_mode", "税率计量模式无效。")
				var drate := int(args.get("rate_basis_points", args.get("rate", 0)))
				if dmode == 0 and (drate < -100000 or drate > 10000):
					return _result(false, "invalid_tax_rate", "区划百分比税率超出允许范围。")
				if dmode == 1 and (drate < -1000000000 or drate > 1000000000):
					return _result(false, "invalid_tax_rate", "区划定额税率超出允许范围。")
		COMMAND_ADMIN_DISTRICT_TAX_CLEAR_POLICY:
			if int(args.get("district_id", 0)) <= 0:
				return _result(false, "invalid_district", "缺少有效的行政区划标识。")
		COMMAND_CONSTRUCTION_DEMOLISH:
			if not args.get("count", 1) is int or args.get("count", 1) not in CONSTRUCTION_COUNTS:
				return _result(false, "invalid_args", "拆除数量无效。")
			if StringName(args.get("building_id", &"")).is_empty():
				return _result(false, "invalid_args", "缺少建筑标识。")
			for field in ["cell_idx", "owner_signature"]:
				if typeof(args.get(field)) != TYPE_INT or args[field] < 0 or args[field] > 2147483647:
					return _result(false, "demolish_target_invalid", "请选择本国已建成的民用建筑。")
		COMMAND_CONSTRUCTION_BUILD:
			if not args.get("count", 1) is int or args.get("count", 1) not in CONSTRUCTION_COUNTS:
				return _result(false, "invalid_args", "建造数量无效。")
			if StringName(args.get("building_id", &"")).is_empty():
				return _result(false, "invalid_args", "缺少建筑标识。")
			if StringName(args.get("ownership_policy", &"")) \
					!= &"treasury_sponsored_private":
				return _result(false, "unsupported_ownership_policy",
					"当前版本仅支持国库资助私人经营。")
		COMMAND_POLITICAL_REGIME_SET:
			var regime_id := StringName(args.get("regime_id", &""))
			if regime_id.is_empty() or facade == null \
				or not facade.has_method("political_regime_catalog_view"):
				return _result(false, "invalid_regime", "体制标识无效。")
			var regime_catalog: Dictionary = facade.political_regime_catalog_view()
			if not bool(regime_catalog.get("ok", false)):
				return _result(false, "political_regime_unavailable",
					"体制目录尚未就绪，请稍后再试。")
			var found := false
			for raw_definition in regime_catalog.get("definitions", []):
				if String((raw_definition as Dictionary).get("id", "")) == String(regime_id):
					found = true
					break
			if not found:
				return _result(false, "invalid_regime", "体制标识无效。")
		COMMAND_FAMILY_COLONIZATION_START:
			# Zero explicitly selects a caravan; an omitted handle is not a caravan.
			if not args.get("family_handle", null) is int or \
					int(args.get("source_cell", -1)) < 0 or \
					int(args.get("target_cell", -1)) < 0 or \
					int(args.get("population", 0)) < 1 or \
					int(args.get("quote_token", 0)) == 0:
				return _result(false, "invalid_args", "开拓命令参数不完整。")
		COMMAND_FAMILY_COLONIZATION_CANCEL:
			if int(args.get("expedition_handle", 0)) == 0:
				return _result(false, "invalid_args", "开拓队句柄无效。")
		COMMAND_ERA_REWARD_CHOOSE:
			if int(args.get("offer_generation", 0)) <= 0 or int(args.get("choice_index", -1)) < 0:
				return _result(false, "invalid_args", "时代奖励参数不完整。")
		COMMAND_FAMILY_FOUNDING_CHOOSE:
			if _economy_facade == null:
				return _result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
			if int(args.get("offer_id", 0)) <= 0 or int(args.get("generation", 0)) <= 0 \
					or int(args.get("choice_index", -1)) < 0:
				return _result(false, "invalid_args", "家族扶持参数不完整。")
		COMMAND_IDEOLOGY_OFFER, COMMAND_IDEOLOGY_REROLL:
			if _ideology_facade == null:
				return _result(false, "runtime_unavailable", "理念系统尚未就绪，请稍后再试。")
		COMMAND_IDEOLOGY_CHOOSE:
			if _ideology_facade == null:
				return _result(false, "runtime_unavailable", "理念系统尚未就绪，请稍后再试。")
			if int(args.get("offer_generation", 0)) <= 0 or \
					int(args.get("choice_index", -1)) < 0 or \
					int(args.get("choice_index", -1)) >= 5:
				return _result(false, "invalid_args", "理念候选代际或选项无效。")
		COMMAND_IDEOLOGY_EQUIP, COMMAND_IDEOLOGY_UNEQUIP, \
				COMMAND_IDEOLOGY_PROMOTE:
			if _ideology_facade == null:
				return _result(false, "runtime_unavailable", "理念系统尚未就绪，请稍后再试。")
			if int(args.get("ideology_id", -1)) < 0:
				return _result(false, "invalid_args", "理念标识无效。")
		COMMAND_PROCUREMENT_SET_POLICY:
			if not args.has("treasury_share_bp") or not args.has("research_share_bp"):
				return _result(false, "invalid_args", "国家购买预算参数不完整。")
		COMMAND_NARRATIVE_CHOOSE:
			if int(args.get("offer_id", 0)) <= 0 \
					or int(args.get("offer_generation", 0)) <= 0 \
					or int(args.get("option_index", -1)) < 0:
				return _result(false, "invalid_args", "事件选项参数无效。")
		COMMAND_MILITARY_FORCE_TARGET:
			var target_mode := int(args.get("mode", -1))
			if target_mode < 0 or target_mode > 1:
				return _result(false, "invalid_args", "目标兵力模式无效。")
			if int(args.get("value", -1)) < 0:
				return _result(false, "invalid_args", "目标兵力不能为负。")
		COMMAND_MILITARY_QUALITY_POLICY:
			var quality_policy := int(args.get("policy", -1))
			if quality_policy < 0 or quality_policy > 1:
				return _result(false, "invalid_args", "品质策略无效。")
		COMMAND_MILITARY_AUTO_RETRAIN, COMMAND_MILITARY_LEVY, \
				COMMAND_MILITARY_AUTO_DISCHARGE:
			if not args.has("enabled"):
				return _result(false, "invalid_args", "军事开关缺少开关值。")
		COMMAND_MILITARY_BARRACKS:
			if int(args.get("cell", -1)) < 0 or not args.has("paused"):
				return _result(false, "invalid_args", "兵营命令缺少地块或状态。")
		COMMAND_MILITARY_TRAIN:
			if int(args.get("cell", -1)) < 0 or String(args.get("to", "")).is_empty() \
					or int(args.get("count", 0)) <= 0:
				return _result(false, "invalid_args", "训练命令缺少地块、兵种或人数。")
		COMMAND_MILITARY_STATE_BUILD, COMMAND_MILITARY_STATE_DEMOLISH:
			if not args.get("count", 1) is int or args.get("count", 1) not in CONSTRUCTION_COUNTS \
					or (id == COMMAND_MILITARY_STATE_DEMOLISH and args.get("count", 1) != 1):
				return _result(false, "invalid_args", "建筑数量无效。")
			if int(args.get("cell", -1)) < 0 or int(args.get("building", -1)) < 0:
				return _result(false, "invalid_args", "官营建筑命令缺少地块或建筑。")
		COMMAND_MILITARY_WAGE:
			var wage_mode := int(args.get("mode", -1))
			if wage_mode < 0 or wage_mode > 1:
				return _result(false, "invalid_args", "军饷模式无效。")
			if int(args.get("value", 0)) < 0:
				return _result(false, "invalid_args", "军饷不能为负。")
		COMMAND_MILITARY_RESERVE, COMMAND_MILITARY_MOBILIZATION:
			if not args.get("tier") is int or args.tier < 0 or args.tier > 3:
				return _result(false, "invalid_args", "请选择有效的军需政策档位。")
		COMMAND_MILITARY_PROCUREMENT:
			var procurement_bp := int(args.get("bp", -1))
			if procurement_bp < 0 or procurement_bp > 10000:
				return _result(false, "invalid_args", "军需采购份额必须在 0–100% 之间。")
		COMMAND_MILITARY_BUDGET:
			# `-1` 是「本次不改」（沿用原生当前值），所以通道份额的合法区间是
			# -1..10000；总份额不接受 -1：它要么启用信封，要么就是 0（关闭）。
			var total_bp := int(args.get("total_bp", -1))
			if total_bp < 0 or total_bp > 10000:
				return _result(false, "invalid_args", "军事预算份额必须在 0–100% 之间。")
			for key in ["wage_bp", "upkeep_bp", "procurement_bp"]:
				if not args.has(key):
					continue
				var channel_bp := int(args[key])
				if channel_bp < -1 or channel_bp > 10000:
					return _result(false, "invalid_args", "军事通道份额必须在 0–100% 之间。")
		COMMAND_MILITARY_CORPS_MOVE, COMMAND_MILITARY_CORPS_HOLD, COMMAND_MILITARY_CORPS_STOP, COMMAND_MILITARY_CORPS_EXPLORE, COMMAND_MILITARY_CORPS_SPLIT, COMMAND_MILITARY_CORPS_MERGE:
			if not args.get("corps_id") is int or args.corps_id <= 0 or args.has("army"):
				return _result(false, "invalid_args", "请选择一个军团。")
			if id in [COMMAND_MILITARY_CORPS_MOVE, COMMAND_MILITARY_CORPS_EXPLORE] and (not args.get("cell") is int or args.cell < 0):
				return _result(false, "invalid_args", "请在地图上选择目标。")
			if id == COMMAND_MILITARY_CORPS_EXPLORE and (not args.get("radius") is int or args.radius < 1 or args.radius > 6):
				return _result(false, "invalid_args", "请选择 1–6 格的侦查半径。")
			if id == COMMAND_MILITARY_CORPS_EXPLORE and args.has("count"):
				return _result(false, "invalid_args", "侦查由整个军团执行。")
			if id in [COMMAND_MILITARY_CORPS_SPLIT, COMMAND_MILITARY_CORPS_MERGE]:
				if not args.get("count") is int or args.count <= 0 or (id == COMMAND_MILITARY_CORPS_MERGE and args.count == args.corps_id):
					return _result(false, "invalid_args", "请核对人数或合并对象。")
		COMMAND_MILITARY_CORPS_OPEN_FRONT:
			if not args.get("corps_id") is int or args.corps_id <= 0:
				return _result(false, "invalid_args", "请选择一个空闲军团。")
			if not args.get("segment_id") is int or args.segment_id <= 0:
				return _result(false, "invalid_args", "请选择一段敌方边境。")
		COMMAND_MILITARY_WAR_STRATEGY:
			if not args.get("war_id") is int or args.war_id <= 0 or not args.get("strategy") is int or args.strategy < 0 or args.strategy > 3:
				return _result(false, "invalid_args", "请选择战争和有效的指挥策略。")
		COMMAND_MILITARY_CORPS_ASSIGN_WAR, COMMAND_MILITARY_CORPS_APPLY_TEMPLATE, COMMAND_MILITARY_CORPS_DEPLOY_BATCH:
			var ids = args.get("corps_ids")
			if not ids is PackedInt64Array or ids.is_empty() or ids.size() > 256 or args.has("corps_id"):
				return _result(false, "invalid_args", "请一次选择 1 至 256 个军团。")
			var previous := 0
			for group in ids:
				if group <= previous:
					return _result(false, "invalid_args", "军团编号必须递增且不重复。")
				previous = group
			if id == COMMAND_MILITARY_CORPS_ASSIGN_WAR:
				if not args.get("war_id") is int or args.war_id <= 0 or args.has("front_id") or args.has("template_id") or args.has("int_pairs"):
					return _result(false, "invalid_args", "请选择当前战争。")
			elif id == COMMAND_MILITARY_CORPS_APPLY_TEMPLATE:
				var quotas = args.get("int_pairs")
				if not args.get("template_id") is int or args.template_id <= 0 or args.has("front_id") \
						or not quotas is PackedInt32Array or quotas.size() % 2 or quotas.size() > 128:
					return _result(false, "invalid_args", "请确认模板和编制定额。")
			elif not args.get("front_id") is int or args.front_id <= 0 or args.has("template_id") or args.has("int_pairs"):
				return _result(false, "invalid_args", "请选择一条战线。")
		COMMAND_MILITARY_CORPS_ASSIGN_FRONT, COMMAND_MILITARY_CORPS_RECALL, COMMAND_MILITARY_FRONT_SET_ORDER, COMMAND_MILITARY_FRONT_SET_OBJECTIVE:
			if id != COMMAND_MILITARY_CORPS_RECALL and (not args.get("front_id") is int or args.front_id <= 0):
				return _result(false, "invalid_args", "请选择战线。")
			if id == COMMAND_MILITARY_FRONT_SET_OBJECTIVE:
				if not args.get("objective") is int or args.objective < -1:
					return _result(false, "invalid_args", "请选择战线目标。")
			elif id == COMMAND_MILITARY_FRONT_SET_ORDER:
				if not args.get("order") is int or args.order < 0 or args.order > 3:
					return _result(false, "invalid_args", "请选择有效的战线指令。")
			elif not args.get("corps_id") is int or args.corps_id <= 0:
				return _result(false, "invalid_args", "请选择军团。")
		COMMAND_MILITARY_CORPS_CREATE, COMMAND_MILITARY_CORPS_TEMPLATE, COMMAND_MILITARY_CORPS_EDIT, COMMAND_MILITARY_CORPS_REMOVE:
			var rally = args.get("rally_cell", -1)
			if not rally is int or rally < -1 or rally > 2147483647:
				return _result(false, "invalid_args", "集结地编号无效。")
			var ref_id = args.get("other", 0)
			if not ref_id is int or ref_id < 0 or (ref_id == 0 and id in [COMMAND_MILITARY_CORPS_EDIT, COMMAND_MILITARY_CORPS_REMOVE]):
				return _result(false, "invalid_args", "请选择军团或模板。")
			var pairs = args.get("int_pairs", PackedInt32Array())
			if not pairs is PackedInt32Array or pairs.size() % 2 != 0 or pairs.size() > 128:
				return _result(false, "invalid_args", "编制需要成对的兵种和人数。")
			if not args.get("name", "") is String or not args.get("priority", 1) is int:
				return _result(false, "invalid_args", "军团名称或补员优先级格式错误。")
		COMMAND_MILITARY_ARMY_STATION, COMMAND_MILITARY_ARMY_STOP:
			if int(args.get("army", 0)) <= 0:
				return _result(false, "invalid_args", "部队句柄无效。")
		COMMAND_MILITARY_ARMY_EXPLORE:
			if int(args.get("army", 0)) <= 0 or int(args.get("cell", -1)) < 0:
				return _result(false, "invalid_args", "探路命令缺少部队或中心格。")
			var explore_radius := int(args.get("radius", 0))
			if explore_radius < 1 or explore_radius > 6:
				return _result(false, "invalid_args", "探查半径必须在 1–6 格之间。")
			var explore_cells = args.get("cells", PackedInt32Array())
			if not explore_cells is PackedInt32Array \
					or (explore_cells as PackedInt32Array).size() > 256:
				return _result(false, "invalid_args", "探查范围上限为 256 格。")
		COMMAND_MILITARY_WAR_DECLARE, COMMAND_MILITARY_WAR_OBJECTIVE:
			var declaring := id == COMMAND_MILITARY_WAR_DECLARE
			var target = args.get("target" if declaring else "war_id", 0)
			var aim = args.get("aim", 0 if declaring else -1)
			var value = args.get("aim_value", 0)
			if not target is int or target == 0 or (not declaring and target < 0):
				return _result(false, "invalid_args", "缺少目标国家或战争编号。")
			if not aim is int or not value is int or aim < 0 or aim > 3 or \
					(aim in [0, 2] and value != 0) or (aim == 1 and (not args.has("aim_value") or value < 0)) or \
					(aim == 3 and (value < 100 or value > 100000000 or value % 100 != 0)):
				return _result(false, "invalid_args", "请检查战争诉求、地区或赔款金额。")
		COMMAND_MILITARY_PEACE_PROPOSE:
			if int(args.get("war_id", 0)) <= 0:
				return _result(false, "invalid_args", "和议需要战争标识。")
			if not args.get("terms", null) is Array:
				return _result(false, "invalid_args", "和议条款格式无效。")
		COMMAND_MILITARY_PEACE_RESPOND:
			if int(args.get("proposal", 0)) <= 0 or not args.has("accept"):
				return _result(false, "invalid_args", "和议答复缺少对方的提议或结果。")
		COMMAND_DIPLOMACY_OPEN_BORDERS, COMMAND_DIPLOMACY_NON_AGGRESSION, COMMAND_DIPLOMACY_ALLIANCE, COMMAND_DIPLOMACY_DEFENSIVE_PACT, COMMAND_DIPLOMACY_TRADE_AGREEMENT, COMMAND_DIPLOMACY_EMBARGO:
			var dip_target = args.get("target", 0)
			if not dip_target is int or dip_target == 0:
				return _result(false, "invalid_args", "缺少目标国家。")
		COMMAND_DIPLOMACY_TRADE_PROPOSE:
			var tr_target = args.get("target", 0)
			var tr_items = args.get("items", null)
			if not tr_target is int or tr_target == 0 or not tr_items is Array or (tr_items as Array).is_empty() or (tr_items as Array).size() > 16:
				return _result(false, "invalid_args", "交易清单无效或为空。")
		COMMAND_DIPLOMACY_TRADE_STANCE, COMMAND_DIPLOMACY_GIFT:
			var target = args.get("target", 0)
			if not target is int or target == 0:
				return _result(false, "invalid_args", "缺少目标国家。")
			if id == COMMAND_DIPLOMACY_TRADE_STANCE and not DIPLOMACY_STANCES.has(args.get("stance", "")):
				return _result(false, "invalid_args", "未知的贸易政策。")
			if id == COMMAND_DIPLOMACY_GIFT and not args.get("tier", -1) in [0, 1, 2]:
				return _result(false, "invalid_args", "未知的礼单。")
		COMMAND_DIPLOMACY_TARIFF_DEFAULT:
			var td_target = args.get("target", 0)
			var mult_bp = args.get("mult_bp", 10000)
			var td_dir = args.get("direction", 0)
			if not td_target is int or td_target == 0 or not mult_bp is int or mult_bp < -20000 or mult_bp > 50000:
				return _result(false, "invalid_args", "双边关税倍率超出有效范围（-200% 补贴至 500% 关税）。")
			if not td_dir is int or not td_dir in [0, 1, 2]:
				return _result(false, "invalid_args", "未知的双边关税方向。")
		COMMAND_DIPLOMACY_TARIFF_GOOD:
			var tg_target = args.get("target", 0)
			var good_id = args.get("good", -1)
			var good_mult = args.get("mult_bp", -1)
			var tg_dir = args.get("direction", 0)
			if not tg_target is int or tg_target == 0 or not good_id is int or good_id < 0:
				return _result(false, "invalid_args", "缺少目标国家或物资编号。")
			if not good_mult is int or good_mult > 50000:
				return _result(false, "invalid_args", "单物资关税倍率超出有效范围。")
			if not tg_dir is int or not tg_dir in [0, 1, 2]:
				return _result(false, "invalid_args", "未知的双边关税方向。")
	return _result(true, "ok", "")


static func _tax_item_exists(facade, kind: int, item_id: StringName) -> bool:
	if facade == null or not facade.has_method("native_catalog"):
		return false
	var key := ""
	match kind:
		0: key = "profession_ids"
		1, 3, 4: key = "good_ids"
		2: key = "building_type_ids"
		_: return false
	var ids: PackedStringArray = facade.native_catalog().get(key, PackedStringArray())
	return ids.find(String(item_id)) >= 0


static func _tax_rate_basis_points(args: Dictionary) -> int:
	if args.has("rate_basis_points"):
		return int(args.get("rate_basis_points", 0))
	if args.has("absolute_amount"):
		return int(args.get("absolute_amount", 0))
	return int(round(float(args.get("rate_percent", 0.0)) * 100.0))


static func _tax_assessment_mode(args: Dictionary) -> int:
	return int(args.get("tax_assessment_mode", args.get("assessment_mode", 0)))


static func _result(ok: bool, code: String, message: String) -> Dictionary:
	return {"ok": ok, "code": code, "message": message}


static func _confirmation_error_message(reason: String) -> String:
	match reason:
		"era_reward_offer_generation_stale":
			return "这组时代奖励已过期，请查看当前候选。"
		"era_reward_choice_invalid":
			return "这个时代奖励选项无效。"
		"family_founding_offer_missing", "family_founding_offer_stale":
			return "这组家族候选已过期，请查看当前候选。"
		"family_district_unavailable":
			return "地块已移出行政区或区内立族名额已满。"
		"family_founding_offer_already_chosen":
			return "这组家族候选已经选择。"
		"family_founding_offer_not_player":
			return "只能选择本国地块的家族候选。"
		"family_founding_choice_invalid":
			return "这个家族扶持选项无效。"
	return reason
