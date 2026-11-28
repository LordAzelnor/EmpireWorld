extends SceneTree
## Tests headless de la phase 0 (aucune dépendance aux autoloads ni à l'arbre de scène).
##
## Première utilisation : importer le projet une fois pour générer le cache des classes :
##   godot --headless --path . --import
## Puis :
##   godot --headless --path . --script res://empire/tests/run_tests.gd
## Code de sortie 0 = tout est vert.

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
	check_eq(Money.format(123456), "1 234,56 É", "format 1 234,56")
	check_eq(Money.format(5), "0,05 É", "format 0,05")
	check_eq(Money.format(-5), "-0,05 É", "format négatif")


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
