extends RefCounted
## 国债存档接入层：把 `pkb5` 段登记进项目既有的存档模块注册表。
##
## 只有这一个文件知道「国债需要被存档」。`country_bonds.gd` 只负责把自己的账本
## 导出成 Dictionary / 从 Dictionary 恢复，不引用任何存档类型；`player_game.gd`
## 只在启动时调一次 `ensure_registered()`。三处各自独立，删掉本文件游戏照常跑，
## 只是国债不再进存档。
##
## 段格式（`pkb5`，schema 1）：
##   {
##     "schema": 1,
##     "book": <BondBook.to_dict>,
##     "slot": 玩家国家在账本里的槽位,
##     "day": 最近一次结算日,
##     "issued_total": 累计发行,
##     "paid_total": 累计付息,
##     "sequence": POD 请求号游标
##   }
##
## 为什么要存 `sequence`：POD 只校验 request_id 非零且不重复，读档后游标归零会
## 撞上存档前用过的号，命令会被静默丢弃。游标必须跟着账本一起跨档。

const RuntimeStateProvider = preload("res://scripts/game/runtime_state_provider.gd")
const Book = preload("res://scripts/economy/bonds/bond_book.gd")

const PROVIDER_ID := &"pkb5"
const SCHEMA_VERSION := 1
const SECTION_ID := "pkb5"
## 账本要等国家和经济都恢复完才能安全落位。
static var RESTORE_AFTER := PackedStringArray(["pkcn", "ecp2"])

static var _registered := false
static var _registration: Dictionary = {}


## 登记一次即幂等。返回 {ok, code, message}；失败时原样上报，不吞错。
static func ensure_registered(save_service) -> Dictionary:
	if _registered:
		return _registration
	if save_service == null or not save_service.has_method("register_state_module"):
		return _error("save_service_missing", "找不到存档服务，国债不会进入存档。")
	var adapter := new()
	var provider = RuntimeStateProvider.new().configure(
		PROVIDER_ID, SCHEMA_VERSION, PackedStringArray([SECTION_ID]),
		Callable(adapter, "can_save"), Callable(adapter, "write_sections"),
		Callable(adapter, "restore_sections"), Callable(adapter, "state_hash"))
	# 账本是一棵普通 Dictionary，用 variant 编解码即可，不需要自定义字节格式。
	provider.configure_codecs({SECTION_ID: "variant"})
	# 老存档没有 pkb5：允许缺失，读档时得到空账本，而不是拒绝整份存档。
	provider.configure_compatibility(PackedInt32Array([SCHEMA_VERSION]), true)
	provider.retain_adapter(adapter)
	var result: Dictionary = save_service.register_state_module(provider, RESTORE_AFTER)
	_registration = result.duplicate(true)
	_registered = bool(result.get("ok", false))
	if not _registered:
		push_warning("[bond/save] 登记失败：%s" % JSON.stringify(result))
	return result


static func provider_id() -> StringName:
	return PROVIDER_ID


static func _error(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


## 存档上下文里没有直接的国债引用，从玩家控制器反查当前场景的模块节点。
## 读档发生在世界就绪之前，此时节点已创建但还没 bind()，账本可以独立恢复。
static func bonds_of(context: Dictionary):
	var player = context.get("player")
	if player == null or not is_instance_valid(player):
		return null
	if not player.has_method("country_bonds"):
		return null
	return player.country_bonds()


func can_save(_context: Dictionary) -> Dictionary:
	# 模块缺失也允许存档：写一个空段，manifest 结构保持稳定。
	return {"ok": true, "code": "ok", "message": ""}


func write_sections(context: Dictionary) -> Dictionary:
	var bonds = bonds_of(context)
	return {"ok": true, "sections": {SECTION_ID: bonds.export_save() if bonds != null else {}}}


func restore_sections(sections: Dictionary, context: Dictionary) -> Dictionary:
	var payload = sections.get(SECTION_ID, {})
	if payload is PackedByteArray:
		payload = bytes_to_var(payload) if not payload.is_empty() else {}
	if not payload is Dictionary:
		return _error("pkb5_decode_failed", "国债存档段无法解析。")
	if payload.is_empty():
		return {"ok": true, "code": "ok", "message": ""}
	var bonds = bonds_of(context)
	if bonds == null:
		# 存档里有国债、运行时却没有模块：拒绝读档，而不是把玩家的债悄悄抹掉。
		return _error("pkb5_module_missing", "存档含国债数据，但当前没有国债模块。")
	return bonds.import_save(payload)


func state_hash(context: Dictionary) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	var bytes := var_to_bytes(context.get("current_provider_sections", {}))
	if not bytes.is_empty():
		hashing.update(bytes)
	return hashing.finish().hex_encode()
