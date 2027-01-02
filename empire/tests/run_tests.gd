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
	test_employee_sources()
	test_manual_orders(rs)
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
	test_production_sales(rs)
	test_warehouses(rs)
	test_training(rs)
	test_shared_energy(rs)
	test_migration_v1(rs)
	test_search(rs)
	test_unit_production(rs)
	test_migration_v3(rs)
	test_market_flow(rs)
	test_notifications(rs)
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
	check_eq(Money.format(123456), "1 234,56 ducats", "format 1 234,56")
	check_eq(Money.format(5), "0,05 ducat", "format 0,05")
	check_eq(Money.format(-5), "-0,05 ducat", "format négatif")
	check_eq(Money.format_short(100), "1" + Money.NBSP + "ducat", "ducat au singulier")
	check_eq(Money.amount(164403), "1" + Money.NBSP + "644,03", "montant du bandeau en centimes")
	check_eq(ProductSheet.parse_cents(Money.format_short(164403)), 164403, "saisie en ducats")
	check_eq(GameState.from_dict({}).empire_tokens, 0, "ancienne sauvegarde sans jetons")
	check_eq(GameState.from_dict({"empire_tokens": -2}).empire_tokens, 0, "solde de jetons positif ou nul")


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
	for pair in [[0, 70000], [9, 450000], [19, 1900000], [29, 5800000]]:
		check_eq(rs.purchase_price({"rarity":"H"}, pair[0]), pair[1], "achat H après %d terrains" % pair[0])
	check_eq(rs.purchase_price({"rarity":"F"}, 5250), -1, "grand rang hors capacité")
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
	var complete: bool = true
	for i in range(0, index.parcels.size(), 7):
		var d: Dictionary = index.parcels[i]
		var p := Vector2(float(d["x"]), float(d["y"]))
		if not index.around(p, 0.2).has(i) or not index.around(p + Vector2(3.0, -3.0), 4.0).has(i):
			all_found = false
		if i % 350 == 0:
			var near := index.around(p, 4.0)
			for j in index.parcels.size():
				var gap := (Vector2(index.parcels[j].x, index.parcels[j].y) - p).abs()
				if maxf(gap.x, gap.y) <= 4.0 and not near.has(j):
					complete = false
	check(all_found, "index : chaque parcelle est retrouvée à son centre et près de son centre")
	check(complete, "index : aucune parcelle voisine n'est oubliée")
	check(index.around(Vector2(-5000, -5000), 4.0).is_empty(), "index : point hors monde = aucune parcelle")
	var counted := 0
	for region: int in index.by_region:
		counted += index.by_region[region].size()
	check_eq(counted, index.parcels.size(), "index : chaque parcelle est rangée dans une région")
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
	return a.submit(GameCommand.make("AcquireParcel", {"parcel_id": parcel_id, "price_cents": a._rs.purchase_price(a._parcels.get(parcel_id, {}), a.state.owned_count())}))


func test_game(rs: Ruleset) -> void:
	check_eq(rs.parcel_price_cents("E"), 200000, "prix parcelle E = 2 000 É")
	check_eq(rs.parcel_price_cents("H"), 70000, "prix parcelle H = 700 É")
	check_eq(rs.parcel_price_cents("G"), 100000, "prix parcelle G = 1 000 É")
	check_eq(rs.parcel_price_cents("F"), 150000, "prix parcelle F = 1 500 É")
	check_eq(Money.format_short(150000), "1\u00a0500\u00a0ducats", "format court")
	check_eq(Money.format_short(150050), "1\u00a0500,50\u00a0ducats", "format court avec centimes")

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
	check_eq(str(a.state.enterprises[0]["name"]), "Dupont", "nom de l'entreprise")
	check_eq(a.submit(GameCommand.make("FoundSociety", {"name": "Autre", "family": "commerce"})).reason_code, "society_exists", "une seule société")

	var cmd: GameCommand = GameCommand.make("AcquireParcel", {"parcel_id": int(first["id"]), "price_cents":rs.purchase_price(first,0)})
	var bought: CommandResult = a.submit(cmd)
	check(bought.accepted, "achat d'une parcelle agricole")
	check_eq(a.state.cash(), 1000000 - rs.purchase_price(first,0), "argent débité")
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
	check(_buy(a, int(third["id"])).accepted, "troisième parcelle")
	var fourth: Dictionary = _pick_parcel(world, cheap, "agriculture", [int(first["id"]), int(second["id"]), int(third["id"])])
	check(_buy(a, int(fourth.id)).accepted, "achat au-delà de l’ancien quota")
	# niveau 5 : l'extraction est débloquée, la société conserve son entreprise
	var a5: LocalAuthority = _new_authority(rs, world)
	a5.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	a5.state.society["level"] = 5
	_buy(a5, int(first["id"]))
	var r5: CommandResult = _buy(a5, int(locked["id"]))
	check(r5.accepted, "achat d'une parcelle d'un autre métier débloqué")
	check_eq(a5.state.enterprises.size(), 1, "la société conserve son entreprise")
	check_eq(r5.events.size(), 3, "achat sans création")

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
	check_eq(_buy(b, int(wrong["id"])).accepted, true, "terrain intersectoriel de la même entreprise")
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


