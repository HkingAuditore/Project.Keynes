extends RefCounted

## Internal collaborator state owned by economy_facade.gd.

var family_trait_sequence: int = 0
var family_founding_sequence: int = 0
var construction_receipt_cursor: int = 0
var colonization_receipt_cursors: Dictionary = {}
var canal_receipt_cursors: Dictionary = {}
