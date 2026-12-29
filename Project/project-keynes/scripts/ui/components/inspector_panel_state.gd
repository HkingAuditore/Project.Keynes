extends RefCounted

## Internal collaborator state owned by inspector_panel.gd.

var presented_population_discontent: Dictionary = {}
var tabs_signature_cache := ""
var scroll_by_tab: Dictionary = {}
var list_scroll_by_tab: Dictionary = {}
var compact_detail := false
var list_wing_enabled := false
var has_list_wing := false
var list_wing_notified := false
var titles_box: Control
var list_shell: PanelContainer
var tax_reset_request: Dictionary = {}
var tax_page_cell := -1
var deferred_object_detail_payload: Dictionary = {}
var construction_model: Dictionary = {}
var detail_change_notify := true
var family_chrome_active := false
var empty_panel_style := StyleBoxEmpty.new()
var content_structure := ""
var last_settled_tab := ""
var last_wild_tab := ""
var economy_segment := "population"
var economy_focus_armed := false
var economy_focus_row := ""
var economy_focus_kind := ""
var economy_focus_open := false
var tax_hub: Control = null
var build_dock: PanelContainer = null
var build_dock_bottom_clearance := 0.0
var build_dock_portrait_styled := false
var build_dock_landscape_styles: Dictionary = {}
var last_construction_sector := ""
var last_construction_sort := "recommended"
var last_construction_search := ""
var return_to_construction_after_detail := false
var return_to_military_after_detail := false
var military_cell_model: Dictionary = {}
var military_scroll: ScrollContainer = null
var military_content: VBoxContainer = null
var military_close_button: Button = null
var military_workspace_ledger = null
var military_button_hovered := false
var build_button_hovered := false
var list_sort_by_key: Dictionary = {}
var list_last_rows: Dictionary = {}
