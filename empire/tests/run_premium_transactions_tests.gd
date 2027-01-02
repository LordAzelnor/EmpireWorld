extends SceneTree
## Transactions EW-028, sans interface ni fournisseur de paiement.

var checks := 0
var errors := 0
var rs := Ruleset.load_from_dir()
var a := LocalAuthority.new()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("ÉCHEC : ", message)


func _initialize() -> void:
	var world := WorldGenerator.generate(rs, 2026, 4200)
	var path := "user://premium-" + GameCommand.new_id() + ".json"
	a.setup(rs, 2026, path, world)
	a.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	a.state.society.level = 10
	a.state.empire_tokens = 3500
	a.state.owned_skins = ["atelier_art_deco"]
	var cmd := test_shop()
	var old := a.state.to_dict()
	var restored := LocalAuthority.new()
	restored.setup(rs, 2026, path, world)
	a = restored
	var replay := a.submit(cmd)
	check(replay.accepted and replay.replayed and replay.events.size() == 1, "reçu après redémarrage")
	if not replay.events.is_empty():
		for employee: Dictionary in replay.events[0].payload.recruits:
			check(a.state.employee(employee.id).name == employee.name, "même recrue après reconnexion")
	check(a.state.empire_tokens == old.empire_tokens and a.state.employees.size() == old.employees.size(), "aucun nouveau tirage ou débit")
	check(a.state.owned_skins == ["atelier_art_deco", "palais_dore", "station_orbitale", "hiver", "cerisiers"], "skins gardés après redémarrage")
	test_skins()
	test_boost(world)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("EW028 transactions · %d vérifications · %d échec(s)" % [checks, errors])
	quit(1 if errors else 0)


func purchase(offer: Dictionary) -> GameCommand:
	var reward: Dictionary = offer.rewards[0]
	return GameCommand.make("BuyPremiumOffer", {"offer_id":offer.id, "price":offer.price,
		"weights":EmployeeRules.premium_weights(rs, reward.get("allowed")),
		"rewards":offer.rewards.duplicate(true), "after_tokens":a.state.empire_tokens-int(offer.price),
		"after_cash":a.state.cash() + (int(reward.qty)*100 if reward.type == "ducats" else 0)})


## Un skin se garde, ne s'achète qu'une fois et ne se pose que s'il est à soi.
func test_skins() -> void:
	var initial := a.state.to_dict()
	var pid := int(a._parcels.keys()[0])
	a._grant_plot(pid, {"enterprise_id":a.state.company_id()}, 0)
	a.state.empire_tokens = 1000
	var hiver: Dictionary = rs.premium_offers.filter(func(o: Dictionary) -> bool: return o.id == "skin_hiver")[0]
	var before := a.state.to_dict()
	check(a.submit(purchase(hiver)).reason_code == "skin_owned" and a.state.to_dict() == before, "un second achat ne débite rien")
	for skin: String in ["inconnu", "atelier_art_deco"]:
		check(a.submit(GameCommand.make("ChooseSkin", {"skin": skin})).reason_code == "skin_missing", "skin refusé · " + skin)
	check(a.submit(GameCommand.make("ChooseSkin", a.state.skin_request(pid,"hiver"))).accepted and a.state.parcel_skin(pid) == "hiver", "skin posé")
	check(GameState.from_dict(a.state.to_dict()).parcel_skin(pid) == "hiver", "skin sauvegardé")
	a.state.owned_skins.erase("cerisiers")
	check(a.submit(GameCommand.make("ChooseSkin", a.state.skin_request(pid,"cerisiers"))).reason_code == "skin_missing" and a.state.parcel_skin(pid) == "hiver", "skin non acheté")
	check(a.submit(GameCommand.make("ChooseSkin", a.state.skin_request(pid,""))).accepted and a.state.parcel_skin(pid) == "", "retour à l’original")
	a.state = GameState.from_dict(initial)


