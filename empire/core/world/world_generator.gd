class_name WorldGenerator
extends RefCounted
## Génère le monde à partir de la géographie réelle (BiomeMap) et des régions (regions.json),
## de façon 100 % déterministe pour une graine donnée.
##
## Coordonnées carte : x = longitude, y = -latitude (degrés, projection équirectangulaire).
## Résultat : { "seed", "regions": Array[Dictionary], "parcels": Array[Dictionary] }
##  région  : { id (slug), index, name, cx, cy, parcel_count, available_count }
##  parcelle: { id, region (indice), x, y, biome (indice), family, family2 ("" si non mixte), rarity }
## Une parcelle est un point sur la terre ferme ; l'affichage la dessine en rond.

const PURPOSE_RARITY: int = 10
const PURPOSE_FAMILY: int = 11
const PURPOSE_MIXED: int = 12
const PURPOSE_PLACE: int = 13

const MIN_PER_REGION: int = 20
const BLOCK_DEG: int = 1

static var _prep: Dictionary = {}


## Région du bloc terrestre de 1° contenant ce point. Les rayons relatifs départagent les régions voisines.
static func region_for_block(rs: Ruleset, lon: float, lat: float) -> int:
	var cx: float = floorf(lon) + 0.5
	var cy: float = floorf(lat) + 0.5
	var best: int = -1
	var best_ratio: float = 1.0
	for i in rs.regions.size():
		var r: Dictionary = rs.regions[i]
		var dx: float = (cx - float(r["lon"])) * cos(deg_to_rad((cy + float(r["lat"])) / 2.0))
		var dy: float = cy - float(r["lat"])
		var ratio: float = sqrt(dx * dx + dy * dy) / float(r["radius"])
		if ratio <= best_ratio:
			best_ratio = ratio
			best = i
	return best


## Blocs de 1° terrestres, rattachés à la région la plus proche (en rayon relatif).
static func _prepare(rs: Ruleset, bm: BiomeMap) -> Dictionary:
	if not _prep.is_empty():
		return _prep
	var n: int = rs.regions.size()
	var blocks: Array = []
	var cums: Array = []
	var areas: PackedFloat32Array = PackedFloat32Array()
	var land_areas: PackedFloat32Array = PackedFloat32Array()
	for i in n:
		blocks.append([])
		cums.append(PackedFloat32Array())
		areas.append(0.0)
		land_areas.append(0.0)
	var lon0: int = int(bm.lon_min)
	var lat_top: int = int(bm.lat_max)
	var lat_bottom: int = int(bm.lat_min)
	for lat in range(lat_top - 1, lat_bottom - 1, -BLOCK_DEG):
		for lon in range(lon0, int(bm.lon_max), BLOCK_DEG):
			var land: int = 0
			var dens: int = 0
			for sy in 4:
				for sx in 4:
					var b: int = bm.biome_at(float(lon) + (float(sx) + 0.5) / 4.0, float(lat) + (float(sy) + 0.5) / 4.0)
					if b != BiomeMap.OCEAN:
						land += 1
						dens += rs.biome_density(b)
			if land == 0:
				continue
			var best: int = region_for_block(rs, lon, lat)
			if best < 0:
				continue
			var coslat: float = cos(deg_to_rad(float(lat) + 0.5))
			var w: float = float(dens) / 1000.0 * coslat
			if w <= 0.0:
				continue
			(blocks[best] as Array).append([float(lon), float(lat), w])
			areas[best] += w
			land_areas[best] += float(land) * coslat
	for i in n:
		var cum: PackedFloat32Array = PackedFloat32Array()
		var acc: float = 0.0
		for b in (blocks[i] as Array):
			acc += float((b as Array)[2])
			cum.append(acc)
		cums[i] = cum
	_prep = {"blocks": blocks, "cum": cums, "area": areas, "land_area": land_areas}
	return _prep


