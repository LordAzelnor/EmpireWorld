extends SceneTree
## Tests headless de la phase 0 (aucune dépendance aux autoloads ni à l'arbre de scène).
##
## Première utilisation : importer le projet une fois pour générer le cache des classes :
##   godot --headless --path . --import
## Puis :
##   godot --headless --path . --script res://empire/tests/run_tests.gd
## Code de sortie 0 = tout est vert.

const STARTER: int = 1000000
var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _initialize() -> void:
	var rs: Ruleset = Ruleset.load_from_dir()
	test_money()
	test_units()
	test_rng()
	test_game_time()
	test_data(rs)
	test_rarity_distribution(rs)
	test_caps_and_acquisition(rs)
	test_local_authority()
	test_biome_map()
	test_coast(rs)
	test_world(rs)
	test_world_index(rs)
	test_game(rs)
	test_production(rs)
	test_xp(rs)
	test_market(rs)
	test_employees(rs)
	test_recipes(rs)
	test_wages(rs)
	test_listings(rs)
	test_upgrade(rs)
	test_stock_gating(rs)
	test_managers(rs)
	test_progression(rs)
	test_listing_expiry(rs)
	test_ranking(rs)
	test_tutorial(rs)
	test_energy(rs)
	test_hq(rs)
	test_retention(rs)
	test_sales(rs)
	test_deals(rs)
	print("--------------------------------")
	if _failures.is_empty():
		print("OK : %d vérifications" % _checks)
		quit(0)
	else:
		for failure in _failures:
			printerr("ÉCHEC : " + failure)
		printerr("%d échec(s) sur %d vérifications" % [_failures.size(), _checks])
		quit(1)


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String) -> void:
	check(actual == expected, "%s (obtenu %s, attendu %s)" % [message, str(actual), str(expected)])


func test_money() -> void:
	check_eq(Money.div_round(5, 2), 3, "div_round(5,2)")
	check_eq(Money.div_round(-5, 2), -3, "div_round(-5,2)")
	check_eq(Money.div_round(4, 3), 1, "div_round(4,3)")
	check_eq(Money.div_round(7, 3), 2, "div_round(7,3)")
	check_eq(Money.mul_percent(10000, 300), 300, "3 % de 100,00")
	check_eq(Money.mul_ratio(1000, 12000, 1000), 12000, "multiplicateur de rareté x12")
	check_eq(Money.from_units(12.34), 1234, "from_units")
	check_eq(Money.format(123456), "1 234,56 $", "format 1 234,56")
	check_eq(Money.format(5), "0,05 $", "format 0,05")
	check_eq(Money.format(-5), "-0,05 $", "format négatif")


func test_units() -> void:
	check_eq(Units.from_units(1.5), 1500, "1,5 kg en milli-unités")
	check_eq(Units.format(1500, "kg"), "1,5 kg", "format 1,5 kg")
	check_eq(Units.format(2000), "2", "format entier")


func test_rng() -> void:
	var a: GameRng = GameRng.derive(42, 7, 100, 1)
	var b: GameRng = GameRng.derive(42, 7, 100, 1)
	var same: bool = true
	for i in 100:
		if a.next_int() != b.next_int():
			same = false
	check(same, "RNG : mêmes entrées doivent donner la même suite")

	var c: GameRng = GameRng.derive(42, 7, 100, 2)
	var d: GameRng = GameRng.derive(42, 7, 100, 1)
	var differs: bool = false
	for i in 10:
		if c.next_int() != d.next_int():
			differs = true
	check(differs, "RNG : un autre purpose doit donner une autre suite")

	var rng: GameRng = GameRng.derive(1, 1, 1, 1)
	var in_bounds: bool = true
	for i in 2000:
		var v: int = rng.range_int(-3, 5)
		if v < -3 or v > 5:
			in_bounds = false
	check(in_bounds, "RNG : range_int dans les bornes")

	var f_ok: bool = true
	for i in 500:
		var f: float = rng.next_float()
		if f < 0.0 or f >= 1.0:
			f_ok = false
	check(f_ok, "RNG : next_float dans [0, 1)")

	var never_middle: bool = true
	var weights: PackedInt32Array = PackedInt32Array([1, 0, 3])
	for i in 2000:
		if rng.pick_weighted(weights) == 1:
			never_middle = false
	check(never_middle, "RNG : un poids nul n'est jamais tiré")
	check_eq(rng.pick_weighted(PackedInt32Array([0, 0])), -1, "RNG : poids tous nuls")


func test_game_time() -> void:
	check_eq(GameTime.tick_real_seconds(24.0), 150.0, "tick = 150 s réelles à x24")
	check_eq(GameTime.game_tick_at(150.0, 0.0, 24.0), 1, "tick 1 à +150 s")
	check_eq(GameTime.game_tick_at(149.0, 0.0, 24.0), 0, "tick 0 à +149 s")
	check_eq(GameTime.game_tick_at(3600.0, 0.0, 24.0), 24, "1 h réelle = 24 ticks (1 jour de jeu)")
	check_eq(GameTime.game_tick_at(-10.0, 0.0, 24.0), 0, "jamais de tick négatif")
	check_eq(GameTime.real_unix_of_tick(24, 1000.0, 24.0), 4600.0, "instant réel du tick 24")
	var d: Dictionary = GameTime.describe(8760 + 25)
	check_eq(d["year"], 1, "date : année")
	check_eq(d["day_of_year"], 1, "date : jour")
	check_eq(d["hour"], 1, "date : heure")
	check_eq(GameTime.describe(24 * 100)["season"], 1, "saison : jour 100 = saison 1")


func test_data(rs: Ruleset) -> void:
	check(rs.errors.is_empty(), "Données de jeu valides : " + ", ".join(rs.errors))
	check_eq(rs.rarity_ids(), PackedStringArray(["S", "A", "B", "C", "D", "E", "F", "G", "H"]), "9 raretés dans l'ordre")
	var broken: Array = rs.rarities.duplicate(true)
	var first: Dictionary = broken[0]
	first["proportion_permille"] = 999
	var errs: PackedStringArray = DataValidator.validate(broken, rs.families, rs.levels, rs.world)
	check(not errs.is_empty(), "Le validateur détecte une somme de proportions fausse")


func test_rarity_distribution(rs: Ruleset) -> void:
	var rng: GameRng = GameRng.derive(2026, 0, 0, 1)
	var counts: Dictionary = {}
	var draws: int = 20000
	for i in draws:
		var id: String = rs.roll_rarity(rng)
		counts[id] = int(counts.get(id, 0)) + 1
	check(int(counts.get("S", 0)) > 120 and int(counts.get("S", 0)) < 290, "S ≈ 1 %% (%d)" % int(counts.get("S", 0)))
	check(int(counts.get("D", 0)) > 4100 and int(counts.get("D", 0)) < 4700, "D ≈ 22 %% (%d)" % int(counts.get("D", 0)))
	check(int(counts.get("H", 0)) > 850 and int(counts.get("H", 0)) < 1150, "H ≈ 5 %% (%d)" % int(counts.get("H", 0)))


func test_caps_and_acquisition(rs: Ruleset) -> void:
	check_eq(rs.max_parcels(0), 0, "plafond niveau 0")
	check_eq(rs.max_parcels(1), 3, "plafond niveau 1")
	check_eq(rs.max_parcels(4), 3, "plafond niveau 4")
	check_eq(rs.max_parcels(5), 6, "plafond niveau 5")
	check_eq(rs.max_parcels(14), 6, "plafond niveau 14")
	check_eq(rs.max_parcels(15), 10, "plafond niveau 15")
	check_eq(rs.max_parcels(25), 15, "plafond niveau 25")
	check_eq(rs.max_parcels(35), 20, "plafond niveau 35")
	check_eq(rs.max_parcels(50), 20, "plafond niveau 50")
	check_eq(rs.min_level_for_rarity("S"), 32, "niveau requis S")
	check_eq(rs.min_level_for_rarity("H"), 1, "niveau requis H")
	check_eq(rs.acquisition_mode("S"), "system_auction", "S = enchère système")
	check_eq(rs.acquisition_mode("A"), "system_auction", "A = enchère système")
	check_eq(rs.acquisition_mode("B"), "purchase", "B = prix d'achat")
	check(rs.can_acquire_rarity(5, "E"), "niveau 5 peut acquérir E")
	check(not rs.can_acquire_rarity(5, "D"), "niveau 5 ne peut pas acquérir D")


func test_local_authority() -> void:
	var authority: LocalAuthority = LocalAuthority.new()
	var ping: GameCommand = GameCommand.make("Ping", {"echo": "salut"})
	var result: CommandResult = authority.submit(ping)
	check(result.accepted, "Ping accepté")
	check_eq(result.events.size(), 1, "Ping produit un événement")
	var event: GameEvent = result.events[0]
	check_eq(event.type, "Pong", "l'événement est Pong")
	check_eq(event.payload["echo"], "salut", "Pong renvoie l'écho")
	check(authority.submit(ping) == result, "commande rejouée : même résultat (idempotence)")
	var unknown: CommandResult = authority.submit(GameCommand.make("Inconnue"))
	check(not unknown.accepted, "commande inconnue rejetée")
	check_eq(unknown.reason_code, "unknown_command", "code de rejet explicite")


