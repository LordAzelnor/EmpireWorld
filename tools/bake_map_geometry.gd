extends SceneTree
## Prépare les limites des parcelles (parcelles.json) pour la carte du continent.
## Une fois écrit : en-tête {"cells": position des contours de chaque parcelle, "sources": empreinte de parcelles.json}.

const ROOT := "res://empire/atlas/"
const ORIGIN := Vector2(-180, -84)   # coin du planisphère dans parcelles.json

func _initialize() -> void:
	var target := ROOT + "geometrie.bin"
	var output := FileAccess.open_compressed(target + ".tmp", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	output.store_32(0)
	var shapes := DataLoader.load_json(ROOT + "parcelles.json")
	var offsets := PackedInt32Array()
	offsets.resize(shapes.size() + 1)
	for id in range(1, offsets.size()):
		offsets[id] = output.get_position()
		var rings := []
		for path in str(shapes[str(id)]).split("M", false):
			var ring := PackedVector2Array()
			for pair in path.trim_suffix("Z").split(" ", false):
				var xy := pair.split(",")
				ring.append(ORIGIN + Vector2(float(xy[0]), float(xy[1])))
			if ring.size() < 3:
				continue
			ring.append(ring[0])
			rings.append(ring)
		output.store_var(rings)

	var header := output.get_position()
	output.store_var({"cells": offsets, "sources": {"parcelles.json": FileAccess.get_sha256(ROOT + "parcelles.json")}})
	output.seek(0)
	output.store_32(header)
	output.close()
	if DirAccess.rename_absolute(target + ".tmp", target) != OK:
		push_error("Écriture impossible de " + target)
		quit(1)
		return
	print("%d parcelles préparées" % shapes.size())
	quit()
