class_name ParcelAtlas
extends RefCounted

const ROOT := "res://empire/atlas/"
const COUNT := 4200
const HISTORICAL_COUNT := 5250
const VERSION := 3
static var _plots: Array = []
static var _regions: Array = []
static var _orders: Array = []

static func _load_catalogue() -> void:
	if not _plots.is_empty():
		return
	var atlas := DataLoader.load_json(ROOT + "monde.json")
	var reserve := DataLoader.load_json(ROOT + "retrait.json")
	var names := DataLoader.load_json(ROOT + "noms.json")
	var continents := DataLoader.load_json(ROOT + "continents.json")
	_plots.resize(HISTORICAL_COUNT)
	for region: Dictionary in atlas.regions:
		var index := _regions.size()
		_regions.append({"id": region.id, "name": region.name, "index": index,
			"cx": float(region.lon), "cy": -float(region.lat), "quota": int(region.count)})
		_orders.append(reserve[region.id].retire_first)
		for item: Dictionary in region.plots + reserve[region.id].plots:
			var pid := int(item.id)
			_plots[pid - 1] = {"id": pid, "region": index, "x": float(item.lon), "y": -float(item.lat),
				"display_x": float(item.get("displayLon", item.lon)), "display_y": -float(item.get("displayLat", item.lat)),
				"name": names[str(pid)].name, "biome": int(item.biome), "biome_key": atlas.biomes[int(item.biome)].key,
				"continent": continents.labels[int(continents.by_id[pid - 1])],
				"family": item.type, "family2": item.type2, "rarity": item.rarity}

## Une région déjà remplie au-delà du quota garde toutes ses parcelles engagées.
static func retire_free(protected_ids: Dictionary) -> Array:
	_load_catalogue()
	var retired := []
	for i in _regions.size():
		var remaining: int = _orders[i].size() - _regions[i].quota
		for entry in _orders[i]:
			if remaining == 0:
				break
			var pid := int(entry)
			if not protected_ids.has(pid):
				retired.append(pid)
				remaining -= 1
	return retired

static func valid_plan(retired: Variant, count: int) -> bool:
	_load_catalogue()
	if not retired is Array or count < COUNT or count + retired.size() != HISTORICAL_COUNT:
		return false
	var seen := {}
	var removed := PackedInt32Array()
	removed.resize(_regions.size())
	for entry in retired:
		if typeof(entry) not in [TYPE_INT, TYPE_FLOAT]:
			return false
		var pid := int(entry)
		if pid != entry or pid < 1 or pid > HISTORICAL_COUNT or seen.has(pid):
			return false
		seen[pid] = true
		var region: int = _plots[pid - 1].region
		removed[region] += 1
		if removed[region] > _orders[region].size() - _regions[region].quota:
			return false
	return true

static func historical_plot(pid: int) -> Dictionary:
	_load_catalogue()
	return _plots[pid - 1]

static func world(seed_value: int, retired: Variant = null) -> Dictionary:
	_load_catalogue()
	if retired == null:
		retired = retire_free({})
	var excluded := {}
	for entry in retired:
		excluded[int(entry)] = true
	var regions := _regions.duplicate(true)
	for region: Dictionary in regions:
		region.parcel_count = 0
		region.available_count = 0
	var plots := []
	for plot: Dictionary in _plots:
		if not excluded.has(plot.id):
			plots.append(plot)
			regions[plot.region].parcel_count += 1
			regions[plot.region].available_count += 1
	return {"seed": seed_value, "atlas_version": VERSION, "retired": excluded.keys(), "regions": regions, "parcels": plots}

## Le format historique persistait la graine et les identifiants, jamais les coordonnées.
static func legacy_collision(seed_value: int) -> String:
	# Les numéros 1 à 4200 de l’atlas ont été importés du monde historique 2026.
	if seed_value != 2026:
		return "Collision géographique : la graine %d ne possède pas de correspondance historique." % seed_value
	return ""

static func title(parcel: Dictionary) -> String:
	return "%s · n° %d" % [parcel.name, parcel.id] if parcel.has("name") else "Parcelle n° %d" % int(parcel.id)