## Démarre à la main la plus grosse production qui tient dans `hours` heures de jeu (l'affectation d'un employé ne lance plus rien).
func _produce(rs: Ruleset, a: LocalAuthority, parcel_id: int, recipe: int = 0, line: int = 0, hours: int = 24) -> CommandResult:
	var b: Dictionary = a.state.building_on(parcel_id)
	var mult: int = maxi(a.production_mult(b, line), 1)
	var rec: Dictionary = rs.recipe_at(rs.building(str(b["type"])), recipe)
	var count: int = maxi(ProductionRules.max_units_for_time(rec, mult, hours), 1)
	# l'énergie de toute la commande doit être disponible : réserve pleine, commande réduite à ce qu'elle permet
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	var cycle_milli: int = ProductionRules.crew_cycle_energy(rs, a.state, b, rec, a.state.team_of_line(int(b.id), line))
	var batch: int = ProductionRules.batch_units(rec)
	while count > 1 and ProductionRules.order_energy_milli(cycle_milli, batch, count) > a.state.energy_pool:
		count -= 1
	return a.submit(GameCommand.make("StartProduction", {"parcel_id": parcel_id, "line": line, "recipe": recipe, "count": count}))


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
	check_eq(_build(a, int(farm["id"]), "bakery").reason_code, "family_locked", "métier pas encore débloqué")
	check_eq(_build(a, int(farm["id"]), "nimportequoi").reason_code, "unknown_building", "bâtiment inconnu")
	var cash0: int = a.state.cash()
	var built: CommandResult = _build(a, int(farm["id"]), "field_wheat")
	check(built.accepted, "champ de blé construit")
	check_eq(a.state.cash(), cash0 - 150000, "coût de construction débité")
	check_eq(_build(a, int(farm["id"]), "field_wheat").reason_code, "parcel_built", "une seule construction par emplacement")
	var field_id: int = int(a.state.building_on(int(farm["id"]))["id"])
	a.advance(8)
	check_eq(a.state.stock("wheat"), 0, "sans employé, pas de production")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(farm["id"]), "line": 0, "recipe": 0, "count": 10})).reason_code, "no_staff", "pas de production sans employé")
	check(_assign(a, STARTER, field_id).accepted, "employé de départ affecté")
	a.advance(1)
	check_eq(a.state.stock("wheat"), 0, "affecter un employé ne lance aucune production")
	var y: int = EmployeeRules.team_yield_permille(rs, [a.state.employee(STARTER)], "agriculture")
	check(y > 600 and y < 900, "rendement de l'employé de départ ≈ 0,75")
	y = y * (1000 + int(a.state.building_on(int(farm.id)).effects.get("speed", 0))) / 1000
	check_eq(a.production_mult(a.state.building_on(int(farm["id"])), 0), y, "niveau 1 : multiplicateur de production = équipe et terrain")
	# production unité par unité : 100 blés / 4 h = 1 blé toutes les 2,4 min de jeu à rendement 1 ; le rendement accélère le travail
	var wheat_w: int = ProductionRules.unit_work(rs.recipe_at(rs.building("field_wheat"), 0))
	check_eq(wheat_w, 40000, "un blé = 0,04 h de jeu de travail nominal")
	check(_produce(rs, a, int(farm["id"])).accepted, "production démarrée à la main")
	var ordered := int(a.state.building_on(farm.id).lines[0].queue[0].qty0)
	a.advance(1)
	var w1: int = y * 1000 / wheat_w   # unités finies après 1 h
	check_eq(a.state.stock("wheat"), w1, "le blé arrive unité par unité dès la première heure, sans attendre la fin d'un lot")
	check(a.state.stock("wheat") > 0 and a.state.stock("wheat") < 100 * y / 1000, "…bien avant un lot complet")
	a.advance(3)
	check_eq(a.state.stock("wheat"), 4 * y * 1000 / wheat_w, "production proportionnelle au temps (4 h)")
	a.advance(8)
	check_eq(a.state.stock("wheat"), mini(ordered, 12 * y * 1000 / wheat_w), "production continue (12 h)")
	check_eq(a.state.tick, 21, "temps autoritaire")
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
	check_eq(a.state.stock("wheat"), wheat_before, "l'affectation ne prélève rien : le moulin attend le démarrage")
	check(_produce(rs, a, int(mill_parcel["id"])).accepted, "production de farine démarrée")
	var mill_first: int = int((ProductionRules.inputs_for(rs.recipe_at(rs.building("mill"), 0), 1)[0] as Dictionary)["qty"])
	check_eq(mill_first, 2, "100 blés pour 80 farines : la 1re farine coûte 2 blés (arrondi cumulé)")
	check_eq(a.state.stock("wheat"), wheat_before - mill_first, "le moulin ne prélève que les intrants de la 1re unité au démarrage")
	a.advance(4)
	check(a.state.stock("flour") > 0, "farine produite après un cycle")
	check_eq(_assign(a, 424242, mill_id).reason_code, "unknown_employee", "employé inconnu")
	check_eq(_assign(a, hire_id, 777).reason_code, "employee_producing", "pendant la production, toute réaffectation est refusée")

	var path: String = "user://test_save2.json"
	var b: LocalAuthority = _new_authority(rs, world, path)
	b.submit(GameCommand.make("FoundSociety", {"name": "Sauvée", "family": "agriculture"}))
	var p2: Dictionary = _pick_parcel(world, cheap, "agriculture")
	_buy(b, int(p2["id"]))
	_build(b, int(p2["id"]), "field_wheat")
	_assign(b, STARTER, int(b.state.building_on(int(p2["id"]))["id"]))
	_produce(rs, b, int(p2["id"]))
	b.advance(5)
	var c: LocalAuthority = _new_authority(rs, world, path)
	check_eq(c.state.buildings.size(), 1, "sauvegarde : bâtiment restauré")
	check_eq(c.state.stock("wheat"), b.state.stock("wheat"), "sauvegarde : stock restauré")
	check(c.state.stock("wheat") > 0, "sauvegarde : le blé produit unité par unité est conservé")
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
	_produce(rs, a, int(farm["id"]))
	check_eq(int(a.state.society["xp"]), 60, "XP : construction")
	a.advance(8)
	var cyc0: int = int(a.state.building_on(int(farm["id"])).get("cycles", 0))
	check(cyc0 >= 1, "un lot de référence (100 blés) terminé = un cycle")
	check_eq(int(a.state.society["xp"]), 60 + 10 * cyc0, "XP : un cycle par lot de référence")
	a.state.society["xp"] = 95
	a.advance(8)
	var cyc1: int = int(a.state.building_on(int(farm["id"])).get("cycles", 0))
	check_eq(a.state.level(), 2, "passage au niveau 2")
	check_eq(int(a.state.society["xp"]), 95 + 10 * (cyc1 - cyc0) - 100, "XP restante après le niveau")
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
		check(def["recipe"] != null or rs.is_sales(def) or def.id == EnergyRules.PLANT, "recette, vente ou centrale définie : %s" % str(def["id"]))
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
	check_eq(npc_emp, 50 + int(rs.employees.pool_size), "bureau junior et offres habituelles en solo")
	check_eq(npc_prod, ListingRules.PRODUCTS_PER_EPOCH, "lots de matières PNJ")
	# Matières : mise en vente
	StockRules.give(rs, a.state, "wheat", 500)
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
	StockRules.give(rs, a.state, "wheat", 100)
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
	check_eq(a.state.cash(), cash3 - int(TradeRules.settlement(rs,10 * int(lot["unit_cents"])).debit), "achat débité")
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
	_produce(rs, a, int(field["id"]))
	var cash0: int = a.state.cash()
	var def: Dictionary = rs.building("field_wheat")
	check(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"]), "building_id": b.id})).accepted, "amélioration niveau 2")
	check_eq(a.state.cash(), cash0 - rs.upgrade_cost_cents(def, 2), "coût d'amélioration débité")
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 1, "travaux : toujours niveau 1")
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"]), "building_id": b.id})).reason_code, "upgrading", "pas de double travaux")
	var stock_w: int = a.state.stock("wheat")
	a.advance(rs.upgrade_hours(2) - 1)
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 1, "travaux pas encore finis")
	check_eq(a.state.stock("wheat"), stock_w, "pas de production pendant les travaux")
	a.advance(1)
	check_eq(int(a.state.building_on(int(field["id"]))["level"]), 2, "niveau 2 après les travaux")
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"]), "building_id": b.id})).reason_code, "level_too_low", "niveau 3 : niveau de société requis")
	a.state.society["level"] = 20
	a.state.society["cash"] = 100000000
	for target in range(3, rs.building_max_level() + 1):
		check(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"]), "building_id": b.id})).accepted, "amélioration niveau %d" % target)
		a.state.society["cash"] = 1000000000
		a.advance(rs.upgrade_hours(target))
		check_eq(int(a.state.building_on(int(field["id"]))["level"]), target, "niveau %d atteint" % target)
	check_eq(a.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": int(field["id"]), "building_id": b.id})).reason_code, "max_building_level", "niveau maximal")
	# production : le niveau 3 produit 1,5× plus
	a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(field.id), "line": 0, "index": 0}))
	a.state.stocks[int(b.enterprise_id)].erase("wheat")
	_produce(rs, a, int(field.id))
	var before: int = a.state.stock("wheat")
	a.advance(2)
	var gained: int = a.state.stock("wheat") - before
	var yield_pm: int = EmployeeRules.team_yield_permille(rs, a.state.team_of(int(b["id"])), "agriculture")
	var mult_max: int = (yield_pm * (1000 + int(b.effects.get("speed", 0))) / 1000) * rs.building_output_permille(rs.building_max_level()) / 1000
	check_eq(a.production_mult(b, 0), mult_max, "niveau maximal : le niveau accélère la production")
	check(absi(gained - 2 * mult_max * 1000 / 40000) <= 1, "production au niveau maximal (2 h × multiplicateur, ± 1 unité d'arrondi)")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(int(back.building_on(int(field["id"]))["level"]), rs.building_max_level(), "niveau sauvegardé")
	# choix de production
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 9, "count": 1})).reason_code, "unknown_recipe", "recette inconnue")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 1, "count": 1})).reason_code, "line_busy", "une seule production à la fois par ligne")
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(field["id"]), "line": 0, "index": 0})).accepted, "production arrêtée")
	check(_produce(rs, a, int(field["id"]), 1).accepted, "autre production démarrée")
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
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 1, "recipe": 7, "count": 1})).reason_code, "unknown_recipe", "recette inconnue (file)")
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 2, "recipe": 0, "count": 2})).accepted, "commande de 2 unités")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 2, "recipe": 1, "count": 0})).reason_code, "line_busy", "ligne occupée")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 1, "recipe": 1, "count": 1})).reason_code, "no_staff", "ligne 2 sans employé")
	var w0: int = a.state.stock("wheat")
	a.advance(8)
	check(a.state.stock("wheat") > w0, "la ligne 3 a produit du blé")
	var q2: Array = ((a.state.building_on(int(field["id"]))["lines"] as Array)[2] as Dictionary)["queue"]
	check_eq(q2.size(), 0, "les 2 unités terminées : la ligne s'arrête d'elle-même")
	check_eq(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(field["id"]), "line": 2, "index": 0})).reason_code, "unknown_order", "rien à retirer")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 2, "recipe": 1, "count": 0})).reason_code, "invalid_count", "plus de production sans quantité")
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
	_produce(rs, a, int(field["id"]))
	StockRules.set_total(rs, a.state, "wheat", 1)   # la 1re farine demande 2 blés
	StockRules.set_total(rs, a.state, "flour", 0)
	a.advance(12)
	check_eq(a.state.stock("wheat"), 1, "intrants insuffisants : rien n'est consommé")
	check_eq(a.state.stock("flour"), 0, "intrants insuffisants : rien n'est produit")
	check(not bool(((a.state.building_on(int(field["id"]))["lines"] as Array)[0] as Dictionary)["running"]), "ligne à l'arrêt sans intrants")
	StockRules.set_total(rs, a.state, "wheat", 250)
	a.advance(1)
	check(a.state.stock("wheat") < 250, "intrants consommés unité par unité au lancement")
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
	_produce(rs, a, int(field["id"]))
	var m: Dictionary = EmployeeRules.starter(rs, "agriculture", 9100, "Chef Test")
	m["role"] = "manager"
	m["rarity"] = "B"
	a.state.employees.append(m)
	check_eq(EmployeeRules.manager_level(rs, m), 5, "manager de carte B : niveau 5")
	check_eq(a.submit(GameCommand.make("AssignEmployee", {"employee_id": 9100, "building_id": int(b["id"])})).reason_code, "manager_not_worker", "un manager ne travaille pas sur une ligne")
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": STARTER, "enterprise_id": int(b["enterprise_id"])})).reason_code, "not_a_manager", "un ouvrier n'est pas manager")
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": 9100, "enterprise_id": 99})).reason_code, "unknown_enterprise", "entreprise inconnue")
	var w0: int = a.state.stock("wheat")
	a.advance(4)
	var base_gain: int = a.state.stock("wheat") - w0
	check(a.submit(GameCommand.make("AssignManager", {"employee_id": 9100, "enterprise_id": int(b["enterprise_id"])})).accepted, "manager affecté")
	var m2: Dictionary = m.duplicate(true)
	m2["id"] = 9101
	a.state.employees.append(m2)
	check_eq(a.submit(GameCommand.make("AssignManager", {"employee_id": 9101, "enterprise_id": int(b["enterprise_id"])})).reason_code, "manager_taken", "un seul manager par entreprise")
	var w1: int = a.state.stock("wheat")
	a.advance(4)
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
	check(lid != -1, "un manager est en vente")
	a.state.society["cash"] = 100000000
	check_eq(a.submit(GameCommand.make("BuyListing", {"listing_id": lid})).reason_code, "manager_locked", "manager verrouillé au niveau 1")
	a.state.society["level"] = rs.manager_min_level()
	check(a.submit(GameCommand.make("BuyListing", {"listing_id": lid})).accepted, "manager acheté au niveau requis")


func test_listing_expiry(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	StockRules.give(rs, a.state, "wheat", 100)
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
	StockRules.give(rs, a.state, "wheat", 50)
	StockRules.give(rs, a.state, "wheat", 50)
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
	check(not TutorialRules.is_done("running", a.state, {}, -1), "affecté mais pas encore démarré")
	_produce(rs, a, int(field["id"]))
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
	_produce(rs, a, int(field["id"]))
	return [a, int(field["id"]), b]


func test_energy(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	var b: Dictionary = setup[2]
	var cost := ProductionRules.crew_cycle_energy(rs, a.state, b, ProductionRules.recipe_at(rs, b, 0), a.state.team_of_line(int(b.id), 0))
	var unit_e: int = ProductionRules.ceil_share(cost, 100, 1)
	check(unit_e > 0 and unit_e < cost, "une unité ne consomme qu'une part de l'énergie d'un cycle")
	var launched: Dictionary = b.lines[0].queue[0]
	check_eq(int(launched.energy_paid), ProductionRules.order_energy_milli(cost, 100, int(launched.qty0)), "l'énergie de toute la commande est notée au lancement")
	check(int(launched.energy_paid) > unit_e, "…et pas seulement celle de la première unité")
	check_eq(a.state.energy_pool, rs.energy_cap(1) * 1000 - int(launched.energy_paid), "la réserve est débitée d'un coup")
	check(rs.energy_coverage_permille(30, 10) > rs.energy_coverage_permille(0, 0), "recharge plus forte avec longévité et rétention")
	# commande lancée avant le débit au lancement : elle paie encore unité par unité, attend à sec, puis repart avec la recharge
	var line: Dictionary = (b["lines"] as Array)[0]
	a.call("_refund_line", b, 0)
	check_eq(a.state.energy_pool, rs.energy_cap(1) * 1000, "rien de produit : toute l'énergie revient")
	launched.erase("energy_paid")
	a.state.energy_pool = 0
	a.state.energy_ready = true
	var w0: int = a.state.stock("wheat")
	check(not a.call("_pay_unit", b, 0), "sans énergie, une unité ne démarre pas")
	check(not bool(line["running"]), "sans énergie, rien ne démarre")
	check_eq(a.state.stock("wheat"), w0, "sans énergie, rien n'est produit")
	a.advance(3)
	a.advance(5)
	check(bool(line["running"]) or a.state.stock("wheat") > w0, "la recharge automatique relance la production")
	check(a.state.energy_pool <= EnergyRules.cap_milli(rs, b), "énergie plafonnée")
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
	check_eq(back.energy_pool, a.state.energy_pool, "énergie sauvegardée")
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
	a.state.parcel_development[str(pid)].level = 3
	check_eq(a.state.service_level(pid, "management"), 0, "bureau non construit")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "parcel_id":pid,"enterprise_id": 99, "kind": "management"})).reason_code, "unknown_enterprise", "entreprise inconnue")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "parcel_id":pid,"enterprise_id": eid, "kind": "x"})).reason_code, "unknown_hq", "bâtiment inconnu")
	var cash0: int = a.state.cash()
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "parcel_id":pid,"enterprise_id": eid, "kind": "management"})).reason_code, "hq_needs_spot", "emplacement obligatoire")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id": eid, "kind": "management", "parcel_id": 9999, "slot": 0})).reason_code, "parcel_not_owned", "parcelle invalide")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id": eid, "kind": "management", "parcel_id": pid, "slot": 7})).reason_code, "hq_needs_spot", "emplacement hors limites")
	check(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id": eid, "kind": "management", "parcel_id": pid, "slot": 1, "target":1})).accepted, "construction du bureau")
	check_eq(a.state.hq_at(pid, 1), "management", "bureau posé sur l'emplacement 1")
	check_eq(a.state.cash(), cash0 - rs.hq_cost_cents("management", 1), "coût débité")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id": eid, "kind": "warehouse", "parcel_id": pid, "slot": 0})).reason_code, "quote_changed", "devis de chantier obligatoire")
	a.advance(rs.hq_hours(1) - 1)
	check_eq(a.state.service_level(pid, "management"), 0, "travaux pas finis")
	a.advance(1)
	check_eq(a.state.service_level(pid, "management"), 1, "bureau niveau 1")
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "parcel_id":pid,"enterprise_id": eid, "kind": "management"})).reason_code, "level_too_low", "niveau de société requis")
	# les bonus s'appliquent
	check(rs.hq_bonus("management", "production_permille_per_level", 5) > rs.hq_bonus("management", "production_permille_per_level", 1), "bonus croissant")
	check(rs.warehouse_capacity(3) > rs.warehouse_capacity(0), "capacité de l'entrepôt croissante")
	# entrepôt plein : la production ne démarre pas
	var b: Dictionary = a.state.building_on(pid)
	var line: Dictionary = (b["lines"] as Array)[0]
	line["running"] = false
	StockRules.give(rs, a.state, "wheat", StockRules.room(rs, a.state))
	a.advance(2)
	check(not bool(line["running"]), "entrepôt plein : production bloquée")
	# sauvegarde
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check_eq(back.service_level(pid, "management"), 1, "niveau du bureau sauvegardé")
	check_eq(back.hq_at(pid, 1), "management", "emplacement sauvegardé")
	a.advance(1)
	check_eq(a.submit(GameCommand.make("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id": eid, "kind": "warehouse", "parcel_id": pid, "slot": 1, "target":1})).reason_code, "spot_taken", "emplacement déjà occupé")


