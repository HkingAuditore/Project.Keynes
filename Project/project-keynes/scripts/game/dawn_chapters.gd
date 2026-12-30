extends RefCounted

const MAP := "res://data/world/maps/DawnValley_Relief.pkmap"
const TITLES := ["河谷的第一天", "让族人有活干", "集市上的粮食", "氏族的钱袋", "未知的土地", "两座聚落", "守卫家园", "河谷之外"]
const CHECKPOINTS := ["opening", "work", "market", "budget", "frontier", "rule", "guard", "envoy"]
const STEPS := [
	["home", "clock"],
	["population", "resources", "build", "speed", "production", "harvest"],
	["market", "consumer", "decision", "reinvest"],
	["treasury", "tax", "review"],
	["technology", "dispatch", "land", "settlement"],
	["politics", "district", "ideology"],
	["military", "lodge", "recruit", "station", "expenses"],
	["diplomacy", "peace", "fieldwork", "recap"],
]
# 跳过只改变教学路径，不撤销已提交的游戏命令。提示、目录和进度共用同一组依赖。
const SKIP := {
	"build":{"omit":["speed", "production", "harvest"], "note":"将直接去集市，略过加速、到岗和收获。"},
	"production":{"omit":["harvest"], "note":"将直接去集市，略过本次收获报告。"},
	"tax":{"omit":["review"], "note":"将略过税收对照和恢复税率的练习。"},
	"technology":{"omit":["military", "lodge", "recruit", "station", "expenses"], "note":"将略过第六章的守卫训练。"},
	"dispatch":{"omit":["land", "settlement", "politics", "district", "ideology", "station", "expenses", "fieldwork"], "note":"将略过新聚落、两地治理、驻防与新地查账。"},
	"land":{"omit":["settlement", "politics", "district", "ideology", "station", "expenses", "fieldwork"], "note":"队伍仍可到达。本次略过新地治理、驻防与查账。"},
	"lodge":{"omit":["recruit", "station", "expenses"], "note":"将略过编组、驻防和军费练习。"},
	"recruit":{"omit":["station", "expenses"], "note":"将略过驻防和军费练习。"},
	"station":{"omit":["expenses"], "note":"将略过驻防后的军费对照。"},
	"diplomacy":{"omit":["peace"], "note":"将一并略过和平外交。"},
}
# 目标、长老短句、实景操作、定位入口、求助说明。
const CONTENT := {
	"founding":["选一户家族立族", "母城临河。想先省粮，还是发展农田？", "点母城上方的家徽，比较三户家风", "founding", "先看每张卡的家风和生效条件。省粮能马上减轻负担，水利取决于河流与降雨。选定后其余候选会离开。"],
	"home":["认出母城", "河谷是我们的家。先认清母城和人口。", "点金圈里的母城，查看右侧人口", "home", "金色六边形是母城。档案右上显示人口，家族页能回看你刚才选中的家风。"],
	"clock":["先停下时间", "先让日期停住，慢慢看清谁需要工作。", "点右上角暂停键或按空格，让日期停住", "clock", "播放与暂停共用一个键。暂停时可以查账和发出请求，继续时间后才会结算。"],
	"speed":["等待第一次开工", "现在需要等工人到岗，可以让日子过快一点。", "点右上角的倍率，加快时间", "speed", "桌面左键切换倍率，右键回退。触屏轻点切换，长按选择。查数据时可再暂停。"],
	"population":["谁在找工作？", "岗位空着，也可能有人还没找到合适的活。", "母城 → 经济 → 人口，点一行看职业", "population", "请用右侧地块档案里的经济页。空岗需要合适的职业和劳力。先记住待业人数，扩建后再看新增岗位。"],
	"resources":["土地能提供什么？", "有野生资源可以采集，有旱地可以耕种。", "母城 → 地理，点一种资源看储量", "resources", "看储量和每日变化。资源正在减少时，别只看现有储量。原料不足的加工产业也可能停工。"],
	"build":["为族人添一个岗位", "先看本地原料，再看添一个岗位要花多少。", "点“建造”，核对岗位和费用再购买", "build", "母城档案左下角有建造入口。支付绿色按钮上的价格即可扩建。采集依赖野生资源，农业依赖耕地。"],
	"production":["新岗位开工了吗？", "有了岗位，还要有人到岗、有原料可用。", "对照扩建前后的到岗与产出", "production", "人员不足看人口，缺料看物资。到岗数字和产出都是本地同类产业的合计。"],
	"harvest":["第一笔投资的结果", "这是首次增员的记录。查查货卖得动吗？", "找回母城的物资页", "production", "先试着自己找。地块档案 → 经济 → 物资。到岗人数和产出包含同类旧产业。"],
	"market":["追踪商品去向", "库存是存下来的货，成交才是卖出去的货。", "打开物资页，点开刚才产出的商品", "market", "母城 → 经济 → 物资。比较市场日供给与日需求，本地产量另算。库存属于商人，国库物资另计。"],
	"consumer":["族人买得起吗？", "全城吃得饱，不代表每户都能存下钱。", "点开一个职业，看净收和人均积蓄", "population", "全城生存满足只反映生存需要。右侧全城满意度和各职业综合满意度还计入其他需求。净收为负时还要看存款和支出。"],
	"decision":["现在值得扩产吗？", "缺货先找能扩产的行业。有余货就查收支。", "根据供需和职业净收选一条路", "market", "扩产要再付一笔钱。查负担会先看国库与税收，不会自动改税。"],
	"reinvest":["独立再投资一次", "这一次，你来决定该扩建哪项产业。", "自己找到建造入口，确认一次投资", "build", "比较原料、需求和可用劳力。地块档案左下有建造入口。暂不投资可跳过本节。"],
	"treasury":["为开拓留出预算", "税收影响族人的余钱，也影响开拓的预算。", "打开国家经济的国库页，查看收支", "treasury", "国库和居民积蓄分开记账。看昨日实收、支出和上次建造花费。"],
	"tax":["微调全国所得税", "试着把所得税下调一个百分点。", "修改默认所得税，如 10% 改 9%，按回车", "tax", "经济 → 税收，调税范围选全国默认税制，点所得税。改默认税率，职业例外另计。结算后可恢复原值。"],
	"review":["核对税率与实收", "实际收了多少，还取决于收入和成交。", "比较两次结算，决定是否保留税率", "review", "教学卡记录首次对比，面板显示最近一天。国库余额还包括其他收支。"],
	"technology":["为守卫研究战团组织", "新家需要守卫，先学会组织战团。", "先研究“思考”，再研究“战团组织”", "technology", "把思考加入研究队列，继续时间。完成后在科技树选择战团组织。研究点按领域分配。"],
	"dispatch":["选择第二处家园", "比较土地与路程，先派一人，留足母城劳力。", "选家族和目的地，核对后派 1 人", "dispatch", "金圈只标已探索的候选地。先核对人数、路程和预算。改变人数会重新报价。"],
	"land":["跟随开拓队", "队伍得备齐物资才能出发。", "查看筹备进度，等队伍抵达", "land", "筹备停滞时核对市场库存与预算。队伍返程可以再次派遣。"],
	"settlement":["找到新的家园", "这里和母城的资源有什么不同？", "点新聚落，查看地理页的资源", "settlement", "两座聚落要一起治理。政务已经开放，接下来核对新地是否属于行政区。"],
	"politics":["新聚落归谁管？", "未归区的聚落不能新立族。", "政务 → 行政区划，选中新地所在的一行", "politics", "本次教学使用简单难度，全国共享商品市场。普通局按行政区分市场，跨市场供货需要运输。"],
	"district":["认出母城所在的区", "回到母城所在的区，为它取一个新名字。", "选母城区，点改名并保存", "district", "改名不会改变辖区。独立散地不属于现有行政区，检查治理范围与名额后再决定如何调区。"],
	"ideology":["为两地选择国策", "先看国策影响谁，再看要付出什么。", "抽取理念，在“选择国策”中确认", "ideology", "核对理念点、阶层支持和生效范围。已持有理念也可装备。暂时无法抽取可跳过。"],
	"military":["组织守卫", "兵员需要训练，还要为军饷留钱。", "完成战团组织后打开军事 → 军团", "military", "军事锁定时先回科技页完成战团组织。第一步是给新兵建营。"],
	"lodge":["为新兵建营", "战士营地提供训练名额。", "在母城建造战士营地", "lodge", "核对建材、费用和营地容量。继续时间等待施工。"],
	"recruit":["组建巡卫军团", "征召兵编制 2 人，和平时常驻 1 人。", "选征召兵，点人数输入 2，再保存", "military", "民兵平时休编。点人数直接输入，按回车确认。集结地选母城或跟随首都。保存后等待训练完成。"],
	"station":["让巡卫抵达新家", "让这支巡卫前往第二座聚落。", "选择行军目标，再点两次新聚落", "military", "首次点选金圈预览，再点同一格才出发。点错时可在确认前改选。"],
	"expenses":["守卫花了多少钱？", "驻防还要发军饷，别忘了留出建造的钱。", "对照近 30 日军饷和当前每日支出", "treasury", "军团的近 30 日实发军饷是累计值，国库的每日支出包括其他开销。"],
	"diplomacy":["认识河谷外的邻国", "先看好感，找出两国间的摩擦。", "查看外交名录和好感构成", "diplomacy", "接壤、民风和近期往来都会影响关系。此时只读名录，无需付款。未发现邻国可派部队探索。"],
	"peace":["尝试一次和平外交", "先看看对方愿意签约吗，再决定是否送礼。", "核对条件，选择和平协议或送礼", "diplomacy", "先看互不侵犯等条约的条件。送礼会花费国库资金。提议被拒也能从回应中了解原因。"],
	"fieldwork":["自己查一次供需", "换座聚落查账。别把存下的货当成每天的供给。", "在新聚落查一种物资，比较每天的供需", "fieldwork", "新聚落 → 经济 → 物资。点开一种商品，比较总需求与市场供给。找不到聚落时，可从教学卡直接打开物资页。"],
	"recap":["河谷交给你了", "扩产前先查市场，再看当地的劳力和原料。", "继续经营我的国家", "home", "教学局全国共享市场。普通局按行政区分市场，跨区要运输。收起后仍可从氏族纪事查阅。"],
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
