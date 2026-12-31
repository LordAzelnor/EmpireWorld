extends SceneTree
## Énergie prise en entier au lancement, rendue au prorata à l'annulation, réglée et ajustée depuis l'administration.
const Admin := preload("res://empire/server/admin_world.gd")
const Economics := preload("res://empire/core/game/economic_content.gd")
const H := GameTime.HOUR_MS

## Équipe neutre : 100 blés en quatre heures pour 40 points d'énergie.
class Neutral extends LocalAuthority:
	func production_mult(_b: Dictionary, _li: int) -> int:
		return 1000

var rs := Ruleset.load_from_dir()
var world: Dictionary
var checks := 0
var failures := 0
var field := 0
var shop := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("ÉCHEC : ", label)


func same(got: Variant, want: Variant, label: String) -> void:
	check(got == want, "%s (obtenu %s, attendu %s)" % [label, got, want])


func _initialize() -> void:
	rs.world.starting_cash_cents = 900000000
	world = WorldGenerator.generate(rs, 2026, 4200)
	production()
	older_orders()
	sales()
	tariffs()
	rules()
	recharge_speed()
	player_energy()
	print("Énergie · %d vérifications · %d échecs" % [checks, failures])
	quit(1 if failures > 0 else 0)


func company() -> Neutral:
	var a := Neutral.new()
	a.setup(rs, 2026, "", world)
	a.submit(GameCommand.make("FoundSociety", {"name": "Méridien", "family": "agriculture"}))
	a.state.society.level = 30
	for want: Array in [["agriculture", "field_wheat"], ["commerce", "supermarket"]]:
		for p: Dictionary in world.parcels:
			if p.family == want[0] and p.rarity == "H" and AcquisitionRules.check(rs, a.state, p).ok:
				a.submit(GameCommand.make("AcquireParcel", {"parcel_id": int(p.id), "price_cents": rs.purchase_price(p, a.state.owned_count())}))
				check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id": int(p.id), "building_id": want[1]})).accepted, "construction " + want[1])
				if want[1] == "field_wheat":
					field = int(p.id)
				else:
					shop = int(p.id)
				break
	a.submit(GameCommand.make("AssignEmployee", {"employee_id": 1000000, "building_id": a.state.building_on(field).id}))
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	return a


func reload(a: Neutral) -> Neutral:
	var copy := Neutral.new()
	copy.setup(rs, 2026, "", world)
	copy.state = HoldingCodec.from_rows(JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(1, a.state))))
	copy.restore_holding()
	return copy


func launch(a: Neutral, count: int) -> CommandResult:
	return a.submit(GameCommand.make("StartProduction", {"parcel_id": field, "line": 0, "recipe": 0, "count": count}))


func stop(a: Neutral) -> CommandResult:
	return a.submit(GameCommand.make("RemoveOrder", {"parcel_id": field, "line": 0, "index": 0}))


## Coût attendu, équipe comprise.
func cost(a: Neutral, count: int) -> int:
	var b := a.state.building_on(field)
	return ProductionRules.order_energy_milli(ProductionRules.crew_cycle_energy(rs, a.state, b, ProductionRules.recipe_at(rs, b, 0), a.state.team_of_line(int(b.id), 0)), 100, count)


