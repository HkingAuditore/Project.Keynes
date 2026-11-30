extends RefCounted

## Internal collaborator state owned by economy_workspace.gd.

var tax_tab_signature := ""
var default_tax_host: Control
var tax_group_list: VBoxContainer
var goods_heading: Control
var trade_views: HBoxContainer
var trade_goods_button: Button
var trade_partners_button: Button
var trade_prev: Button
var trade_next: Button
var trade_page_label: Label
var ledger_title: Label
var ledger_subtitle: Label
var trade_rows: Dictionary = {}
var trade_view := "goods"
var trade_offset := 0
var trade_revision := -1
var trade_cache: Dictionary = {}
var draft_timer: Timer
var draft_commit_key := ""
var draft_commit_kind := ""
