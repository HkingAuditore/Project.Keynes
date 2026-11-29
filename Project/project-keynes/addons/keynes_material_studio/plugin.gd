@tool
extends EditorPlugin

const MaterialStudioPanelScript = preload("res://addons/keynes_material_studio/material_studio_panel.gd")
const MaterialStudioDebuggerScript = preload("res://addons/keynes_material_studio/material_studio_debugger.gd")

var _panel: Control
var _panel_button: Button
var _debugger: EditorDebuggerPlugin


func _enter_tree() -> void:
	_debugger = MaterialStudioDebuggerScript.new()
	add_debugger_plugin(_debugger)

	_panel = MaterialStudioPanelScript.new()
	_panel.set_debugger_plugin(_debugger)
	_panel_button = add_control_to_bottom_panel(_panel, "Material Studio")


func _exit_tree() -> void:
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null
	_panel_button = null
	if _debugger != null:
		remove_debugger_plugin(_debugger)
		_debugger = null
