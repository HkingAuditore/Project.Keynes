extends RefCounted

## Internal collaborator state owned by technology_workspace.gd.

const TechnologySpecializationCompassScript = preload("res://scripts/ui/technology_specialization_compass.gd")

var queue_signature := ""
var last_states := PackedInt32Array()
var era_label_key := 0
var current_era_text := ""
var schedule_inputs: Dictionary = {}
var prev_era: Button
var next_era: Button
var queue_zones: Array = []
var queue_headers: Array = []
var research_signature := 0
var unknown_summary_key := 0
var unknown_summaries: Dictionary = {}
var optimistic_country_handle := 0
var optimistic_baseline_stock := -1
var optimistic_baseline_consumed := -1
var optimistic_reconcile_fail_logged := false
var compass := TechnologySpecializationCompassScript.new()
var endowment_filter_btn: Button
var endowment_only := false
var bonus_generator = null