func production() -> void:
	var a := company()
	var full := a.state.energy_pool
	var due := cost(a, 100)
	check(due > 0, "une production coûte de l'énergie")
	var started := launch(a, 100)
	check(started.accepted, "lancement")
	same(full - a.state.energy_pool, due, "toute l'énergie part au lancement")
	same(int(started.events[0].payload.energy), due, "l'événement dit ce qui a été pris")
	var after := a.state.energy_pool
	a.advance_ms(H - 1)
	check(a.state.stock("wheat") > 0, "des unités sont sorties")
	same(a.state.energy_pool, after, "plus aucun débit pendant la production")
	a = reload(a)
	var order: Dictionary = a.state.building_on(field).lines[0].queue[0]
	same(int(order.energy_paid), due, "l'énergie payée survit à la sauvegarde")
	# Prorata : seules les unités à produire comptent, celle en cours comprise.
	var left := int(order.left)
	check(left > 0 and left < 100, "commande entamée")
	same(EnergyRules.line_refund(a.state.building_on(field).lines[0]), due * left / 100, "remboursement annoncé")
	var before := a.state.energy_pool
	var stopped := stop(a)
	same(a.state.energy_pool - before, due * left / 100, "arrêt : la part non produite revient")
	same(int(stopped.events[0].payload.energy_back), due * left / 100, "l'événement dit ce qui revient")
	check(not stop(a).accepted and a.state.energy_pool - before == due * left / 100, "un seul remboursement")
	# Terminée : rien à rendre, et l'énergie prise est exactement le coût annoncé.
	a = company()
	launch(a, 10)
	a.advance_ms(H - 1)
	check(a.state.building_on(field).lines[0].queue.is_empty(), "petite commande terminée")
	same(full - a.state.energy_pool, cost(a, 10), "commande finie : son coût, une seule fois")
	# Refus : rien ne bouge. L'employé de départ, tiré au sort, change le coût d'une société à l'autre.
	due = cost(a, 100)
	a.state.energy_pool = due - 1
	same(launch(a, 100).reason_code, "no_energy", "un millième manque : refus")
	same(a.state.energy_pool, due - 1, "refus sans débit")
	check(a.state.building_on(field).lines[0].queue.is_empty(), "refus sans commande")
	a.state.energy_pool = due
	var exact := launch(a, 100)
	check(exact.accepted, "énergie juste suffisante " + exact.reason_code)
	same(a.state.energy_pool, 0, "réserve vidée d'un coup")
	a.advance_ms(H - 1)
	check(bool(a.state.building_on(field).lines[0].running), "la réserve vide n'arrête pas une commande payée")
	# La réserve ne déborde jamais : lancer puis annuler ne sert pas à en stocker.
	a.state.energy_pool = full - 1000
	same(int(stop(a).events[0].payload.energy_back), 1000, "remboursement limité à la place dans la réserve")
	same(a.state.energy_pool, full, "réserve pleine, pas davantage")
	# Accélérer ne reprend pas d'énergie.
	a = company()
	a.state.empire_tokens = 1000
	launch(a, 100)
	after = a.state.energy_pool
	var target := {"kind": "production", "id": int(a.state.building_on(field).id), "line": 0, "task_id": a.state.building_on(field).lines[0].queue[0].task_id}
	var sim := LocalAuthority.boost_simulator(rs, a.state, a.tick_milliseconds)
	var quote: Dictionary = sim.project_boost(target, "finish", 0, [])
	check(not quote.has("error") and sim.state.energy_pool == after, "accélération sans énergie supplémentaire (%s)" % quote.get("error", ""))


## Commande et vente lancées avant cette règle : ni débit surprise, ni remboursement indu.
func older_orders() -> void:
	var a := company()
	launch(a, 100)
	var order: Dictionary = a.state.building_on(field).lines[0].queue[0]
	order.erase("energy_paid")
	a.state.energy_pool = 50000
	a = reload(a)
	check(not a.state.building_on(field).lines[0].queue[0].has("energy_paid"), "ancienne commande reconnue")
	a.advance_ms(H - 1)
	var made := int(a.state.building_on(field).lines[0].queue[0].made)
	check(made > 0 and a.state.energy_pool < 50000, "elle paie toujours unité par unité")
	var paid := int(a.state.building_on(field).lines[0].e_paid)
	var before := a.state.energy_pool
	stop(a)
	same(a.state.energy_pool - before, paid, "elle rend l'unité en cours, comme avant")
	stock(a, 100)
	sell(a, 100)
	a.state.building_on(shop).lines[0].sale.erase("energy_paid")
	before = a.state.energy_pool
	unshelve(a)
	same(a.state.energy_pool, before, "ancienne vente gratuite : rien à rendre")