func _world_signature(world: Dictionary) -> int:
	var h: int = 17
	for p in world["parcels"]:
		var d: Dictionary = p
		h = (h * 31 + int(d["id"]) * 7 + int(float(d["x"]) * 100.0) * 13 + int(float(d["y"]) * 100.0) * 17 + str(d["rarity"]).hash() + str(d["family"]).hash() + str(d["family2"]).hash()) & 0x7FFFFFFF
	return h


func test_biome_map() -> void:
	var bm: BiomeMap = BiomeMap.load_default()
	check_eq(bm.width * bm.height, bm.cells.size(), "biomes : taille de la grille")
	check(not bm.is_land(-30.0, 0.0), "biomes : Atlantique = océan")
	check(not bm.is_land(-150.0, 0.0), "biomes : Pacifique = océan")
	check(bm.is_land(2.35, 48.85), "biomes : Paris est sur terre")
	check_eq(bm.biome_at(10.0, 25.0), 7, "biomes : Sahara = désert")
	check_eq(bm.biome_at(-62.0, -4.0), 9, "biomes : Amazonie = forêt tropicale")
	check_eq(bm.biome_at(-40.0, 75.0), 1, "biomes : Groenland = glace")
	check(bm.is_land(134.0, -25.0), "biomes : Australie sur terre")
	check_eq(bm.biome_at(500.0, 0.0), 0, "biomes : hors carte = océan")


func test_world(rs: Ruleset) -> void:
	var bm: BiomeMap = BiomeMap.load_default()
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var parcels: Array = world["parcels"]
	check_eq(world["regions"].size(), rs.regions.size(), "monde : une région par définition")
	check_eq(parcels.size(), 4200, "monde : 4 200 parcelles exactement")
	check(parcels.size() >= rs.parcels_needed(100), "monde : au moins 40 parcelles par joueur pour 100 joueurs")
	check_eq(rs.parcels_needed(100), 4000, "parcels_needed(100)")

	var seen_ids: Dictionary = {}
	var seen_pos: Dictionary = {}
	var rarity_counts: Dictionary = {}
	var family_counts: Dictionary = {}
	var agri_by_biome: Dictionary = {}
	var total_by_biome: Dictionary = {}
	var mixed: int = 0
	var mixed_ok: bool = true
	var land_ok: bool = true
	var families_ok: bool = true
	var region_counts: Dictionary = {}
	for p in parcels:
		var d: Dictionary = p
		seen_ids[d["id"]] = true
		seen_pos["%d/%d" % [int(float(d["x"]) * 1000.0), int(float(d["y"]) * 1000.0)]] = true
		region_counts[int(d["region"])] = int(region_counts.get(int(d["region"]), 0)) + 1
		rarity_counts[d["rarity"]] = int(rarity_counts.get(d["rarity"], 0)) + 1
		family_counts[d["family"]] = int(family_counts.get(d["family"], 0)) + 1
		var b: int = int(d["biome"])
		total_by_biome[b] = int(total_by_biome.get(b, 0)) + 1
		if d["family"] == "agriculture":
			agri_by_biome[b] = int(agri_by_biome.get(b, 0)) + 1
		if not bm.is_land(float(d["x"]), -float(d["y"])) or b == 0:
			land_ok = false
		if not rs.family_ids().has(str(d["family"])):
			families_ok = false
		if str(d["family2"]) != "":
			mixed += 1
			if not WorldGenerator.is_mixed_eligible(rs, str(d["rarity"])) or d["family2"] == d["family"]:
				mixed_ok = false
	check_eq(seen_ids.size(), parcels.size(), "monde : identifiants uniques")
	check_eq(seen_pos.size(), parcels.size(), "monde : pas deux parcelles au même endroit")
	check(land_ok, "monde : toutes les parcelles sont sur la terre ferme, avec un biome")
	check(families_ok, "monde : toutes les familles sont valides")
	check(mixed_ok, "monde : parcelles mixtes de rareté suffisante et de deux familles différentes")
	var min_region: int = 99999
	for k in region_counts:
		min_region = mini(min_region, int(region_counts[k]))
	check(min_region >= WorldGenerator.MIN_PER_REGION, "monde : chaque région a au moins %d parcelles (min %d)" % [WorldGenerator.MIN_PER_REGION, min_region])
	check(mixed > 190 and mixed < 320, "monde : ≈ 6 %% de parcelles mixtes (%d)" % mixed)
	var s_count: int = int(rarity_counts.get("S", 0))
	check(s_count >= 20 and s_count <= 70, "monde : S ≈ 1 %% (%d)" % s_count)
	var agri_total: int = int(family_counts.get("agriculture", 0))
	check(agri_total > 600 and agri_total < 1700, "monde : agriculture entre 15 et 40 %% (%d)" % agri_total)
	var desert_share: float = float(agri_by_biome.get(7, 0)) / float(maxi(1, int(total_by_biome.get(7, 0))))
	var temperate_share: float = float(agri_by_biome.get(4, 0)) / float(maxi(1, int(total_by_biome.get(4, 0))))
	check(desert_share < 0.12, "monde : peu d'agriculture dans le désert (%.2f)" % desert_share)
	check(temperate_share > 0.3, "monde : beaucoup d'agriculture en forêt tempérée (%.2f)" % temperate_share)

	var again: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	check_eq(_world_signature(again), _world_signature(world), "monde : même graine, même monde")
	var other: Dictionary = WorldGenerator.generate(rs, 2027, 4200)
	check(_world_signature(other) != _world_signature(world), "monde : autre graine, autre monde")
	check_eq(WorldGenerator.generate(rs, 1, 0)["parcels"].size(), 0, "monde : 0 parcelle demandée")
	check_eq(WorldGenerator.mixed_conditional_permille(rs), 231, "part conditionnelle de mixtes (60/260)")
	var alloc: PackedInt32Array = WorldGenerator.allocate(PackedFloat32Array([100.0, 50.0, 10.0]), 1000)
	check_eq(alloc[0] + alloc[1] + alloc[2], 1000, "allocation : somme exacte")