func test_retention(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	a.state.society["streak"] = 1
	var cash0: int = a.state.cash()
	check_eq(a.submit(GameCommand.make("SetAvatar", {"avatar": 0})).reason_code, "bad_avatar", "avatar 0 refusé")
	check_eq(a.submit(GameCommand.make("SetAvatar", {"avatar": 101})).reason_code, "bad_avatar", "avatar 101 refusé")
	check(a.submit(GameCommand.make("SetAvatar", {"avatar": 37})).accepted and int(a.state.society.get("avatar", 0)) == 37, "SetAvatar : avatar 37 enregistré sur la société")
	check_eq(int(GameState.from_dict(a.state.to_dict()).society.get("avatar", 0)), 37, "l'avatar survit à la sauvegarde")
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
	StockRules.give(rs, a.state, "bread", 300)
	StockRules.give(rs, a.state, "wheat", 300)
	StockRules.give(rs, a.state, "phones", 10)
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "wheat", "qty": 10, "unit_cents": 60})).reason_code, "not_sellable_here", "une matière première non vendable aux PNJ")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "phones", "qty": 5, "unit_cents": 15000})).reason_code, "not_sellable_here", "le supermarché ne vend pas de téléphones")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": 1, "line": 0, "product": "bread", "qty": 10, "unit_cents": 95})).reason_code, "not_sales_building", "il faut un bâtiment de vente")
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 10, "unit_cents": 999999})).reason_code, "bad_price", "prix absurde refusé")
	StockRules.set_total(rs, a.state, "bread", 9000)  # ancienne sauvegarde en excédent
	check_eq(a.submit(GameCommand.make("StartSale", {"parcel_id": pid, "line": 0, "product": "bread", "qty": 5000, "unit_cents": 95})).reason_code, "storage_full", "capacité de stockage du bâtiment")
	StockRules.set_total(rs, a.state, "bread", 300)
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
	StockRules.set_total(rs, a.state, "wheat", 0)
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 50, "unit_cents": ref})).reason_code, "not_enough_stock", "pas de stock : pas de contrat")
	check_eq((a.state.society.get("deals", []) as Array).size(), 0, "rien d'enregistré après un refus immédiat")
	StockRules.give(rs, a.state, "wheat", 500)
	a.state.energy_pool = 1000000
	a.state.energy_ready = true
	var cash0: int = a.state.cash()
	var e0: int = a.state.energy_pool
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 50, "unit_cents": ref, "partner": "Maison Lambert"})).accepted, "contrat proposé et accepté")
	var deal: Dictionary = (a.state.society["deals"] as Array)[0]
	check_eq(str(deal["status"]), "active", "contrat actif")
	check_eq(str(deal["partner"]), "Maison Lambert", "partenaire choisi")
	check_eq(int(deal["delivered"]), 50, "première livraison immédiate")
	check_eq(a.state.cash(), cash0 + 50 * ref, "le receveur paie le vendeur")
	check_eq(a.state.stock("wheat"), 450, "marchandise livrée")
	check(a.state.energy_pool < e0, "le vendeur dépense de l'énergie")
	# puis toutes les 24 h
	var t0: int = a.state.tick
	a.state.energy_pool = 1000000
	a.state.energy_ready = true
	a.advance(23)
	check_eq(int(deal["delivered"]), 50, "pas de livraison avant 24 h")
	a.advance(1)
	check_eq(int(deal["delivered"]), 100, "livraison toutes les 24 h")
	check_eq(int(deal["next"]), a.state.tick + 24, "prochaine échéance")
	# manque de stock à une échéance : le contrat n'est pas rompu, la livraison est reportée
	StockRules.set_total(rs, a.state, "wheat", 0)
	var cash1: int = a.state.cash()
	deal["next"] = a.state.tick
	a._run_deals()
	check_eq(str(deal["status"]), "active", "stock manquant : le contrat continue")
	check_eq(int(deal["delivered"]), 100, "rien de livré")
	check_eq(int(deal["next"]), a.state.tick + 24, "reportée à la prochaine échéance")
	check_eq(int(deal["fails"]), 1, "report compté")
	check_eq(a.state.cash(), cash1, "aucune pénalité")
	StockRules.give(rs, a.state, "wheat", 200)
	a.state.energy_pool = 1000000
	a.state.energy_ready = true
	deal["next"] = a.state.tick
	a._run_deals()
	check_eq(int(deal["delivered"]), 150, "livraison reprise dès qu'il y a du stock")
	# récurrence : hebdomadaire et ponctuel
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 10, "unit_cents": ref, "recurrence": "weekly"})).accepted, "contrat hebdomadaire")
	var wk: Dictionary = (a.state.society["deals"] as Array).back()
	check_eq(int(wk["next"]), a.state.tick + 168, "échéance hebdomadaire")
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 10, "unit_cents": ref, "recurrence": "once"})).accepted, "contrat ponctuel")
	var once: Dictionary = (a.state.society["deals"] as Array).back()
	check_eq(str(once["status"]), "ended", "ponctuel : terminé après la livraison")
	check_eq(str(once["end_reason"]), "done", "ponctuel : terminé normalement")
	check_eq(int(once["delivered"]), 10, "ponctuel : une livraison")
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 10, "unit_cents": ref, "recurrence": "x"})).reason_code, "bad_recurrence", "récurrence inconnue")
	# impossible d'envoyer sans les ressources (stock, énergie ou argent)
	StockRules.set_total(rs, a.state, "wheat", 0)
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 10, "unit_cents": ref, "recurrence": "daily"})).reason_code, "not_enough_stock", "envoi refusé sans stock")
	StockRules.give(rs, a.state, "wheat", 100)
	a.state.energy_pool = 0
	a.state.energy_ready = true
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "seller", "product": "wheat", "qty": 10, "unit_cents": ref, "recurrence": "daily"})).reason_code, "no_energy", "envoi refusé sans énergie")
	a.state.energy_pool = 1000000
	a.state.energy_ready = true
	(a.state.society["deals"] as Array).erase(wk)
	# le joueur acheteur paie
	check(a.submit(GameCommand.make("ProposeDeal", {"role": "buyer", "product": "flour", "qty": 20, "unit_cents": MarketRules.price_cents(rs, a.state, 2026, "flour") * 11 / 10})).accepted, "contrat d'achat")
	var buy_deal: Dictionary = (a.state.society["deals"] as Array).back()
	check_eq(a.state.stock("flour"), 20, "marchandise reçue dès l'acceptation")
	check_eq(int(buy_deal["balance"]), -20 * int(buy_deal["unit_cents"]), "argent versé au vendeur")
	a.state.society["cash"] = 0
	buy_deal["next"] = a.state.tick
	a._run_deals()
	check_eq(str(buy_deal["status"]), "active", "fonds manquants : contrat reporté, pas annulé")
	check_eq(a.submit(GameCommand.make("ProposeDeal", {"role": "buyer", "product": "flour", "qty": 20, "unit_cents": MarketRules.price_cents(rs, a.state, 2026, "flour")})).reason_code, "insufficient_funds", "envoi d'achat refusé sans argent")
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


## Recette « Production, stock et ventes » : file par ligne, annonces du Marché, rayons du Commerce, saisie des prix.
func test_production_sales(rs: Ruleset) -> void:
	# --- saisie des prix : centimes entiers, jamais de flottant
	check_eq(ProductSheet.parse_cents("0,65"), 65, "prix « 0,65 » = 65 centimes")
	check_eq(ProductSheet.parse_cents("0.65"), 65, "prix « 0.65 » = 65 centimes")
	check_eq(ProductSheet.parse_cents("1"), 100, "prix « 1 » = 100 centimes")
	check_eq(ProductSheet.parse_cents(" 1,5 $ "), 150, "prix « 1,5 $ » = 150 centimes")
	check_eq(ProductSheet.parse_cents("0,655"), -1, "prix à 3 décimales refusé")
	check_eq(ProductSheet.parse_cents("abc"), -1, "prix non numérique refusé")
	check_eq(ProductSheet.parse_cents("-1"), -1, "prix négatif refusé")
	check_eq(ProductSheet.parse_cents(""), -1, "prix vide refusé")
	check_eq(ProductSheet.cents_text(3250), "32,50", "affichage du prix saisi")
	check_eq(50 * ProductSheet.parse_cents("0,65"), 3250, "50 blés à 0,65 $ = 32,50 $ potentiel")
	# --- 1. une production par ligne, démarrée à la main, durée plafonnée
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var pid: int = setup[1]
	var b: Dictionary = setup[2]
	b["level"] = 5
	while (b["lines"] as Array).size() < rs.building_lines(5):
		(b["lines"] as Array).append({"queue": [], "acc": 0, "running": false})
	check((b["lines"] as Array).size() >= 2, "deux lignes débloquées")
	var q0: Array = ((b["lines"] as Array)[0] as Dictionary)["queue"]
	check_eq(q0.size(), 1, "ligne 1 : la production démarrée à la main")
	check(int((q0[0] as Dictionary)["left"]) > 0, "une quantité finie, jamais « en continu »")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": pid, "line": 0, "recipe": 1, "count": 400})).reason_code, "line_busy", "ligne occupée : une seule production à la fois")
	check_eq(((b["lines"] as Array)[1] as Dictionary)["queue"].size(), 0, "la ligne 2 reste à l'arrêt tant qu'on ne la démarre pas")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": pid, "line": 1, "recipe": 1, "count": 10})).reason_code, "no_staff", "ligne 2 sans employé")
	var wheat0: int = a.state.stock("wheat")
	a.advance(3)
	check(a.state.stock("wheat") > wheat0, "la production démarrée avance")
	# --- 2. pauses, arrêt, affectation qui ne relance rien
	var emp_id: int = int(a.state.employees[0]["id"])
	check_eq(a.submit(GameCommand.make("AssignEmployee", {"employee_id":emp_id,"building_id":0})).reason_code,"employee_producing","la commande protège son équipe")
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id":pid,"line":0,"index":0})).accepted,"arrêt explicite")
	check(a.submit(GameCommand.make("AssignEmployee", {"employee_id":emp_id,"building_id":0})).accepted,"employé libéré après arrêt")
	check_eq(q0.size(), 0, "ligne libre après l'arrêt")
	var w_stop: int = a.state.stock("wheat")
	check(a.submit(GameCommand.make("AssignEmployee", {"employee_id": emp_id, "building_id": int(b["id"]), "line": 0})).accepted, "ré-affectation")
	a.advance(2)
	check_eq(a.state.stock("wheat"), w_stop, "affecter un employé ne relance aucune production")
	# durée maximale : la quantité tient dans max_order_hours avec l'équipe actuelle
	var rec0: Dictionary = rs.recipe_at(rs.building("field_wheat"), 0)
	var n_max: int = rs.max_order_hours() * ProductionRules.hour_budget(a.production_mult(b, 0)) / ProductionRules.unit_work(rec0)
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": pid, "line": 0, "recipe": 0, "count": n_max + 1})).reason_code, "too_long", "plus de 24 h de production refusé")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": pid, "line": 0, "recipe": 0, "count": 0})).reason_code, "invalid_count", "quantité obligatoire")
	check(_produce(rs, a, pid).accepted, "la plus grosse quantité payable en énergie est acceptée")
	# --- 3. Marché : la publication réserve, ne rapporte rien ; l'achat encaisse une seule fois
	var w: Array = _farm_setup(rs)
	var m: LocalAuthority = w[0]
	StockRules.give(rs, m.state, "wheat", 200)
	var stock0: int = m.state.stock("wheat")
	var cash0: int = m.state.cash()
	var unit: int = maxi(m._ref_price("wheat") * 7 / 10, 1)
	check(m.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 50, "unit_cents": unit})).accepted, "annonce de 50 blés publiée")
	check_eq(m.state.stock("wheat"), stock0 - 50, "le stock disponible baisse de 50")
	check_eq(m.state.cash(), cash0, "la publication seule rapporte 0 $")
	check_eq(m.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 200, "unit_cents": unit})).reason_code, "nothing_to_sell", "pas de double réservation du même stock")
	var mine: Dictionary = {}
	for l in m.state.listings:
		if str((l as Dictionary)["seller"]) == "player":
			mine = l
	check_eq(int(mine["qty0"]), 50, "quantité initiale suivie")
	for k in 22:
		m.advance(1)
		if int(mine["sold"]) > 0:
			break
	check(int(mine["sold"]) > 0, "un acheteur PNJ a pris une partie de l'annonce")
	check_eq(int(mine["earned"]), TradeRules.settlement(rs,int(mine["sold"])*unit).credit, "encaissement net du premier lot")
	check_eq(m.state.cash() - cash0, int(mine["earned"]), "la trésorerie n'a été créditée qu'une fois")
	check_eq(int(mine["qty"]) + int(mine["sold"]), 50, "quantité proposée + vendue = quantité publiée")
	var remaining: int = int(mine["qty"])
	var cash_mid: int = m.state.cash()
	if remaining > 0:
		var stock_pre: int = m.state.stock("wheat")   # la production continue pendant le test
		check(m.submit(GameCommand.make("CancelListing", {"listing_id": int(mine["id"])})).accepted, "retrait du reliquat")
		check_eq(m.state.stock("wheat"), stock_pre + remaining, "le reliquat revient au stock")
	check_eq(m.state.cash(), cash_mid, "le retrait ne touche pas à la trésorerie")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(m.state.to_dict())))
	check_eq(back.cash(), m.state.cash(), "sauvegarde : trésorerie identique")
	# --- 4. Commerce : mise en rayon partielle, retrait du reliquat, recette conservée
	var c: Array = _commerce_setup(rs)
	var s: LocalAuthority = c[0]
	var spid: int = c[1]
	StockRules.give(rs, s.state, "vegetables", 100)
	var cashs: int = s.state.cash()
	var vref: int = s._ref_price("vegetables")
	check_eq(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "wheat", "qty": 10, "unit_cents": 60})).reason_code, "not_sellable_here", "produit incompatible refusé")
	check(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "vegetables", "qty": 40, "unit_cents": vref})).accepted, "légumes mis en rayon")
	check_eq(s.state.stock("vegetables"), 60, "le stock disponible baisse de la quantité mise en rayon")
	check_eq(s.state.cash(), cashs, "la mise en rayon seule ne rapporte rien")
	check_eq(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "vegetables", "qty": 10, "unit_cents": vref})).reason_code, "line_busy", "rayon occupé refusé")
	s.advance(1)
	var sale: Dictionary = ((s.state.building_on(spid)["lines"] as Array)[0] as Dictionary)["sale"]
	check(int(sale["left"]) < 40 and int(sale["left"]) > 0, "vente partielle")
	var earned: int = int(sale["earned"])
	check(earned > 0, "montant encaissé suivi")
	check_eq(s.state.cash() - cashs, earned, "l'argent encaissé = montant suivi (bonus compris)")
	var left_now: int = int(sale["left"])
	check(s.submit(GameCommand.make("CancelSale", {"parcel_id": spid, "line": 0})).accepted, "retrait du rayon")
	check_eq(s.state.stock("vegetables"), 60 + left_now, "les invendus reviennent au stock")
	check_eq(s.state.cash() - cashs, earned, "les recettes déjà encaissées sont conservées")


