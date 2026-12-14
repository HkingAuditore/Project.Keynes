class_name AnnualChronicleScribe
extends Node

## 润色只作用于正文。内存、磁盘和在途请求统一使用同一版本的底稿指纹。
signal finished(key: String, body: Dictionary)

const CACHE_DIR := "user://annual_work_reports"
const VERSION := 2
const REPHRASE := {
	"截至年末": "到年末", "比上年": "较上年", "比年初": "较年初",
	"本年": "本年度", "截至年末，全国已掌握科技共": "到年末，全国累计掌握科技", "增加": "增长", "减少": "下降",
	"合计": "共计", "各项税收收入": "税收总收入", "本年新增科技": "本年新掌握科技",
	"本年新竣工建筑共": "本年共竣工建筑", "年末全国总人口": "全国年末总人口",
	"对外贸易共成交": "跨国贸易共成交", "居民消费支出合计": "居民消费支出总计",
}
var _client = null
var _pending := {}
var _memory := {}


func configure(client) -> void:
	_client = client


func enabled() -> bool:
	return is_instance_valid(_client) and _client.can_polish_annual_report()


static func cache_key(model: Dictionary) -> String:
	return JSON.stringify([VERSION, model.country_name, model.year, model.era_name, model.draft]).sha256_text()


static func build_messages(model: Dictionary) -> Array:
	var rules := "你是政府工作报告编辑。润色下列中文底稿，仅返回含 review 和 problems 两个字符串数组的 JSON 对象。"
	rules += "保持每段的顺序、事实、判断和全部数据。按公文节奏把连续短句用逗号或分号衔接，保留段末句号。"
	rules += "只允许调整句读及使用以下同义替换，不要增删任何其他文字，不要给出建议。" + JSON.stringify(REPHRASE)
	var body := {"review": model.draft.review, "problems": model.draft.problems}
	return [{"role":"system", "content":rules}, {"role":"user", "content":JSON.stringify(body)}]


static func _canonical(text: String) -> String:
	var result := text.replace("；", "。").replace("，", "。")
	for source in REPHRASE:
		result = result.replace(REPHRASE[source], source)
	return result


static func validate(raw: String, draft: Dictionary) -> Dictionary:
	var json := JSON.new()
	var text := raw.strip_edges().trim_prefix("```json").trim_suffix("```").strip_edges()
	if json.parse(text) != OK or not json.data is Dictionary or json.data.size() != 2:
		return {}
	var body: Dictionary = json.data
	var length := 0
	for section in ["review", "problems"]:
		if not body.get(section) is Array or body[section].size() != draft[section].size():
			return {}
		for i in draft[section].size():
			var line: Variant = body[section][i]
			if not line is String or not line.ends_with("。") or _canonical(line) != _canonical(draft[section][i]):
				return {}
			length += line.length()
	return body if length <= 800 else {}


func cached(model: Dictionary) -> Dictionary:
	var key := cache_key(model)
	if _memory.has(key):
		return _memory[key]
	var path := CACHE_DIR.path_join(key + ".json")
	if not FileAccess.file_exists(path):
		return {}
	var body := validate(FileAccess.get_file_as_string(path), model.draft)
	if not body.is_empty():
		_memory[key] = body
	return body


func request(model: Dictionary) -> void:
	var key := cache_key(model)
	if _pending.has(key):
		return
	_pending[key] = true
	_client.request_text(build_messages(model), {"report_id": model.id}, 0.35, 40.0, _finish.bind(key, model.draft))


func _finish(result: Dictionary, key: String, draft: Dictionary) -> void:
	if not _pending.erase(key):
		return
	var body := validate(result.get("text", ""), draft) if result.get("ok", false) else {}
	if not body.is_empty():
		_memory[key] = body
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
		var file := FileAccess.open(CACHE_DIR.path_join(key + ".json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(body))
			file.close()
	finished.emit(key, body)