func test_world_index(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var index: WorldIndex = WorldIndex.from_world(world)
	var all_found: bool = true
	var all_inside: bool = true
	for i in range(0, index.parcels.size(), 7):
		var d: Dictionary = index.parcels[i]
		var p := Vector2(float(d["x"]), float(d["y"]))
		if index.parcel_at(p, 0.2) != i:
			all_found = false
		if index.parcel_at(p + Vector2(0.05, 0.03), 0.2) != i:
			all_found = false
		if index.parcel_at(p, 0.2, int(d["region"])) != i:
			all_found = false
		if not index.bounds.has_point(p):
			all_inside = false
	check(all_found, "index : chaque parcelle est retrouvée à son centre et près de son centre")
	check(all_inside, "index : toutes les parcelles sont dans l'emprise")
	check_eq(index.parcel_at(Vector2(-5000, -5000)), -1, "index : point hors monde = aucune parcelle")
	var first: Dictionary = index.parcels[0]
	check_eq(index.parcel_at(Vector2(float(first["x"]), float(first["y"])), 0.2, int(first["region"]) + 1), -1, "index : filtre par région")
	check(index.region_bounds(0).size.x > 1.0, "index : emprise de région")
	check_eq(rs.family_name("commerce"), "Commerce", "nom de famille")
	check_eq(rs.biome_name(7), "Désert", "nom de biome")
	check_eq(rs.biome_palette().size(), 12, "palette : 12 biomes")


func test_coast(rs: Ruleset) -> void:
	var coast: CoastGeometry = CoastGeometry.load_default()
	check(coast.land_rings.size() > 300, "côtes : plus de 300 anneaux de terre (%d)" % coast.land_rings.size())
	check(coast.land_indices.size() > 30000 * 3, "côtes : terres triangulées")
	check(coast.failed_rings <= 6, "côtes : peu d'anneaux non triangulables (%d)" % coast.failed_rings)
	check(coast.contains_land(2.35, 48.85), "côtes : Paris sur terre")
	check(not coast.contains_land(-30.0, 0.0), "côtes : Atlantique en mer")
	check(not coast.contains_land(33.0, -1.0), "côtes : lac Victoria = eau")
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var checked: int = 0
	var on_land: int = 0
	for i in range(0, world["parcels"].size(), 13):
		var d: Dictionary = world["parcels"][i]
		checked += 1
		if coast.contains_land(float(d["x"]), -float(d["y"])):
			on_land += 1
	check(float(on_land) / float(checked) > 0.97, "côtes : parcelles sur la terre vectorielle (%d/%d)" % [on_land, checked])


func _pick_parcel(world: Dictionary, rarities: Array, family: String, skip_ids: Array = []) -> Dictionary:
	for p in world["parcels"]:
		var d: Dictionary = p
		if rarities.has(str(d["rarity"])) and str(d["family"]) == family and str(d["family2"]) == "" and not skip_ids.has(int(d["id"])):
			return d
	return {}


func _new_authority(rs: Ruleset, world: Dictionary, save_path: String = "") -> LocalAuthority:
	var a := LocalAuthority.new()
	a.setup(rs, 2026, save_path, world)
	return a


func _buy(a: LocalAuthority, parcel_id: int) -> CommandResult:
	return a.submit(GameCommand.make("AcquireParcel", {"parcel_id": parcel_id}))


func test_game(rs: Ruleset) -> void:
	check_eq(rs.parcel_price_cents("E"), 200000, "prix parcelle E = 2 000 É")
	check_eq(rs.parcel_price_cents("H"), 70000, "prix parcelle H = 700 É")
	check_eq(rs.parcel_price_cents("G"), 100000, "prix parcelle G = 1 000 É")
	check_eq(rs.parcel_price_cents("F"), 150000, "prix parcelle F = 1 500 É")
	check_eq(Money.format_short(150000), "1\u00a0500\u00a0$", "format court")
	check_eq(Money.format_short(150050), "1\u00a0500,50\u00a0$", "format court avec centimes")

	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var cheap: Array = ["E", "F", "G", "H"]
	var a: LocalAuthority = _new_authority(rs, world)
	var first: Dictionary = _pick_parcel(world, cheap, "agriculture")
	check_eq(_buy(a, int(first["id"])).reason_code, "no_society", "achat sans société refusé")

	check_eq(a.submit(GameCommand.make("FoundSociety", {"name": "x", "family": "agriculture"})).reason_code, "invalid_name", "nom trop court")
	check_eq(a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "magie"})).reason_code, "invalid_family", "famille inconnue")
	var founded: CommandResult = a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	check(founded.accepted, "création de la société")
	check_eq(founded.events.size(), 2, "création : 2 événements")
	check_eq(a.state.cash(), 1000000, "capital de départ 10 000 É")
	check_eq(a.state.enterprises.size(), 1, "première entreprise créée")
	check_eq(str(a.state.enterprises[0]["name"]), "Ferme Dupont", "nom de l'entreprise")
	check_eq(a.submit(GameCommand.make("FoundSociety", {"name": "Autre", "family": "commerce"})).reason_code, "society_exists", "une seule société")

	var cmd: GameCommand = GameCommand.make("AcquireParcel", {"parcel_id": int(first["id"])})
	var bought: CommandResult = a.submit(cmd)
	check(bought.accepted, "achat d'une parcelle agricole")
	check_eq(a.state.cash(), 1000000 - rs.parcel_price_cents(str(first["rarity"])), "argent débité")
	check_eq(a.state.owned_count(), 1, "parcelle possédée")
	check(a.submit(cmd) == bought, "achat rejoué : même résultat")
	check_eq(a.state.owned_count(), 1, "achat rejoué : pas de double débit")
	check_eq(_buy(a, int(first["id"])).reason_code, "parcel_taken", "parcelle déjà prise")

	var locked: Dictionary = _pick_parcel(world, cheap, "extraction")
	check_eq(_buy(a, int(locked["id"])).reason_code, "family_locked", "catégorie pas encore débloquée")
	var second: Dictionary = _pick_parcel(world, cheap, "agriculture", [int(first["id"])])
	var r2: CommandResult = _buy(a, int(second["id"]))
	check(r2.accepted, "achat d'une deuxième parcelle agricole")
	check_eq(a.state.enterprises.size(), 1, "pas de nouvelle entreprise pour le même métier")
	var third: Dictionary = _pick_parcel(world, cheap, "agriculture", [int(first["id"]), int(second["id"])])
	check(_buy(a, int(third["id"])).accepted, "troisième parcelle (plafond niveau 1 = 3)")
	var fourth: Dictionary = _pick_parcel(world, cheap, "agriculture", [int(first["id"]), int(second["id"]), int(third["id"])])
	check_eq(_buy(a, int(fourth["id"])).reason_code, "parcel_cap_reached", "plafond de parcelles")
	# niveau 5 : l'extraction est débloquée, une entreprise est créée automatiquement
	var a5: LocalAuthority = _new_authority(rs, world)
	a5.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	a5.state.society["level"] = 5
	_buy(a5, int(first["id"]))
	var r5: CommandResult = _buy(a5, int(locked["id"]))
	check(r5.accepted, "achat d'une parcelle d'un autre métier débloqué")
	check_eq(a5.state.enterprises.size(), 2, "une entreprise est créée automatiquement")
	check_eq(r5.events.size(), 4, "achat avec création : 4 événements")

	var b: LocalAuthority = _new_authority(rs, world)
	b.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var rare_c: Dictionary = _pick_parcel(world, ["C"], "agriculture")
	check_eq(_buy(b, int(rare_c["id"])).reason_code, "level_too_low", "niveau trop bas (C)")
	var rare_s: Dictionary = _pick_parcel(world, ["S", "A"], "agriculture")
	if not rare_s.is_empty():
		check_eq(_buy(b, int(rare_s["id"])).reason_code, "auction_only", "S/A : enchère système uniquement")
	var wrong: Dictionary = _pick_parcel(world, cheap, "extraction")
	check_eq(_buy(b, int(wrong["id"])).reason_code, "family_locked", "extraction verrouillée au niveau 1")
	b.state.society["level"] = 5
	check_eq(_buy(b, int(wrong["id"])).reason_code, "no_matching_enterprise", "entreprise vide : seule sa famille est achetable")
	b.state.society["level"] = 1
	b.state.society["cash"] = 1000
	var okp: Dictionary = _pick_parcel(world, cheap, "agriculture")
	check_eq(_buy(b, int(okp["id"])).reason_code, "insufficient_funds", "fonds insuffisants")
	check_eq(_buy(b, 99999999).reason_code, "unknown_parcel", "parcelle inconnue")

	var path: String = "user://test_save.json"
	var c: LocalAuthority = _new_authority(rs, world, path)
	c.submit(GameCommand.make("FoundSociety", {"name": "Sauvée", "family": "agriculture"}))
	_buy(c, int(first["id"]))
	var d: LocalAuthority = _new_authority(rs, world, path)
	check_eq(d.state.owned_count(), 1, "sauvegarde : parcelle restaurée")
	check_eq(str(d.state.society["name"]), "Sauvée", "sauvegarde : société restaurée")
	check_eq(d.state.cash(), c.state.cash(), "sauvegarde : argent restauré")
	check(d.state.owners.has(int(first["id"])), "sauvegarde : propriétaire restauré (clés entières)")
	d.submit(GameCommand.make("ResetGame"))
	check(not d.state.has_society(), "nouvelle partie : société effacée")
	check(not FileAccess.file_exists(path), "nouvelle partie : sauvegarde supprimée")


func _build(a: LocalAuthority, parcel_id: int, building_id: String) -> CommandResult:
	return a.submit(GameCommand.make("BuildBuilding", {"parcel_id": parcel_id, "building_id": building_id}))


func _assign(a: LocalAuthority, employee_id: int, building_id: int) -> CommandResult:
	return a.submit(GameCommand.make("AssignEmployee", {"employee_id": employee_id, "building_id": building_id}))