# --- Entrepôts par entreprise, formation, énergie commune, migration -----------------------------------

## Deux entreprises : 1 = agriculture (champ de blé, employé de départ), 2 = transformation (moulin, employé supplémentaire).
func _two_company_setup(rs: Ruleset) -> Array:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	a.state.society["level"] = 30
	a.state.society["cash"] = 900000000
	var world: Dictionary = a.world()
	var mill_parcel: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "transformation")
	check(_buy(a, int(mill_parcel["id"])).accepted, "parcelle de transformation achetée")
	check(_build(a, int(mill_parcel["id"]), "mill").accepted, "moulin construit")
	var mill: Dictionary = a.state.building_on(int(mill_parcel["id"]))
	var worker: Dictionary = EmployeeRules.starter(rs, "transformation", 2000001, "Bob Moulin")
	a.state.employees.append(worker)
	check(_assign(a, 2000001, int(mill["id"])).accepted, "employé affecté au moulin")
	_produce(rs, a, int(mill_parcel["id"]))
	return [a, int(setup[1]), setup[2], int(mill_parcel["id"]), mill]


func test_warehouses(rs: Ruleset) -> void:
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var farm: Dictionary = t[2]
	var mill: Dictionary = t[4]
	var ea: int = int(farm["enterprise_id"])
	var eb: int = int(mill["enterprise_id"])
	var pa := int(farm.parcel_id)
	var pb := int(mill.parcel_id)
	check(ea == eb and pa != pb, "deux parcelles de la même entreprise")
	check(a.state.stocks.has(ea) and a.state.stocks.has(eb), "chaque entreprise a son entrepôt dès sa création")
	# A possède 7 blés, B en possède 5 ; un besoin de 9 lancé par B : il reste 3 chez A et 0 chez B
	for pid in ["wheat", "flour"]:
		StockRules.set_total(rs, a.state, pid, 0)
	StockRules.deposit(a.state, ea, "wheat", 7, pa)
	StockRules.deposit(a.state, eb, "wheat", 5, pb)
	check_eq(a.state.stock("wheat"), 12, "disponible au total = somme des entrepôts")
	var before: Dictionary = a.state.stocks.duplicate(true)
	check(StockRules.take(a.state, "wheat", 13, eb, pb).is_empty(), "quantité insuffisante : refus")
	check_eq(a.state.stocks, before, "refus : tous les soldes intacts")
	var src: Array = StockRules.take(a.state, "wheat", 9, eb, pb)
	check_eq(StockRules.src_total(src), 9, "9 unités prélevées")
	check_eq(StockRules.in_plot(a.state, pb, "wheat"), 0, "B vidé en premier")
	check_eq(StockRules.in_plot(a.state, pa, "wheat"), 3, "il reste 3 chez A")
	check_eq(a.state.stock("wheat"), 3, "ces 3 sont immédiatement disponibles à la vente")
	check(StockRules.take(a.state, "wheat", 4, ea, pa).is_empty(), "une commande de 4 est refusée")
	check_eq(a.state.stock("wheat"), 3, "…sans aucun mouvement")
	# cycle du moulin (100 blés) lancé par B : d'abord B, puis A
	StockRules.set_total(rs, a.state, "wheat", 0)
	StockRules.deposit(a.state, ea, "wheat", 70, pa)
	StockRules.deposit(a.state, eb, "wheat", 1, pb)
	var line: Dictionary = (mill["lines"] as Array)[0]
	line["running"] = false
	a.call("_try_start", mill, 0)   # la 1re farine demande 2 blés
	check(bool(line["running"]), "le moulin démarre avec les blés de deux entrepôts")
	check_eq(StockRules.in_plot(a.state, pb, "wheat"), 0, "le moulin prélève d'abord chez B")
	check_eq(StockRules.in_plot(a.state, pa, "wheat"), 69, "puis chez A")
	check_eq(StockRules.src_total(line["taken"]), 2, "provenance des intrants conservée")
	a.call("_refund_line", mill, 0)
	check_eq(StockRules.in_plot(a.state, pb, "wheat"), 1, "annulation : B retrouve son blé")
	check_eq(StockRules.in_plot(a.state, pa, "wheat"), 70, "annulation : A retrouve ses 70")
	# annonce de 10 unités depuis deux entrepôts : 4 vendues, annulation, le reliquat revient à l'origine
	StockRules.set_total(rs, a.state, "wheat", 0)
	StockRules.deposit(a.state, ea, "wheat", 6, pa)
	StockRules.deposit(a.state, eb, "wheat", 4, pb)
	var cmd: CommandResult = a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 10, "unit_cents": 60, "enterprise_id": ea, "parcel_id": pa}))
	check(cmd.accepted, "annonce de 10 blés")
	check_eq(a.state.stock("wheat"), 0, "une réservation rend les unités indisponibles partout")
	check(not a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 1, "unit_cents": 60})).accepted, "pas de double réservation")
	var l: Dictionary = a.state.listings[a.state.listings.size() - 1]
	check_eq(l["src"], [{"eid": ea, "parcel": pa, "qty": 6}, {"eid": eb, "parcel": pb, "qty": 4}], "provenance : l'entrepôt de départ d'abord")
	l["qty"] = 6   # 4 unités vendues : elles sortent de la provenance dans l'ordre du prélèvement
	l["sold"] = 4
	l["src"] = StockRules.consume(l["src"], 4)
	var cash0: int = a.state.cash()
	check(a.submit(GameCommand.make("CancelListing", {"listing_id": int(l["id"])})).accepted, "annulation de l'annonce")
	check_eq(StockRules.in_plot(a.state, pa, "wheat"), 2, "A récupère son reliquat")
	check_eq(StockRules.in_plot(a.state, pb, "wheat"), 4, "B récupère son reliquat")
	check_eq(a.state.stock("wheat") + 4, 10, "total cumulé, ventes comprises = 10")
	check_eq(a.state.cash(), cash0, "l'annulation ne crédite rien")
	# la sauvegarde conserve annonce, provenance et suivi
	check(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 6, "unit_cents": 60, "enterprise_id": eb, "parcel_id": pb})).accepted, "nouvelle annonce")
	var back: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	var lb: Dictionary = back.listings[back.listings.size() - 1]
	check_eq(lb["src"], [{"eid": eb, "parcel": pb, "qty": 4}, {"eid": ea, "parcel": pa, "qty": 2}], "provenance sauvegardée")
	check_eq(int(lb["qty0"]), 6, "quantité initiale de l'annonce sauvegardée")
	check_eq(back.stocks, a.state.stocks, "stocks par entreprise sauvegardés")
	# achat sans destination : entreprise de la famille du produit ; capacité traitée avant l'achat
	var npc: Dictionary = {}
	for x in a.state.listings:
		if str((x as Dictionary)["seller"]) == "npc" and str((x as Dictionary)["kind"]) == "product":
			npc = x
	if not npc.is_empty():
		var fam_e: int = StockRules.default_enterprise(rs, a.state, str(npc["product"]))
		var have0: int = StockRules.in_enterprise(a.state, fam_e, str(npc["product"]))
		var qty: int = mini(int(npc["qty"]), 5)
		check(a.submit(GameCommand.make("BuyListing", {"listing_id": int(npc["id"]), "qty": qty})).accepted, "achat d'une annonce")
		check_eq(StockRules.in_enterprise(a.state, fam_e, str(npc["product"])), have0 + qty, "achat reçu chez l'entreprise de la famille du produit")
	check_eq(StockRules.default_enterprise(rs, a.state, "wheat"), ea, "blé : entreprise agricole")
	check_eq(StockRules.default_enterprise(rs, a.state, "phones"), ea, "sans entreprise de la famille : la plus ancienne")
	# capacité : le cycle terminé attend de la place, rien n'est perdu ; deux lignes respectent la capacité
	var cap: int = StockRules.capacity(rs, a.state)
	(mill["lines"] as Array)[0]["queue"] = []   # le moulin ne doit pas consommer de blé pendant ce test
	(mill["lines"] as Array)[0]["running"] = false
	StockRules.set_total(rs, a.state, "wheat", 0)
	StockRules.deposit(a.state, ea, "wheat", StockRules.room(rs, a.state) - 30, pa)
	var fline: Dictionary = (farm["lines"] as Array)[0]
	fline["running"] = true
	fline["acc"] = 0
	a.advance(3)
	check_eq(StockRules.used(a.state), cap, "entrepôt plein : la production s'arrête pile à la capacité")
	check(not bool(fline["running"]), "entrepôt plein : la ligne attend de la place sans rien prélever")
	StockRules.set_total(rs, a.state, "wheat", 0)
	a.advance(1)
	check(StockRules.in_plot(a.state, pa, "wheat") > 0, "dès qu'il y a de la place, la production est créditée")
	check_eq(StockRules.in_plot(a.state, pb, "wheat"), 0, "seule l'entreprise propriétaire est créditée")
	# agrégats : bilan hors ligne (chaque entrepôt une fois)
	var tot: Dictionary = StockRules.totals(a.state)
	check_eq(int(tot.get("wheat", 0)), a.state.stock("wheat"), "totaux = somme des entrepôts, comptés une fois")


