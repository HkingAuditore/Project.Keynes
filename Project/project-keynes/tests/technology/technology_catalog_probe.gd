extends SceneTree

const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")

func _init() -> void:
	var baseline := OS.get_static_memory_usage()
	var start := Time.get_ticks_usec()
	var network := TechnologyCatalogScript._network_payload()
	var parse_us := Time.get_ticks_usec() - start
	var parse_peak := OS.get_static_memory_peak_usage() - baseline
	if not network.get("ok", false) or not is_same(network, TechnologyCatalogScript._network_payload()):
		printerr("[TECH_CATALOG_ERROR] network load or cache reuse failed")
		quit(1)
		return
	var source_hash := network.hash()
	start = Time.get_ticks_usec()
	var catalog: Dictionary = TechnologyCatalogScript.compile_native_catalog()
	var compile_us := Time.get_ticks_usec() - start
	var compile_peak := OS.get_static_memory_peak_usage() - baseline
	if not bool(catalog.get("ok", false)):
		print("[TECH_CATALOG_ERROR] ", JSON.stringify(catalog))
		quit(1)
		return
	var definitions := TechnologyCatalogScript.public_definitions()
	var edges := TechnologyCatalogScript.public_visual_edges()
	if definitions.size() != network.nodes.size() or edges.size() != network.visual_edges.size() \
			or network.hash() != source_hash:
		printerr("[TECH_CATALOG_ERROR] source mutated or presentation incomplete")
		quit(1)
		return
	print("[TECH_COLD] ", [parse_us, parse_peak, compile_us, compile_peak],
		" hashes=", [source_hash, catalog.hash(), definitions.hash(), edges.hash()])
	print("[TECH_CATALOG_OK] nodes=", (catalog.technology_ids as PackedStringArray).size(),
		" starting=", (catalog.starting_technology_ids as PackedStringArray).size(),
		" eligible=", (catalog.starter_eligible_technology_ids as PackedStringArray).size())
	quit(0)