## Répartit `total` parcelles entre les régions proportionnellement à leur surface terrestre.
static func allocate(areas: PackedFloat32Array, total: int) -> PackedInt32Array:
	var sum: float = 0.0
	for a in areas:
		sum += a
	var counts: PackedInt32Array = PackedInt32Array()
	var fracs: Array = []
	var used: int = 0
	for i in areas.size():
		if areas[i] <= 0.0 or sum <= 0.0:
			counts.append(0)
			fracs.append(0.0)
			continue
		var exact: float = float(total) * areas[i] / sum
		var c: int = maxi(MIN_PER_REGION, int(floor(exact)))
		counts.append(c)
		fracs.append(exact - floor(exact))
		used += c
	# Ajuste pour retomber exactement sur `total`.
	var guard: int = 0
	while used != total and guard < 100000:
		guard += 1
		if used < total:
			var bi: int = -1
			for i in counts.size():
				if counts[i] > 0 and (bi < 0 or float(fracs[i]) > float(fracs[bi])):
					bi = i
			if bi < 0:
				break
			counts[bi] += 1
			fracs[bi] = float(fracs[bi]) - 1.0
			used += 1
		else:
			var big: int = 0
			for i in counts.size():
				if counts[i] > counts[big]:
					big = i
			counts[big] -= 1
			used -= 1
	return counts


static func generate(rs: Ruleset, world_seed: int, total_parcels: int) -> Dictionary:
	var bm: BiomeMap = BiomeMap.load_default()
	var prep: Dictionary = _prepare(rs, bm)
	var counts: PackedInt32Array = allocate(prep["area"], total_parcels)
	var regions: Array = []
	var parcels: Array = []
	var next_id: int = 1
	for ri in rs.regions.size():
		var rdef: Dictionary = rs.regions[ri]
		var placed: Array = _place_region(prep, ri, counts[ri], world_seed, bm)
		var sx: float = 0.0
		var sy: float = 0.0
		for pt in placed:
			var p: Vector2 = pt
			var parcel: Dictionary = _make_parcel(rs, bm, world_seed, next_id, ri, p)
			parcels.append(parcel)
			sx += p.x
			sy += p.y
			next_id += 1
		var n: int = placed.size()
		regions.append({
			"id": str(rdef["id"]), "index": ri, "name": str(rdef["name"]),
			"cx": sx / float(maxi(n, 1)), "cy": sy / float(maxi(n, 1)),
			"parcel_count": n, "available_count": n,
		})
	return {"seed": world_seed, "regions": regions, "parcels": parcels}


## Tirage « dart throwing » : points sur la terre, séparés d'au moins une distance minimale
## qui diminue si la région est trop dense pour la contrainte.
static func _place_region(prep: Dictionary, ri: int, wanted: int, world_seed: int, bm: BiomeMap) -> Array:
	var placed: Array = []
	var blocks: Array = prep["blocks"][ri]
	var cum: PackedFloat32Array = prep["cum"][ri]
	if wanted <= 0 or blocks.is_empty():
		return placed
	var total_w: float = cum[cum.size() - 1]
	var rng: GameRng = GameRng.derive(world_seed, ri, 0, PURPOSE_PLACE)
	var spacing: float = sqrt(float(prep["land_area"][ri]) / 16.0 / float(wanted)) * 0.6
	var grid: Dictionary = {}
	var attempts_left: int = wanted * 40
	while placed.size() < wanted:
		if attempts_left <= 0:
			spacing *= 0.92
			attempts_left = wanted * 20
			grid.clear()
			for q in placed:
				_grid_add(grid, q, spacing)
		attempts_left -= 1
		var pick: float = rng.next_float() * total_w
		var bi: int = clampi(cum.bsearch(pick), 0, blocks.size() - 1)
		var b: Array = blocks[bi]
		var lon: float = float(b[0]) + rng.next_float() * float(BLOCK_DEG)
		var lat: float = float(b[1]) + rng.next_float() * float(BLOCK_DEG)
		if not _solid_land(bm, lon, lat):
			continue
		var pt := Vector2(lon, -lat)
		if _grid_too_close(grid, pt, spacing):
			continue
		placed.append(pt)
		_grid_add(grid, pt, spacing)
	return placed