func test_training(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	var b: Dictionary = setup[2]
	var e: Dictionary = a.state.employee(STARTER)
	check_eq(int((e["skills"] as Dictionary)["agriculture"]), 62, "départ : agriculture 62")
	check_eq(int(e["train_level"]), 1, "niveau de formation initial 1")
	var cost1: int = EmployeeRules.training_cost_cents(rs, e)
	check_eq(cost1, int(rs.employees["training"]["base_cents"]), "niveau 1 : prix de base")
	var prev: Dictionary = EmployeeRules.training_preview(rs, a.state, e, "agriculture")
	check(int(prev["from"]) == 62 and int(prev["to"]) == 63, "aperçu 62 → 63")
	check(int(prev["yield_after"]) >= int(prev["yield_before"]), "aperçu du rendement du poste")
	var cash0: int = a.state.cash()
	check_eq(a.submit(GameCommand.make("TrainEmployee", {"employee_id":STARTER,"skill":"agriculture"})).reason_code,"employee_producing","formation bloquée pendant la production")
	check(a.submit(GameCommand.make("RemoveOrder",{"parcel_id":int(setup[1]),"line":0,"index":0})).accepted,"arrêt avant formation")
	var cmd: CommandResult = a.submit(GameCommand.make("TrainEmployee", {"employee_id": STARTER, "skill": "agriculture"}))
	check(cmd.accepted, "formation lancée")
	check_eq(a.state.cash(), cash0 - cost1, "coût encaissé une fois")
	check(not a.submit(GameCommand.make("TrainEmployee", {"employee_id": STARTER, "skill": "agriculture"})).accepted, "double clic refusé")
	check(not a.submit(GameCommand.make("TrainEmployee", {"employee_id": STARTER, "skill": "commerce"})).accepted, "une seule formation à la fois")
	check_eq(a.state.cash(), cash0 - cost1, "pas de second débit")
	check_eq(int(e["assigned"]), 0, "pendant la formation, l'employé quitte son poste")
	check(a.state.team_of_line(int(b["id"]), 0).is_empty(), "sa contribution est suspendue")
	check_eq(a.submit(GameCommand.make("ListEmployee", {"employee_id": STARTER, "price_cents": 100})).reason_code, "training_busy", "formation et mise en vente s'excluent")
	# rechargement à mi-parcours, puis fin
	var hours: int = EmployeeRules.training_hours(rs)
	a.advance(hours - 1)
	check_eq(int((e["skills"] as Dictionary)["agriculture"]), 62, "avant l'échéance : pas de point")
	var again: GameState = GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	check(EmployeeRules.is_training(again.employee(STARTER)), "formation sauvegardée")
	a.advance(1)
	check_eq(int((e["skills"] as Dictionary)["agriculture"]), 63, "+1 exactement à l'échéance")
	check_eq(int((e["skills"] as Dictionary)["commerce"]), int(again.employee(STARTER)["skills"]["commerce"]), "les autres compétences ne bougent pas")
	check_eq(int(e["train_level"]), 2, "niveau de formation +1")
	check_eq(int(e["assigned"]), int(b["id"]), "affectation rétablie")
	check_eq(EmployeeRules.training_cost_cents(rs, e), cost1 + int(rs.employees["training"]["step_cents"]), "prix du niveau suivant")
	a.advance(hours * 3)
	check_eq(int((e["skills"] as Dictionary)["agriculture"]), 63, "aucun second point (rattrapage hors ligne compris)")
	# plafond et fonds
	(e["skills"] as Dictionary)["agriculture"] = EmployeeRules.skill_max(rs)
	check_eq(a.submit(GameCommand.make("TrainEmployee", {"employee_id": STARTER, "skill": "agriculture"})).reason_code, "skill_max", "refus au plafond")
	a.state.society["cash"] = 0
	check_eq(a.submit(GameCommand.make("TrainEmployee", {"employee_id": STARTER, "skill": "commerce"})).reason_code, "insufficient_funds", "fonds insuffisants")
	check_eq(a.submit(GameCommand.make("TrainEmployee", {"employee_id": 424242, "skill": "commerce"})).reason_code, "unknown_employee", "employé non possédé (ex. mis en vente)")


func test_shared_energy(rs: Ruleset) -> void:
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var farm: Dictionary = t[2]
	var mill: Dictionary = t[4]
	var cap_total: int = EnergyRules.total_cap_milli(rs, a.state)
	check_eq(cap_total, EnergyRules.cap_milli(rs, farm) + EnergyRules.cap_milli(rs, mill), "plafond commun = somme des bâtiments")
	check(a.state.energy_ready, "réserve initialisée par la première construction")
	# deux opérations de deux entreprises se partagent le solde
	var c1 := ProductionRules.crew_cycle_energy(rs, a.state, farm, ProductionRules.recipe_at(rs, farm, 0), a.state.team_of_line(int(farm.id), 0))
	var c2 := ProductionRules.crew_cycle_energy(rs, a.state, mill, ProductionRules.recipe_at(rs, mill, 0), a.state.team_of_line(int(mill.id), 0))
	StockRules.set_total(rs, a.state, "wheat", 500)
	for bb in [farm, mill]:
		var ln: Dictionary = ((bb as Dictionary)["lines"] as Array)[0]
		ln["running"] = false
		ln["acc"] = 0
		ln.queue[0].erase("energy_paid")   # deux commandes d'avant le débit au lancement
	var u1: int = ProductionRules.ceil_share(c1, 100, 1)
	var u2: int = ProductionRules.ceil_share(c2, 80, 1)
	a.state.energy_pool = maxi(u1, u2) + 1
	a.call("_try_start", farm, 0)
	a.call("_try_start", mill, 0)
	var started: int = 0
	for bb in [farm, mill]:
		if bool((((bb as Dictionary)["lines"] as Array)[0] as Dictionary)["running"]):
			started += 1
	check_eq(started, 1, "une seule des deux opérations démarre")
	check(EnergyRules.now_milli(rs, a.state) < maxi(u1, u2), "le solde commun a été partagé")
	var waiting: Dictionary = mill if bool(((farm["lines"] as Array)[0] as Dictionary)["running"]) else farm
	check(not bool(((waiting["lines"] as Array)[0] as Dictionary)["running"]), "l'autre reste en attente")
	if waiting == mill:
		check_eq(StockRules.total(a.state, "wheat"), 500, "intrants de la ligne en attente intacts")
	# une heure de régénération, une seule fois
	for bb in [farm, mill]:
		((bb as Dictionary)["lines"] as Array)[0]["queue"] = []
		((bb as Dictionary)["lines"] as Array)[0]["running"] = false
	a.state.energy_pool = 0
	var regen: int = EnergyRules.total_regen_milli(rs, a.state)
	a.advance(1)
	check_eq(a.state.energy_pool, regen, "une heure = une seule régénération commune")
	# augmenter le plafond ne crée pas d'énergie
	var pool0: int = a.state.energy_pool
	mill["level"] = 3
	a.call("_init_energy")
	check_eq(a.state.energy_pool, pool0, "capacité plus haute : pas d'énergie en plus")
	check(EnergyRules.total_cap_milli(rs, a.state) > cap_total, "…mais le plafond monte")
	# récompense quotidienne : une seule fois
	var day: int = int((rs.retention["energy_refill_days"] as Array)[0])
	a.state.society["streak"] = day
	a.state.energy_pool = 0
	check(a.submit(GameCommand.make("ClaimDaily", {"date": "2026-12-01"})).accepted, "récompense quotidienne")
	check_eq(a.state.energy_pool, EnergyRules.total_cap_milli(rs, a.state), "recharge quotidienne au plafond commun")
	check(not a.submit(GameCommand.make("ClaimDaily", {"date": "2026-12-01"})).accepted, "pas de seconde récompense le même jour")
	# annulation : l'énergie est rendue à la réserve commune, plafonnée
	var f2: Dictionary = (farm["lines"] as Array)[0]
	f2["queue"] = [{"recipe": 0, "left": -1, "made": 0, "qty0": 0}]
	f2["running"] = false
	# Un ordre ancien sans coût mémorisé conserve le tarif de référence.
	var legacy_recipe := ProductionRules.recipe_at(rs, farm, 0)
	var legacy_unit := ProductionRules.ceil_share(rs.energy_cycle_cost("agriculture", legacy_recipe) * 1000, ProductionRules.batch_units(legacy_recipe), 1)
	a.state.energy_pool = legacy_unit
	a.call("_try_start", farm, 0)
	check_eq(a.state.energy_pool, 0, "ordre ancien : énergie de référence débitée de la réserve commune")
	a.call("_refund_line", farm, 0)
	check_eq(a.state.energy_pool, legacy_unit, "annulation : énergie réellement payée rendue")


func _legacy_v1_dict(rs: Ruleset, a: LocalAuthority, world_seed: int) -> Dictionary:
	var d: Dictionary = a.state.to_dict()
	var inv: Dictionary = StockRules.totals(a.state)
	d.erase("stocks")
	d.erase("energy_pool")
	d.erase("energy_ready")
	d["inventory"] = inv
	var en: Dictionary = {}
	for bv in a.state.buildings:
		en[str(int((bv as Dictionary)["parcel_id"]))] = 5000
	d["energy"] = en
	for bv in (d["buildings"] as Array):   # ancien format : cycles entiers (progress en heures), aucune ligne en cours ici
		for ln in (bv as Dictionary)["lines"]:
			(ln as Dictionary).erase("acc")
			(ln as Dictionary).erase("e_paid")
			(ln as Dictionary).erase("cyc")
			(ln as Dictionary)["progress"] = 0
			(ln as Dictionary)["running"] = false
			(ln as Dictionary).erase("taken")
	return {"version": 1, "world_seed": world_seed, "state": d}


func test_migration_v1(rs: Ruleset) -> void:
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var world: Dictionary = a.world()
	var farm: Dictionary = t[2]
	StockRules.set_total(rs, a.state, "wheat", 5000)   # au-delà du plafond : conservé
	StockRules.set_total(rs, a.state, "flour", 30)
	StockRules.set_total(rs, a.state, "phones", 12)
	a.submit(GameCommand.make("StartSale", {"parcel_id": int(t[3]), "line": 0, "product": "wheat", "qty": 1, "unit_cents": 60}))
	check(a.submit(GameCommand.make("ListProduct", {"product": "flour", "qty": 10, "unit_cents": 80})).accepted, "annonce de farine avant migration")
	var legacy: Dictionary = _legacy_v1_dict(rs, a, 2026)
	legacy.state.erase("empire_tokens")
	# les annonces ne portent pas de provenance dans une ancienne sauvegarde
	for l in (legacy["state"]["listings"] as Array):
		(l as Dictionary).erase("src")
	var path: String = "user://test_v1_save.json"
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(legacy))
	f.close()
	var b2: LocalAuthority = _new_authority(rs, world, path)
	check(b2.state.has_society(), "ancienne sauvegarde chargée (version 1)")
	check_eq(b2.state.cash(), a.state.cash(), "centimes de la trésorerie conservés à la migration")
	check_eq(b2.state.empire_tokens, 0, "ancienne sauvegarde sur disque sans solde premium")
	var ea: int = StockRules.default_enterprise(rs, b2.state, "wheat")
	check_eq(StockRules.in_enterprise(b2.state, ea, "wheat"), 5000, "blé : entreprise de sa famille, au-delà du plafond conservé")
	check_eq(b2.state.stock("flour"), 20, "farine : disponible au total (hors annonce)")
	check_eq(StockRules.in_enterprise(b2.state, StockRules.default_enterprise(rs, b2.state, "flour"), "flour"), 20, "farine : entreprise de transformation")
	check_eq(StockRules.in_enterprise(b2.state, StockRules.oldest_enterprise(b2.state), "phones"), 12, "sans entreprise de sa famille : la plus ancienne")
	var sum_pool: int = 5000 * b2.state.buildings.size()
	check_eq(b2.state.energy_pool, mini(sum_pool, EnergyRules.total_cap_milli(rs, b2.state)), "énergie : somme des soldes, bornée par les plafonds")
	check(b2.state.energy_ready, "réserve commune initialisée")
	var listing: Dictionary = {}
	for x in b2.state.listings:
		if str((x as Dictionary)["seller"]) == "player":
			listing = x
	check(not listing.is_empty() and StockRules.src_total(listing["src"]) == int(listing["qty"]), "réservation engagée : provenance reconstruite")
	check(b2.state.building_on(int(farm["parcel_id"]))["lines"].size() >= 1, "bâtiments et files conservés")
	# sauvegarde (version 2), puis rechargement : même état
	b2.state.empire_tokens = 73
	b2.touch(1.0)
	var b3: LocalAuthority = _new_authority(rs, world, path)
	check_eq(b3.state.empire_tokens, 73, "solde premium conservé après rechargement du fichier solo")
	check_eq(JSON.stringify(b3.state.to_dict()), JSON.stringify(b2.state.to_dict()), "un second chargement redonne le même état")
	var b4: LocalAuthority = _new_authority(rs, world, path)
	check_eq(JSON.stringify(b4.state.to_dict()), JSON.stringify(b3.state.to_dict()), "…et un troisième aussi")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Recherche du HUD : casse et accents ignorés, lignes actives uniquement (pas de commande en attente), groupe entrepôt, joueurs réels.
