extends RefCounted

## Internal collaborator state owned by ideology_workspace.gd.

var live_explain: Dictionary = {}
var live_by_id := {}
var metadata := {}
var pending_promotion_id := -1
var pending_draw_sequence := -1
var revealed_generation := 0
var chosen_generation := -1
var dismissed_generation := -1
var active_resonances := {}
var entry_intro_played := false
var stage_card_applied := Vector2.ZERO
var stage_slot_count_applied := 3
var stage_available_height := 0.0
var offer_title: Label
var offer_hint: Label
var offer_column: VBoxContainer
var offer_body: MarginContainer
var offer_cards: HBoxContainer
var offer_actions: Container
var offer_header: VBoxContainer
var offer_footer: VBoxContainer
var ideology_slots: VBoxContainer
var spirit_slots: VBoxContainer
var ideology_section_header: PanelContainer
var spirit_section_header: PanelContainer
var spirit_alcove: PanelContainer
var spirit_inset: MarginContainer
var resonance_bar: HFlowContainer
var resonance_views := {}
var slot_column: VBoxContainer
var collection_column: VBoxContainer
var deck_table: PanelContainer
var deck_heading: HBoxContainer
var deck_scroll: ScrollContainer
var deck_column: VBoxContainer
var resonance_panel: PanelContainer
var collection_margin: MarginContainer
var collection_heading: VBoxContainer
var collection_heading_surface: PanelContainer
var collection_heading_top: HBoxContainer
var collection_title: Label
var collection_tabs_scroll: ScrollContainer
var top_title: Label
var collection: HFlowContainer
var promotion_dialog: ConfirmationDialog
var promotion_sheet: PanelContainer
var promotion_title: Label
var promotion_copy: Label
var promotion_confirm: Button
var promotion_cancel: Button
var modal_canvas: CanvasLayer
var detail_sheet: VBoxContainer
var detail_body_host: VBoxContainer
var detail_ideology_id := -1
var detail_is_offer := false
var mobile_segment_bar: HBoxContainer
var mobile_slots_button: Button
var mobile_collection_button: Button
var mobile_pane := "slots"
var armed_offer_index := -1
var armed_offer_identity: Array = []
var confirm_offer_button: Button