func test_shop() -> GameCommand:
	var prices := {"releve":[30,55,75], "specialistes":[60,110,150], "elite":[120,220,300]}
	var pools := {"releve":["E","D","C","B"], "specialistes":["D","C","B"], "elite":["C","B"]}
	var weights := {"E":22, "D":22, "C":15, "B":7}
	var seen := {}
	var last: GameCommand
	var sample: Dictionary
	for offer: Dictionary in rs.premium_offers:
		if offer.currency == "eur_cents":
			check(a.submit(purchase(offer)).reason_code == "offer_unavailable", "aucun crédit en euros · " + offer.id)
			continue
		var cmd := purchase(offer)
		var before := a.state.empire_tokens
		var result := a.submit(cmd)
		check(result.accepted and a.state.empire_tokens == before-int(offer.price), "débit atomique · " + offer.id)
		if not result.accepted:
			continue
		if offer.tab == "Ducats":
			check(a.state.cash() == cmd.payload.after_cash, "conversion en centimes · " + offer.id)
			continue
		if offer.tab == "Skins":
			check(a.state.owned_skins.has(offer.rewards[0].skin) and result.events[0].payload.recruits.is_empty(), "skin ajouté · " + offer.id)
			continue
		var tier: String = offer.id.get_slice("_", 0)
		var count := int(offer.quantity)
		check(offer.price == prices[tier][count-1] and offer.rewards[0].allowed == pools[tier], "configuration de l’offre · " + offer.id)
		for grade: String in pools[tier]:
			check(cmd.payload.weights.get(grade) == weights[grade], "poids du rang " + grade)
		var team: Array = result.events[0].payload.recruits
		check(team.size() == count, "nombre de recrues")
		for e: Dictionary in team:
			check(pools[tier].has(e.rarity) and not seen.has(e.id) and not e.spec.is_empty() and not e.skills.is_empty(), "garantie, métier et identifiant")
			seen[e.id] = true
		last = cmd
		sample = offer
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for pool: Array in pools.values():
		var counts := {}
		var weighted := EmployeeRules.premium_weights(rs, pool)
		var total := 0
		for grade: String in pool:
			counts[grade] = 0
			total += int(weighted[grade])
		for i in 3000:
			var recruit := EmployeeRules.premium_recruit(rs, rng, i, weighted)
			counts[recruit.rarity] += 1
		for grade: String in pool:
			check(absf(counts[grade] / 3000.0 - float(weighted[grade]) / total) < 0.035, "fréquence du rang " + grade)
	var counter := {"next_employee_id":2000051}
	check(EmployeeRules.reserve_id(counter, [], []) == 2000051 and EmployeeRules.reserve_id(counter, [], []) == 2000052, "identifiants réservés après départ d’une recrue")
	check(seen.size() == 18, "18 employés pour neuf formules")
	for invalid in [[], ["C","A"], ["B","B"], "C", null]:
		check(EmployeeRules.premium_weights(rs, invalid).is_empty(), "pool invalide")
	var bad := sample.duplicate(true)
	bad.id = "invalid_test"
	bad.rewards[0].allowed = []
	rs.premium_offers.append(bad)
	var previous := a.state.empire_tokens
	a.state.society.level = 1
	check(a.submit(purchase(sample)).reason_code == "employee_cap_reached" and a.state.empire_tokens == previous, "capacité de l’effectif respectée")
	a.state.society.level = 10
	check(a.submit(purchase(bad)).reason_code == "invalid_pool" and a.state.empire_tokens == previous, "pool vide refusé")
	rs.premium_offers.pop_back()
	var old_path := a.save_path
	a.save_path = "user://missing-" + GameCommand.new_id() + "/save.json"
	check(a.submit(purchase(sample)).reason_code == "save_failed" and a.state.empire_tokens == previous, "échec de sauvegarde sans débit")
	a.save_path = old_path
	var changed := purchase(sample)
	a.state.empire_tokens -= 1
	check(a.submit(changed).reason_code == "offer_changed", "solde réévalué")
	a.state.empire_tokens = 0
	check(a.submit(purchase(sample)).reason_code == "insufficient_tokens", "solde insuffisant")
	a.state.empire_tokens = previous
	check(a.submit(GameCommand.make("BuyPremiumOffer", {"offer_id":"atelier_art_deco", "price":90})).reason_code == "offer_unavailable", "achat de skin refusé")
	return last