func test_search(rs: Ruleset) -> void:
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var farm: Dictionary = t[2]
	var ea: int = int(farm["enterprise_id"])
	check_eq(SearchRules.norm("BLÉ Forêt"), "ble foret", "normalisation : casse et accents")
	var world: Dictionary = a.world()
	var pidx: Array = SearchRules.build_parcel_index(rs, world)
	check(pidx.size() > 0, "index des parcelles construit")
	var wheat_name: String = SearchRules.norm(rs.product_name("wheat"))
	# deux lignes de blé actives + une commande de blé en attente derrière la ligne 0
	var pid: int = int(farm["parcel_id"])
	var b: Dictionary = a.state.building_on(pid)
	while (b["lines"] as Array).size() < 2:
		(b["lines"] as Array).append({"queue": [], "acc": 0, "running": false})
	for li in 2:
		var line: Dictionary = (b["lines"] as Array)[li]
		line["queue"] = [{"recipe": 0, "left": -1}]
		line["running"] = true
		line["acc"] = 3000
	((b["lines"] as Array)[0]["queue"] as Array).append({"recipe": 0, "left": 2})
	var ranking: Array = [{"id": 7, "name": "Éléonore", "level": 4, "simulated": true}, {"id": 8, "name": "Zed", "level": 2, "simulated": false}]
	var res: Dictionary = SearchRules.run(rs, a.state, pidx, ranking, wheat_name)
	var g: Dictionary = res["groups"]
	check_eq(int((g["lines"] as Dictionary)["count"]), 2, "« blé » : deux lignes actives (la commande en attente n'en ajoute pas)")
	check_eq(int((g["stock"] as Dictionary)["count"]), StockRules.holders(a.state, "wheat").size(), "« blé » : une entrée entrepôt par couple produit–entreprise")
	StockRules.set_total(rs, a.state, "wheat", 0)
	StockRules.deposit(a.state, ea, "wheat", 5)
	res = SearchRules.run(rs, a.state, pidx, ranking, "BLE")
	check_eq(int((res["groups"]["stock"] as Dictionary)["count"]), 1, "stock positif : le groupe Entrepôt apparaît (casse ignorée)")
	check_eq(int((res["groups"]["lines"] as Dictionary)["count"]), 2, "« BLE » trouve les mêmes lignes que « blé »")
	var it: Dictionary = ((res["groups"]["lines"] as Dictionary)["items"] as Array)[1]
	check(int(it["line"]) == 1 and int(it["parcel_id"]) == pid, "le résultat désigne la deuxième ligne exacte")
	StockRules.set_total(rs, a.state, "wheat", 0)
	res = SearchRules.run(rs, a.state, pidx, ranking, "ble")
	check_eq(int((res["groups"]["stock"] as Dictionary)["count"]), 0, "sans stock : pas de groupe Entrepôt")
	res = SearchRules.run(rs, a.state, pidx, ranking, "eleo")
	var pl: Dictionary = ((res["groups"]["players"] as Dictionary)["items"] as Array)[0]
	check(int(pl["id"]) == 7 and bool(pl["simulated"]) and str(pl["sub"]).contains("simulée"), "joueur trouvé sans accent, mention « société simulée » conservée")
	check_eq(int(((SearchRules.run(rs, a.state, pidx, ranking, "b")["groups"]["lines"]) as Dictionary)["count"]), 0, "moins de 2 caractères : aucun résultat")
	# ligne terminée : plus listée
	((b["lines"] as Array)[1] as Dictionary)["running"] = false
	res = SearchRules.run(rs, a.state, pidx, ranking, "ble")
	check_eq(int((res["groups"]["lines"] as Dictionary)["count"]), 1, "une ligne arrêtée n'est plus une production en cours")


# --- Production unité par unité, bonus, migration v3, flux de marché -----------------------------------------

func test_unit_production(rs: Ruleset) -> void:
	# calculs purs : un lot complet coûte exactement ce que dit la recette, quelle que soit la quantité d'unités
	var mill_rec: Dictionary = rs.recipe_at(rs.building("mill"), 0)   # 100 blés -> 80 farines en 4 h
	check_eq(ProductionRules.batch_units(mill_rec), 80, "lot de référence du moulin = 80 farines")
	var sum_in: int = 0
	for n in range(1, 81):
		sum_in += ProductionRules.ceil_share(100, 80, n)
	check_eq(sum_in, 100, "80 farines coûtent exactement 100 blés (arrondis cumulés)")
	var sum_out: int = 0
	for n in range(1, 81):
		sum_out += ProductionRules.floor_share(30, 80, n)
	check_eq(sum_out, 30, "un sous-produit de 30 sur 80 unités se répartit sans perte")
	check_eq(int((ProductionRules.inputs_for(mill_rec, 160)[0] as Dictionary)["qty"]), 200, "160 farines = 2 lots = 200 blés")
	check_eq(int((ProductionRules.inputs_for(mill_rec, 1, 0)[0] as Dictionary)["qty"]), 2, "1re unité : 2 blés")
	check_eq(int((ProductionRules.inputs_for(mill_rec, 1, 1)[0] as Dictionary)["qty"]), 1, "2e unité : 1 blé")
	var phone: Dictionary = rs.recipe_at(rs.building("electronics_plant"), 0)
	check_eq(ProductionRules.unit_milli_hours(phone, 1000), 1000 * int(phone["cycle_hours"]) / ProductionRules.batch_units(phone), "durée d'une unité = cycle / quantité du lot")
	check(ProductionRules.unit_milli_hours(rs.recipe_at(rs.building("field_wheat"), 0), 1000) < ProductionRules.unit_milli_hours(phone, 1000), "un blé se fait bien plus vite qu'un téléphone")
	check_eq(ProductionRules.unit_milli_hours(mill_rec, 2000) * 2, ProductionRules.unit_milli_hours(mill_rec, 1000), "un multiplicateur ×2 divise la durée par 2")
	# moteur : une commande de 40 farines, arrêtée en cours de route
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var mill: Dictionary = t[4]
	var eb: int = int(mill["enterprise_id"])
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(t[1]), "line": 0, "index": 0})).accepted, "champ arrêté")
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(t[3]), "line": 0, "index": 0})).accepted, "ordre continu du moulin retiré")
	StockRules.set_total(rs, a.state, "wheat", 1000)
	StockRules.set_total(rs, a.state, "flour", 0)
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(t[3]), "line": 0, "recipe": 0, "count": ProductionRules.MAX_ORDER_UNITS + 1})).reason_code, "invalid_count", "quantité maximale d'une commande")
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(t[3]), "line": 0, "recipe": 0, "count": 40})).accepted, "commande de 40 farines")
	var line: Dictionary = (mill["lines"] as Array)[0]
	var order: Dictionary = (line["queue"] as Array)[0]
	check_eq(int(order["left"]), 40, "commande en unités")
	check_eq(int(order["qty0"]), 40, "quantité initiale mémorisée")
	check_eq(a.state.stock("wheat"), 998, "au lancement, seuls les intrants de la 1re unité sont prélevés")
	a.advance(1)
	var made: int = a.state.stock("flour")
	check(made > 0 and made < 40, "la farine arrive unité par unité, dès la première heure (%d)" % made)
	check_eq(int(order["made"]), made, "la commande compte les unités terminées")
	check_eq(int(order["left"]), 40 - made, "…et les unités restantes")
	mill_rec = ProductionRules.recipe_at(rs,mill,0)
	var spent: int = int((ProductionRules.inputs_for(mill_rec, made + 1)[0] as Dictionary)["qty"])
	check_eq(a.state.stock("wheat"), 1000 - spent, "intrants consommés proportionnellement aux unités démarrées")
	check(a.production_mult(mill, 0) > 0 and a.line_progress_permille(mill, 0) >= 0, "avancement de l'unité en cours lisible")
	check(a.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(t[3]), "line": 0, "index": 0})).accepted, "ordre arrêté en cours de route")
	check_eq(a.state.stock("flour"), made, "arrêt : les unités déjà produites restent en stock")
	check_eq(a.state.stock("wheat"), 1000 - int((ProductionRules.inputs_for(mill_rec, made)[0] as Dictionary)["qty"]), "arrêt : seuls les intrants de l'unité en cours sont rendus")
	check(not bool(line["running"]), "ligne à l'arrêt")
	check_eq(StockRules.in_enterprise(a.state, eb, "flour"), made, "farine créditée chez l'entreprise propriétaire")
	# commande menée au bout : exactement la quantité demandée, intrants exacts
	StockRules.set_total(rs, a.state, "wheat", 1000)
	StockRules.set_total(rs, a.state, "flour", 0)
	a.submit(GameCommand.make("StartProduction", {"parcel_id": int(t[3]), "line": 0, "recipe": 0, "count": 40}))
	a.advance(6)
	check_eq(a.state.stock("flour"), 40, "commande de 40 farines terminée : 40 exactement")
	check_eq(a.state.stock("wheat"), 1000 - int((ProductionRules.inputs_for(mill_rec, 40)[0] as Dictionary)["qty"]), "40 farines = 50 blés")
	check_eq(((mill["lines"] as Array)[0] as Dictionary)["queue"].size(), 0, "file vide à la fin de la commande")
	check(not bool(((mill["lines"] as Array)[0] as Dictionary)["running"]), "ligne à l'arrêt après la commande")
	# bonus : ils accélèrent la production (et la vente), sans changer ce que coûte une unité
	var s1: Array = _farm_setup(rs)
	var s2: Array = _farm_setup(rs)
	var a1: LocalAuthority = s1[0]
	var a2: LocalAuthority = s2[0]
	var b2: Dictionary = s2[2]
	var m1: int = a1.production_mult(s1[2], 0)
	a2.state.parcel_development[str(b2.parcel_id)].services.management = {"slot":0, "level":5, "upgrade_to":0, "upgrade_left":0}
	var m2: int = a2.production_mult(b2, 0)
	check(m2 > m1, "le siège de gestion augmente le multiplicateur (%d > %d)" % [m2, m1])
	StockRules.set_total(rs, a1.state, "wheat", 0)
	StockRules.set_total(rs, a2.state, "wheat", 0)
	a1.advance(4)
	a2.advance(4)
	check(a2.state.stock("wheat") > a1.state.stock("wheat"), "plus de bonus = plus d'unités dans le même temps")
	check(absi(a2.state.stock("wheat") - 4 * m2 * 1000 / 40000) <= 1, "unités = temps × multiplicateur / durée nominale")


