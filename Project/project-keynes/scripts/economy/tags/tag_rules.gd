extends RefCounted
## 派生标签的纯规则：只看一组数字，不读世界、不碰快照、不缓存。
##
## 像 bond_ledger / stabilization_rule 一样可在无世界、无原生扩展下单测。
## 服务层（country_tag_service.gd）负责采集快照、按日刷新、缓存瞬时内存。
##
## 标签是稳定 ID（StringName），可直接写进 .tres 的 Trigger 条件。
## 规则全部是阈值判定，无随机；同一组输入永远得到同一组标签。
## 阈值集中为常量，方便平衡时只改一处。

## ---- 国家画像 -----------------------------------------------------------
## sector_units 是 PackedInt64Array，按部门顺序；这里用最大部门占比判定。
const AGRI_SECTOR := 0          # 部门索引：农业（按目录顺序，见 economy catalog）
const PROFILE_HHI_FARM_BP := 4000   # 农业占比 ≥40% → 农业国
const PROFILE_HHI_TRADE_BP := 3000  # 净贸易/产出 ≥30% → 贸易枢纽
const PROFILE_MILITARY_BP := 2000   # 军事部门占比 ≥20% → 战争经济
const PROFILE_MANUFACTURE_BP := 4000 # 制造部门合计 ≥40% → 制造型

## ---- 财政 ---------------------------------------------------------------
const FISCAL_FRAGILE_BP := 12000    # 债务/年收入 >120% → 财政脆弱
const FISCAL_HIGH_SAVING_BP := 5000 # 国库现金/年支出 >50% → 高储蓄
const FISCAL_HIGH_DEBT_BP := 6000   # 债务/年收入 >60% → 高负债

## ---- 结构 ---------------------------------------------------------------
const STRUCTURE_MONOCROP_BP := 5000  # 单一商品占产出 >50% → 单一作物依赖
const STRUCTURE_HHI_CONCENTRATED := 6000 # HHI >0.6 → 产业集中
const STRUCTURE_TRADE_OPEN_BP := 5000    # 进出口/产出 >50% → 外贸敞口高

## ---- 地块 ---------------------------------------------------------------
const CELL_ECSTRESS_Q16 := 52428   # 0.8 in Q16 → 生态压力
const CELL_FRONTIER_DIST := 6      # 距首都 >6 格 → 边疆


## view 全部是可选数字；缺失时该维度不产标签（不臆测）。
## 返回 PackedStringArray 的稳定标签 ID（排序去重）。
static func derive(view: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	_profile(out, view)
	_fiscal(out, view)
	_structure(out, view)
	_cell(out, view)
	return out


static func _profile(out: PackedStringArray, view: Dictionary) -> void:
	var sector_units: Array = view.get("sector_units", [])
	if not sector_units.is_empty():
		var total := 0
		for value in sector_units:
			total += maxi(0, int(value))
		if total > 0:
			var farm := _bp(sector_units, AGRI_SECTOR, total)
			var military := _bp(sector_units, 4, total)  # 军事部门索引 4
			if farm >= PROFILE_HHI_FARM_BP:
				out.append(&"country.agricultural")
			if military >= PROFILE_MILITARY_BP:
				out.append(&"country.war_economy")
			# 制造型：除农业、矿业、军事外的主要部门合计。
			var manufacture := total - int(sector_units[0]) - int(sector_units[1]) \
				- _qty(sector_units, 4)
			if manufacture * 10000 / total >= PROFILE_MANUFACTURE_BP:
				out.append(&"country.manufacturing")
	# 贸易枢纽：净贸易相对产出。
	var trade_bp := int(view.get("net_trade_bp", 0))
	var output := int(view.get("output_per_day", 0))
	if output > 0 and trade_bp * 10000 / output >= PROFILE_HHI_TRADE_BP:
		out.append(&"country.trade_hub")
	# 资源型：矿业部门占比。
	var mining_bp := int(view.get("mining_share_bp", 0))
	if mining_bp >= 4000:
		out.append(&"country.resource")


static func _fiscal(out: PackedStringArray, view: Dictionary) -> void:
	var income := int(view.get("income_per_day", 0))
	var debt := int(view.get("debt", 0))
	var cash := int(view.get("treasury_cash", 0))
	var expense := int(view.get("expense_per_day", 0))
	if income > 0:
		var debt_bp := debt * 10000 / (income * 360)
		if debt_bp >= FISCAL_FRAGILE_BP:
			out.append(&"fiscal.fragile")
		elif debt_bp >= FISCAL_HIGH_DEBT_BP:
			out.append(&"fiscal.high_debt")
		else:
			out.append(&"fiscal.balanced")
	if expense > 0 and cash * 10000 / (expense * 360) >= FISCAL_HIGH_SAVING_BP:
		out.append(&"fiscal.high_saving")


static func _structure(out: PackedStringArray, view: Dictionary) -> void:
	var shares: Array = view.get("good_output_shares_bp", [])
	if not shares.is_empty():
		var max_share := 0
		# HHI 用 0-10000 尺度：每项是 (bp/100)^2，三项各 3333 → 约 3333。
		var hhi := 0
		for value in shares:
			var bp := maxi(0, int(value))
			max_share = maxi(max_share, bp)
			var pct := bp / 100  # 0-100
			hhi += pct * pct
		if max_share >= STRUCTURE_MONOCROP_BP:
			out.append(&"structure.monocrop")
		if hhi >= STRUCTURE_HHI_CONCENTRATED:
			out.append(&"structure.concentrated")
	var trade_open := int(view.get("trade_open_bp", 0))
	if trade_open >= STRUCTURE_TRADE_OPEN_BP:
		out.append(&"structure.trade_exposed")


static func _cell(out: PackedStringArray, view: Dictionary) -> void:
	if not bool(view.get("is_cell", false)):
		return
	var stress := int(view.get("eco_stress_q16", 0))
	if stress >= CELL_ECSTRESS_Q16:
		out.append(&"cell.ecological_stress")
	var distance := int(view.get("distance_to_capital", 0))
	if distance >= CELL_FRONTIER_DIST:
		out.append(&"cell.frontier")
	var belt := String(view.get("industry_belt", ""))
	if not belt.is_empty():
		out.append(StringName("cell.belt." + belt))


static func _bp(sector_units: Array, index: int, total: int) -> int:
	return _qty(sector_units, index) * 10000 / total


static func _qty(sector_units: Array, index: int) -> int:
	if index < 0 or index >= sector_units.size():
		return 0
	return maxi(0, int(sector_units[index]))


## 稳定化：排序去重，供缓存比较与哈希。
static func normalize(tags: PackedStringArray) -> PackedStringArray:
	var arr := PackedStringArray(tags)
	# 排序用字符串数组；PackedStringArray 本身没有 sort，转 Array 再排。
	var list: Array = []
	for tag in arr:
		list.append(String(tag))
	list.sort()
	var out := PackedStringArray()
	var previous := ""
	for value in list:
		if String(value) != previous:
			out.append(StringName(value))
			previous = String(value)
	return out
