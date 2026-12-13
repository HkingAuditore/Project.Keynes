extends SceneTree
# Standalone bridge fixture. Pass the absolute script path with --path Project/project-keynes.
# It exercises the same native scheduler and MILB reader as ACTIVE, not the worker loop.

const CATALOG := {"units": [{"id": "militia", "militia": true, "attack": 0.5,
	"defense": 0.6, "speed": 1.0, "training_days": 0}], "state_buildings": []}
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(label: String, passed: bool) -> void:
	if not passed:
		failures += 1
		push_error(label)


func _run() -> void:
	var ext := DCWorldExt.new()
	_check("configure", ext.configure_military(CATALOG, 42).ok)
	var progress := PackedInt64Array([7, 10, 7])
	_check("seed previous session", ext.restore_military_event_progress(progress))
	_check("reconfigure", ext.configure_military(CATALOG, 42).ok)
	var empty := PackedInt64Array([0, -1, 0])
	_check("new event ring starts at id 1", ext.capture_military_event_progress() == empty)
	var zero := PackedByteArray([0])
	var terrain := {"cell_count": 1, "width": 1, "height": 1,
		"neighbors": PackedInt32Array([-1, -1, -1, -1, -1, -1]), "landform": zero,
		"vegetation": zero, "cover": zero, "is_water": zero, "has_river": zero,
		"settlement_tier": zero}
	_check("terrain", ext.set_military_terrain(terrain).ok)
	_check("step D10", ext.run_military_daily({"day_index": 10}).ok)
	_check("idle control", not ext.military_should_run(11))
	var wire: PackedByteArray = ext.encode_military_state()
	var at := wire.size()
	if wire.decode_u32(4) != 6 or at != 12 + wire.decode_u32(8) + 36 or wire.decode_u32(at - 4) != 0:
		push_error("expected an empty MILB v6 pending table")
		quit(1)
		return
	_check_payroll(ext, wire, progress, terrain)
	# Model translate_military_intent's missing-source ENLIST: no command identity,
	# one failed row retained by run_day for the next fold. Keep the real core intact.
	wire.encode_u32(at - 4, 1)
	var row := PackedByteArray()
	row.resize(92)
	row.fill(0)
	wire.append_array(row)
	wire.encode_u32(at, 1) # ENLIST
	wire.encode_u32(at + 4, 2) # Economy
	wire.encode_s32(at + 12, -1) # no good
	wire.encode_s64(at + 32, 1) # one head
	wire.encode_s64(at + 64, 11) # D+1
	wire.encode_u32(at + 72, 3) # resolved failed
	wire.encode_s32(at + 84, -1) # no target signature
	var earlier := wire.duplicate()
	earlier.encode_s64(at + 64, 9)
	_check("older row can still settle", ext.restore_military_state(earlier).ok and ext.encode_military_state() == earlier)
	_check("seed stale cursor", ext.restore_military_event_progress(progress))
	_check("MILB without MDJ1 installs", ext.restore_military_state(wire).ok)
	_check("no inherited cursor", ext.capture_military_event_progress() == empty)
	_check("same day stays sealed", not ext.military_should_run(10))
	_check("terminal alone wakes D11", ext.military_should_run(11))
	var checkpoint := _with_progress(wire, progress)
	_check("MDJ1 installs", ext.restore_military_state(checkpoint).ok)
	_check("MDJ1 wins", ext.capture_military_event_progress() == progress)
	var before: PackedByteArray = ext.encode_military_state()
	for day in [-1, 0, 12, 9223372036854775807]:
		var bad := wire.duplicate()
		bad.encode_s64(at + 64, day)
		var result: Dictionary = ext.restore_military_state(bad)
		_check("refuse invalid seal %s" % day, not result.ok and result.reason == "pkmi_pending_day_invalid")
		_check("atomic refusal", ext.encode_military_state() == before and ext.capture_military_event_progress() == progress)
	var folded: Dictionary = ext.run_military_daily({"day_index": 11})
	_check("fold D11 exactly once without credit or ACK", folded.ok and folded.receipts_folded == 1
		and folded.settled_recruits == 0 and folded.economy_ops == 0)
	_check("drained", ext.get_military_report().pending_intents == 0 and not ext.military_should_run(12))
	var settled: PackedByteArray = ext.encode_military_state()
	_check("no repeat", ext.run_military_daily({"day_index": 11}).skipped and ext.encode_military_state() == settled)
	var cold := DCWorldExt.new()
	_check("new runtime", cold.configure_military(CATALOG, 42).ok and cold.set_military_terrain(terrain).ok)
	_check("cold resume", cold.restore_military_state(checkpoint).ok and cold.military_should_run(11))
	var resumed: Dictionary = cold.run_military_daily({"day_index": 11})
	_check("same fold on fresh runtime", resumed.ok and resumed.receipts_folded == 1
		and cold.encode_military_state() == settled
		and cold.capture_military_event_progress() == ext.capture_military_event_progress())
	print("MILITARY_HANDOFF failures=", failures)
	quit(0 if failures == 0 else 1)


# Empty D10 MILB v6 plus two equal requests. Only the bridge table is synthetic;
# this test checks restore and no-credit behavior, not Economy's payment amounts.
func _pay_pair(base: PackedByteArray, opcode: int) -> PackedByteArray:
	var data := base.duplicate()
	var at := data.size()
	data.encode_s64(at - 36, 2) # sequence
	data.encode_s64(at - 12, 3) # next POD request
	data.encode_u32(at - 4, 2)
	for request in [1, 2]:
		var row := PackedByteArray()
		row.resize(92)
		row.fill(0)
		row.encode_u32(0, 14 if opcode == 34 else 5)
		row.encode_u32(4, 2)
		row.encode_s32(12, -1)
		var holder: int = (1 << 32) + request
		if opcode == 34:
			row.encode_s64(16, holder)
		row.encode_s64(24, 1 << 32)
		row.encode_s64(40, 500)
		row.encode_s64(48, request)
		row.encode_s64(56, request)
		row.encode_s64(64, 11)
		row.encode_u32(72, 1)
		row.encode_s64(76, holder)
		row.encode_s32(84, -1)
		row.encode_u32(88, opcode)
		data.append_array(row)
	return data