func test_migration_v3(rs: Ruleset) -> void:
	var t: Array = _two_company_setup(rs)
	var a: LocalAuthority = t[0]
	var farm: Dictionary = t[2]
	var mill: Dictionary = t[4]
	var eb: int = int(mill["enterprise_id"])
	StockRules.set_total(rs, a.state, "wheat", 500)
	StockRules.set_total(rs, a.state, "flour", 0)
	var d: Dictionary = a.state.to_dict()
	for bv in (d["buildings"] as Array):   # ancien format v2 : cycles entiers, progress en heures
		var bd: Dictionary = bv
		for ln in bd["lines"]:
			var l: Dictionary = ln
			l.erase("acc")
			l.erase("e_paid")
			l.erase("cyc")
			for o in l["queue"]:
				(o as Dictionary).erase("made")
				(o as Dictionary).erase("qty0")
			l.erase("taken")
			if int(bd["id"]) == int(farm["id"]) and (l["queue"] as Array).size() > 0:
				l["running"] = true
				l["progress"] = 2
				(l["queue"] as Array)[0] = {"recipe": 0, "left": 3}
			elif int(bd["id"]) == int(mill["id"]) and (l["queue"] as Array).size() > 0:
				l["running"] = true
				l["progress"] = 1
				l["taken"] = [{"product": "wheat", "eid": eb, "qty": 100}]
				(l["queue"] as Array)[0] = {"recipe": 0, "left": -1}
	var path: String = "user://test_v2_save.json"
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 2, "world_seed": 2026, "state": d}))
	f.close()
	var b: LocalAuthority = _new_authority(rs, a.world(), path)
	var fb: Dictionary = b.state.building_on(int(farm["parcel_id"]))
	var mb: Dictionary = b.state.building_on(int(mill["parcel_id"]))
	var fo: Dictionary = ((fb["lines"] as Array)[0] as Dictionary)["queue"][0]
	check_eq(int(fo["left"]), 250, "migration : 3 cycles dont 2/4 faits -> 2 cycles + 50 unités restantes")
	check_eq(int(fo["made"]), 50, "migration : 50 unités déjà faites")
	check_eq(int(fo["qty0"]), 300, "migration : 300 unités au total")
	check_eq(b.state.stock("wheat"), 500 + 50 + 75, "migration : 50 blés crédités + 75 blés rendus au prorata du moulin")
	check_eq(b.state.stock("flour"), 20, "migration : 20 farines (1 h sur 4) créditées")
	check_eq(((mb["lines"] as Array)[0] as Dictionary)["queue"].size(), 0, "migration : la production en continu est arrêtée (plus de continu)")
	check(not bool(((mb["lines"] as Array)[0] as Dictionary)["running"]), "migration : la ligne arrêtée ne tourne plus")
	check(not bool(((fb["lines"] as Array)[0] as Dictionary)["running"]) and not (((fb["lines"] as Array)[0] as Dictionary) as Dictionary).has("taken"), "migration : plus de cycle entier en cours")
	check(not ((fb["lines"] as Array)[0] as Dictionary).has("legacy_progress"), "migration : champ temporaire retiré")
	b.advance(2)
	check(b.state.stock("wheat") > 500 + 50 + 75 - 100, "après migration la production reprend unité par unité")
	# une sauvegarde déjà en v3 n'est pas retouchée
	var wheat_after: int = b.state.stock("wheat")
	var c: LocalAuthority = _new_authority(rs, a.world(), path)
	check_eq(c.state.tick, b.state.tick, "double chargement : état identique")
	check(wheat_after > 0, "sauvegarde migrée utilisable")


func test_market_flow(rs: Ruleset) -> void:
	var setup: Array = _farm_setup(rs)
	var a: LocalAuthority = setup[0]
	a.advance(1)
	StockRules.give(rs, a.state, "wheat", 500)
	var unit: int = a._ref_price("wheat")
	check(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 400, "unit_cents": unit})).accepted, "annonce de 400 blés au cours")
	var mine: Dictionary = {}
	for l in a.state.listings:
		if str((l as Dictionary)["seller"]) == "player":
			mine = l
	var rate: int = a.market_flow_rate_milli(mine)
	check(rate > 0, "flux régulier au cours : débit positif (%d)" % rate)
	check_eq(rs.market_flow_milli("wheat"), 25000, "blé : débit nominal = débit de fabrication (100 / 4 h)")
	check(rs.market_flow_milli("phones") < rs.market_flow_milli("wheat"), "un téléphone s'écoule plus lentement qu'un blé")
	var prev: int = 0
	var expected_net := 0
	for h in 8:
		a.advance(1)
		var now: int = int(mine["sold"])
		check(now - prev > 0 and now - prev <= 2 * rate / 1000 + 2, "chaque heure écoule des unités, pas de gros lots (+%d, débit %d)" % [now - prev, rate / 1000])
		expected_net += int(TradeRules.settlement(rs,(now-prev)*unit).credit)
		prev = now
	check(int(mine["sold"]) > 8 * rate / 2000 and int(mine["sold"]) < 8 * rate / 500, "total écoulé de l'ordre de 8 h × débit (%d)" % int(mine["sold"]))
	check_eq(int(mine["earned"]), expected_net, "encaissement net arrondi par exécution")
	check_eq(int(mine["qty"]) + int(mine["sold"]), 400, "quantité proposée + vendue = publiée")
	# prix trop haut : écoulement nul ; prix bas : plus rapide
	var hi: Dictionary = mine.duplicate()
	hi["unit_cents"] = unit * 2
	check_eq(a.market_flow_rate_milli(hi), 0, "prix doublé : plus personne n'achète")
	var lo: Dictionary = mine.duplicate()
	lo["unit_cents"] = unit * 6 / 10
	check(a.market_flow_rate_milli(lo) > rate, "prix cassé : écoulement plus rapide")
	# bonus de niveau de société : revenu majoré
	a.state.society["level"] = 11
	check(a.market_revenue_permille(mine) > 1000, "le niveau de société majore les revenus de vente")


## Sources d'employés : solo = pool PNJ conservé ; employé gagné déterministe, de rareté basse, identifiant libre ; échange en ligne ailleurs (run_multi_tests).
## Production et vente lancées à la main : rien ne démarre seul, quantité obligatoire, durée plafonnée (max_order_hours).
func test_manual_orders(rs: Ruleset) -> void:
	# numéro de version : « majeur.mineur » + nombre de commits (monte tout seul)
	check_eq(AppVersion.major_minor("0.1.0"), "0.1", "version : majeur.mineur d'un numéro complet")
	check_eq(AppVersion.major_minor("2"), "2.0", "version : mineur manquant = 0")
	var vparts: PackedStringArray = AppVersion.version().split(".")
	check(vparts.size() == 3 and vparts[2].is_valid_int(), "version : forme majeur.mineur.n (%s)" % AppVersion.version())
	check_eq(rs.max_order_hours(), 24, "durée maximale d'une production ou d'une vente : 24 h de jeu")
	# construire et affecter ne lance rien
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	check_eq(((b["lines"] as Array)[0] as Dictionary)["queue"].size(), 0, "un bâtiment neuf n'a aucune production")
	_assign(a, STARTER, int(b["id"]))
	a.advance(6)
	check_eq(a.state.stock("wheat"), 0, "bâtiment construit et employé affecté : rien ne se produit")
	check(not bool(b["running"]), "la ligne est à l'arrêt")
	# la durée se calcule avec l'équipe actuelle
	var rec: Dictionary = rs.recipe_at(rs.building("field_wheat"), 0)
	var n_max: int = 24 * ProductionRules.hour_budget(a.production_mult(b, 0)) / ProductionRules.unit_work(rec)
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 0, "count": n_max + 1})).reason_code, "too_long", "au-delà de 24 h : refusé")
	# énergie : toute la commande doit être payable au départ, sinon rien ne démarre
	var cycle_milli := ProductionRules.crew_cycle_energy(rs, a.state, b, rec, a.state.team_of_line(int(b.id), 0))
	var batch: int = ProductionRules.batch_units(rec)
	# Avec une bonne équipe, la réserve pleine peut désormais couvrir 24 h.
	var full_cost := ProductionRules.order_energy_milli(cycle_milli, batch, n_max)
	a.state.energy_pool = mini(a.state.energy_pool, full_cost - 1)
	var pool0: int = EnergyRules.now_milli(rs, a.state)
	check(pool0 > 0 and full_cost > pool0, "réserve entamée insuffisante pour la commande de 24 h")
	check_eq(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 0, "count": n_max})).reason_code, "no_energy", "pas assez d'énergie : la production ne démarre pas")
	check_eq(EnergyRules.now_milli(rs, a.state), pool0, "refus : aucune énergie débitée")
	check(((b["lines"] as Array)[0] as Dictionary)["queue"].is_empty(), "refus : rien en file")
	var n_e: int = n_max
	while ProductionRules.order_energy_milli(cycle_milli, batch, n_e) > pool0:
		n_e -= 1
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 0, "count": n_e})).accepted, "la plus grosse commande payable est acceptée")
	a.advance(26)
	check_eq(a.state.stock("wheat"), n_e, "la quantité demandée est exactement produite, puis la ligne s'arrête")
	# EW-072 : tarification, recharge et livraison de référence.
	check_eq(rs.energy_cycle_cost("agriculture", rec), 24, "énergie · un cycle de blé coûte 24")
	check_eq(rs.energy_need_milli("agriculture", 1), 3750, "énergie · référence par ligne agricole")
	check_eq(rs.energy_sale_units_per_energy(), 20, "énergie · 20 unités livrées par point")
	a.advance(3)
	check_eq(a.state.stock("wheat"), n_e, "plus aucune production sans nouveau démarrage")
	# vente : même plafond, et un prix où personne n'achète est refusé
	var c: Array = _commerce_setup(rs)
	var s: LocalAuthority = c[0]
	var spid: int = c[1]
	var sb: Dictionary = s.state.building_on(spid)
	StockRules.set_total(rs, s.state, "vegetables", 100000)  # inventaire excédentaire, les ventes restent permises
	var vref: int = s._ref_price("vegetables")
	var cap: int = rs.sales_storage(rs.building(str(sb["type"])), int(sb["level"]))
	var rate: int = s.sale_rate_milli(sb, {"product": "vegetables", "unit_cents": vref})
	check(rate > 0, "au cours, des clients achètent")
	var q_max: int = rate * 24 / 1000
	check_eq(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "vegetables", "qty": mini(cap, 100000), "unit_cents": vref * ListingRules.MAX_PRICE_FACTOR})).reason_code, "no_buyers", "trop cher : personne n'achète")
	if q_max + 1 <= cap:
		check_eq(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "vegetables", "qty": q_max + 1, "unit_cents": vref})).reason_code, "too_long", "vente de plus de 24 h refusée")
	check(s.submit(GameCommand.make("StartSale", {"parcel_id": spid, "line": 0, "product": "vegetables", "qty": maxi(mini(q_max, cap), 1), "unit_cents": vref})).accepted, "vente tout juste dans les 24 h")
	# anciennes sauvegardes : la production en continu est arrêtée, ce qui est déjà produit reste
	var d: Dictionary = a.state.to_dict()
	for bv in (d["buildings"] as Array):
		var lines: Array = (bv as Dictionary)["lines"]
		(lines[0] as Dictionary)["queue"] = [{"recipe": 0, "left": -1, "made": 7, "qty0": 0}]
	var path: String = "user://test_continuous_save.json"
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 3, "world_seed": 2026, "state": d}))
	f.close()
	var legacy: LocalAuthority = _new_authority(rs, a.world(), path)
	check_eq((((legacy.state.buildings[0] as Dictionary)["lines"] as Array)[0] as Dictionary)["queue"].size(), 0, "ancienne production continue arrêtée au chargement")
	check_eq(legacy.state.stock("wheat"), a.state.stock("wheat"), "le stock déjà produit est conservé")
	legacy.submit(GameCommand.make("ResetGame"))


