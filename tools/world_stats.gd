extends SceneTree
## Génère le monde et affiche des statistiques ; exporte un JSON si --out est donné.
##   godot --headless --path . --script res://tools/world_stats.gd -- --seed 2026 --parcels 4200 --out monde.json


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seed_value: int = int(_opt(args, "--seed", "2026"))
	var total: int = int(_opt(args, "--parcels", "4200"))
	var out: String = _opt(args, "--out", "")
	var rs: Ruleset = Ruleset.load_from_dir()
	var world: Dictionary = WorldGenerator.generate(rs, seed_value, total)
	var rarity: Dictionary = {}
	var family: Dictionary = {}
	var mixed: int = 0
	for p in world["parcels"]:
		var d: Dictionary = p
		rarity[d["rarity"]] = int(rarity.get(d["rarity"], 0)) + 1
		family[d["family"]] = int(family.get(d["family"], 0)) + 1
		if str(d["family2"]) != "":
			mixed += 1
	print("Graine %d : %d régions, %d parcelles (%d mixtes)" % [seed_value, world["regions"].size(), world["parcels"].size(), mixed])
	for r in world["regions"]:
		print("  %-34s %4d" % [r["name"], r["parcel_count"]])
	print("Raretés : ", rarity)
	print("Familles : ", family)
	if out != "":
		var f: FileAccess = FileAccess.open(out, FileAccess.WRITE)
		if f == null:
			printerr("Impossible d'écrire " + out)
			quit(1)
			return
		f.store_string(JSON.stringify(world))
		print("Exporté : " + out)
	quit(0)


func _opt(args: PackedStringArray, name: String, fallback: String) -> String:
	var i: int = args.find(name)
	if i >= 0 and i + 1 < args.size():
		return args[i + 1]
	return fallback