func test_production(rs: Ruleset) -> void:
	check(rs.buildings.size() >= 20, "bâtiments chargés")
	check_eq(rs.product_price_cents("wheat"), 60, "prix du blé")
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var cheap: Array = ["E", "F", "G", "H"]
	var a: LocalAuthority = _new_authority(rs, world)
	var farm: Dictionary = _pick_parcel(world, cheap, "agriculture")
	check_eq(_build(a, int(farm["id"]), "field_wheat").reason_code, "no_society", "construire sans société")
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	check_eq(_build(a, int(farm["id"]), "field_wheat").reason_code, "parcel_not_owned", "parcelle non possédée")
	_buy(a, int(farm["id"]))
	check_eq(_build(a, int(farm["id"]), "bakery").reason_code, "wrong_family", "bâtiment d'un autre métier")
	check_eq(_build(a, int(farm["id"]), "nimportequoi").reason_code, "unknown_building", "bâtiment inconnu")
	var cash0: int = a.state.cash()
	var built: CommandResult = _build(a, int(farm["id"]), "field_wheat")
	check(built.accepted, "champ de blé construit")
	check_eq(a.state.cash(), cash0 - 150000, "coût de construction débité")
	check_eq(_build(a, int(farm["id"]), "field_wheat").reason_code, "parcel_built", "une seule construction par parcelle")
	var field_id: int = int(a.state.building_on(int(farm["id"]))["id"])
	a.advance(8)
	check_eq(a.state.stock("wheat"), 0, "sans employé, pas de production")
	check(_assign(a, STARTER, field_id).accepted, "employé de départ affecté")
	var y: int = EmployeeRules.team_yield_permille(rs, [a.state.employee(STARTER)], "agriculture")
	var w1: int = int(round(100.0 * float(y) / 1000.0))
	check(y > 600 and y < 900, "rendement de l'employé de départ ≈ 0,75")
	a.advance(3)
	check_eq(a.state.stock("wheat"), 0, "pas de récolte avant la fin du cycle")
	a.advance(1)
	check_eq(a.state.stock("wheat"), w1, "récolte = 100 × rendement de l'équipe")
	a.advance(8)
	check_eq(a.state.stock("wheat"), 3 * w1, "production continue")
	check_eq(a.state.tick, 20, "temps autoritaire")
	check(not a.submit(GameCommand.make("SellProduct", {"product": "wheat", "qty": 100})).accepted, "plus de vente instantanée aux PNJ")
	MarketRules.register_sale(a.state, "wheat", 100)
	check(int(a.state.market["wheat"]["sat"]) == 100, "une vente sature le marché")
	var p_before: int = MarketRules.price_cents(rs, a.state, 2026, "wheat")
	a.state.market["wheat"]["sat"] = 3000
	check(MarketRules.price_cents(rs, a.state, 2026, "wheat") < p_before, "saturation : le prix baisse")
	a.state.market["wheat"]["sat"] = 0
	check(p_before > 30 and p_before < 80, "prix du blé plausible (≈ 0,60 $ l'unité)")

	# Chaîne blé -> farine : moulin sur une parcelle de transformation, avec un employé recruté.
	var mill_parcel: Dictionary = _pick_parcel(world, cheap, "transformation")
	a.state.society["level"] = 10
	check(_buy(a, int(mill_parcel["id"])).accepted, "parcelle de transformation")
	check(_build(a, int(mill_parcel["id"]), "mill").accepted, "moulin construit")
	var mill_id: int = int(a.state.building_on(int(mill_parcel["id"]))["id"])
	var hire_listing: Dictionary = {}
	for l in a.state.listings:
		if str((l as Dictionary)["kind"]) == "employee":
			hire_listing = l
			break
	check(not hire_listing.is_empty(), "des employés sont à vendre au marché")
	var hire_id: int = int((hire_listing["employee"] as Dictionary)["id"])
	check_eq(a.submit(GameCommand.make("BuyListing", {"listing_id": 999999})).reason_code, "unknown_listing", "annonce inconnue")
	var cash2: int = a.state.cash()
	check(a.submit(GameCommand.make("BuyListing", {"listing_id": int(hire_listing["id"])})).accepted, "achat d'un employé")
	check_eq(a.state.cash(), cash2 - int(hire_listing["unit_cents"]), "prix de l'annonce débité")
	check_eq(a.submit(GameCommand.make("BuyListing", {"listing_id": int(hire_listing["id"])})).reason_code, "unknown_listing", "on n'achète pas deux fois")
	var wheat_before: int = a.state.stock("wheat")
	check(_assign(a, hire_id, mill_id).accepted, "employé affecté au moulin")
	check_eq(a.state.stock("wheat"), wheat_before - 100, "le moulin consomme 100 blé au démarrage")
	a.advance(4)
	check(a.state.stock("flour") > 0, "farine produite après un cycle")
	check_eq(_assign(a, 424242, mill_id).reason_code, "unknown_employee", "employé inconnu")
	check_eq(_assign(a, hire_id, 777).reason_code, "unknown_building", "bâtiment inconnu")

	var path: String = "user://test_save2.json"
	var b: LocalAuthority = _new_authority(rs, world, path)
	b.submit(GameCommand.make("FoundSociety", {"name": "Sauvée", "family": "agriculture"}))
	var p2: Dictionary = _pick_parcel(world, cheap, "agriculture")
	_buy(b, int(p2["id"]))
	_build(b, int(p2["id"]), "field_wheat")
	_assign(b, STARTER, int(b.state.building_on(int(p2["id"]))["id"]))
	b.advance(5)
	var c: LocalAuthority = _new_authority(rs, world, path)
	check_eq(c.state.buildings.size(), 1, "sauvegarde : bâtiment restauré")
	check_eq(c.state.stock("wheat"), w1, "sauvegarde : stock restauré")
	check_eq(c.state.tick, 5, "sauvegarde : temps restauré")
	check_eq(c.state.employees.size(), 1, "sauvegarde : employé restauré")
	check_eq(int(c.state.employees[0]["assigned"]), int(b.state.employees[0]["assigned"]), "sauvegarde : affectation restaurée")
	c.submit(GameCommand.make("ResetGame"))


func test_xp(rs: Ruleset) -> void:
	check_eq(rs.xp_to_next(1), 100, "XP niveau 1 → 2")
	check_eq(rs.xp_to_next(4), 800, "XP niveau 4 → 5")
	check(rs.unlocks_at(5).size() >= 1, "déblocages au niveau 5 (plafond)")
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var farm: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(farm["id"]))
	check_eq(int(a.state.society["xp"]), 20, "XP : achat de parcelle")
	_build(a, int(farm["id"]), "field_wheat")
	_assign(a, STARTER, int(a.state.building_on(int(farm["id"]))["id"]))
	check_eq(int(a.state.society["xp"]), 60, "XP : construction")
	a.advance(8)
	check_eq(int(a.state.society["xp"]), 80, "XP : deux cycles")
	a.advance(8)
	check_eq(a.state.level(), 2, "passage au niveau 2")
	check_eq(int(a.state.society["xp"]), 0, "XP restante après le niveau")
	a.state.society["xp"] = 99999
	a._gain_xp(1)
	check(a.state.level() > 5, "plusieurs niveaux d'un coup")
	check(a.state.level() <= rs.max_level(), "niveau plafonné")


func test_market(rs: Ruleset) -> void:
	var s := GameState.new()
	s.tick = 100
	var p1: int = MarketRules.price_cents(rs, s, 2026, "bread")
	check_eq(MarketRules.price_cents(rs, s, 2026, "bread"), p1, "prix déterministe")
	var prices: Array = []
	for t in range(0, 24 * 20, 7):
		s.tick = t
		prices.append(MarketRules.price_cents(rs, s, 2026, "bread"))
	var bread0: int = rs.product_price_cents("bread")
	check(prices.min() >= bread0 * 90 / 100 and prices.max() <= bread0 * 110 / 100 + 1, "fluctuation bornée (±6 % pour le pain)")
	check(prices.min() != prices.max(), "le prix fluctue")
	s.society = {"name": "x", "cash": 0, "level": 1, "xp": 0}
	MarketRules.register_sale(s, "bread", 2000)
	var sat0: int = int(s.market["bread"]["sat"])
	MarketRules.hourly(rs, s, 2026)
	check(int(s.market["bread"]["sat"]) < sat0, "la saturation se résorbe")
	check_eq((s.market["bread"]["hist"] as Array).size(), 1, "historique des prix")


func test_employees(rs: Ruleset) -> void:
	var c1: Dictionary = EmployeeRules.candidate(rs, 2026, 3, 2)
	check_eq(EmployeeRules.candidate(rs, 2026, 3, 2), c1, "candidat déterministe")
	check(EmployeeRules.candidate(rs, 2026, 4, 2) != c1, "autre époque, autre candidat")
	var seen: Dictionary = {}
	for e in range(0, 40):
		for i in 8:
			var c: Dictionary = EmployeeRules.candidate(rs, 2026, e, i)
			seen[c["rarity"]] = true
			check(["B", "C", "D", "E", "F", "G", "H"].has(str(c["rarity"])), "rareté du pool plafonnée à B")
	check(seen.size() >= 5, "pool varié en raretés")
	var weak: Dictionary = EmployeeRules.starter(rs, "agriculture", 1, "x")
	var strong: Dictionary = weak.duplicate(true)
	strong["skills"]["agriculture"] = 95
	check(EmployeeRules.efficiency(rs, strong, "agriculture") > EmployeeRules.efficiency(rs, weak, "agriculture"), "meilleure compétence = meilleur rendement")
	check(EmployeeRules.efficiency(rs, weak, "agriculture") > EmployeeRules.efficiency(rs, weak, "commerce"), "affinité : métier de spécialité")
	check_eq(EmployeeRules.team_yield_permille(rs, [], "agriculture"), 0, "équipe vide : 0")
	var two: int = EmployeeRules.team_yield_permille(rs, [strong, weak], "agriculture")
	check(two > EmployeeRules.team_yield_permille(rs, [strong], "agriculture"), "un 2e employé aide un peu")
	check(two <= 1600, "rendement d'équipe plafonné")
	check(EmployeeRules.value_cents(rs, weak) > 0 and EmployeeRules.wage_cents_per_day(rs, weak) > 0, "valeur et salaire")


func test_recipes(rs: Ruleset) -> void:
	var produced: Dictionary = {}
	for b in rs.buildings:
		var def: Dictionary = b
		check(def["recipe"] != null or rs.is_sales(def), "recette (ou vente) définie : %s" % str(def["id"]))
		if def["recipe"] == null:
			continue
		check(int(def["recipe"]["cycle_hours"]) > 0, "cycle > 0 : %s" % str(def["id"]))
		check(not (def["recipe"]["outputs"] as Array).is_empty(), "sorties : %s" % str(def["id"]))
		for rc in rs.recipes_of(def):
			for o in (rc as Dictionary)["outputs"]:
				produced[str((o as Dictionary)["product"])] = true
		for o in def["recipe"]["outputs"]:
			check(not rs.product(str((o as Dictionary)["product"])).is_empty(), "produit de sortie connu : %s" % str((o as Dictionary)["product"]))
	for b in rs.buildings:
		var def2: Dictionary = b
		for rc2 in rs.recipes_of(def2):
			for i in (rc2 as Dictionary)["inputs"]:
				check(produced.has(str((i as Dictionary)["product"])), "intrant produisible : %s (%s)" % [str((i as Dictionary)["product"]), str(def2["id"])])
	# Rentabilité : la valeur des sorties dépasse celle des intrants (aux prix de base).
	for b in rs.buildings:
		var def3: Dictionary = b
		for rc3 in rs.recipes_of(def3):
			var cost: int = 0
			var gain: int = 0
			for i in (rc3 as Dictionary)["inputs"]:
				cost += int((i as Dictionary)["qty"]) * rs.product_price_cents(str((i as Dictionary)["product"]))
			for o in (rc3 as Dictionary)["outputs"]:
				gain += int((o as Dictionary)["qty"]) * rs.product_price_cents(str((o as Dictionary)["product"]))
			check(gain > cost, "recette rentable : %s" % str(def3["id"]))


