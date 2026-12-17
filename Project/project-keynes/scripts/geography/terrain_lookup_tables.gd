extends RefCounted

# ─── P1：terrain → passable_sea 静态 LUT（256 byte 表） ────────────────
# 给 dynamic_visual_atlas dyn_smooth pass 的 K*6 邻居循环用：原本每个邻居要
# `var nb_cell = map.cell_at(ni); nb_cell.passable_sea` —— 这是
# Dictionary 哈希反查 + RefCounted 字段读取双开销。改用 LUT 后：
#     passable_sea_lut[terrain_arr[ni]]
# 直接 PackedByteArray 索引 → 0 字段解引用 / 0 dict 查找。
#
# LUT 仅依赖 TerrainProfileRegistry（启动时静态注册），构建一次后永久可复用，
# 不随 cell terrain 变化（terrain 改时 terrain_arr[ni] 改，查表结果自动跟随）。
const _PassableSeaLUT_TerrainTypeScript = preload("res://scripts/geography/terrain_type.gd")
static var _passable_sea_lut_cache: PackedByteArray = PackedByteArray()
static var _passable_sea_lut_built: bool = false
static var _trade_passable_lut_cache: PackedByteArray = PackedByteArray()
static var _trade_move_cost_lut_cache: PackedInt32Array = PackedInt32Array()
static var _trade_luts_built: bool = false

## 256-byte LUT：lut[terrain_byte] = 1 if passable_sea else 0。
## 第一次调用时 build；之后零分配返回。线程安全：build 只读 TerrainProfileRegistry。
static func passable_sea_lut() -> PackedByteArray:
	if _passable_sea_lut_built:
		return _passable_sea_lut_cache
	var lut: PackedByteArray = PackedByteArray()
	lut.resize(256)
	# 仅枚举值 0..N-1 有意义（其余字节 byte 默认 0=不通行海，安全 fallback）。
	for t_int in range(256):
		# is_passable_sea 接收 enum；超出枚举范围时 TerrainProfileRegistry 返回 default
		# profile（passable_sea=false），与默认值 0 一致，无需特判。
		lut[t_int] = 1 if _PassableSeaLUT_TerrainTypeScript.is_passable_sea(t_int) else 0
	_passable_sea_lut_cache = lut
	_passable_sea_lut_built = true
	return lut

static func _build_trade_luts() -> void:
	if _trade_luts_built:
		return
	var passable := PackedByteArray()
	var move_cost := PackedInt32Array()
	passable.resize(256)
	move_cost.resize(256)
	for terrain_id in range(256):
		var profile := TerrainProfileRegistry.get_profile(terrain_id)
		passable[terrain_id] = 1 if profile.trade_passable else 0
		move_cost[terrain_id] = int(profile.trade_move_cost)
	_trade_passable_lut_cache = passable
	_trade_move_cost_lut_cache = move_cost
	_trade_luts_built = true

static func trade_passable_lut() -> PackedByteArray:
	_build_trade_luts()
	return _trade_passable_lut_cache

static func trade_move_cost_lut() -> PackedInt32Array:
	_build_trade_luts()
	return _trade_move_cost_lut_cache

# ─── terrain → physical water 静态 LUT ────────────────────────────────
# cell.is_water 是气候/海洋系统的物理水体掩码，不是通行性掩码。
# 不能用 `not passable_land` 推导：MOUNTAIN/SNOW/GLACIER 也不可陆行，但它们
# 不是水体；SEA_ICE 可陆行，但底层仍是海域，必须视为 water。
static var _is_water_lut_cache: PackedByteArray = PackedByteArray()
static var _is_water_lut_built: bool = false

static func terrain_is_water(t: int) -> bool:
	return t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.OCEAN) \
			or t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.COAST) \
			or t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.LAKE) \
			or t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.REEF) \
			or t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.SEA_ICE) \
			or t == int(_PassableSeaLUT_TerrainTypeScript.TERRAIN.KELP)

static func terrain_is_water_u8(t: int) -> int:
	return 1 if terrain_is_water(t) else 0

## 256-byte LUT：lut[terrain_byte] = 1 if physical water body.
static func is_water_lut() -> PackedByteArray:
	if _is_water_lut_built:
		return _is_water_lut_cache
	var lut: PackedByteArray = PackedByteArray()
	lut.resize(256)
	for t_int in range(256):
		lut[t_int] = terrain_is_water_u8(t_int)
	_is_water_lut_cache = lut
	_is_water_lut_built = true
	return lut

# ─── sea-ice-render-source-unify 阶段 D：渲染水陆判定 LUT ───────────────
# 渲染管线与气候/海洋系统现在共享同一套物理水体语义：
# OCEAN/COAST/LAKE/REEF/SEA_ICE/KELP 为 water，其余地形为 land。不要用
# passable_land/passable_sea 推导，否则山地、雪地、冰面会被错误归类。
#
# 重要：is_water_lut / is_water_render_lut 都是物理水体语义；通行性、寻路、
#       AI 移动决策必须读 terrain profile 的 passable_land/passable_sea。
static var _is_water_render_lut_cache: PackedByteArray = PackedByteArray()
static var _is_water_render_lut_built: bool = false

const _SEA_ICE_TERRAIN_INT: int = 20  # TerrainType.TERRAIN.SEA_ICE 的 int 值

## 256-byte LUT：lut[terrain_byte] = 1 if 渲染上视为水（含 SEA_ICE）。
static func is_water_render_lut() -> PackedByteArray:
	if _is_water_render_lut_built:
		return _is_water_render_lut_cache
	var lut: PackedByteArray = PackedByteArray()
	lut.resize(256)
	for t_int in range(256):
		lut[t_int] = terrain_is_water_u8(t_int)
	_is_water_render_lut_cache = lut
	_is_water_render_lut_built = true
	return lut
