extends SceneTree
func _init():
	var rs := Ruleset.new()
	rs.load_all()
	var w: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var n := 0
	for p in w["parcels"]:
		if (p["families"] as Array).size()==1 and p["families"][0]=="agriculture" and p["rarity"] in ["H","G"]:
			print("PICK ", p["id"]); n+=1
			if n>=3: break
	quit()
