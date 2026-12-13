# Repro / root cause: economy_runtime_persistence_section_restore_inventory.inc:216
# historically accepted purchase terminals on non-negative quantity and cash alone.
# military_purchase_receipt (economy_runtime_military_view.cpp:431) reads the first
# committed match by sequence, so two terminals are ambiguous. ACK tombstones must
# not retain either asset. Use the real conservation world before and after ACK;
# alter only the tested fields, never the PKEC section count or payload length.
# integrityRed: 11 malformed streams accepted + 1 aggregate failure, not a
# positive-control failure. D1 and D2 originals each round-tripped all three rows.
extends "res://tests/runtime/military_conservation_test.gd"

# economy_runtime_persistence_codec.h:84 and persistence_write_section_core_records.inc:342.
const COMMAND_SECTION := 4
const PURCHASE_TERMINAL := 38
const HEADER_BYTES := 16
const ROW_BYTES := 76
const DAY_AT := 4
const SEQUENCE_AT := 12
const OWNER_AT := 20
const CELL_AT := 28
const GOOD_AT := 32
const QUANTITY_AT := 36
const CASH_AT := 44
const REFUSAL := "restore_purchase_receipt_invalid"

var _fixture_compiled: Dictionary
var _fixture_catalog: Dictionary
var _fixture_profile: Dictionary
var _checked_days: Array[int] = []
var _refused := 0
var _live_terminal: PackedByteArray


func _run() -> void:
	# Inherit the conservation runner, including every spend, stock and replay check.
	super._run()
	_expect("integrity inspected live terminals and ACKs", _checked_days == [1, 2])
	_expect("all seventeen malformed saves rejected for the purchase-specific reason", _refused == 17)


func _new_runtime(compiled: Dictionary, catalog: Dictionary, profile: Dictionary,
		seed: int, stock_survival: bool = true,
		excluded_technology_ids: PackedStringArray = PackedStringArray()) -> Object:
	_fixture_compiled = compiled
	_fixture_catalog = catalog
	_fixture_profile = profile
	return super._new_runtime(compiled, catalog, profile, seed, stock_survival, excluded_technology_ids)


func _finish_day(ext: Object, day: int) -> void:
	super._finish_day(ext, day)
	if day != 1 and day != 2: return
	var country := _save_country(ext)
	var economy := _save(ext)
	_expect("D%d real Country and Economy streams" % day, country.get("ok", false) and economy.get("ok", false))
	if not country.get("ok", false) or not economy.get("ok", false): return
	var chunks: Array = economy.chunks
	var rows := _receipt_rows(chunks)
	_expect("D%d one terminal per purchase" % day, rows.size() == 3 and rows.has_all([201, 202, 203]))
	if rows.size() != 3 or not rows.has_all([201, 202, 203]): return
	var ids: PackedStringArray = _fixture_compiled.good_ids
	var owner := int(ext.get_country_cell_summary(0).country_handle)
	if day == 1:
		_expect("D1 real full terminal", _matches(rows[201], owner, 0, ids.find("bows"), 641))
		_expect("D1 real short terminal 317/1000", _matches(rows[202], owner, 0, ids.find("stone_spears"), 317))
		_expect("D1 real zero terminal retains source", _matches(rows[203], owner, 0, ids.find("raw_hide"), 0))
	else:
		for seq in [201, 202, 203]:
			_expect("D2 ACK %d has no assets or source" % seq, _matches(rows[seq], 0, -1, -1, 0))
	var cold := _cold_country(country.chunks)
	if cold == null: return
	var loaded := _restore(cold, chunks)
	_expect("D%d unmodified stream cold loads: %s" % [day, loaded.get("reason", "")], loaded.get("ok", false))
	if not loaded.get("ok", false): return
	_expect("D%d logical state unchanged" % day, cold.get_economy_state_hash() == ext.get_economy_state_hash())
	var saved := _save(cold)
	_expect("D%d restored economy re-encodes" % day, saved.get("ok", false))
	if not saved.get("ok", false): return
	var roundtrip := _receipt_rows(saved.chunks)
	_expect("D%d no terminal lost or added" % day, roundtrip.size() == 3)
	for seq in [201, 202, 203]:
		_expect("D%d receipt %d byte exact" % [day, seq], roundtrip.has(seq) and roundtrip[seq].bytes == rows[seq].bytes)
	_checked_days.append(day)
	if day == 1:
		_reject(country.chunks, chunks, rows[202], SEQUENCE_AT, 201, "duplicate live terminal")
		_reject(country.chunks, chunks, rows[202], CASH_AT, 0, "quantity without payment")
		_reject(country.chunks, chunks, rows[202], QUANTITY_AT, 0, "payment without quantity")
		_reject(country.chunks, chunks, rows[202], CELL_AT, -1, "negative source cell")
		_reject(country.chunks, chunks, rows[202], CELL_AT, CELL_COUNT, "past last source cell")
		_reject(country.chunks, chunks, rows[202], GOOD_AT, -1, "negative good")
		_reject(country.chunks, chunks, rows[202], GOOD_AT, ids.size(), "past last good")
		_live_terminal = rows[201].bytes
		_reject(country.chunks, chunks, rows[202], SEQUENCE_AT, 0, "zero terminal identity")
		_reject(country.chunks, chunks, rows[202], DAY_AT, day + 1, "uncommitted future terminal")
		_reject(country.chunks, chunks, rows[202], OWNER_AT, 0, "paid terminal without payer")
		_reject(country.chunks, chunks, rows[202], OWNER_AT, 1, "payer without generation")
	else:
		_reject(country.chunks, chunks, rows[202], SEQUENCE_AT, 201, "duplicate ACK marker")
		_reject(country.chunks, chunks, rows[202], QUANTITY_AT, 1, "ACK carries quantity")
		_reject(country.chunks, chunks, rows[202], CASH_AT, 1, "ACK carries payment")
		# A general quantity/cash parity check alone must not accept a paid ACK.
		_reject(country.chunks, chunks, rows[202], QUANTITY_AT, 317, "ACK carries both assets", true)
		_reject(country.chunks, chunks, rows[202], OWNER_AT, owner, "ACK retains payer")
		# Replace ACK 202 with the original D1 terminal 201. Both rows are
		# independently valid; only the collision with ACK 201 is illegal.
		_expect("live terminal available for mixed collision", _live_terminal.size() == ROW_BYTES)
		if _live_terminal.size() != ROW_BYTES: return
		var marker: Dictionary = rows[202]
		var mixed := chunks.duplicate()
		var data: PackedByteArray = chunks[marker.chunk].duplicate()
		for i in ROW_BYTES:
			data[marker.start + i] = _live_terminal[i]
		mixed[marker.chunk] = data
		_expect_refusal(country.chunks, mixed, "live terminal aliases ACK identity")


