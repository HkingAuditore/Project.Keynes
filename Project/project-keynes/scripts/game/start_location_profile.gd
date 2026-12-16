class_name StartLocationProfile
extends RefCounted

const TEMPERATURE_MIN := 0.24
const TEMPERATURE_MAX := 0.82
const MOISTURE_MIN := 0.24
const MOISTURE_MAX := 0.90
const ELEVATION_MIN := 0.08
const ELEVATION_MAX := 0.82
const VITALITY_MIN := 0.18

## 外国高密度选址第二档（宽松气候/植被门槛）：开局会补足基础生存资源，
## 允许外国在半干旱、高寒或较稀疏的草原/高原边缘开局。
const RELAXED_TEMPERATURE_MIN := 0.10
const RELAXED_TEMPERATURE_MAX := 0.92
const RELAXED_MOISTURE_MIN := 0.10
const RELAXED_MOISTURE_MAX := 0.96
const RELAXED_ELEVATION_MIN := 0.02
const RELAXED_ELEVATION_MAX := 0.90
const RELAXED_VITALITY_MIN := 0.04

const MINIMUM_RESERVES := {
	"fertile_soil": 350000.0,
	"timber": 300000.0,
	"wild_game": 120000.0,
	"stone": 60000.0,
	"pasture": 160000.0,
	# Opening placer-gold deposits are deliberately marginal workings, not mines.
	"gold_ore": 15000.0,
}

## Upper bound on capital-cell mineral deposits that should stay marginal at game start
## rather than turning every capital into a mega-mine.
const CAPITAL_MAX_RESERVES := {
	"gold_ore": 25000.0,
}

## Opening top-up never invents fish, paddy or clay on dry inland cells.
## Pasture is included so knowledge can close without generation-time weather.
## Timber is always topped up: the opening construction backbone is deadwood.
const OPENING_TOPUP_RESOURCE_IDS := [
	"fertile_soil",
	"timber",
	"wild_game",
	"stone",
	"pasture",
]