func test_wages(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var cash0: int = a.state.cash()
	a.advance(24)
	var wage: int = EmployeeRules.wage_cents_per_day(rs, a.state.employee(STARTER))
	check_eq(a.state.cash(), cash0 - wage, "salaire quotidien prélevé")
	check(not bool(a.state.employee(STARTER)["suspended"]), "employé payé : actif")
	a.state.society["cash"] = 0
	a.advance(24)
	check(bool(a.state.employee(STARTER)["suspended"]), "salaire impayé : employé suspendu")
	check_eq(a.state.team_of(1).size(), 0, "un employé suspendu ne compte plus dans l'équipe")
	a.state.society["cash"] = 100000
	a.advance(24)
	check(not bool(a.state.employee(STARTER)["suspended"]), "salaire rattrapé : employé réactivé")
	check_eq(a.submit(GameCommand.make("DismissEmployee", {"employee_id": STARTER})).accepted, true, "renvoi d'un employé")
	check_eq(a.state.employees.size(), 0, "employé renvoyé")


func test_listings(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var npc_emp: int = 0
	var npc_prod: int = 0
	for l in a.state.listings:
		if str(l["kind"]) == "employee":
			npc_emp += 1
		else:
			npc_prod += 1
	check_eq(npc_emp, 8, "8 employés en vente par des PNJ")
	check_eq(npc_prod, ListingRules.PRODUCTS_PER_EPOCH, "lots de matières PNJ")
	# Matières : mise en vente
	a.state.add_stock("wheat", 500)
	var ref: int = MarketRules.price_cents(rs, a.state, 2026, "wheat")
	check_eq(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 900, "unit_cents": ref})).reason_code, "nothing_to_sell", "stock insuffisant")
	check_eq(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 100, "unit_cents": 0})).reason_code, "invalid_price", "prix invalide")
	check_eq(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 100, "unit_cents": ref * 50})).reason_code, "invalid_price", "prix démesuré")
	var cash0: int = a.state.cash()
	var r: CommandResult = a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 200, "unit_cents": ref * 8 / 10}))
	check(r.accepted, "mise en vente de blé")
	check_eq(a.state.stock("wheat"), 300, "le blé est mis en réserve")
	var lid: int = int(((r.events[0] as GameEvent).payload["listing"] as Dictionary)["id"])
	# annulation
	check(a.submit(GameCommand.make("CancelListing", {"listing_id": lid})).accepted, "annulation")
	check_eq(a.state.stock("wheat"), 500, "le blé revient")
	# un prix bas se vend (au bout de quelques heures)
	r = a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 200, "unit_cents": ref * 8 / 10}))
	lid = int(((r.events[0] as GameEvent).payload["listing"] as Dictionary)["id"])
	a.advance(23)
	check(a.state.cash() > cash0 - 2000000, "des ventes PNJ ont rapporté de l'argent")
	var l2: Dictionary = a.state.listing(lid)
	check(l2.is_empty() or int(l2["qty"]) < 200, "l'annonce à bon prix a trouvé preneur")
	# un prix démesuré ne se vend pas
	a.state.add_stock("wheat", 100)
	r = a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 100, "unit_cents": ref * 4}))
	var lid2: int = int(((r.events[0] as GameEvent).payload["listing"] as Dictionary)["id"])
	a.advance(22)
	check_eq(int(a.state.listing(lid2)["qty"]), 100, "un prix trop haut ne se vend pas")
	# Employés
	var cash1: int = a.state.cash()
	var starter_val: int = EmployeeRules.value_cents(rs, a.state.employee(STARTER))
	check_eq(a.submit(GameCommand.make("ListEmployee", {"employee_id": STARTER, "price_cents": 0})).reason_code, "invalid_price", "prix d'employé invalide")
	r = a.submit(GameCommand.make("ListEmployee", {"employee_id": STARTER, "price_cents": starter_val * 4}))
	check(r.accepted, "employé mis en vente")
	check_eq(a.state.employees.size(), 0, "la carte quitte l'équipe")
	var elid: int = int(((r.events[0] as GameEvent).payload["listing"] as Dictionary)["id"])
	check(a.submit(GameCommand.make("CancelListing", {"listing_id": elid})).accepted, "employé repris")
	check_eq(a.state.employees.size(), 1, "la carte revient")
	check_eq(a.state.cash(), cash1, "aucun flux d'argent à l'annulation")
	r = a.submit(GameCommand.make("ListEmployee", {"employee_id": STARTER, "price_cents": starter_val}))
	elid = int(((r.events[0] as GameEvent).payload["listing"] as Dictionary)["id"])
	a.state.society["cash"] = a.state.cash()
	a.advance(6)
	check(a.state.listing(elid).is_empty() or a.state.employees.size() == 0, "l'employé reste ou est vendu, jamais dupliqué")
	# achat de matières PNJ
	var lot: Dictionary = {}
	for l in a.state.listings:
		if str(l["kind"]) == "product" and str(l["seller"]) == "npc":
			lot = l
			break
	var stock_before: int = a.state.stock(str(lot["product"]))
	var cash3: int = a.state.cash()
	check(a.submit(GameCommand.make("BuyListing", {"listing_id": int(lot["id"]), "qty": 10})).accepted, "achat de 10 unités")
	check_eq(a.state.stock(str(lot["product"])), stock_before + 10, "stock augmenté")
	check_eq(a.state.cash(), cash3 - 10 * int(lot["unit_cents"]), "achat débité")
	# renouvellement quotidien
	var first_npc_ids: Array = []
	for l in a.state.listings:
		if str(l["seller"]) == "npc":
			first_npc_ids.append(int(l["id"]))
	a.advance(24)
	var renewed: bool = true
	for l in a.state.listings:
		if str(l["seller"]) == "npc" and first_npc_ids.has(int(l["id"])):
			renewed = false
	check(renewed, "les annonces PNJ sont renouvelées chaque jour")
	# sauvegarde
	var d: Dictionary = a.state.to_dict()
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(d)))
	check_eq(back.listings.size(), a.state.listings.size(), "annonces sauvegardées")


