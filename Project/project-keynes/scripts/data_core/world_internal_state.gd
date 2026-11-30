extends RefCounted

## Internal collaborator state owned by world.gd.

var debug_pass_active: bool = false
var debug_pass_writes: Array = []  # Array[StringName]
var debug_pass_reads: Array = []   # Array[StringName]
var debug_pass_id: StringName = &""
var query_in_use: Array = []         # Array[bool] —— 与 _query_pool 同 idx
var archetypes: Array = []                      # Array[Dictionary]：archetype 描述
var archetype_by_name: Dictionary = {}          # StringName → arch_id
var topo_neighbors: PackedInt32Array = PackedInt32Array()  # 引用 MapData._neighbor_indices
var topo_built: bool = false
var pool_by_name: Dictionary = {}              # StringName → pool_id (int)
var pool_free_lists: Array = []                # Array[PackedInt32Array]