func test_employee_sources() -> void:
	var rs: Ruleset = Ruleset.load_from_dir()
	var low: Array = ["E", "F", "G", "H"]
	var e1: Dictionary = EmployeeRules.reward(rs, 2026, "first_employee|Alpha", 2000000, low)
	var e2: Dictionary = EmployeeRules.reward(rs, 2026, "first_employee|Alpha", 2000000, low)
	check_eq(JSON.stringify(e1), JSON.stringify(e2), "employé gagné : déterministe pour une même clé")
	check(low.has(str(e1["rarity"])), "employé gagné : rareté basse")
	# Portrait : déduit du nom et de l'âge, dans la planche de 100 portraits, identique quel que soit le propriétaire.
	var seen: Dictionary = {}
	for i in 60:
		var c: Dictionary = EmployeeRules.candidate(rs, 2026, 1, i)
		var pi: int = EmployeeRules.portrait_index(rs, c)
		check(pi >= 0 and pi < EmployeeRules.PORTRAIT_COUNT, "portrait dans la planche (0-99)")
		seen[pi] = true
		var fem: bool = (rs.employees["first_name_gender"]["female"] as Array).has(str(c["name"]).get_slice(" ", 0))
		check((rs.employees["portraits"]["female" if fem else "male"] as Array).has(float(pi)), "portrait du même genre que le prénom")
		var moved: Dictionary = c.duplicate(true)
		moved["id"] = 2000000 + i
		moved["assigned"] = 7
		check_eq(EmployeeRules.portrait_index(rs, moved), pi, "portrait inchangé quand l'employé change d'identifiant ou de poste")
	check(seen.size() >= 25, "portraits variés d'un candidat à l'autre")
	check_eq(str(e1["role"]), "worker", "employé gagné : ordinaire")
	var rarities: Dictionary = {}
	for i in 200:
		var r: Dictionary = EmployeeRules.reward(rs, 2026, "k%d" % i, 2000000 + i, low)
		rarities[str(r["rarity"])] = true
		check(low.has(str(r["rarity"])), "employé gagné n°%d : rareté basse" % i)
	check(rarities.size() >= 3, "employé gagné : plusieurs raretés basses selon leurs poids")
	check_eq(EmployeeRules.next_id([{"id": 1000000}, {"id": 2000004}]), 2000005, "identifiant libre : au-dessus du plus grand")
	check_eq(EmployeeRules.next_id([{"id": 1000000}]), 2000000, "identifiant libre : au moins 2 000 000")
	check_eq(EmployeeRules.next_id([], [{"seller":"player", "kind":"employee", "employee":{"id":2000003}}]), 2000004, "réserve aussi les identifiants des employés mis en vente")
	var modulo: int = int(rs.employees["manager"]["index_modulo"])
	check_eq(str(EmployeeRules.candidate(rs, 2026, 5, modulo - 1)["role"]), "manager", "pool : le dernier candidat d'un groupe est un manager")
	check_eq(str(EmployeeRules.candidate(rs, 2026, 5, 0)["role"]), "worker", "pool : les autres candidats sont des ouvriers")
	check_eq(JSON.stringify(EmployeeRules.candidate(rs, 2026, 5, 1)), JSON.stringify(EmployeeRules.candidate(rs, 2026, 5, 1)), "pool : candidat déterministe")
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 400)
	var solo: LocalAuthority = _new_authority(rs, world)
	solo.submit(GameCommand.make("FoundSociety", {"name": "Solo", "family": "agriculture"}))
	var npc_emp: int = 0
	for l in solo.state.listings:
		if str((l as Dictionary)["seller"]) == "npc" and str((l as Dictionary)["kind"]) == "employee":
			npc_emp += 1
	check_eq(npc_emp, 50 + int(rs.employees["pool_size"]), "solo : les juniors complètent le pool PNJ")
	var path := "user://test_ew013_solo.json"
	solo.state.society.erase("junior_market_v1")
	solo.state.listings = solo.state.listings.filter(func(l: Dictionary) -> bool: return l.id >= 0)
	solo.save_path = path
	solo._save()
	var upgraded := _new_authority(rs, world, path)
	var offers := upgraded.state.listings.filter(func(l: Dictionary) -> bool: return l.id < -1)
	check_eq(offers.size(), 50, "ancienne sauvegarde : ajout du Bureau une seule fois")
	check_eq(upgraded.state.employees[0].name, solo.state.employees[0].name, "ancienne sauvegarde : employé conservé")
	var lid: int = offers[0].id
	check(upgraded.submit(GameCommand.make("BuyListing", {"listing_id": lid})).accepted, "embauche dans une sauvegarde mise à jour")
	var restored := _new_authority(rs, world, path)
	check(restored.state.listing(lid).is_empty() and restored.state.employees.size() == 2, "reprise solo : recrue en équipe et offre retirée")
	restored.advance(24)
	check_eq(restored.state.listings.filter(func(l: Dictionary) -> bool: return l.id < -1).size(), 50, "minuit solo : cinquante nouvelles recrues")
	DirAccess.remove_absolute(path)
	var online: LocalAuthority = LocalAuthority.new()
	online.npc_employee_market = false
	online.setup(rs, 2026, "", world)
	online.submit(GameCommand.make("FoundSociety", {"name": "En ligne", "family": "agriculture"}))
	var ids: Array = []
	for l in online.state.listings:
		ids.append(int((l as Dictionary)["id"]))
	var uniq: Dictionary = {}
	for i in ids:
		uniq[i] = true
		check(not (str(online.state.listing(i)["kind"]) == "employee" and str(online.state.listing(i)["seller"]) == "npc"), "en ligne : pas d'annonce d'employé PNJ")
	check_eq(uniq.size(), ids.size(), "en ligne : identifiants d'annonces tous distincts")


## Notifications : événement de fin de commande de production + centre de notifications (non lus, menus, messages).
func test_notifications(rs: Ruleset) -> void:
	var world: Dictionary = WorldGenerator.generate(rs, 2026, 4200)
	var a: LocalAuthority = _new_authority(rs, world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Dupont", "family": "agriculture"}))
	var field: Dictionary = _pick_parcel(world, ["E", "F", "G", "H"], "agriculture")
	_buy(a, int(field["id"]))
	_build(a, int(field["id"]), "field_wheat")
	var b: Dictionary = a.state.building_on(int(field["id"]))
	_assign(a, STARTER, int(b["id"]))
	var seen: Array = []
	a.event_emitted.connect(func(e: GameEvent) -> void: seen.append(e))
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id": int(field["id"]), "line": 0, "recipe": 0, "count": 2})).accepted, "notifications : commande de 2 unités acceptée")
	a.advance(26)
	var done: Array = seen.filter(func(e: GameEvent) -> bool: return e.type == "ProductionOrderDone")
	check_eq(done.size(), 1, "une seule notification de fin pour la commande entière")
	if not done.is_empty():
		var p: Dictionary = (done[0] as GameEvent).payload
		check(int(p["building_id"]) == int(b["id"]) and int(p["units"]) == 2 and str(p["type"]) == "field_wheat", "fin de commande : bâtiment, type et nombre d'unités")
	var n := NotificationCenter.new()
	var changes: Array = [0]
	n.changed.connect(func() -> void: changes[0] += 1)
	n.push("production", "Production terminée", "Ferme · 2 × Blé", {"type": "building", "id": 1})
	n.push("sale", "Vente", "+10")
	n.push("inconnu", "Autre")
	check_eq(n.unread_total(), 3, "centre : 3 non lues")
	check_eq(n.unread_for_menu("companies"), 1, "centre : la production relève du menu Entreprises")
	check_eq(n.unread_for_menu("market"), 1, "centre : la vente relève du menu Marché")
	check_eq(str((n.items[0] as Dictionary)["kind"]), "event", "centre : type inconnu = événement (cloche seulement)")
	n.mark_menu_read("companies")
	check_eq(n.unread_total(), 2, "centre : ouvrir un menu lit ses notifications")
	n.set_messages([{"peer": 7, "username": "Anna", "body": "Salut", "unread": 2}, {"peer": 8, "username": "Bob", "body": "yo", "unread": 0}])
	check_eq(n.unread_total(), 3, "centre : un message privé non lu par conversation")
	check_eq(n.unread_for_menu("ranking"), 1, "centre : les messages portent le badge Social")
	var before: int = changes[0]
	n.set_messages([{"peer": 7, "username": "Anna", "body": "Salut", "unread": 2}])
	check_eq(changes[0], before, "centre : liste de messages inchangée, aucun signal")
	n.mark_menu_read("ranking")
	n.mark_all_read()
	check_eq(n.unread_for_menu("ranking"), 1, "centre : un message ne se lit qu'en ouvrant la conversation")
	n.set_messages([])
	check_eq(n.unread_total(), 0, "centre : conversation lue = notification retirée")
	for i in 70:
		n.push("event", "e%d" % i)
	check_eq(n.items.size(), NotificationCenter.MAX_ITEMS, "centre : historique borné")
	n.push("finance", "Salaires", "", {}, "wages")
	n.push("finance", "Salaires", "", {}, "wages")
	check_eq(n.items.filter(func(it: Dictionary) -> bool: return str(it["key"]) == "wages").size(), 1, "centre : une clé = une seule entrée")
	var now: float = Time.get_unix_time_from_system()
	check_eq(NotificationCenter.time_ago(now - 5, now), "à l'instant", "durée : à l'instant")
	check_eq(NotificationCenter.time_ago(now - 300, now), "il y a 5 min", "durée : minutes")
	check_eq(NotificationCenter.time_ago(now - 7200, now), "il y a 2 h", "durée : heures")
	check_eq(NotificationCenter.time_ago(now - 3 * 86400, now), "il y a 3 j", "durée : jours")
	# EW-042 : la cloche ignore les messages privés ; groupes par jour et colonne d'heure (fuseau fixé à UTC pour être déterministe)
	var f := NotificationCenter.new()
	f.push("sale", "Vente", "+10")
	f.push("event", "Niveau 5")
	f.set_messages([{"peer": 7, "username": "Anna", "body": "Salut", "unread": 2}, {"peer": 8, "username": "Bob", "body": "yo", "unread": 1}])
	check_eq(f.alerts().size(), 2, "alertes : les messages privés sont écartés de la liste")
	check_eq(f.alert_unread_total(), 2, "alertes : le compteur de la cloche ignore les messages")
	check_eq(f.unread_total(), 4, "alertes : unread_total garde les messages (badge Social)")
	check(NotificationCenter.is_alert({"kind": "sale"}) and not NotificationCenter.is_alert({"kind": "message"}), "alertes : filtre commun")
	f.mark_all_read()
	check_eq(f.alert_unread_total(), 0, "alertes : tout marquer comme lu")
	check_eq(f.alerts(true).size(), 0, "alertes : filtre « non lues » vide une fois tout lu")
	check_eq(f.unread_for_menu("ranking"), 2, "alertes : les messages restent non lus après « tout marquer comme lu »")
	var noon: float = 1796126400.0   # 1ᵉʳ décembre 2026, 12 h 00 UTC
	check_eq(NotificationCenter.day_label(noon - 3600, noon, 0), "Aujourd’hui", "jour : aujourd'hui")
	check_eq(NotificationCenter.day_label(noon - 86400, noon, 0), "Hier", "jour : hier")
	check_eq(NotificationCenter.day_label(noon - 3 * 86400, noon, 0), "28 novembre", "jour : date en toutes lettres")
	check_eq(NotificationCenter.day_label(noon - 400 * 86400, noon, 0), "27 octobre 2025", "jour : année affichée si différente")
	check_eq(NotificationCenter.when_text(noon - 120, noon, 0), "Il y a 2 min", "heure : écoulé aujourd'hui")
	check_eq(NotificationCenter.when_text(noon - 86400 + 16 * 60, noon, 0), "12 h 16", "heure : horloge les jours précédents")
