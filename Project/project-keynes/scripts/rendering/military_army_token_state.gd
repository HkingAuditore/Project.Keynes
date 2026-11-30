extends RefCounted

## Internal collaborator state owned by military_army_token_layer.gd.

var klass := PackedByteArray()
var heading := PackedInt32Array()
var last_attack_seq := PackedInt32Array()
var last_hit_seq := PackedInt32Array()
var formed_start := PackedInt32Array()
var formed_proto := PackedByteArray()
var agg_slot := PackedInt32Array()
var agg_klass := PackedByteArray()
var agg_heads := PackedInt64Array()
var agg_flags := PackedInt32Array()
var formation_write_count := 0