func test_upgrade(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).reason_code, "no_building", "pas de bâtiment à améliorer")
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	check_eq(int(b["level"]), 1, "bâtiment neuf : niveau 1")
	_assign(a, STARTER, int(b["id"]))
	var cash0: int = a.state.cash()
	var def: Dictionary = rs.building("field_wheat")
	check(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).accepted, "amélioration niveau 2")
	check_eq(a.state.cash(), cash0 - rs.upgrade_cost_cents(def, 2), "coût d'amélioration débité")
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 1, "travaux : toujours niveau 1")
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).reason_code, "upgrading", "pas de double travaux")
	var stock_w: int = a.state.stock("wheat")
	a.advance(rs.upgrade_hours(2) - 1)
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 1, "travaux pas encore finis")
	check_eq(a.state.stock("wheat"), stock_w, "pas de production pendant les travaux")
	a.advance(1)
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 2, "niveau 2 après les travaux")
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).reason_code, "level_too_low", "niveau 3 : niveau de société requis")
	a.state.society["level"] = 20
	a.state.society["cash"] = 100000000
	for target in range(3, rs.building_max_level() + 1):
		check(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).accepted, "amélioration niveau %d" % target)
		a.state.society["cash"] = 1000000000
		a.advance(rs.upgrade_hours(target))
		check_eq(int(a.state.building_on(int(field["id"]))["level"]), target, "niveau %d atteint" % target)
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"])})).reason_code, "max_building_level", "niveau maximal")
	# production : le niveau 3 produit 1,5× plus
	var before: int = a.state.stock("wheat")
	a.advance(4)
	var gained: int = a.state.stock("wheat") - before
	var yield_pm: int = EmployeeRules.team_yield_permille(rs, a.state.team_of(int(b["id"])), "agriculture")
	check_eq(gained, int(round(100.0 * float(yield_pm) / 1000.0 * float(rs.building_output_permille(rs.building_max_level())) / 1000.0)), "production au niveau maximal")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(int(back.building_on(int(field["id"]))["level"]), rs.building_max_level(), "niveau sauvegardé")
	# choix de production
	check_eq(a.submit(GameCommand.make("SetProduction", {"parcel_id": int(field["id"]), "recipe": 9})).reason_code, "unknown_recipe", "recette inconnue")
	check(a.submit(GameCommand.make("SetProduction", {"parcel_id": int(field["id"]), "recipe": 1})).accepted, "changement de production")
	var veg: int = a.state.stock("vegetables")
	a.advance(4)
	check(a.state.stock("vegetables") > veg, "le bâtiment produit maintenant des légumes")
	# lignes de production, postes et files
	var fb: Dictionary = a.state.building_on(int(field["id"]))
	check_eq((fb["lines"] as Array).size(), rs.building_lines(rs.building_max_level()), "lignes selon le niveau")
	var e2: Dictionary = a.state.employee(STARTER).duplicate(true)
	e2["id"] = 9001
	e2["assigned"] = 0
	a.state.employees.append(e2)
	check_eq(a.submit(GameCommand.make("AssignEmployee", {"employee_id": 9001, "building_id": int(fb["id"]), "line": 9})).reason_code, "unknown_line", "ligne inconnue")
	check(a.submit(GameCommand.make("AssignEmployee", {"employee_id": 9001, "building_id": int(fb["id"]), "line": 2})).accepted, "employé sur la ligne 3")
	check_eq(a.state.team_of_line(int(fb["id"]), 2).size(), 1, "un employé sur la ligne 3")
	check_eq(a.state.team_of_line(int(fb["id"]), 0).size(), 1, "un employé sur la ligne 1")
	check_eq(a.submit(GameCommand.make("QueueProduction", {"parcel_id": int(field["id"]), "line": 1, "recipe": 7, "count": 1})).reason_code, "unknown_recipe", "recette inconnue (file)")
	check(a.submit(GameCommand.make("QueueProduction", {"parcel_id": int(field["id"]), "line": 2, "recipe": 0, "count": 2})).accepted, "commande de 2 cycles")
	check(a.submit(GameCommand.make("QueueProduction", {"parcel_id": int(field["id"]), "line": 2, "recipe": 1, "count": 0})).accepted, "puis production continue")
	var w0: int = a.state.stock("wheat")
	a.advance(8)
	check(a.state.stock("wheat") > w0, "la ligne 3 a produit du blé")
	var q2: Array = ((a.state.building_on(int(field["id"]))["lines"] as Array)[2] as Dictionary)["queue"]
	check_eq(q2.size(), 1, "les 2 cycles terminés, il reste la production continue")
	check_eq(int((q2[0] as Dictionary)["recipe"]), 1, "la file passe à la commande suivante")
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(field["id"]), "line": 2, "index": 0})).accepted, "commande retirée")
	var back2: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(((back2.building_on(int(field["id"]))["lines"] as Array)[2] as Dictionary)["queue"].size(), 0, "files sauvegardées")


## Production conditionnée par les stocks ; ventes limitées au stock réel.
func test_stock_gating(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	# on transforme le bâtiment en moulin (intrants : 100 blé) pour tester le blocage
	b["type"] = "mill"
	_assign(a, STARTER, int(b["id"]))
	a.state.inventory["wheat"] = 40
	a.state.inventory["flour"] = 0
	a.advance(12)
	check_eq(a.state.stock("wheat"), 40, "intrants insuffisants : rien n'est consommé")
	check_eq(a.state.stock("flour"), 0, "intrants insuffisants : rien n'est produit")
	check(not bool(((a.state.building_on(int(field["id"]))["lines"] as Array)[0] as Dictionary)["running"]), "ligne à l'arrêt sans intrants")
	a.state.inventory["wheat"] = 250
	a.advance(1)
	check(a.state.stock("wheat") <= 150, "intrants consommés au lancement")
	a.advance(24)
	var fl: int = a.state.stock("flour")
	check(fl > 0, "farine produite")


func test_managers(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var mgr_seen: bool = false
	for i in 8:
		var c: Dictionary = EmployeeRules.candidate(rs, 2026, 1, i)
		if EmployeeRules.is_manager(c):
			mgr_seen = true
			check(EmployeeRules.manager_level(rs, c) >= 1, "niveau de manager >= 1")
	check(mgr_seen, "le marché propose des managers")
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	_assign(a, STARTER, int(b["id"]))
	var m: Dictionary = EmployeeRules.starter(rs, "agriculture", 9100, "Chef Test")
	m["role"] = "manager"
	m["rarity"] = "B"
	a.state.employees.append(m)
	check_eq(EmployeeRules.manager_level(rs, m), 5, "manager de carte B : niveau 5")
	check_eq(a.submit(GameCommand.make("AssignEmployee", {"employee_id": 9100, "building_id": int(b["id"])})).reason_code, "manager_not_worker", "un manager ne travaille pas sur une ligne")
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": STARTER, "enterprise_id": int(b["enterprise_id"])})).reason_code, "not_a_manager", "un ouvrier n'est pas manager")
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": 9100, "enterprise_id": 99})).reason_code, "unknown_enterprise", "entreprise inconnue")
	var w0: int = a.state.stock("wheat")
	a.advance(8)
	var base_gain: int = a.state.stock("wheat") - w0
	check(a.submit(GameCommand.make("AssignManager", {"employee_id": 9100, "enterprise_id": int(b["enterprise_id"])})).accepted, "manager affecté")
	var m2: Dictionary = m.duplicate(true)
	m2["id"] = 9101
	a.state.employees.append(m2)
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": 9101, "enterprise_id": int(b["enterprise_id"])})).reason_code, "manager_taken", "un seul manager par entreprise")
	var w1: int = a.state.stock("wheat")
	a.advance(8)
	var boosted: int = a.state.stock("wheat") - w1
	check(boosted > base_gain, "le manager augmente la production")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(int(back.employee(9100)["enterprise"]), int(b["enterprise_id"]), "manager sauvegardé")
	check(a.submit(GameCommand.make("AssignManager", {"employee_id": 9100, "enterprise_id": 0})).accepted, "manager libéré")


func test_progression(rs: Ruleset) -> void:
	check_eq(rs.sales_bonus_permille(1), 0, "pas de bonus de vente au niveau 1")
	check(rs.sales_bonus_permille(20) > rs.sales_bonus_permille(10), "le bonus de vente croît avec le niveau")
	check(rs.manager_min_level() > 1, "managers débloqués plus tard")
	var seen_upg: bool = false
	for lv in range(2, 51):
		for t in rs.unlocks_at(lv):
			if str(t).begins_with("Améliorations de bâtiment"):
				seen_upg = true
	check(seen_upg, "les déblocages d'amélioration sont listés")
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var lid: int = -1
	for l in a.state.listings:
		if str((l as Dictionary)["kind"]) == "employee" and EmployeeRules.is_manager((l as Dictionary)["employee"]):
			lid = int((l as Dictionary)["id"])
	check(lid > 0, "un manager est en vente")
	a.state.society["cash"] = 100000000
	check_eq(a.submit(GameCommand.make("BuyListing", {"listing_id": lid})).reason_code, "manager_locked", "manager verrouillé au niveau 1")
	a.state.society["level"] = rs.manager_min_level()
	check(a.submit(GameCommand.make("BuyListing", {"listing_id": lid})).accepted, "manager acheté au niveau requis")


func test_listing_expiry(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	a.state.add_stock("wheat", 100)
	var ref: int = a._ref_price("wheat")
	check(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 100, "unit_cents": ref * 4})).accepted, "annonce créée")
	var mine: Dictionary = {}
	for l in a.state.listings:
		if str((l as Dictionary)["seller"]) == "player":
			mine = l
	check_eq(int(mine["expires"]), a.state.tick + ListingRules.LISTING_HOURS, "échéance posée")
	check_eq(a.submit(GameCommand.make("RelistListing", {"listing_id": int(mine["id"]), "price_cents": ref * 99})).reason_code, "invalid_price", "prix de remise en vente plafonné")
	a.advance(40)
	check(a.submit(GameCommand.make("RelistListing", {"listing_id": int(mine["id"]), "price_cents": ref * 3})).accepted, "remise en vente")
	check_eq(int(mine["unit_cents"]), ref * 3, "nouveau prix")
	check_eq(int(mine["expires"]), a.state.tick + ListingRules.LISTING_HOURS, "durée renouvelée")
	a.advance(ListingRules.LISTING_HOURS + 1)
	check_eq(a.state.player_listing_count(), 0, "annonce expirée retirée")
	check_eq(a.state.stock("wheat"), 100, "stock rendu à l'expiration")


func test_ranking(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var all: Array = [RankingRules.player_entry(rs, a.state, 0)]
	all.append_array(RankingRules.rival_entries(2026, a.state.tick))
	check_eq(all.size(), 1 + RankingRules.RIVALS.size(), "joueur + sociétés simulées")
	for m in RankingRules.METRICS:
		var r: Array = RankingRules.ranked(all, str(m[0]))
		check_eq(int((r[0] as Dictionary)["rank"]), 1, "rang 1 : %s" % str(m[0]))
		check(int((r[0] as Dictionary)[str(m[0])]) >= int((r[r.size() - 1] as Dictionary)[str(m[0])]), "tri décroissant : %s" % str(m[0]))
	check_eq(RankingRules.rival_entries(2026, 100), RankingRules.rival_entries(2026, 100), "rivaux déterministes")
	check(int((RankingRules.rival_entries(2026, 2400)[0] as Dictionary)["sales_total"]) > int((RankingRules.rival_entries(2026, 24)[0] as Dictionary)["sales_total"]), "les rivaux progressent")
	var fld: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(fld["id"]))
	_build(a, int(fld["id"]), "field_wheat")
	a.state.add_stock("wheat", 50)
	a.state.add_stock("wheat", 50)
	a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 50, "unit_cents": 30}))
	a.advance(48)
	check(int(a.state.society.get("sales_total", 0)) > 0, "chiffre d'affaires enregistré (vente au marché)")