func stock(a: Neutral, qty: int) -> void:
	StockRules.set_total(rs, a.state, "vegetables", qty)


func sell(a: Neutral, qty: int) -> CommandResult:
	return a.submit(GameCommand.make("StartSale", {"parcel_id": shop, "line": 0, "product": "vegetables", "qty": qty, "unit_cents": a._ref_price("vegetables")}))


func unshelve(a: Neutral) -> CommandResult:
	return a.submit(GameCommand.make("CancelSale", {"parcel_id": shop, "line": 0}))


func sales() -> void:
	var a := company()
	stock(a, 200)
	a.state.energy_pool = 3999
	same(sell(a, 40).reason_code, "no_energy", "vente refusée sans énergie")
	check(a.state.stock("vegetables") == 200 and a.state.energy_pool == 3999 and a.state.building_on(shop).lines[0].get("sale", {}).is_empty(), "refus sans rien prendre")
	a.state.energy_pool = 20000
	var started := sell(a, 40)
	check(started.accepted, "mise en rayon")
	same(a.state.energy_pool, 16000, "40 unités = 4 points, pris d'un coup")
	same(int(started.events[0].payload.energy), 4000, "l'événement dit ce qui a été pris")
	for i in 60:
		if int(a.state.building_on(shop).lines[0].sale.left) < 40:
			break
		a.advance_ms(60000)
	a = reload(a)
	var sale: Dictionary = a.state.building_on(shop).lines[0].sale
	var left := int(sale.left)
	check(left > 0 and left < 40 and int(sale.energy_paid) == 4000, "vente entamée et sauvegardée")
	var before := a.state.energy_pool
	var stopped := unshelve(a)
	same(a.state.energy_pool - before, 4000 * left / 40, "retrait : la part des invendus revient")
	same(int(stopped.events[0].payload.energy_back), 4000 * left / 40, "l'événement dit ce qui revient")
	same(a.state.stock("vegetables"), 160 + left, "les invendus aussi")
	# Annulée aussitôt : tout revient. Vendue en entier : rien.
	before = a.state.energy_pool
	sell(a, 25)
	same(before - a.state.energy_pool, 2500, "coût proportionnel, sans arrondi au point")
	unshelve(a)
	same(a.state.energy_pool, before, "annulation immédiate : tout revient")
	# Un contrat garde le même tarif, débité à chaque livraison.
	same(a.deal_energy_cost({"product": "vegetables", "qty": 40}), 4, "livraison au même tarif")


## Le tarif montré au joueur est celui que l'autorité débite, avec ou sans pôle logistique.
func tariffs() -> void:
	var a := company()
	stock(a, 0)
	StockRules.deposit(a.state, a.state.company_id(), "vegetables", 30, shop)
	StockRules.deposit(a.state, a.state.company_id(), "vegetables", 50, field)
	a.state.plot_state(field).services["logistics"] = {"level": 3, "upgrade_to": 0, "slot": 0}
	var tariff := EnergyRules.sale_tariff(rs, a.state, "vegetables", a.state.company_id(), shop)
	same(tariff.steps.size(), 2, "deux provenances")
	check(int(tariff.steps[0][1]) == 10000 and int(tariff.steps[1][1]) < 10000, "remise sur le stock du pôle logistique seulement")
	var exact := true
	for qty in [1, 29, 30, 31, 79, 80]:
		var src := StockRules.sources(a.state, "vegetables", qty, a.state.company_id(), shop)
		exact = exact and EnergyRules.tariff_cost(tariff, qty) == EnergyRules.sale_cost(rs, a.state, src, qty)
	check(exact, "aperçu et débit identiques")
	for energy in [0, 99, 100, 2999, 3000, 3050, 4321, 7000, 9000]:
		var most := EnergyRules.tariff_max(tariff, energy, 80)
		exact = exact and EnergyRules.tariff_cost(tariff, most) <= energy and (most == 80 or EnergyRules.tariff_cost(tariff, most + 1) > energy)
	check(exact, "quantité maximale au plus juste")
	same(EnergyRules.tariff_max(tariff, 1000000, 500), 500, "au-delà du stock connu : plein tarif, sans boucle")
	tariff.units = 0
	check(EnergyRules.tariff_cost(tariff, 80) == 0 and EnergyRules.tariff_max(tariff, 0, 80) == 80, "ventes gratuites")


