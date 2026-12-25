extends RefCounted

## Internal collaborator state owned by player_controller.gd.

var pause_before_menu := false
var modal_pause_sources: Dictionary = {}
var era_reward_last_status := "NONE"
var era_reward_dismissed_generation := 0
var shown_ideology_generation := 0
var touch_gm_active: Dictionary = {}
var touch_gm_armed_ms := 0
var touch_gm_tap_times: PackedInt64Array = PackedInt64Array()
var territory_snapshot := -1
var last_music_pop_sample_ms := 0
var camera_zoom_baseline := -1.0
var camera_zoom_user_engaged := false
var era_advancement_snapshot_hash := 0
var military_last_sequence := -1
var military_order_army := 0
var military_order_corps := 0
var military_order_mode := ""
var military_order_radius := 0
var military_order_target := -1
var military_order_preview: Dictionary = {}
var military_order_message := ""
var military_drag := preload("res://scripts/game/military_corps_drag.gd").new()