func quote(target: Dictionary, mode := "finish") -> Dictionary:
	return LocalAuthority.boost_simulator(rs, a.state, a.tick_milliseconds).project_boost(target, mode, 0, [])


func test_boost(world: Dictionary) -> void:
	a.tick_milliseconds = 60000
	var pid := 0
	for p: Dictionary in world.parcels:
		if p.family == "agriculture" and p.rarity == "H" and AcquisitionRules.check(rs, a.state, p).ok:
			pid = int(p.id)
			check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id":pid,"price_cents":rs.purchase_price(p,0)})).accepted, "acquérir une parcelle")
			break
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id":pid,"building_id":"field_wheat"})).accepted, "construire le champ")
	var b := a.state.building_on(pid)
	if b.is_empty():
		return
	var bid := int(b.id)
	var eid := int(b.enterprise_id)
	var works := {"kind":"building","id":bid,"level":2}
	var hq := {"kind":"hq","epoch":a.state.plot_state(pid).epoch,"id":pid,"level":2,"hq_kind":"warehouse"}
	a.state.plot_state(pid).level = 3
	a.state.plot_state(pid).services.warehouse = {"level":1,"slot":0,"upgrade_left":23,"upgrade_to":2}
	b.upgrade_to = 2
	for minutes: int in [15,23,60]:
		b.upgrade_left = minutes
		var estimate := quote(works)
		check(estimate.get("price") == ceili(minutes/5.0) and estimate.get("gain_ms") == minutes*60000, "barème · %d min" % minutes)
	var time := a.state.tick
	var lagged := LocalAuthority.boost_simulator(rs, a.state, a.tick_milliseconds)
	check(lagged.project_boost(works, "short", a.tick_milliseconds, []).get("error") == "quote_changed", "tick naturel déjà dû, devis suspendu")
	var partial := quote(works, "short")
	check(partial.price == 3 and not partial.finished and partial.after_ms == 45*60000, "devis partiel")
	var partial_cmd := GameCommand.make("AccelerateTask", partial)
	var tokens := a.state.empire_tokens
	check(a.submit(partial_cmd).accepted, "accélérer les travaux")
	check(a.state.tick == time and a.state.building_by_id(bid).upgrade_left == 45 and a.state.service(pid,"warehouse").upgrade_left == 23, "horloge et deuxième chantier intacts")
	check(a.submit(partial_cmd).replayed and a.state.empire_tokens == tokens-3, "double accélération ignorée")
	var finish := GameCommand.make("AccelerateTask", quote(works))
	var res := a.submit(finish)
	check(res.accepted and a.state.building_by_id(bid).level == 2 and res.events.any(func(e:GameEvent)->bool: return e.type == "BuildingUpgraded"), "fin normale du chantier")
	var after := a.state.empire_tokens
	check(a.submit(GameCommand.make("AccelerateTask", finish.payload)).reason_code == "task_gone" and a.state.empire_tokens == after, "tâche terminée avant confirmation")
	check(a.submit(GameCommand.make("AccelerateTask", quote(hq))).accepted and a.state.service_level(pid,"warehouse") == 2, "fin du chantier du siège")
	check(a.submit(GameCommand.make("AssignEmployee", {"employee_id":1000000,"building_id":bid})).accepted, "équipe de production")
	b = a.state.building_by_id(bid)
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	a.tick_milliseconds = 150000
	var order := {"parcel_id":pid, "recipe":0, "line":0, "count":120}
	check(a.submit(GameCommand.make("StartProduction", order)).accepted, "lancer 120 blés")
	var line: Dictionary = b.lines[0]
	if line.queue.is_empty():
		return
	var target := {"kind":"production","id":bid,"line":0,"task_id":line.queue[0].task_id}
	var natural := LocalAuthority.boost_simulator(rs, a.state, a.tick_milliseconds)
	var nb := natural.state.building_by_id(bid)
	var unit := ProductionRules.unit_work(ProductionRules.recipe_at(rs,b,0))
	line.acc = unit/2
	nb.lines[0].acc = line.acc
	var full := quote(target)
	check(full.units == 120 and full.finished, "devis de la commande déjà commencée")
	var room := StockRules.room(rs,a.state,eid,"wheat")
	StockRules.deposit(a.state,eid,"wheat",room,pid)
	check(quote(target).get("error") == "warehouse_full", "entrepôt plein")
	check(a.submit(GameCommand.make("AccelerateTask",full)).reason_code == "warehouse_full", "aucun débit si bloqué")
	StockRules.take(a.state, "wheat", 2, eid, pid)
	var limited := quote(target)
	check(limited.get("units") == 2 and limited.limited and limited.price < full.price, "gain limité à la place disponible")
	check(a.submit(GameCommand.make("AccelerateTask", full)).reason_code == "quote_changed", "nouvel accord pour le gain réduit")
	var before := a.state.stock("wheat")
	var balance := a.state.empire_tokens
	check(a.submit(GameCommand.make("AccelerateTask", limited)).accepted, "achat de deux livraisons")
	check(a.state.stock("wheat") == before+2 and a.state.empire_tokens == balance-int(limited.price), "seules les livraisons utilisables sont facturées")
	StockRules.set_total(rs, a.state, "wheat", 2)
	var remaining := quote(target)
	var saved_cmd := GameCommand.make("AccelerateTask",remaining)
	check(a.submit(saved_cmd).accepted and a.state.building_by_id(bid).lines[0].queue.is_empty(), "livraison des 118 unités restantes")
	var progress := {"batches":[],"orders_done":[],"cycles":0}
	for hour in 100:
		if nb.lines[0].queue.is_empty():
			break
		natural._tick_line(nb,0,progress)
	check(a.state.energy_pool == natural.state.energy_pool and a.state.stock("wheat") == natural.state.stock("wheat") and a.state.building_by_id(bid).cycles == nb.cycles, "énergie, cycles et sorties identiques à la progression normale")
	check(a.state.tick == time, "horloge mondiale inchangée")
	var restored := LocalAuthority.new()
	restored.setup(rs, 2026, a.save_path, world)
	check(restored.submit(saved_cmd).replayed and restored.state.stock("wheat") == 120, "livraison persistante et unique")
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	check(a.submit(GameCommand.make("StartProduction", order)).accepted and quote(target).get("error") == "task_gone", "nouvelle commande de même recette protégée")
	a.submit(GameCommand.make("RemoveOrder", {"parcel_id":pid,"line":0,"index":0}))
	# Même ligne équipée, avec une recette de transformation nécessitant de la farine.
	b = a.state.building_by_id(bid)
	b.type = "bakery"
	order.count = 12
	check(a.submit(GameCommand.make("StartProduction", order)).accepted, "commande de pain en attente des intrants")
	target.task_id = b.lines[0].queue[0].task_id
	check(quote(target).get("error") == "missing_inputs", "intrants manquants")
	StockRules.deposit(a.state,eid,"flour",100)
	a.state.energy_pool = 0
	check(not quote(target).has("error"), "énergie prise au lancement : la réserve vide n'arrête plus la commande")
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	a._try_start(b,0)
	var recipe := ProductionRules.recipe_at(rs,b,0)
	b.lines[0].acc = ProductionRules.unit_work(recipe)/2
	var reference := LocalAuthority.boost_simulator(rs,a.state,a.tick_milliseconds)
	var bakery := reference.state.building_by_id(bid)
	var normal := {"batches":[],"orders_done":[],"cycles":0}
	for hour in 100:
		if bakery.lines[0].queue.is_empty():
			break
		reference._tick_line(bakery,0,normal)
	check(bakery.lines[0].queue.is_empty(), "la commande de référence a été livrée")
	check(a.submit(GameCommand.make("AccelerateTask",quote(target))).accepted, "terminer la transformation")
	check(a.state.stock("flour") == reference.state.stock("flour") and a.state.stock("bread") == reference.state.stock("bread") and a.state.energy_pool == reference.state.energy_pool, "transformation et frais déjà prélevés identiques au cycle normal")