func rules() -> void:
	var base := WorldContent.economy(rs)
	var known := {"energy_speed": 1000, "energy_cap": 100, "energy_cap_level": 40, "energy_regen": 2500, "energy_coverage": 700, "energy_age_day": 10, "energy_age_max": 200,
		"energy_streak_day": 25, "energy_streak_max": 200, "energy_hour": 10, "energy_sale_units": 10, "energy:manufacturing": 1500}
	for key: String in known:
		same(int(base[key]), known[key], "valeur du jeu · " + key)
	check(base.keys().all(func(key: String) -> bool: return not key.begins_with("energy:") or rs.family_ids().has(key.get_slice(":", 1))), "une ligne par filière")
	var host := WorldHost.new(Ruleset.load_from_dir(), 2026)
	var data := base.duplicate()
	data.merge({"energy_cap": 250, "energy_cap_level": 0, "energy_regen": 4000, "energy_coverage": 500, "energy_hour": 20, "energy:agriculture": 2000, "energy_sale_units": 0}, true)
	var entry := {"category": "economy", "item": "world", "version": 1, "value": data}
	var shown := Admin.preview(host, {"entry": entry, "records": [entry]})
	check(shown.ok, "publication acceptée " + str(shown.get("error", "")))
	var now: Dictionary = shown.energy_before
	var then: Dictionary = shown.energy_after
	same([now.small, now.large, now.regen, now.lot, now.sale], [100000, 460000, 1750, 40000, 10000], "repères en vigueur")
	same([then.small, then.large, then.regen, then.lot, then.sale], [250000, 250000, 4000, 160000, 0], "repères du projet")
	check(host.rs.energy_cap(1) == 100, "l'aperçu ne touche pas au monde")
	for bad: Array in [["energy_cap", 0], ["energy_hour", 0], ["energy_coverage", -1], ["energy_speed", -1], ["energy_speed", 10001], ["energy:agriculture", 99], ["energy_sale_units", 1.5], ["energy_regen", "2"]]:
		var wrong := data.duplicate()
		wrong[bad[0]] = bad[1]
		check(not Admin.validate(rs, {"category": "economy", "item": "world", "version": 1, "value": wrong}).is_empty(), "valeur refusée · " + str(bad))
	var short := data.duplicate()
	short.erase("energy_cap")
	check(not Admin.validate(rs, {"category": "economy", "item": "world", "version": 1, "value": short}).is_empty(), "réglage manquant refusé")
	same(Economics.energy_warnings(rs, rs), [], "aucune alerte avec les valeurs du jeu")
	var tight := Ruleset.load_from_dir()
	data.merge({"energy_cap": 1, "energy_regen": 0, "energy_hour": 1000}, true)
	WorldContent.apply(tight, [entry])
	same(Economics.energy_warnings(rs, tight).size(), 2, "unité hors de portée et recharge coupée signalées")
	# Une publication antérieure, sans ces réglages, garde les valeurs du jeu.
	var old := base.duplicate()
	for key: String in base:
		if key.begins_with("energy_") or key.begins_with("energy:"):
			old.erase(key)
	WorldContent.apply(tight, [{"category": "economy", "item": "world", "version": 1, "value": old}])
	check(tight.energy_cap(2) == 140 and tight.energy_sale_units_per_energy() == 10 and tight.energy_need_milli("manufacturing", 1) == 3750, "ancienne publication : valeurs du jeu")


