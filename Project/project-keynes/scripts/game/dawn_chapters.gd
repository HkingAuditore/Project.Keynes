extends RefCounted

const MAP := "res://data/world/maps/DawnValley_Relief.pkmap"
const TITLES := ["河谷的第一天", "让族人有活干", "集市上的粮食", "氏族的钱袋", "未知的土地", "两座聚落", "守卫家园", "河谷之外"]
const CHECKPOINTS := ["opening", "work", "market", "budget", "frontier", "rule", "guard", "envoy"]
const STEPS := [
	["home", "clock", "speed"],
	["population", "resources", "build", "production", "harvest"],
	["market", "consumer", "decision", "reinvest"],
	["treasury", "tax", "review"],
	["technology", "dispatch", "land", "settlement"],
	["politics", "district", "ideology"],
	["military", "lodge", "recruit", "station", "expenses"],
	["diplomacy", "peace", "recap"],
]
# 目标、长老短句、实景操作、定位入口、求助说明。
const CONTENT := {
	"founding":["选一户家族立族", "谁的家风适合这片河谷？", "展开家族候选，比较家风", "founding", "看看家风在哪些地方生效，再选择一户。其余候选将离开。"],
	"home":["河谷立族", "这是我们的家。看看住在这里的族人。", "选中母城，打开地块档案", "home", "点击地图上的母城。家族页可查看选中的家族与家风。"],
	"clock":["让时间流动", "时间走起来，族人才会开始劳作。", "点击暂停键，切换到运行", "clock", "按空格可暂停或继续。处理待答事项后才能继续。"],
	"speed":["调整时间倍率", "等待收成时，可以让日子过得快一些。", "点击倍率，切换速度", "speed", "长按倍率可以直接选择速度。需要仔细查看数字时再暂停。"],
	"population":["看看有多少人需要工作", "先看看哪些族人还在寻找生计。", "查看母城人口与就业", "population", "打开经济页的人口栏，比较就业人数与可用岗位。"],
	"resources":["看看母城的资源", "先看土地能提供什么，再决定造什么。", "打开母城地理页", "resources", "查看资源储量和地形。采集依赖自然资源，加工依赖原料。"],
	"build":["投资一项基础产业", "选一项有原料、付得起的生计。", "核对费用与岗位，确认营造", "build", "优先尝试采集或农业。缺料时检查市场库存，钱不够时查看国库。"],
	"production":["等工人到岗并开工", "让时间继续，看看这项投资能产出什么。", "查看雇员和实际产出", "production", "关闭营造窗口，等待一次生产结算。缺工看人口，缺料看市场，停产看建筑详情。"],
	"harvest":["第一季的收获", "有人工作，土地上的收获才能进入集市。", "追踪商品去向", "production", "同一地块同类产业按经营组展示。扩建后的产出包含原有产业。"],
	"market":["追踪商品去向", "库存是存下来的货，成交才是卖出去的货。", "对照库存、成交和价格", "market", "库存属于商人。查看同种商品的供应、成交和价格，国库物资另计。"],
	"consumer":["族人买得起吗？", "有货也得买得起。看看收入和需求满足。", "查看人口收入与需求", "population", "对比一个职业的收入和财富。收入是本期所得，财富是已有积累。"],
	"decision":["你想先改善什么？", "货少可以扩产，钱少先看看负担。", "自行选择下一步", "market", "选扩产可再投资一次，选购买力可先核对税收。两条路线都能继续。"],
	"reinvest":["独立再投资一次", "这一次，你来决定该扩建哪项产业。", "找到营造入口，确认一次投资", "build", "比较原料、需求和可用劳力，核对支出。选择跳过可直接查看财政。"],
	"treasury":["为开拓留出预算", "出发前，先看看氏族的钱袋。", "查看国库和日常开支", "treasury", "营造和开拓都要花钱。比较国库余额与每天的支出。"],
	"tax":["微调全国默认税率", "所得税会改变族人拿到手的钱。", "小幅调整默认税率，回车提交", "tax", "记下原值，尝试调整一个百分点。职业或商品例外规则单独计算。"],
	"review":["核对税率与实收", "收入和成交也会影响实收。", "等结算后对照昨日税收", "review", "可在全国默认税率中填回原值。同期余额还受其他收支影响。"],
	"technology":["研究战团组织", "先研究「思考」，再安排「战团组织」。", "将战团组织加入研究队列", "technology", "查看战团组织的研究条件，先完成未满足的前置科技，确保研究领域有分配。"],
	"dispatch":["选择第二处家园", "比较两处土地的资源和路程。", "选择家族、目的地并派遣", "dispatch", "点选已探索的无主地，核对人口、预算与物资。源分支至少留下一人。"],
	"land":["跟随开拓队", "留意物资筹备，让队伍平安抵达。", "查看开拓进度", "land", "筹备停滞时核对市场库存与预算。队伍返程可以再次派遣。"],
	"settlement":["新的家园", "两座聚落有了共同的政务。", "定位新聚落，查看当地资源", "settlement", "比较两地的人口与资源，再查看政务。"],
	"politics":["管理两座聚落", "现在，我们需要共同的规矩。", "打开政务，查看体制与区划", "politics", "体制决定国库营造权限。未划区的聚落不能新立族。"],
	"district":["调整行政区划", "先看新地归属，给母城所在的区取个名字。", "选中母城区，点击改名并保存", "district", "超出治理范围时，新地暂时未划区。可在现有行政区改名，或在满足条件时调整辖区。"],
	"ideology":["选择氏族的理念", "选择适合两地发展的理念。", "抽取或装备一项理念", "ideology", "检查理念点、阶层支持和可用槽位。暂时无法抽取时可跳过。"],
	"military":["组织守卫", "守卫家园也要有人手和装备。", "完成战团组织后打开军事", "military", "若军事尚未开放，回科技页核对战团组织研究。查看兵员、装备和费用。"],
	"lodge":["为新兵建营", "战士营地提供训练名额。", "在母城营造战士营地", "lodge", "核对建材、费用和营地容量。继续时间等待施工。"],
	"recruit":["组建巡卫军团", "民兵在和平时休编，选征召兵。", "新建军团，编入两名征召兵", "military", "在地图上选择母城作为集结地，保存编制。两名征召兵在平时提供一个常驻岗位。训练需要时间。"],
	"station":["部署一支部队", "让守卫沿边境巡视。", "点选新聚落，确认行军", "military", "到岗后选择行军，在地图上点选新聚落并确认。继续时间等待军团抵达。"],
	"expenses":["核对军费", "军队驻扎后，也需要持续供养。", "查看财政支出", "treasury", "查看军费和国库余额，给产业与物资采购留出预算。"],
	"diplomacy":["发现河谷之外的国家", "边境之外，也有人建立了家园。", "发现邻国后查看外交名录", "diplomacy", "未发现邻国时，派部队向边境探索。只有已经发现的国家才会进入名录。"],
	"peace":["尝试一次和平外交", "看看邻国如何回应我们的善意。", "选择邻国，赠礼或提出和平协议", "diplomacy", "检查关系、费用和资格。对方拒绝提议也能学到原因。"],
	"recap":["氏族的黎明", "往后的路，就由你来决定了。", "继续经营我的国家", "home", "随时可从氏族纪事查阅各项经营方法。"],
}


