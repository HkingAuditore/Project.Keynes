extends RefCounted
## 平准仓存档接入层：把 `pkb6` 段登记进项目既有的存档模块注册表。
##
## 与 `bonds_save_provider.gd` 同构，但完全独立：只有本文件知道「平准仓需要被存档」。
## 删掉本文件，平准仓照常运行，只是持仓不再进存档。
##
## 段格式（pkb6，schema 1）：
##   {"schema": 1, "book": <StabilizationBook.to_dict>, "day": 最近结算日}

const RuntimeStateProvider = preload("res://scripts/game/runtime_state_provider.gd")

const PROVIDER_ID := &"pkb6"
const SCHEMA_VERSION := 1
const SECTION_ID := "pkb6"
## 账本只依赖自己的数据，排在 pkcn/ecp2/pkb5 之后即可。
static var RESTORE_AFTER := PackedStringArray(["pkcn", "ecp2", "pkb5"])

static var _registered := false
static var _registration: Dictionary = {}


static func ensure_registered(save_service) -> Dictionary:
	if _registered:
		return _registration
	if save_service == null or not save_service.has_method("register_state_module"):
		return _error("save_service_missing", "找不到存档服务，平准仓不会进入存档。")
	var adapter := new()
	var provider = RuntimeStateProvider.new().configure(
		PROVIDER_ID, SCHEMA_VERSION, PackedStringArray([SECTION_ID]),
		Callable(adapter, "can_save"), Callable(adapter, "write_sections"),
		Callable(adapter, "restore_sections"), Callable(adapter, "state_hash"))
	provider.configure_codecs({SECTION_ID: "variant"})
	provider.configure_compatibility(PackedInt32Array([SCHEMA_VERSION]), true)
	provider.retain_adapter(adapter)
	var result: Dictionary = save_service.register_state_module(provider, RESTORE_AFTER)
	_registration = result.duplicate(true)
	_registered = bool(result.get("ok", false))
	if not _registered:
		push_warning("[stabilization/save] 登记失败：%s" % JSON.stringify(result))
	return result


static func provider_id() -> StringName:
	return PROVIDER_ID


static func _error(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


## 存档上下文里从玩家控制器反查服务节点；读档发生在世界就绪前，
## 节点已创建但还没 bind()，账本可独立恢复。
static func service_of(context: Dictionary):
	var player = context.get("player")
	if player == null or not is_instance_valid(player):
		return null
	if not player.has_method("stabilization_service"):
		return null
	return player.stabilization_service()


func can_save(_context: Dictionary) -> Dictionary:
	return {"ok": true, "code": "ok", "message": ""}


func write_sections(context: Dictionary) -> Dictionary:
	var service = service_of(context)
	return {"ok": true, "sections": {SECTION_ID: service.export_save() if service != null else {}}}


func restore_sections(sections: Dictionary, context: Dictionary) -> Dictionary:
	var payload = sections.get(SECTION_ID, {})
	if payload is PackedByteArray:
		payload = bytes_to_var(payload) if not payload.is_empty() else {}
	if not payload is Dictionary:
		return _error("pkb6_decode_failed", "平准仓存档段无法解析。")
	if payload.is_empty():
		return {"ok": true, "code": "ok", "message": ""}
	var service = service_of(context)
	if service == null:
		return _error("pkb6_module_missing", "存档含平准仓数据，但当前没有平准仓模块。")
	return service.import_save(payload)


func state_hash(context: Dictionary) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	var bytes := var_to_bytes(context.get("current_provider_sections", {}))
	if not bytes.is_empty():
		hashing.update(bytes)
	return hashing.finish().hex_encode()
