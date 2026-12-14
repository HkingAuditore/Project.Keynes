extends SceneTree

## Unit + refusal tests (AGENTS.md Rule 6) for DossierLedgerPortrait and
## DossierLedgerTable portrait/narrow two-line card layout.

const PortraitLedger = preload("res://scripts/ui/components/dossier/dossier_ledger_portrait.gd")

const SAMPLE_COLUMNS := [
	{"id": "name", "label": "税种", "kind": "text", "expand": true, "min_width": 96.0},
	{"id": "base", "label": "税基", "kind": "money", "width": 112.0},
	{"id": "collected", "label": "实收", "kind": "money", "width": 112.0},
	{"id": "requested", "label": "补贴申请", "kind": "money", "width": 112.0},
	{"id": "paid", "label": "补贴实付", "kind": "money", "width": 112.0},
	{"id": "actions", "label": "", "kind": "actions", "width": 40.0, "sortable": false},
]

const SAMPLE_ROWS := [
	{
		"id": "income",
		"cells": {
			"name": {"text": "所得税"},
			"base": {"text": "1200", "value": 1200.0},
			"collected": {"text": "180", "value": 180.0},
			"requested": {"text": "20", "value": 20.0},
			"paid": {"text": "20", "value": 20.0},
		},
		"actions": [{"id": "locate", "icon": &"action.locate", "tooltip": "定位"}],
	},
	{
		"id": "business",
		"cells": {
			"name": {"text": "营业税"},
			"base": {"text": "2400", "value": 2400.0},
			"collected": {"text": "360", "value": 360.0},
			"requested": {"text": "0", "value": 0.0},
			"paid": {"text": "0", "value": 0.0},
		},
		"actions": [{"id": "locate", "icon": &"action.locate", "tooltip": "定位"}],
	},
]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures.append(label)
		push_error("  [FAIL] %s" % label)


func _run() -> void:
	# Refusal tests for pure helper
	_expect("REFUSE card mode for zero width",
		not PortraitLedger.should_use_card_mode(0.0, SAMPLE_COLUMNS))
	_expect("REFUSE card mode for negative width",
		not PortraitLedger.should_use_card_mode(-200.0, SAMPLE_COLUMNS))
	_expect("REFUSE card mode for NaN width",
		not PortraitLedger.should_use_card_mode(NAN, SAMPLE_COLUMNS))
	_expect("REFUSE card mode for 2-column compact table",
		not PortraitLedger.should_use_card_mode(400.0, SAMPLE_COLUMNS.slice(0, 2)))
	_expect("REFUSE card mode at comfortable desktop/720px portrait width",
		not PortraitLedger.should_use_card_mode(720.0, SAMPLE_COLUMNS))
	_expect("enable card mode at narrow 480px with 5 mandatory columns",
		PortraitLedger.should_use_card_mode(480.0, SAMPLE_COLUMNS))

	# Live control test: table mode -> card mode -> sort & hit test -> back to table mode
	var host := Control.new()
	host.size = Vector2(720.0, 600.0)
	root.add_child(host)

	var table := DossierLedgerTable.new()
	table.size = Vector2(720.0, 400.0)
	host.add_child(table)
	table.set_columns(SAMPLE_COLUMNS, "collected", true)
	table.set_rows(SAMPLE_ROWS)
	await process_frame

	_expect("720px stays classic table mode", not table.is_card_mode())
	_expect("default descending sort puts business first",
		table.sorted_ids() == ["business", "income"])

	var selected_ids: Array = []
	var actions: Array = []
	table.row_selected.connect(func(id) -> void: selected_ids.append(id))
	table.row_action.connect(func(id, act) -> void: actions.append([id, act]))

	# Resize into narrow portrait width -> enters two-line card mode
	table.size = Vector2(460.0, 400.0)
	await process_frame
	_expect("460px switches to two-line card mode", table.is_card_mode())
	_expect("card mode grows minimum height for two-line rows",
		table.custom_minimum_size.y >= PortraitLedger.CARD_HEADER_HEIGHT + PortraitLedger.CARD_ROW_HEIGHT * 2.0)

	# Click second row -> selects "income"
	var hh: float = table.call("_header_height")
	var rh: float = table.call("_effective_row_height")
	table.call("_activate_at", Vector2(120.0, hh + rh * 1.5), true)
	_expect("card mode row tap selects second sorted row", selected_ids == ["income"])

	# Click sticky header -> cycles sort column
	var before_col := table.sort_column
	table.call("_activate_at", Vector2(360.0, hh * 0.5), true)
	_expect("card mode header tap cycles sort column", table.sort_column != before_col)

	# Resize back to landscape 960px -> returns cleanly to table mode
	table.size = Vector2(960.0, 400.0)
	await process_frame
	_expect("rotating back to 960px restores table mode", not table.is_card_mode())

	host.queue_free()
	await process_frame
	print("dossier_ledger_portrait_test: %d failures" % _failures.size())
	quit(0 if _failures.is_empty() else 1)
