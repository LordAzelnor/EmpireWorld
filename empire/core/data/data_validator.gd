class_name DataValidator
extends RefCounted
## Valide les définitions de jeu (références, sommes, monotonie). Exécuté au chargement
## et en test : une donnée incohérente doit échouer tôt et clairement.
## Renvoie la liste des erreurs (vide = données valides).

const ACQUISITION_MODES: Array = ["purchase", "system_auction"]


static func validate(rarities: Array, families: Array, levels: Dictionary, world: Dictionary) -> PackedStringArray:
	var errs: PackedStringArray = PackedStringArray()
	var rarity_ids: Array = _check_rarities(rarities, errs)
	_check_families(families, errs)
	_check_levels(levels, errs)
	_check_world(world, rarity_ids, errs)
	return errs


static func _check_rarities(rarities: Array, errs: PackedStringArray) -> Array:
	var ids: Array = []
	if rarities.size() != 9:
		errs.append("rarities : 9 raretés attendues (S/A/B/C/D/E/F/G/H), trouvé %d" % rarities.size())
	var total: int = 0
	var previous_level: int = 1 << 30
	for entry in rarities:
		var r: Dictionary = entry
		var id: String = str(r.get("id", ""))
		if id == "":
			errs.append("rarities : entrée sans id")
			continue
		if ids.has(id):
			errs.append("rarities : id en double « %s »" % id)
		ids.append(id)
		total += int(r.get("proportion_permille", 0))
		if int(r.get("attr_min", 0)) > int(r.get("attr_max", 0)):
			errs.append("rarities[%s] : attr_min > attr_max" % id)
		if int(r.get("bonus_min", 0)) > int(r.get("bonus_max", 0)):
			errs.append("rarities[%s] : bonus_min > bonus_max" % id)
		var level: int = int(r.get("min_level_to_acquire", 1))
		if level > previous_level:
			errs.append("rarities[%s] : niveau requis supérieur à celui de la rareté plus haute" % id)
		previous_level = level
		if not ACQUISITION_MODES.has(str(r.get("acquisition", ""))):
			errs.append("rarities[%s] : mode d'acquisition inconnu" % id)
		if int(r.get("parcel_price_mult_permille", 0)) <= 0:
			errs.append("rarities[%s] : multiplicateur de prix de parcelle invalide" % id)
		if int(r.get("employee_value_mult_permille", 0)) <= 0:
			errs.append("rarities[%s] : multiplicateur de valeur d'employé invalide" % id)
	if total != 1000:
		errs.append("rarities : la somme des proportions doit valoir 1000 (‰), trouvé %d" % total)
	return ids


static func _check_families(families: Array, errs: PackedStringArray) -> void:
	if families.size() != 6:
		errs.append("families : 6 familles attendues, trouvé %d" % families.size())
	var seen: Dictionary = {}
	for entry in families:
		var f: Dictionary = entry
		var id: String = str(f.get("id", ""))
		if id == "":
			errs.append("families : entrée sans id")
		elif seen.has(id):
			errs.append("families : id en double « %s »" % id)
		seen[id] = true


static func _check_levels(levels: Dictionary, errs: PackedStringArray) -> void:
	var slots: Array = levels.get("activity_slot_levels", [])
	if slots.size() != 3 or int(slots[0]) != 1:
		errs.append("levels : trois emplacements requis, le premier au niveau 1")
	else:
		for i in range(1, slots.size()):
			if int(slots[i]) <= int(slots[i-1]) or int(slots[i]) > int(levels.max_level):
				errs.append("levels : palier d’activité invalide")
	var rate := int(levels.get("land_growth_bps", -1))
	if rate < 0 or rate > 10000:
		errs.append("levels : taux foncier invalide")
	if int(levels.get("terrain_bonus_permille", -1)) < 0:
		errs.append("levels : bonus de terrain invalide")


static func _check_world(world: Dictionary, rarity_ids: Array, errs: PackedStringArray) -> void:
	if float(world.get("time_scale", 0.0)) <= 0.0:
		errs.append("world : time_scale doit être > 0")
	if int(world.get("tick_game_hours", 0)) < 1:
		errs.append("world : tick_game_hours doit être >= 1")
	if int(world.get("min_parcels_per_player", 0)) < 1:
		errs.append("world : min_parcels_per_player doit être >= 1")
	var occupancy: int = int(world.get("new_region_occupancy_permille", 0))
	if occupancy < 1 or occupancy > 1000:
		errs.append("world : new_region_occupancy_permille hors de [1, 1000]")
	if not rarity_ids.has(str(world.get("mixed_parcel_min_rarity", ""))):
		errs.append("world : mixed_parcel_min_rarity inconnue")
