extends RefCounted

const MAP := "res://data/world/maps/DawnValley_Relief.pkmap"
const TITLES := ["河谷的第一天", "让族人有活干", "集市上的粮食", "氏族的钱袋", "未知的土地", "两座聚落", "守卫家园", "河谷之外"]
const CHECKPOINTS := ["opening", "work", "market", "budget", "frontier", "rule", "guard", "envoy"]
const STEPS := [
	["home", "clock"],
	["population", "resources", "build", "speed", "production", "harvest"],
	["market", "consumer", "decision", "reinvest"],
	["treasury", "tax", "review"],
	["dispatch", "land", "settlement"],
	["politics", "ideology"],
	["technology", "knowledge", "military", "lodge", "recruit", "station", "expenses"],
	["diplomacy", "peace", "fieldwork", "recap"],
]
# 跳过只改变教学路径，不撤销已提交的游戏命令。提示、目录和进度共用同一组依赖。
const SKIP := {
	"build":{"omit":["speed", "production", "harvest"], "note":"将直接去集市，略过加速、到岗和收获。"},
	"production":{"omit":["harvest"], "note":"将直接去集市，略过本次收获报告。"},
	"tax":{"omit":["review"], "note":"将略过税收对照和恢复税率的练习。"},
	"technology":{"omit":["knowledge", "military", "lodge", "recruit", "station", "expenses"], "note":"将略过第六章的科研建筑与守卫训练。"},
	"dispatch":{"omit":["land", "settlement", "politics", "ideology", "station", "expenses", "fieldwork"], "note":"将略过新聚落、两地治理、驻防与新地查账。"},
	"land":{"omit":["settlement", "politics", "ideology", "station", "expenses", "fieldwork"], "note":"队伍仍可到达。本次略过新地治理、驻防与查账。"},
	"lodge":{"omit":["recruit", "station", "expenses"], "note":"将略过编组、驻防和军费练习。"},
	"recruit":{"omit":["station", "expenses"], "note":"将略过驻防和军费练习。"},
	"station":{"omit":["expenses"], "note":"将略过驻防后的军费对照。"},
	"diplomacy":{"omit":["peace"], "note":"将一并略过和平外交。"},
}
# 目标、极短原因、柔和路标、定位入口、备用说明。{home} 与 {new_city} 运行时替换为真实城市名。
const CONTENT := {
	"founding":["先选一户带领氏族的家族", "不同家族擅长的生计和家风条件不同，先比较一下再决定。", "点击{home}上方家徽，查看三户候选家族", "founding", "先看每张卡的家风与生效条件，再确认立族。"],
	"home":["先看看{home}的基本情况", "人口和就业决定了起步方向，我们先看看这里有多少族人。", "在地图上点击{home}，打开右侧聚落档案", "home", "点选{home}即可查看人口、资源与家族概况。"],
	"clock":["先把游戏时间暂停", "为了更好地查账和做决定，我们需要先把游戏时间暂停。", "点击右上角暂停键，或按空格键", "clock", "阅读与查账时可随时暂停，等待结算时再播放。"],
	"speed":["加快时间，等新建筑开工", "建筑建好后需要等工人到岗、原料到位，才会开始产出。", "点击右上角倍率键，可以加快时间", "speed", "左键加速，右键降速。"],
	"population":["看看聚落里谁还在找工作", "了解待业人数和岗位缺口，才知道该先扩产还是先补原料。", "在人口页点开一个职业，查看人数和待业", "population", "在{home}的经济 → 人口页查看各职业。"],
	"resources":["看看本地土地能提供什么", "采集靠野生资源，耕作靠旱地，储量决定了本地产能上限。", "在地理页点开一种资源，查看储量与变化", "resources", "在{home}的地理页查看自然资源。"],
	"build":["为族人建一座新建筑", "优先选本地有原料、市场有需求的产业，同时留意国库费用。", "在建造清单里点击绿色价格按钮即可动工", "build", "打开建造清单，核对原料、岗位与费用后再建。"],
	"production":["看看新岗位有没有开工", "建筑落成不等于盈利，缺人或缺料都会让新产业一直空转。", "留在建筑页，等待新产业招人并首次产出", "production", "缺工看人口页，缺料看物资页。"],
	"harvest":["看看第一笔投资的结果", "商品产出来后，我们得去市场看它卖不卖得动，避免盲目扩建。", "暂停时间，前往物资页核对供需与价格", "production", "接下来对照产出商品的日供给与日需求。"],
	"market":["看看新产出的商品卖得怎么样", "只看库存容易误判，把日供给、日需求和价格放在一起看更准。", "在物资页点开刚才产出的商品，看日供需", "market", "在{home}的经济 → 物资页查看商品。"],
	"consumer":["看看族人手里买不买得起", "就算货很充足，族人没钱买也会滞销，先看看大家的人均收支。", "在人口页点开一个职业，查看净收与积蓄", "population", "在人口页查看具体职业的收支与满意度。"],
	"decision":["现在适合继续扩产吗？", "缺货且有闲人就继续建；如果大家买不起或国库吃紧，先查税负。", "结合下方数据，决定下一步方向", "market", "根据市场供需与居民收支做决定。"],
	"reinvest":["趁势再投资一座产业", "结合刚才看到的市场缺口、原料和劳力，再选一座合适的建筑。", "在建造清单里点击绿色价格按钮即可扩建", "build", "优先选择本地有原料、市场有需求的建筑。"],
	"treasury":["为开拓新地留出预算", "国库和居民积蓄分开算，科研、建造和开拓都需要花国库的钱。", "打开经济里的国库页，查看余额与昨日支出", "treasury", "留意科研采购、工程支出与开拓采购等非税开销。"],
	"tax":["试着微调全国所得税", "降税能让居民多留些钱消费，但短期也会减少国库的现金流。", "在全国默认所得税里下调 1 个百分点", "tax", "在经济 → 税收的全国默认税制下修改并按回车。"],
	"review":["对比调税前后的实际税收", "实收还受收入和交易规模影响，降税未必会按同样比例少收钱。", "对照下方数据，看看实收与国库的变化", "review", "确认满意后可继续，也可一键恢复原税率。"],
	"dispatch":["挑选第二处安家的地方", "开拓会花国库物资并抽走人口，记得给{home}留足劳力。", "先点击地图上标出金圈的空白地块", "dispatch", "先点击地图上相邻的空白地块，再点右栏右上角的「开拓」。"],
	"land":["留意开拓队的进度", "队伍筹备时会采购市场物资，备齐后就会自动出发建立新聚落。", "在「进行中」页面查看筹备与行军进度", "land", "可加快时间等待队伍抵达并自动建城。"],
	"settlement":["看看新聚落有哪些资源", "新地资源决定了两座聚落的分工，不一定照搬母城的产业。", "点击{new_city}，打开地理页看资源", "settlement", "比较{new_city}与{home}的资源差异，规划互补产业。"],
	"politics":["看看{new_city}归哪片区管", "未归区的散地不能新立家族，归区决定了市场范围和家族名额。", "在行政区划里选中{new_city}所在行", "politics", "核对{new_city}当前的区划归属与市场范围。"],
	"ideology":["为两地挑选一项国策", "国策有作用范围和代价，而且每次抽取的理念点费用都会上涨。", "抽取理念后比较候选效果，再确认一项", "ideology", "先看理念点消耗、作用范围与负面代价再确认。"],
	"technology":["先研究「战团组织」", "这项科技用来解锁营地和军事面板，开拓本身并不依赖它。", "先将「思考」入队，再把「战团组织」入队", "technology", "「思考」是起点前置；「战团组织」完成才开放军事页。"],
	"knowledge":["建一座科研建筑产出科技值", "思考解锁了科研建筑，建好并有人到岗产出科技值，科研才能继续。", "在{home}的建造清单里切到「知识」建一座", "knowledge", "在建造清单切到「知识」分类，建造一座早期知识机构，等学者到岗即可产出科技值。"],
	"military":["看看组建守卫需要什么条件", "组建军团会抽走平民劳力，并带来持续的日常军饷开销。", "打开军事里的军团页，查看编制条件", "military", "等待战团组织研究完成后即可开放军事页。"],
	"lodge":["为新兵建一座战士营地", "有了战士营地才能训练新兵，动工前先看看建材和国库预算。", "在{home}的建造清单里找到战士营地", "lodge", "核对建材与国库费用后确认建造。"],
	"recruit":["组建一支小型巡卫军团", "征兵会占青壮劳力并每天发军饷，我们先从 2 人小编试起。", "选征召兵，把人数设为 2 后保存", "military", "保存后继续时间等待兵员到岗训练。"],
	"station":["派巡卫前往{new_city}驻防", "调兵可以保护新聚落，离城驻防期间同样会按日扣除军饷。", "点击选点按钮，再点两次{new_city}", "military", "第一次点击预览路线，再点同一格确认出发。"],
	"expenses":["核对一下守卫花了多少钱", "把近 30 日军饷和日常收支放在一起看，避免财政悄悄吃紧。", "打开国库页，对比军饷与日常收支", "treasury", "留足后续建造、科研与开拓的周转资金。"],
	"diplomacy":["认识河谷之外的邻国", "好感和摩擦决定了外交成本，先看清对方态度再决定是否投入。", "打开外交名录，查看对方的好感构成", "diplomacy", "已探索区域保留记录，视野决定能否看见近况。"],
	"peace":["试着开展一次和平外交", "送礼和条约都需要预算或让步，量力而行换取外部稳定。", "选一项和平协议或送礼，核对后再确认", "diplomacy", "核对费用与好感条件，合理提议也可能被拒。"],
	"fieldwork":["自己查一次{new_city}的供需", "别把存货当成日供给，用每天的流量来判断是真的缺还是真剩。", "在{new_city}物资页任选一种商品作答", "fieldwork", "自己在新聚落物资页选一种商品判断供需。"],
	"recap":["河谷就交给你来经营了", "以后做决定前，记得先看供需、劳力和国库，再安排扩张。", "点击下方按钮结束引导，自由经营国家", "home", "引导结束后仍可从角落随时翻看手册。"],
}


