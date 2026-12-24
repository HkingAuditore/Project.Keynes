extends Node

## Smooths presentation-only music parameters. PlayerController remains event driven.
var situation: RefCounted


func _process(delta: float) -> void:
	if situation == null:
		return
	var update: Dictionary = situation.process_audio_update(delta)
	if not bool(update.get("tension_write_due", false)):
		return
	var audio := get_node_or_null("/root/GameAudio")
	if audio == null:
		return
	var wrote := false
	if audio.has_method("set_active_suite_emotion"):
		wrote = bool(audio.set_active_suite_emotion(
			float(update.get("tension", 0.0)),
			float(update.get("war", 0.0)),
			float(update.get("ceremony", 0.0)),
			false))
	if audio.has_method("set_active_suite_music_state"):
		wrote = bool(audio.set_active_suite_music_state(
			int(update.get("music_state", 0)),
			float(update.get("activity", 0.0)),
			false)) or wrote
	if wrote:
		situation.consume_tension_write()