func test_tutorial(rs: Ruleset) -> void:
	var steps: Array = TutorialRules.steps()
	check(steps.size() >= 10, "étapes du tutoriel chargées")
	var ids: Dictionary = {}
	for s in steps:
		var sd: Dictionary = s
		check(sd.has("id") and sd.has("title") and sd.has("text") and sd.has("check"), "étape complète : %s" % str(sd.get("id", "?")))
		check(not ids.has(str(sd["id"])), "id d'étape unique : %s" % str(sd["id"]))
		ids[str(sd["id"])] = true
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	check(not TutorialRules.is_done("has_parcel", a.state, {}, -1), "pas de parcelle au départ")
	check(TutorialRules.is_done("selected_parcel", a.state, {}, 3), "parcelle sélectionnée")
	check(TutorialRules.is_done("flag:market", a.state, {"market": true}, -1), "drapeau écran ouvert")
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	check(TutorialRules.is_done("has_parcel", a.state, {}, -1), "parcelle achetée")
	_build(a, int(field["id"]), "field_wheat")
	check(TutorialRules.is_done("has_building", a.state, {}, -1), "bâtiment construit")
	_assign(a, STARTER, int(a.state.building_on(int(field["id"]))["id"]))
	a.advance(8)
	check(TutorialRules.is_done("running", a.state, {}, -1), "activité lancée")
	check(not TutorialRules.is_done("sold", a.state, {}, -1), "rien vendu encore")
	a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 5, "unit_cents": 60}))
	check(TutorialRules.is_done("sold", a.state, {}, -1), "première vente")


func _farm_setup(rs: Ruleset) -> Array:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	_assign(a, STARTER, int(b["id"]))
	return [a, int(field["id"]), b]


func test_energy(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	var b: Dictionary = setup[2]
	var cost: int = rs.energy_cycle_cost("agriculture", rs.recipe_at(rs.building("field_wheat"), 0)) * 1000
	check_eq(a.state.energy_of(pid), rs.energy_cap(1) * 1000 - cost, "un cycle consomme de l'énergie au lancement")
	check(rs.energy_coverage_permille(30, 10) > rs.energy_coverage_permille(0, 0), "recharge plus forte avec longévité et rétention")
	# énergie à sec : la ligne ne démarre pas, puis repart grâce à la recharge automatique
	var line: Dictionary = (b["lines"] as Array)[0]
	line["running"] = false
	line["progress"] = 0
	a.state.energy[pid] = 0
	var w0: int = a.state.stock("wheat")
	a.advance(3)
	check(not bool(line["running"]), "sans énergie, rien ne démarre")
	check_eq(a.state.stock("wheat"), w0, "sans énergie, rien n'est produit")
	a.advance(5)
	check(bool(line["running"]) or a.state.stock("wheat") > w0, "la recharge automatique relance la production")
	check(a.state.energy_of(pid) <= EnergyRules.cap_milli(rs, b), "énergie plafonnée")
	# rétention : série de jours consécutifs
	check(a.submit(GameCommand.make("CheckIn", {"date": "2026-11-26"})).accepted, "première connexion")
	check_eq(int(a.state.society["streak"]), 1, "série = 1")
	a.submit(GameCommand.make("CheckIn", {"date": "2026-11-26"}))
	check_eq(int(a.state.society["streak"]), 1, "même jour : série inchangée")
	a.submit(GameCommand.make("CheckIn", {"date": "2026-11-27"}))
	check_eq(int(a.state.society["streak"]), 2, "jour suivant : série = 2")
	a.submit(GameCommand.make("CheckIn", {"date": "2026-11-30"}))
	check_eq(int(a.state.society["streak"]), 1, "jours manqués : série remise à 1")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(back.energy_of(pid), a.state.energy_of(pid), "énergie sauvegardée")
	# catégories par niveau
	check(rs.family_unlocked(1, "agriculture"), "agriculture dès le départ")
	check(not rs.family_unlocked(1, "extraction"), "extraction verrouillée au niveau 1")
	check(rs.family_unlocked(rs.family_unlock_level("services_tech"), "services_tech"), "dernière catégorie débloquée à son niveau")
	check_eq(a.submit(GameCommand.make("BuildBuilding", {"parcel_id": 1, "building_id": "quarry"})).reason_code, "parcel_not_owned", "construction vérifiée après la parcelle")


func test_hq(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	var eid: int = int(a.state.owners[pid])
	check_eq(a.state.hq_level(eid, "management"), 0, "bureau non construit")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": 99, "kind": "management"})).reason_code, "unknown_enterprise", "entreprise inconnue")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "x"})).reason_code, "unknown_hq", "bâtiment inconnu")
	var cash0: int = a.state.cash()
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "management"})).reason_code, "hq_needs_spot", "emplacement obligatoire")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "management", "parcel_id": 9999, "slot": 0})).reason_code, "bad_spot", "parcelle invalide")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "management", "parcel_id": pid, "slot": 7})).reason_code, "hq_needs_spot", "emplacement hors limites")
	check(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "management", "parcel_id": pid, "slot": 1})).accepted, "construction du bureau")
	check_eq(a.state.hq_at(pid, 1), "management", "bureau posé sur l'emplacement 1")
	check_eq(a.state.cash(), cash0 - rs.hq_cost_cents("management", 1), "coût débité")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "warehouse", "parcel_id": pid, "slot": 0})).reason_code, "hq_busy", "un chantier à la fois")
	a.advance(rs.hq_hours(1) - 1)
	check_eq(a.state.hq_level(eid, "management"), 0, "travaux pas finis")
	a.advance(1)
	check_eq(a.state.hq_level(eid, "management"), 1, "bureau niveau 1")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "management"})).reason_code, "level_too_low", "niveau de société requis")
	# les bonus s'appliquent
	check(rs.hq_bonus("management", "production_permille_per_level", 5) > rs.hq_bonus("management", "production_permille_per_level", 1), "bonus croissant")
	check(rs.warehouse_capacity(3) > rs.warehouse_capacity(0), "capacité de l'entrepôt croissante")
	# entrepôt plein : la production ne démarre pas
	var b: Dictionary = a.state.building_on(pid)
	var line: Dictionary = (b["lines"] as Array)[0]
	line["running"] = false
	a.state.add_stock("wheat", rs.warehouse_capacity(0))
	a.advance(2)
	check(not bool(line["running"]), "entrepôt plein : production bloquée")
	# sauvegarde
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(back.hq_level(eid, "management"), 1, "niveau du bureau sauvegardé")
	check_eq(back.hq_at(pid, 1), "management", "emplacement sauvegardé")
	a.advance(1)
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid, "kind": "warehouse", "parcel_id": pid, "slot": 1})).reason_code, "spot_taken", "emplacement déjà occupé")


func test_retention(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	a.state.society["streak"] = 1
	var cash0: int = a.state.cash()
	check(a.submit(GameCommand.make("ClaimDaily", {"date": "2026-11-28"})).accepted, "récompense du jour récupérée")
	check(a.state.cash() > cash0, "la récompense crédite de l'argent")
	check_eq(a.submit(GameCommand.make("ClaimDaily", {"date": "2026-11-28"})).reason_code, "already_claimed", "une fois par jour")
	check(a.submit(GameCommand.make("ClaimDaily", {"date": "2026-11-29"})).accepted, "lendemain : nouvelle récompense")
	# hors ligne
	a.touch(1000.0)
	check_eq(a.apply_offline(1010.0).size(), 0, "absence trop courte ignorée")
	a.touch(1000.0)
	var rep: Dictionary = a.apply_offline(1000.0 + 6 * 3600.0)
	check(int(rep.get("game_hours", 0)) > 0, "progression hors ligne appliquée")
	a.touch(1000.0)
	var big: Dictionary = a.apply_offline(1000.0 + 500 * 3600.0)
	check(float(big.get("real_seconds", 0.0)) <= rs.offline_cap_hours() * 3600.0 + 1.0, "absence plafonnée")


func _commerce_setup(rs: Ruleset) -> Array:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	a.state.society["level"] = 30
	a.state.society["cash"] = 900000000
	_buy(a, int(_pick_parcel(world, ["E", "F", "G", "H"], "agriculture")["id"]))
	var parcel: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "commerce")
	var rb: CommandResult = _buy(a, int(parcel["id"]))
	check(rb.accepted, "achat de la parcelle de commerce (%s)" % rb.reason_code)
	var rc: CommandResult = _build(a, int(parcel["id"]), "supermarket")
	check(rc.accepted, "construction du supermarché (%s)" % rc.reason_code)
	return [a, int(parcel["id"])]