static func is_dawn(base: Dictionary) -> bool:
	return base.get("pkmap_path") == MAP and base.get("dawn_scenario") == 1


static func config() -> NewGameConfig:
	var result := NewGameConfig.create_default()
	result.base.map_source = NewGameConfig.MAP_SOURCE_PKMAP
	result.base.pkmap_path = MAP
	result.base.dawn_scenario = 1
	result.base.initial_seed = 7321
	result.base.difficulty = 0
	result.country.name = "河谷氏族"
	result.country.foreign_count = 5
	return result


static func lesson(id: String) -> Dictionary:
	var entry: Array = CONTENT[id]
	var chapter := 0
	for i in STEPS.size():
		if id in STEPS[i]:
			chapter = i
			break
	return {"id":id, "chapter_id":chapter, "chapter":TITLES[chapter], "title":entry[0],
		"body":entry[1], "action":entry[2], "target":entry[3], "hint":entry[4]}


static func supply_start(start: Dictionary, goods_scale: int) -> void:
	# 预留「思考」与「战团组织」研究点。营地建材由国库从市场实际采购。
	start.starter_treasury_quantity = 3220 * goods_scale
	var lodge = preload("res://data/economy/buildings/warrior_lodge.tres")
	start.starter_construction_selected_good_ids.append_array(lodge.construction_good_ids)
	start.starter_construction_selected_quantities.append_array(lodge.construction_quantities)