func _receipt_rows(chunks: Array) -> Dictionary:
	var rows := {}
	for i in chunks.size():
		var chunk: PackedByteArray = chunks[i]
		if chunk.size() < HEADER_BYTES or chunk.decode_u32(0) != 0x43454b50:
			_expect("PKEC chunk header", false)
			return {}
		if chunk.decode_u16(6) != COMMAND_SECTION: continue
		var count := chunk.decode_u32(8)
		if chunk.decode_u32(12) != count * ROW_BYTES or chunk.size() != HEADER_BYTES + count * ROW_BYTES:
			_expect("PKEC command layout changed", false)
			return {}
		for index in count:
			var start := HEADER_BYTES + index * ROW_BYTES
			if chunk.decode_s32(start) != PURCHASE_TERMINAL: continue
			var seq := chunk.decode_s64(start + SEQUENCE_AT)
			if rows.has(seq):
				_expect("unexpected duplicate in positive fixture", false)
				return {}
			rows[seq] = {"chunk": i, "start": start, "bytes": chunk.slice(start, start + ROW_BYTES)}
	return rows


func _matches(row: Dictionary, owner: int, cell: int, good: int, quantity: int) -> bool:
	var data: PackedByteArray = row.bytes
	var cash := data.decode_s64(CASH_AT)
	return data.decode_s64(OWNER_AT) == owner and data.decode_s32(CELL_AT) == cell \
		and data.decode_s32(GOOD_AT) == good and data.decode_s64(QUANTITY_AT) == quantity \
		and (cash > 0 if quantity > 0 else cash == 0)


func _cold_country(country: Array) -> Object:
	var cold: Object = _new_ext(_fixture_compiled)
	if not CountryTestHelper.configure_all_technologies(cold, _fixture_catalog, CELL_COUNT, SEED_ID) \
			or not _restore_country(cold, country) \
			or not cold.configure_economy(_fixture_catalog, _fixture_profile, CELL_COUNT, SEED_ID).get("ok", false):
		_expect("cold fixture ready before testing receipt validation", false)
		return null
	return cold


func _reject(country: Array, chunks: Array, row: Dictionary, field: int, value: int, label: String, paid_ack: bool = false) -> void:
	var damaged := chunks.duplicate()
	var chunk: PackedByteArray = chunks[row.chunk].duplicate()
	var at := int(row.start) + field
	if field == CELL_AT or field == GOOD_AT:
		chunk.encode_s32(at, value)
	else:
		chunk.encode_s64(at, value)
	if paid_ack: chunk.encode_s64(int(row.start) + CASH_AT, 3170)
	_expect(label + " changes the original terminal", chunk != chunks[row.chunk])
	damaged[row.chunk] = chunk
	_expect_refusal(country, damaged, label)


func _expect_refusal(country: Array, damaged: Array, label: String) -> void:
	var cold := _cold_country(country)
	if cold == null: return
	var result := _restore(cold, damaged)
	var refused: bool = result.get("ok", true) == false and result.get("reason", "") == REFUSAL
	_expect("%s: %s" % [label, result.get("reason", "accepted")], refused)
	if refused: _refused += 1
