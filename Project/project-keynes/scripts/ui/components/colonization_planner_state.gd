extends RefCounted

## Internal collaborator state owned by colonization_planner_panel.gd.

# An archive selection is an intent, not a signed quote. A cold family-cell
# subscription can finish after this panel was closed or reused.
var source_read: SceneTreeTimer
var requested_house := 0
var requested_target := -1

func reset_source_read(house: int = 0) -> void:
	source_read = null
	requested_house = house
	requested_target = -1

var workflow: Label
var target_button: Button
var preview_route: Label
var population_label: Label
var population_slider: HSlider
var route_stepper: Control
var source_pick_button: Button
var family_step_label: Label
var source_step_icon: IconBadge
var family_step_icon: IconBadge
var target_step_icon: IconBadge
var city_cards_box: VBoxContainer
var city_cards_identity := ""
var city_card_buttons: Array[Button] = []
var guide_card: Control
var guide_icon: IconBadge
var guide_title: Label
var guide_facts: InspectorFactGrid
var guide_notes: InspectorNoteList
var identity_card: Control
var preview_crest: IconBadge
var preview_origin: Label
var preview_state_pill: Label
var preview_trait_summary: RichTextLabel
var preview_effect_summary: RichTextLabel
var preview_facts: InspectorFactGrid
var detail_section: Control
var route_block: Control
var route_card_icon: IconBadge
var route_ready_pill: Label
var route_facts: InspectorFactGrid
var kit_badges: BadgeRow
var kit_prof_kicker: Label
var kit_prof_badges: BadgeRow
var route_notes: InspectorNoteList
var source_filter_scroll: ScrollContainer
var source_filter_bar: BoxContainer
var source_filter_cell := -1
var source_filter_identity := ""
## 多城目录里展开的出发城。-1 表示只显示城市行。
var expanded_source_cell := -1
## 0 路程、1 人口、2 可派人数。只排城市行。
var city_sort_mode := 0
var city_sort_identity := ""
var traits_block: Control
var traits_head: Control
var traits_box: VBoxContainer
var trait_rows: ColonizationDetailRows
var pref_rows: ColonizationDetailRows
var effects_block: Control
var effects_head: Control
var effects_box: VBoxContainer
var effect_rows: ColonizationDetailRows
var max_population_button: Button
var min_population_button: Button
var half_population_button: Button
var resource_lens_button: Button
var view_expeditions_button: Button
var family_detail_toggle: Button
var family_details_expanded := false
var prospect_card: Control
var prospect_icon: IconBadge
var prospect_title: Label
var prospect_subtitle: Label
var prospect_locate_button: Button
var prospect_retarget_button: Button
var prospect_facts: InspectorFactGrid
var prospect_resource_kicker: Label
var prospect_resource_badges: BadgeRow
var prospect_resource_note: Label
var prospect_species_kicker: Label
var prospect_species_badges: BadgeRow
var prospect_map: MapData
var prospect_inspector: CellInspectorViewModel
var source_travel_days: Dictionary = {}
var preview_hovering := false
var preview_retry_scheduled := false
var read_view_retry_scheduled := false
var awaiting_roster := false
var identity_pulse_tween: Tween
var map_pick_pill: Control
var map_pick_collapsed := false