func _with_progress(wire: PackedByteArray, progress: PackedInt64Array) -> PackedByteArray:
	var checkpoint := wire.duplicate()
	checkpoint.resize(wire.size() + 28)
	checkpoint.encode_u32(wire.size(), 0x314a444d)
	for i in range(3):
		checkpoint.encode_s64(wire.size() + 4 + 8 * i, progress[i])
	return checkpoint


func _refuse(ext: DCWorldExt, bad: PackedByteArray, reason: String, label: String) -> void:
	var before: PackedByteArray = ext.encode_military_state()
	var cursor: PackedInt64Array = ext.capture_military_event_progress()
	# Include a different, valid MDJ1: neither half of a rejected archive may install.
	var archive := _with_progress(bad, PackedInt64Array([9, 10, 9]))
	var result: Dictionary = ext.restore_military_state(archive)
	_check(label, not result.ok and result.get("reason") == reason)
	_check(label + " preserves MILB and MDJ1", ext.encode_military_state() == before
		and ext.capture_military_event_progress() == cursor)


func _check_payroll(ext: DCWorldExt, base: PackedByteArray, progress: PackedInt64Array,
		terrain: Dictionary) -> void:
	var first := base.size()
	var second := first + 92
	for opcode in [34, 40]:
		var pair := _pay_pair(base, opcode)
		var control := DCWorldExt.new()
		_check("clean payroll control %d" % opcode, control.configure_military(CATALOG, 42).ok
			and control.set_military_terrain(terrain).ok
			and control.restore_military_state(_with_progress(pair, progress)).ok)
		_check("distinct POD pay requests %d" % opcode, ext.restore_military_state(pair).ok
			and ext.encode_military_state() == pair)
		_check("nonempty MDJ1 control", ext.restore_military_event_progress(progress))
		for state in [0, 2]:
			var forged := pair.duplicate()
			forged.encode_u32(second + 72, state)
			_refuse(ext, forged, "pkmi_pending_state_invalid", "pay %d state %d" % [opcode, state])
		for request in [-1, 0, 1, 3, 4]:
			var bad := pair.duplicate()
			bad.encode_s64(second + 56, request)
			_refuse(ext, bad, "pkmi_payroll_request_duplicate" if request == 1 else "pkmi_payroll_request_invalid",
				"pay %d request %d" % [opcode, request])
		var cross := pair.slice(0, second)
		cross.append_array(_pay_pair(base, 40 if opcode == 34 else 34).slice(second))
		cross.encode_s64(second + 56, 1)
		_refuse(ext, cross, "pkmi_payroll_request_duplicate", "army/garrison collision")
		var wrong := pair.duplicate()
		wrong.encode_u32(second + 88, 40 if opcode == 34 else 34)
		_refuse(ext, wrong, "pkmi_payroll_request_invalid", "wrong pay lane")
		var unpaid := pair.duplicate()
		unpaid.encode_s64(second + 40, 0)
		_refuse(ext, unpaid, "pkmi_payroll_request_invalid", "zero requested amount")
		var mixed := pair.duplicate()
		mixed.encode_s64(second + 56, 1)
		mixed.encode_u32(second, 1) # personnel shares the POD cursor
		mixed.encode_s64(second + 16, 0)
		mixed.encode_s64(second + 32, 1)
		mixed.encode_s64(second + 40, 0)
		mixed.encode_u32(second + 88, 24)
		_refuse(ext, mixed, "pkmi_payroll_request_duplicate", "pay/personnel collision")
		var daily: Dictionary = ext.run_military_daily({"day_index": 11})
		_check("no terminal cannot credit payroll", daily.ok and daily.receipts_folded == 0
			and daily.booked_payroll == 0 and daily.settled_payroll_cash == 0
			and ext.get_military_report().pending_intents == 2)
		var clean: Dictionary = control.run_military_daily({"day_index": 11})
		_check("D11 matches clean payroll control %d" % opcode, clean.ok
			and daily.booked_payroll == clean.booked_payroll
			and daily.settled_payroll_cash == clean.settled_payroll_cash
			and daily.receipts_folded == clean.receipts_folded
			and ext.encode_military_state() == control.encode_military_state()
			and ext.capture_military_event_progress() == control.capture_military_event_progress())
		var failed := pair.duplicate()
		failed.encode_u32(second + 72, 3)
		failed.encode_s64(second + 56, 0)
		_check("failed admission without request", ext.restore_military_state(failed).ok)
		var fold: Dictionary = ext.run_military_daily({"day_index": 11})
		_check("failed pay drains once without credit", fold.ok and fold.receipts_folded == 1
			and fold.booked_payroll == 0 and fold.settled_payroll_cash == 0
			and ext.get_military_report().pending_intents == 1)
		mixed.encode_u32(second, 20) # Country may reuse request 1
		mixed.encode_u32(second + 4, 1)
		mixed.encode_s64(second + 76, 0)
		mixed.encode_u32(second + 88, 0)
		_check("independent Country request space", ext.restore_military_state(mixed).ok
			and ext.encode_military_state() == mixed)
	_check("restore original D10", ext.restore_military_state(base).ok and ext.encode_military_state() == base)