## Vitesse de recharge : multiplie tout le regain, bonus et pôle logistique compris, sans toucher à la réserve ni aux coûts.
func recharge_speed() -> void:
	var a := company()
	var own := Ruleset.load_from_dir()
	var data := WorldContent.economy(own)
	a.state.society.streak = 5
	var building: Dictionary = a.state.buildings[0]
	var bare := EnergyRules.total_regen_milli(own, a.state)
	a.state.plot_state(int(building.parcel_id)).services["logistics"] = {"level": 4, "upgrade_to": 0, "slot": 0}
	var normal := EnergyRules.total_regen_milli(own, a.state)
	check(normal > bare and bare > 0, "pôle logistique compté dans le regain")
	var set_speed := func(permille: int) -> void:
		data.energy_speed = permille
		WorldContent.apply(own, [{"category": "economy", "item": "world", "version": 1, "value": data}])
	var cap := EnergyRules.total_cap_milli(own, a.state)
	var lot := Economics.energy_sample(own)
	for permille: int in [2000, 500, 10000]:
		set_speed.call(permille)
		same(EnergyRules.total_regen_milli(own, a.state), normal * permille / 1000, "regain à %d %%" % (permille / 10))
	var fast := Economics.energy_sample(own)
	same([fast.small, fast.lot, fast.sale, EnergyRules.total_cap_milli(own, a.state)], [lot.small, lot.lot, lot.sale, cap], "réserve et coûts inchangés")
	same(fast.regen, lot.regen * 10, "repère de l'aperçu")
	set_speed.call(0)
	same(EnergyRules.total_regen_milli(own, a.state), 0, "regain coupé")
	same(Economics.energy_warnings(rs, own).size(), 1, "regain coupé signalé avant publication")
	set_speed.call(1000)
	same(EnergyRules.total_regen_milli(own, a.state), normal, "retour à la vitesse normale")


func player_energy() -> void:
	var a := company()
	var host := WorldHost.new(rs, 2026)
	host.engines[7] = a
	var cap := EnergyRules.total_cap_milli(rs, a.state)
	a.state.energy_pool = 30000
	var ask := func(direction: String, amount: int, expected: int) -> Dictionary:
		return {"holding_id": 7, "reference": "recette", "entry": {"category": "adjust", "item": "1", "version": 1,
			"value": {"currency": "energy", "direction": direction, "amount": amount, "expected": expected, "compensation": null}}}
	var shown := Admin.preview(host, ask.call("credit", 12500, 30000))
	same([shown.before, shown.after], [30000, 42500], "aperçu de l'ajout")
	same(a.state.energy_pool, 30000, "aperçu sans effet")
	check(not Admin.preview(host, ask.call("credit", cap, 30000)).ok, "au-delà de la réserve : refusé")
	check(Admin.preview(host, ask.call("credit", cap - 30000, 30000)).ok, "jusqu'à la réserve pleine : accepté")
	check(not Admin.preview(host, ask.call("debit", 30001, 30000)).ok, "solde négatif refusé")
	var done := Admin.apply(host, ask.call("credit", 12500, 30000))
	check(done.ok and done.events[0].type == "AdministrationChanged", "ajout appliqué et signalé " + str(done.get("error", "")))
	same(host.engines[7].state.energy_pool, 42500, "énergie ajoutée")
	host.revert(done.token)
	same(host.engines[7].state.energy_pool, 30000, "retour arrière si la base refuse")
	check(not Admin.apply(host, ask.call("debit", 1000, 29999)).ok and host.engines[7].state.energy_pool == 30000, "solde périmé refusé")
	done = Admin.apply(host, ask.call("debit", 30000, 30000))
	host.confirm(done.token)
	same(host.engines[7].state.energy_pool, 0, "retrait jusqu'à zéro")
	var bare := LocalAuthority.new()
	bare.setup(rs, 2026, "", world)
	bare.submit(GameCommand.make("FoundSociety", {"name": "Neuve", "family": "agriculture"}))
	host.engines[8] = bare
	var empty: Dictionary = ask.call("credit", 1000, 0)
	empty.holding_id = 8
	check(str(Admin.preview(host, empty).get("error", "")).contains("aucun bâtiment"), "sans bâtiment : pas de réserve")
