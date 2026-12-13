extends RefCounted

## Keep the interleaved body order. Mixed shadows store the original zero-based
## body indices so a lower_bound on the LOD prefix selects exactly its casters.
const STRIDE := 16
var body := PackedFloat32Array()
var shadow := PackedFloat32Array()
var indices := PackedInt32Array()


static func pack(payloads: Array, total: int, max_count: int, casters: PackedByteArray,
		with_shadow: bool) -> RefCounted:
	var batch := new()
	if total == 0:
		return batch
	var shadow_count := 0
	if with_shadow:
		for payload in payloads:
			if casters[int(payload.get("style_id", 0))] != 0:
				shadow_count += int(payload.instance_count)
	var mixed := shadow_count > 0 and shadow_count < total
	var merged := PackedFloat32Array()
	if payloads.size() == 1:
		var source: PackedFloat32Array = payloads[0].buffer
		merged = source.slice(0, total * STRIDE)
		var offset := float(payloads[0].get("style_id", 0)) * 4.0
		for i in range(15, merged.size(), STRIDE):
			merged[i] = offset + clampf(merged[i], 0.0, 3.9999)
		batch.body = merged
		if shadow_count > 0:
			batch.shadow = merged
		return batch
	var dst := 0
	for rank in max_count:
		for payload in payloads:
			if rank >= int(payload.instance_count):
				continue
			var source: PackedFloat32Array = payload.buffer
			var src := rank * STRIDE
			var row := source.slice(src, src + STRIDE)
			var style := int(payload.get("style_id", 0))
			row[15] = float(style) * 4.0 + clampf(row[15], 0.0, 3.9999)
			merged.append_array(row)
			if mixed and casters[style] != 0:
				batch.indices.append(dst)
				batch.shadow.append_array(row)
			dst += 1
	batch.body = merged
	if shadow_count == total:
		batch.shadow = batch.body
	return batch
