extends RefCounted

# Only a split Web build has this marker. Keep the digest in the boot PCK so a
# cached or interrupted deploy cannot mount another build's visual assets.
const MARKER := "res://world_visuals.sha256"
const TARGET := "/tmp/world_visuals.pck"
var mounted := true
var _digest := ""
var _bridge: Object
var _attempted := false


func begin() -> void:
	if not OS.has_feature("web") or not FileAccess.file_exists(MARKER):
		return
	mounted = false
	_digest = FileAccess.get_file_as_string(MARKER)
	if _digest.length() != 64 or not ("0x" + _digest).is_valid_hex_number(true):
		return
	_bridge = Engine.get_singleton("JavaScriptBridge")
	if _bridge != null:
		_fetch()


func _fetch() -> void:
	_bridge.call("eval", """
(function(expected) {
    window.pkVisualStatus = 'loading';
    (async () => {
        const url = 'world_visuals.pck?v=' + expected + (window.pkVisualRetry ? '&retry=' + Date.now() : '');
        const response = await fetch(url, {cache:'no-cache', signal:AbortSignal.timeout(120000)});
        if (!response.ok) throw Error('HTTP ' + response.status);
        const data = await response.arrayBuffer();
        const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
        const hash = Array.from(digest, b => b.toString(16).padStart(2, '0')).join('');
        if (hash !== expected) throw Error('world_visuals digest mismatch');
        engine.rtenv.copyToFS('/tmp/world_visuals.pck', data, true);
        window.pkVisualStatus = 'ready';
    })().catch(e => { window.pkVisualRetry = true; window.pkVisualStatus = 'failed'; console.warn('[world-pack]', String(e)); });
})(%s);
""" % JSON.stringify(_digest), true)


func ensure(frames, still_current: Callable) -> bool:
	if mounted:
		return true
	if _bridge == null:
		return false
	var window: Object = _bridge.get_interface("window")
	if _attempted and window.pkVisualStatus == "failed":
		_fetch()
	_attempted = true
	while window.pkVisualStatus == "loading":
		await frames.next_frame()
		if frames.canceled or not still_current.call():
			return false
	if window.pkVisualStatus != "ready":
		return false
	mounted = ProjectSettings.load_resource_pack(TARGET, false)
	print("[world-pack] mounted=", mounted)
	return mounted