const REQUIRED_BUILDINGS := ["early_knowledge_institution", "warrior_lodge"]
const REQUIRED_TECHNOLOGIES := [
	"tech.early_knowledge_institution",
	"tech.military.war_bands",
]
const REQUIRED_UNITS := ["conscript"]
const CHAPTER_SPECS := [
	{"key": "opening", "warmup_days": 0},
	{"key": "work", "warmup_days": 0, "founding": true},
	{"key": "market", "warmup_days": 1, "founding": true, "starter_industry": true},
	{"key": "budget", "warmup_days": 1, "founding": true, "starter_industry": true},
	{"key": "frontier", "warmup_days": 1, "founding": true, "starter_industry": true},
	{"key": "rule", "warmup_days": 1, "founding": true, "starter_industry": true, "colonization": true},
	{"key": "guard", "warmup_days": 1, "founding": true, "starter_industry": true, "colonization": true, "ideology": true},
	{"key": "envoy", "warmup_days": 2, "founding": true, "starter_industry": true, "research": true, "colonization": true, "ideology": true, "lodge": true, "garrison": true},
]


static func is_dawn(base: Dictionary) -> bool:
	return base.get("pkmap_path") == MAP and base.get("dawn_scenario") == 1


static func start_chapter(base: Dictionary) -> int:
	if not is_dawn(base):
		return 0
	return clampi(int(base.get("dawn_chapter", 0)), 0, CHECKPOINTS.size() - 1)


static func chapter_spec(chapter: int) -> Dictionary:
	return CHAPTER_SPECS[clampi(chapter, 0, CHAPTER_SPECS.size() - 1)]


static func prior_steps(chapter: int) -> PackedStringArray:
	var result := PackedStringArray()
	if chapter <= 0:
		return result
	result.append("founding")
	for idx in range(mini(chapter, STEPS.size())):
		for step_id in STEPS[idx]:
			result.append(String(step_id))
	return result


static func config(chapter: int = 0) -> NewGameConfig:
	var result := NewGameConfig.create_default()
	result.base.map_source = NewGameConfig.MAP_SOURCE_PKMAP
	result.base.pkmap_path = MAP
	result.base.dawn_scenario = 1
	result.base.dawn_chapter = clampi(chapter, 0, CHECKPOINTS.size() - 1)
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
