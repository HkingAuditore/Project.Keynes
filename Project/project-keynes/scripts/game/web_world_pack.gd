extends RefCounted

# Only a split Web build has this marker. Keep the digest in the boot PCK so a
# cached or interrupted deploy cannot mount another build's visual assets.
var mounted := true
var failed := false
var _stem: String
var _status: String
var _started := false
var _digest := ""
var _bridge: Object


func _init(stem: String = "world_visuals") -> void:
	_stem = stem
	_status = "pkPack_" + stem
	var marker := "res://%s.sha256" % stem
	if not OS.has_feature("web") or not FileAccess.file_exists(marker):
		return
	mounted = false
	_digest = FileAccess.get_file_as_string(marker)
	if _digest.length() != 64 or not ("0x" + _digest).is_valid_hex_number(true):
		return
	_bridge = Engine.get_singleton("JavaScriptBridge")


func begin() -> void:
	if not mounted and not _started and _bridge != null:
		_fetch()


func _fetch() -> void:
	_started = true
	failed = false
	_bridge.call("eval", """
(function(stem, expected) {
    const key = 'pkPack_' + stem;
    const retry = window[key] === 'failed';
    window[key] = 'loading';
    (async () => {
        const url = stem + '.pck?v=' + expected;
        const response = await fetch(url, {cache: retry ? 'reload' : 'default', signal:AbortSignal.timeout(120000)});
        if (!response.ok) throw Error('HTTP ' + response.status);
        const data = await response.arrayBuffer();
        const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
        const hash = Array.from(digest, b => b.toString(16).padStart(2, '0')).join('');
        if (hash !== expected) throw Error(stem + ' digest mismatch');
        engine.rtenv.copyToFS('/tmp/' + stem + '.pck', data, true);
        window[key] = 'ready';
    })().catch(e => { window[key] = 'failed'; console.warn('[world-pack]', stem, String(e)); });
})(%s, %s);
""" % [JSON.stringify(_stem), JSON.stringify(_digest)], true)


func ensure(frames, still_current: Callable) -> bool:
	if frames.canceled or not still_current.call():
		return false
	if mounted:
		return true
	if _bridge == null:
		failed = true
		return false
	var window: Object = _bridge.get_interface("window")
	if not _started or window[_status] == "failed":
		_fetch()
	while window[_status] == "loading":
		await frames.next_frame()
		if frames.canceled or not still_current.call():
			return false
	if mounted:
		return true
	if window[_status] != "ready":
		failed = true
		return false
	mounted = ProjectSettings.load_resource_pack("/tmp/%s.pck" % _stem, false)
	failed = not mounted
	print("[world-pack] mounted=", mounted, " pack=", _stem)
	return mounted
