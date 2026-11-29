extends RefCounted
## 国家订单存档接入层：注册 pkb7 段，与 pkb5/pkb6 完全隔离。
## 删掉本文件，订单照常运行，只是不进存档。

const RuntimeStateProvider = preload("res://scripts/game/runtime_state_provider.gd")

const PROVIDER_ID := &"pkb7"
const SCHEMA_VERSION := 1
const SECTION_ID := "pkb7"
static var RESTORE_AFTER := PackedStringArray(["pkcn", "ecp2", "pkb5", "pkb6"])

static var _registered := false
static var _registration: Dictionary = {}


static func ensure_registered(save_service) -> Dictionary:
	if _registered:
		return _registration
	if save_service == null or not save_service.has_method("register_state_module"):
		return _error("save_service_missing", "找不到存档服务。")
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
		push_warning("[state-order/save] 登记失败：%s" % JSON.stringify(result))
	return result


static func provider_id() -> StringName:
	return PROVIDER_ID


static func _error(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


static func service_of(context: Dictionary):
	var player = context.get("player")
	if player == null or not is_instance_valid(player):
		return null
	if not player.has_method("state_order_service"):
		return null
	return player.state_order_service()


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
		return _error("pkb7_decode_failed", "国家订单存档段无法解析。")
	if payload.is_empty():
		return {"ok": true, "code": "ok", "message": ""}
	var service = service_of(context)
	if service == null:
		return _error("pkb7_module_missing", "存档含国家订单数据，但当前没有该模块。")
	return service.import_save(payload)


func state_hash(context: Dictionary) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	var bytes := var_to_bytes(context.get("current_provider_sections", {}))
	if not bytes.is_empty():
		hashing.update(bytes)
	return hashing.finish().hex_encode()