## Terre ferme « sûre » : le point et ses 4 voisins à 0,15° sont sur terre (évite les parcelles
## qui déborderaient sur la mer le long des côtes vectorielles).
static func _solid_land(bm: BiomeMap, lon: float, lat: float) -> bool:
	const OFF: float = 0.15
	return bm.is_land(lon, lat) and bm.is_land(lon + OFF, lat) and bm.is_land(lon - OFF, lat) \
		and bm.is_land(lon, lat + OFF) and bm.is_land(lon, lat - OFF)


static func _grid_key(pt: Vector2, spacing: float) -> Vector2i:
	return Vector2i(floori(pt.x / spacing), floori(pt.y / spacing))


static func _grid_add(grid: Dictionary, pt: Vector2, spacing: float) -> void:
	var key: Vector2i = _grid_key(pt, spacing)
	if not grid.has(key):
		grid[key] = []
	(grid[key] as Array).append(pt)


static func _grid_too_close(grid: Dictionary, pt: Vector2, spacing: float) -> bool:
	var c: Vector2i = _grid_key(pt, spacing)
	var limit: float = spacing * spacing
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var key := Vector2i(c.x + dx, c.y + dy)
			if grid.has(key):
				for other in (grid[key] as Array):
					if pt.distance_squared_to(other) < limit:
						return true
	return false


static func _make_parcel(rs: Ruleset, bm: BiomeMap, world_seed: int, id: int, region: int, pt: Vector2) -> Dictionary:
	var families: PackedStringArray = rs.family_ids()
	var biome: int = bm.biome_at(pt.x, -pt.y)
	var weights: PackedInt32Array = rs.family_weights_for_biome(biome)

	var rarity_rng: GameRng = GameRng.derive(world_seed, id, 0, PURPOSE_RARITY)
	var rarity: String = rs.roll_rarity(rarity_rng)

	var family_rng: GameRng = GameRng.derive(world_seed, id, 0, PURPOSE_FAMILY)
	var fi: int = family_rng.pick_weighted(weights)
	if fi < 0:
		fi = 0
	var family: String = families[fi]

	# Parcelle mixte : uniquement à partir de la rareté minimale (D-28), 2 familles différentes.
	var family2: String = ""
	if is_mixed_eligible(rs, rarity):
		var mixed_rng: GameRng = GameRng.derive(world_seed, id, 0, PURPOSE_MIXED)
		if mixed_rng.chance_permille(mixed_conditional_permille(rs)):
			var w2: PackedInt32Array = weights.duplicate()
			w2[fi] = 0
			var fj: int = mixed_rng.pick_weighted(w2)
			if fj >= 0:
				family2 = families[fj]

	return {"id": id, "region": region, "x": pt.x, "y": pt.y, "biome": biome,
		"family": family, "family2": family2, "rarity": rarity}


## Vrai si la rareté est au moins égale à la rareté minimale des parcelles mixtes.
static func is_mixed_eligible(rs: Ruleset, rarity: String) -> bool:
	var ids: PackedStringArray = rs.rarity_ids()
	var min_index: int = ids.find(str(rs.world.get("mixed_parcel_min_rarity", "C")))
	var index: int = ids.find(rarity)
	return index >= 0 and min_index >= 0 and index <= min_index


## Probabilité (‰) qu'une parcelle éligible soit mixte, pour que la part globale
## de parcelles mixtes vaille mixed_parcel_share_permille.
static func mixed_conditional_permille(rs: Ruleset) -> int:
	var ids: PackedStringArray = rs.rarity_ids()
	var weights: PackedInt32Array = rs.rarity_weights()
	var min_index: int = ids.find(str(rs.world.get("mixed_parcel_min_rarity", "C")))
	var total: int = 0
	var eligible: int = 0
	for i in weights.size():
		total += weights[i]
		if i <= min_index:
			eligible += weights[i]
	if eligible <= 0:
		return 0
	var share: int = int(rs.world.get("mixed_parcel_share_permille", 0))
	return clampi(int(round(float(share) * float(total) / float(eligible))), 0, 1000)