func test_sales(rs: Ruleset) -> void:
	var setup: Array = _commerce_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	check(rs.is_sales(rs.building("supermarket")), "le supermarché est un bâtiment de vente")
	for bid in ["supermarket", "clothes_store", "furniture_store", "electronics_store", "car_dealer"]:
		check(rs.is_sales(rs.building(bid)), "bâtiment de vente : %s" % bid)
	# chaque produit vendable aux PNJ a un bâtiment vendeur existant et une vitesse de base
	for p in rs.products:
		var pd: Dictionary = p
		if bool(pd.get("sellable_pnj", false)):
			check((pd["sold_by"] as Array).size() > 0 and rs.is_sales(rs.building(str((pd["sold_by"] as Array)[0]))), "vendeur défini : %s" % str(pd["id"]))
			check(rs.product_sale_speed_milli(str(pd["id"])) > 0, "vitesse de vente définie : %s" % str(pd["id"]))
	var sale := {"parcel_id": pid, "line": 0, "product": "bread", "qty": 100, "unit_cents": 95}
	check_eq(a.submit(GameCommand.make("StartSale", sale)).reason_code, "not_enough_stock", "pas de vente sans stock")
	a.state.add_stock("bread", 300)
	a.state.add_stock("wheat", 300)
	a.state.add_stock("phones", 10)
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "wheat", "qty": 10, "unit_cents": 60})).reason_code, "not_sellable_here", "une matière première non vendable aux PNJ")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "phones", "qty": 5, "unit_cents": 15000})).reason_code, "not_sellable_here", "le supermarché ne vend pas de téléphones")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": 1, "line": 0, "product": "bread", "qty": 10, "unit_cents": 95})).reason_code, "not_sales_building", "il faut un bâtiment de vente")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 10, "unit_cents": 999999})).reason_code, "bad_price", "prix absurde refusé")
	a.state.add_stock("bread", 9000)
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 5000, "unit_cents": 95})).reason_code, "storage_full", "capacité de stockage du bâtiment")
	a.state.inventory["bread"] = 300
	var cash0: int = a.state.cash()
	check(a.submit(GameCommand.make("StartSale", sale)).accepted, "mise en vente")
	check_eq(a.state.stock("bread"), 200, "les unités mises en vente quittent le stock")
	check_eq(a.submit(GameCommand.make("StartSale", sale)).reason_code, "line_busy", "un emplacement = une vente à la fois")
	a.advance(2)
	var line: Dictionary = (a.state.building_on(pid)["lines"] as Array)[0]
	var left2: int = int((line["sale"] as Dictionary)["left"])
	check(left2 < 100 and left2 > 0, "les unités s'écoulent petit à petit")
	check(a.state.cash() > cash0, "l'argent rentre au fil de la vente")
	var b: Dictionary = a.state.building_on(pid)
	var ref: int = MarketRules.price_cents(rs, a.state, 2026, "bread")
	var fair: int = a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref * 11 / 10})
	check(a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref * 15 / 10}) < fair, "prix élevé : écoulement plus lent")
	check(a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref * 8 / 10}) > fair, "prix bas : écoulement plus rapide")
	check_eq(a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref * 3}), 0, "prix démesuré : personne n'achète")
	# la vitesse dépend du niveau du bâtiment (courbe paramétrable), plus de valeur fixe
	var rate1: int = a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref})
	b["level"] = 5
	var rate5: int = a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref})
	b["level"] = 10
	var rate10: int = a.sale_rate_milli(b, {"product": "bread", "unit_cents": ref})
	check(rate5 > rate1 and rate10 > rate5, "vitesse de vente croissante avec le niveau")
	check_eq(rate10 * 1000 / rate1, rs.sales_level_curve_permille(10), "la courbe vient des données")
	check_eq(rs.lines_for(rs.building("supermarket"), 10), 10, "supermarché : une référence par niveau")
	check(rs.lines_for(rs.building("car_dealer"), 10) < rs.lines_for(rs.building("supermarket"), 10), "concession : peu de références")
	check(rs.sales_storage(rs.building("supermarket"), 10) > rs.sales_storage(rs.building("car_dealer"), 10), "le supermarché stocke plus que la concession")
	b["level"] = 1
	a.advance(60)
	check((line["sale"] as Dictionary).is_empty(), "vente terminée : emplacement libre")
	check(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 50, "unit_cents": 95})).accepted, "on peut remettre autre chose en vente")
	var stock_mid: int = a.state.stock("bread")
	check(a.submit(GameCommand.make("CancelSale", {"parcel_id": pid, "line": 0})).accepted, "vente annulée")
	check(a.state.stock("bread") > stock_mid, "les invendus reviennent en stock")
	check(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 20, "unit_cents": 95})).accepted, "nouvelle vente")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check(not ((back.building_on(pid)["lines"] as Array)[0] as Dictionary).get("sale", {}).is_empty(), "vente sauvegardée")


func test_deals(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "x", "product": "wheat", "qty": 10, "unit_cents": 60})).reason_code, "bad_role", "rôle inconnu")
	var ref: int = MarketRules.price_cents(rs, a.state, 2026, "wheat")
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 100, "unit_cents": ref * 2})).reason_code, "deal_refused", "acheteur simulé : prix trop haut refusé")
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "buyer", "product": "wheat", "qty": 100, "unit_cents": maxi(ref / 2, 1)})).reason_code, "deal_refused", "vendeur simulé : prix trop bas refusé")
	# première livraison à l'acceptation ; sans stock le contrat n'est même pas créé
	a.state.inventory["wheat"] = 0
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 50, "unit_cents": ref})).reason_code, "not_enough_stock", "pas de stock : pas de contrat")
	check_eq((a.state.society.get("deals", []) as Array).size(), 0, "rien d'enregistré après un refus immédiat")
	a.state.add_stock("wheat", 500)
	a.state.energy[pid] = 1000000
	var cash0: int = a.state.cash()
	var e0: int = a.state.energy_of(pid)
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 50, "unit_cents": ref, "partner": "Maison Lambert"})).accepted, "contrat proposé et accepté")
	var deal: Dictionary = (a.state.society["deals"] as Array)[0]
	check_eq(str(deal["status"]), "active", "contrat actif")
	check_eq(str(deal["partner"]), "Maison Lambert", "partenaire choisi")
	check_eq(int(deal["delivered"]), 50, "première livraison immédiate")
	check_eq(a.state.cash(), cash0 + 50 * ref, "le receveur paie le vendeur")
	check_eq(a.state.stock("wheat"), 450, "marchandise livrée")
	check(a.state.energy_of(pid) < e0, "le vendeur dépense de l'énergie")
	# puis toutes les 24 h
	var t0: int = a.state.tick
	a.state.energy[pid] = 1000000
	a.advance(23)
	check_eq(int(deal["delivered"]), 50, "pas de livraison avant 24 h")
	a.advance(1)
	check_eq(int(deal["delivered"]), 100, "livraison toutes les 24 h")
	check_eq(int(deal["next"]), a.state.tick + 24, "prochaine échéance")
	# manquement : le contrat est annulé, sans pénalité
	a.state.inventory["wheat"] = 0
	var cash1: int = a.state.cash()
	deal["next"] = a.state.tick
	a._run_deals()
	check_eq(str(deal["status"]), "ended", "stock manquant : contrat annulé")
	check_eq(str(deal["end_reason"]), "not_enough_stock", "raison de l'annulation")
	check(a.state.cash() >= cash1 - 1000000 and int(deal["delivered"]) == 100, "aucune pénalité")
	# le joueur acheteur paie
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "buyer", "product": "flour", "qty": 20, "unit_cents": MarketRules.price_cents(rs, a.state, 2026, "flour") * 11 / 10})).accepted, "contrat d'achat")
	var buy_deal: Dictionary = (a.state.society["deals"] as Array).back()
	check_eq(a.state.stock("flour"), 20, "marchandise reçue dès l'acceptation")
	check_eq(int(buy_deal["balance"]), -20 * int(buy_deal["unit_cents"]), "argent versé au vendeur")
	a.state.society["cash"] = 0
	buy_deal["next"] = a.state.tick
	a._run_deals()
	check_eq(str(buy_deal["status"]), "ended", "fonds manquants : contrat annulé")
	# propositions reçues
	a.state.society["deals"] = []
	a.advance(24)
	var props: Array = []
	for d in a.state.society["deals"]:
		if str((d as Dictionary)["status"]) == "proposed":
			props.append(d)
	check(props.size() > 0, "une société simulée envoie des propositions")
	check(props.size() <= rs.deal_param("max_proposals"), "2 propositions en attente au plus")
	if props.size() > 0:
		var pd: Dictionary = props[0]
		check_eq(str(pd["status"]), "proposed", "jamais acceptée automatiquement")
		check(a.submit(GameCommand.make("AnswerDeal", {"id": int(pd["id"]), "accept": false})).accepted, "proposition refusée")
		check_eq(a.submit(GameCommand.make("AnswerDeal", {"id": 99999, "accept": true})).reason_code, "unknown_deal", "proposition inconnue")
