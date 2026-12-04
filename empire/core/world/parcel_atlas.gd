class_name ParcelAtlas
extends RefCounted
## La géographie est commune à toutes les parties ; chaque autorité conserve son état économique.
const ROOT := "res://empire/atlas/"
const COUNT := 5250
const VERSION := 1
static var _parcels: Array = []
static var _regions: Array = []

static func world(seed_value: int) -> Dictionary:
	if _parcels.is_empty():
		var atlas := DataLoader.load_json(ROOT + "monde.json")
		var names := DataLoader.load_json(ROOT + "noms.json")
		var continents := DataLoader.load_json(ROOT + "continents.json")
		_parcels.resize(COUNT)
		for region: Dictionary in atlas.regions:
			var index := _regions.size()
			var count := int(region.count)
			_regions.append({"id": region.id, "name": region.name, "index": index,
				"cx": float(region.lon), "cy": -float(region.lat), "parcel_count": count, "available_count": count})
			for item: Dictionary in region.plots:
				var pid := int(item.id)
				_parcels[pid - 1] = {"id": pid, "region": index, "x": float(item.lon), "y": -float(item.lat),
					"display_x": float(item.get("displayLon", item.lon)), "display_y": -float(item.get("displayLat", item.lat)),
					"name": names[str(pid)].name, "biome": int(item.biome), "biome_key": atlas.biomes[int(item.biome)].key,
					"continent": continents.labels[int(continents.by_id[pid - 1])],
					"family": item.type, "family2": item.type2, "rarity": item.rarity}
	return {"seed": seed_value, "atlas_version": VERSION, "regions": _regions.duplicate(true), "parcels": _parcels}

## Le format historique persistait la graine et les identifiants, jamais les coordonnées.
static func legacy_collision(rs: Ruleset, seed_value: int) -> String:
	var reference := world(seed_value)
	var old := WorldGenerator.generate(rs, seed_value, 4200)
	for parcel: Dictionary in old.parcels:
		var current: Dictionary = reference.parcels[int(parcel.id) - 1]
		if current.region != parcel.region or absf(current.x - parcel.x) > 0.00005 or absf(current.y - parcel.y) > 0.00005:
			return "Collision de la parcelle %d : ancien emplacement %.5f, %.5f ; atlas %.5f, %.5f" % [
				parcel.id, parcel.x, -parcel.y, current.x, -current.y]
	return ""

static func title(parcel: Dictionary) -> String:
	return "%s · n° %d" % [parcel.name, parcel.id] if parcel.has("name") else "Parcelle n° %d" % int(parcel.id)
