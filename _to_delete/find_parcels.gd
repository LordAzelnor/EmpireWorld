extends SceneTree
func _initialize() -> void:
	var rs: Ruleset = load("res://empire/core/data/ruleset.gd").new() if false else null
	var reg: Node = root.get_node("DataRegistry")
	var w: Dictionary = WorldGenerator.generate(reg.ruleset, 2026, 4200)
	var n: int = 0
	for p in w["parcels"]:
		if str(p["rarity"]) == "H" and str(p["family"]) == "agriculture" and n < 3:
			print("PARCEL ", p["id"]); n += 1
	quit()
