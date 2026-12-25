extends Control

## Minimal boot scene that waits for OtaBootstrap to finish mounting core
## services (and any pending local OTA patch) before entering main_menu.tscn.

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"


func _ready() -> void:
	var bootstrap := get_node_or_null("/root/OtaBootstrap")
	if bootstrap != null and not bool(bootstrap.get("services_mounted")):
		await bootstrap.services_ready
	await get_tree().process_frame
	var err := get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	if err != OK:
		push_error("[boot-scene] failed to transition to %s (err=%d)" % [MAIN_MENU_SCENE, err])
