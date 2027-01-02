extends SceneTree
## EW-071, données locales éphémères. Aucun compte ni monde distant.
const D := preload("res://empire/core/game/demolition.gd")
const Works := preload("res://empire/core/game/work_materials.gd")
const Exchange := preload("res://empire/server/parcel_exchange.gd")
const PID := 46
var rs := Ruleset.load_from_dir()
var world := {}
var count := 0
var failures := 0
var base := "user://ew071-" + GameCommand.new_id()


func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
		printerr("ÉCHEC · ", label)


func _initialize() -> void:
	var p: Dictionary
	for parcel: Dictionary in ParcelAtlas.world(2026).parcels:
		if int(parcel.id) == PID:
			p = parcel
	world = {"parcels":[p]}
	_activity()
	_services()
	_energy_loss()
	_refusals()
	_history()
	_sale()
	_loops()
	_replacements()
	print("EW-071 · %d vérifications · %d échecs" % [count, failures])
	quit(int(failures != 0))


func action(a: LocalAuthority, type: String, data: Dictionary) -> CommandResult:
	var result := a.submit(GameCommand.make(type, data))
	check(result.accepted, type + " · " + result.reason_code + " · " + result.detail)
	return result


func setup(plot := true) -> LocalAuthority:
	var a := LocalAuthority.new()
	a.setup(rs, 2026, "", world)
	action(a, "FoundSociety", {"name":"Recette", "family":"agriculture"})
	a.state.society.level = 25
	a.state.society.cash = 100000000
	if plot:
		action(a, "AcquireParcel", {"parcel_id":PID, "price_cents":rs.purchase_price(a._parcels[PID],0)})
		a.state.plot_state(PID).level = 7
	return a


func work(a: LocalAuthority, kind: String, slot := 0, service := false, target := 1) -> void:
	var type := "UpgradeHq" if service else ("BuildBuilding" if target == 1 else "UpgradeBuilding")
	var data := {"action":type, "parcel_id":PID, "slot":slot, "kind":kind,
		"building_id":kind if target == 1 else a.state.building_on(PID,slot).get("id",0)}
	var q := Works.quote(rs,a.state,data,[])
	check(q.reason == "" and q.blocked == "", "devis de travaux " + str(q))
	data.merge({"epoch":q.epoch, "work_quote":q.stamp, "target":q.target, "cost":q.cost})
	action(a,type,data)


func finish(a: LocalAuthority, task: Dictionary, kind := "") -> void:
	check(int(task.upgrade_to) > 0, "chantier en cours")
	var elapsed := GameTime.work_left(task)
	if kind != "":
		a._advance_local_work(task, PID, kind, elapsed)
	else:
		a._advance_works(task, int(task.id), elapsed)


func command(q: Dictionary) -> GameCommand:
	return GameCommand.make("DemolishBuilding", D.confirmation(q))


func quote(a: LocalAuthority, slot := 0, service := false) -> Dictionary:
	return D.quote(rs, a.state, PID, slot, service)


func refuse(a: LocalAuthority, cmd: GameCommand, reason: String) -> void:
	var before := JSON.stringify(a.snapshot())
	var result := a.submit(cmd)
	check(not result.accepted and result.reason_code == reason, "%s attendu, reçu %s" % [reason,result.reason_code])
	check(before == JSON.stringify(a.snapshot()), "aucune écriture · " + reason)


func _activity() -> void:
	var a := setup()
	var st := a.state
	work(a, "field_wheat")
	work(a, "field_wheat", 1)
	var b := st.building_on(PID, 0)
	var other := st.building_on(PID, 1)
	var manager := EmployeeRules.starter(rs, "agriculture", 1000001, "Laure")
	manager.merge({"role":"manager","enterprise":st.company_id(),"rarity":"A"},true)
	st.employees.append(manager)
	var before := st.cash()
	work(a,"field_wheat",0,false,2)
	check(quote(a).reason == "upgrading", "chantier protégé")
	var net := before - st.cash()
	check(net < rs.upgrade_cost_cents(rs.building("field_wheat"),2), "remise manager effective")
	finish(a,b)
	st.energy_pool = 0
	StockRules.deposit(st, st.company_id(), "wheat", 22, PID)
	action(a,"AssignEmployee",{"employee_id":1000000,"building_id":b.id})
	var trainee := EmployeeRules.starter(rs,"agriculture",1000002,"Louis")
	trainee.training = {"assigned":b.id,"line":0,"start":1,"end":10,"from":1,"to":2,"skill":"agriculture"}
	st.employees.append(trainee)
	other.lines[0].queue.append(a._new_order(0, 3))
	var snapshot := JSON.stringify(a.snapshot())
	var q := quote(a)
	check(q.reason == "" and q.employees.size() == 2, "autre exemplaire en attente, deux affectations sur la cible")
	check(snapshot == JSON.stringify(a.snapshot()), "consulter et refermer sans aucune mutation")
	check(q.percent == 50 and q.upgrades == net and q.refund == (150000+net)/2, "somme nette et remise")
	var cmd := command(q)
	rs.world.demolition_percent = 15
	refuse(a,command(q),"quote_changed")
	rs.world.demolition_percent = 50
	rs.demolition_revision += 1
	refuse(a,command(q),"quote_changed")
	q = quote(a)
	cmd = command(q)
	var fake := command(q)
	fake.payload.refund = 12345678
	refuse(a, fake, "quote_changed")
	var previous := st.cash()
	a.save_path = base + "/inexistant/partie.json"
	refuse(a,cmd,"save_failed")
	a.save_path = base + ".json"
	var xp := int(st.society.xp)
	var old_team := st.employees.duplicate(true)
	check(a.submit(cmd).accepted, "réessai après échec disque")
	check(st.cash() == q.balance and st.cash() == previous+q.refund, "solde du devis exact")
	check(st.building_on(PID,0).is_empty() and st.building_on(PID,1) == other and not other.lines[0].queue.is_empty(), "seul le site visé est vidé")
	check(st.employees[0].assigned == 0 and st.employees[2].training.assigned == 0 and st.employees[2].training.to == 2 and st.employees[1] == manager, "retour de formation et manager conservés")
	check(st.employees[0].skills == old_team[0].skills and st.stock("wheat") == 22 and st.plot_level(PID) == 7, "talents, stocks et parcelle")
	var tx: Dictionary = st.cash_entries.back()
	check(tx.reason == D.REASON and tx.net == q.refund and tx.details.level == 2 and tx.details.parcel_id == PID and tx.source == q.name, "journal au centime")
	check(a.submit(cmd).replayed and st.cash() == q.balance, "double clic")
	refuse(a,GameCommand.make("BuildBuilding",{"parcel_id":PID,"slot":0,"building_id":"orchard"}),"quote_changed")
	work(a,"orchard")
	check(st.building_on(PID,0).type == "orchard" and int(st.building_on(PID,0).level) == 1 and int(st.society.xp) == xp, "autre activité niveau initial sans second gain")
	var loaded := LocalAuthority.new()
	loaded.setup(rs,2026,a.save_path,world)
	var after := loaded.state.cash()
	check(loaded.load_error.is_empty() and loaded.submit(cmd).replayed and loaded.state.cash() == after and loaded.state.building_on(PID,0).type == "orchard", "reprise persistante sans atteindre le remplaçant")
	check(loaded.state.cash_entries.filter(func(e): return e.reason == D.REASON).size() == 1,"journal unique après redémarrage")
	refuse(loaded,command(q),"quote_changed")


func _services() -> void:
	var a := setup()
	var st := a.state
	work(a,"field_wheat")
	work(a,"warehouse",0,true)
	check(quote(a,0,true).reason == "upgrading","chantier de service bloqué")
	finish(a,st.service(PID,"warehouse"),"warehouse")
	work(a,"warehouse",0,true,2)
	finish(a,st.service(PID,"warehouse"),"warehouse")
	var q := quote(a,0,true)
	check(q.construction == 300000 and q.upgrades == 450000, "installation et seconde dépense du service")
	StockRules.deposit(st,st.company_id(),"wheat",995,PID)
	st.listings.append({"seller":"player","kind":"product","qty":9,"src":[{"qty":9}]})
	st.buildings[0].lines[0].taken = [{"qty":7}]
	st.buildings[0].lines[0].sale = {"left":2,"src":[{"qty":2}]}
	check("13 unité" in quote(a,0,true).message, "stock et retours sans double compte")
	refuse(a,command(q),"warehouse_full")
	st.listings.pop_back()
	st.buildings[0].lines[0].erase("taken")
	st.buildings[0].lines[0].erase("sale")
	st.society.deals = [{"status":"active","role":"buyer","id":9,"qty":12}]
	refuse(a,command(q),"contract_blocked")
	st.society.deals.clear()
	var cmd := command(q)
	check(a.submit(cmd).accepted and st.service(PID,"warehouse").is_empty() and st.stock("wheat") == 995, "l’activité sur la même dalle logique demeure")
	work(a,"warehouse",0,true)
	finish(a,st.service(PID,"warehouse"),"warehouse")
	work(a,"warehouse",0,true,2)
	finish(a,st.service(PID,"warehouse"),"warehouse")
	check(quote(a,0,true).instance != q.instance, "identité distincte à type et niveau identiques")
	check(a.submit(cmd).replayed and st.service_level(PID,"warehouse") == 2, "rejeu réseau du service")
	refuse(a,command(q),"quote_changed")
	for pair in [["management",1],["logistics",2]]:
		var kind: String = pair[0]
		work(a,kind,pair[1],true)
		finish(a,st.service(PID,kind),kind)
		var prev := EnergyRules.total_regen_milli(rs,st)
		var offer := quote(a,pair[1],true)
		check(offer.effects.size() >= 4,"bonus chiffrés " + kind)
		check(a.submit(command(offer)).accepted and st.service_level(PID,kind)==0, "retrait " + kind)
		if kind == "logistics":
			check(EnergyRules.total_regen_milli(rs,st) < prev, "recharge recalculée")
		else:
			check(st.plot_bonus(rs, PID, kind,"production_permille_per_level") == 0, "bonus gestion retiré")


func _energy_loss() -> void:
	var a := setup()
	var st := a.state
	work(a, "field_wheat")
	var single := EnergyRules.total_cap_milli(rs, st)
	var last := quote(a)
	check(last.reason == "" and last.energy_lost_milli == single, "dernier bâtiment démolissable à pleine charge")
	st.energy_pool = 1
	refuse(a, command(last), "quote_changed")
	last = quote(a)
	check(EnergyRules.exact_amount(last.energy_lost_milli) == "0,001", "perte au millième")
	var before := st.cash()
	a.save_path = base + "/inexistant/perte.json"
	refuse(a, command(last), "save_failed")
	a.save_path = base + "-perte.json"
	var cmd := command(last)
	check(a.submit(cmd).accepted, "démolition vers un plafond nul")
	check(st.energy_pool == 0 and st.energy_ready and st.buildings.is_empty(), "solde nul après le dernier bâtiment")
	check(st.cash() == before + last.refund and st.cash_entries.back().details.energy_lost_milli == 1, "Ducats seuls et perte au reçu")
	var loaded := LocalAuthority.new()
	loaded.setup(rs, 2026, a.save_path, world)
	check(loaded.load_error.is_empty() and loaded.submit(cmd).replayed and loaded.state.energy_pool == 0, "redémarrage sans restitution")
	work(loaded, "orchard")
	check(loaded.state.energy_pool == 0, "reconstruction à vide sans énergie gratuite")
	work(loaded, "field_wheat", 1)
	st = loaded.state
	st.energy_pool = single + 12345
	var partial := quote(loaded)
	check(partial.energy_lost_milli == 12345 and EnergyRules.exact_amount(partial.energy_lost_milli) == "12,345", "surplus de deux bâtiments")
	st.energy_pool += 1
	refuse(loaded, command(partial), "quote_changed")
	var fresh := quote(loaded)
	check(fresh.refund == partial.refund and fresh.energy_lost_milli == 12346, "aucune conversion en Ducats")
	check(loaded.submit(command(fresh)).accepted and st.energy_pool == single, "seul le surplus disparaît")
	work(loaded, "field_wheat")
	st.energy_pool = single - 1
	var low := quote(loaded)
	check(not low.has("energy_lost_milli") and loaded.submit(command(low)).accepted and st.energy_pool == single - 1, "aucun prélèvement sous le plafond")


func _refusals() -> void:
	var a := setup()
	var st := a.state
	work(a,"field_wheat")
	st.energy_pool = 0
	var q := quote(a)
	check(D.quote(rs,st,570,0,false).reason == "parcel_not_owned", "étranger")
	check(quote(a,-1).reason == "bad_spot" and quote(a,0,true).reason == "no_building", "aucun élément fixe")
	st.society.parcel_sales = {str(PID):{"status":"open"}}
	refuse(a,command(q),"parcel_for_sale")
	st.society.erase("parcel_sales")
	var line: Dictionary = st.buildings[0].lines[0]
	for pair in [["running",true,"production_active"],["queue",[a._new_order(0,2)],"production_active"],["sale",{"left":1},"sale_active"],["e_paid",3,"resources_reserved"]]:
		var old := line.duplicate(true)
		line[pair[0]]=pair[1]
		refuse(a,command(q),pair[2])
		line.clear()
		line.merge(old)
	for key in ["stamp","epoch","level","instance","confirmed"]:
		var altered := command(q)
		altered.payload.erase(key)
		refuse(a, altered, "quote_changed")
	st.employees[0].assigned = st.buildings[0].id
	refuse(a, command(q), "quote_changed")
	st.employees[0].assigned = 0
	st.society.deals = [{"status":"active","role":"seller","id":21,"qty":5,"product":"wheat"}]
	refuse(a,command(q),"contract_blocked")


func _history() -> void:
	var a := setup()
	work(a,"field_wheat")
	work(a,"field_wheat",0,false,2)
	finish(a,a.state.buildings[0])
	a.state.energy_pool = 0
	var raw := a.snapshot()
	raw.erase("investment_schema")
	raw.buildings[0].erase("investment")
	raw.shop_receipts.clear()
	raw.cash_entries = raw.cash_entries.filter(func(tx): return tx.reason != "Amélioration")
	var path := base + "-ancien.json"
	var f := FileAccess.open(path,FileAccess.WRITE)
	f.store_string(JSON.stringify({"version":6,"world_seed":2026,"state":raw}))
	f.close()
	a.setup(rs,2026,path,world)
	var q := quote(a)
	check(FileAccess.file_exists(path+".pre-ew071") and a.load_error == "", "copie de sécurité avant migration")
	check(q.estimated == 15300 and q.construction == 150000 and q.unknown == 0, "justificatif puis tarif plancher sur le seul niveau absent")
	rs.factors.upgrade = 350
	a.setup(rs,2026,path,world)
	check(quote(a) == q,"seconde lecture et hausse tarifaire sans réévaluation")
	rs.factors.erase("upgrade")
	raw.buildings[0].free_levels=[1]
	var st := GameState.from_dict(raw)
	check(D.quote(rs,st,PID,0,false).construction == 0, "niveau offert jamais valorisé")
	st.buildings[0].investment.levels.erase("2")
	var missing := D.quote(rs,st,PID,0,false)
	check(missing.refund == 0 and missing.unknown == 1, "niveau sans référence identifié")
	var legacy := raw.duplicate(true)
	legacy.erase("cash_entries")
	legacy.buildings[0].erase("free_levels")
	legacy.shop_receipts = {"r":{"effects":[{"type":"BuildingBuilt","payload":{"cost":1000001,"building":{"id":1}}},{"type":"UpgradeStarted","payload":{"cost":400001,"level":2,"building_id":1}}]}}
	var exact := D.quote(rs,GameState.from_dict(legacy),PID,0,false)
	check(exact.refund == 700001 and exact.estimated == 0, "un seul arrondi inférieur sur les deux débits impairs")


func _sale() -> void:
	var seller := setup()
	var buyer := setup(false)
	work(seller,"field_wheat")
	work(seller,"management",1,true)
	finish(seller,seller.state.service(PID,"management"),"management")
	seller.state.energy_pool = 0
	var q := quote(seller)
	var service := quote(seller,1,true)
	buyer.state.next_building_id = 101
	var sale := {"id":"42-1","pid":PID,"bid":91234567,"lot":Exchange.Rules.lot(seller.state,PID)}
	Exchange.transfer(rs,seller.state,buyer,sale)
	check(quote(buyer).refund == q.refund and quote(buyer,1,true).refund == service.refund, "enchère sans surévaluation")
	check(quote(buyer).instance != q.instance and quote(buyer,1,true).instance != service.instance, "nouveau titre, nouvelles identités")
	check(buyer.submit(command(quote(buyer))).accepted and buyer.submit(command(quote(buyer,1,true))).accepted, "démolition après transfert")
	action(buyer,"CedeParcel",{"parcel_id":PID,"price_cents":rs.parcel_price_cents("H")})
	check(not buyer.state.owners.has(PID),"cession distincte du terrain redevenu nu")


func _loops() -> void:
	var a := setup()
	rs.missions.append({"objective":"BuildBuilding","id":"test071","qty":20})
	var starting := a.state.cash()
	rs.world.demolition_percent = 100
	var xp := 0
	for i in 3:
		work(a,"field_wheat")
		if i == 0:
			xp = int(a.state.society.xp)
			a.state.energy_pool = 0
		var q := quote(a)
		check(q.percent == 100 and a.submit(command(q)).accepted, "remboursement intégral sans recharge")
		check(a.state.cash() == starting and a.state.energy_pool == 0 and int(a.state.society.xp) == xp, "ni monnaie ni énergie ni XP créées")
	check(int(a.state.society.mission_progress.test071.count) == 1,"mission de construction non répétable sur le même site")
	rs.world.demolition_percent = 0
	work(a,"orchard")
	var before := a.state.cash()
	check(a.submit(command(quote(a))).accepted and a.state.cash() == before and a.state.cash_entries.back().net == 0, "reçu même au taux nul")
	rs.missions.pop_back()
	rs.world.demolition_percent = 50


func _replacements() -> void:
	var a := setup()
	var st := a.state
	work(a, "orchard")
	work(a, "field_wheat", 1)
	work(a, "orchard", 0, false, 2)
	finish(a, st.building_on(PID, 0))
	var former := st.building_on(PID, 0)
	action(a, "AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":former.id})
	st.energy_pool = EnergyRules.total_cap_milli(rs, st)
	st.solar_pool = 157000
	StockRules.deposit(st, st.company_id(), "wheat", 21, PID)
	st.society.cash = 100
	var original := JSON.stringify(a.snapshot())
	var q := D.quote(rs, st, PID, 0, false, null, "field_wheat")
	check(original == JSON.stringify(a.snapshot()), "D03 devis sans débit ni mutation")
	check(q.reason == "" and q.refund == 242000 and q.net == 92000 and q.balance == 92100, "D01 remboursement, chantier et solde net " + str(q))
	check(q.energy_lost_milli == 140000 and q.solar_lost_milli == 57000 and q.final_capacity_milli == 200000, "D02 perte intermédiaire et nouvelle capacité chiffrées")
	st.energy_pool -= 1
	refuse(a, command(q), "quote_changed")
	st.energy_pool += 1
	var cmd := command(q)
	st.building_on(PID, 0).investment.instance = "concurrent"
	refuse(a, cmd, "quote_changed")
	st.building_on(PID, 0).investment.instance = q.instance
	cmd = command(q)
	st.building_on(PID, 0).lines[0].queue.append(a._new_order(0, 3))
	refuse(a, cmd, "production_active")
	st.building_on(PID, 0).lines[0].queue.clear()
	cmd = command(q)
	rs.work_materials["field_wheat:1"] = [{"product":"wheat","qty":22}]
	refuse(a, cmd, "materials_missing")
	rs.work_materials["field_wheat:1"][0].qty = 8
	refuse(a, command(q), "quote_changed")
	q = D.quote(rs, st, PID, 0, false, null, "field_wheat")
	cmd = command(q)
	a.save_path = base + "/inexistant/remplacement.json"
	refuse(a, cmd, "save_failed")
	a.save_path = base + "-remplacement.json"
	var seq := st.cash_entries.size()
	var xp := int(st.society.xp)
	check(a.submit(cmd).accepted, "D03 nouvelle tentative après échec disque")
	check(st.cash_entries.size() == seq+1 and st.cash_entries.back().net == 92000 and st.cash() == q.balance, "D01 écriture unique")
	check(st.energy_pool == 100000 and st.solar_pool == 100000 and st.stock("wheat") == 13, "D02 plafond et provenance après travaux")
	check(st.employees[0].assigned == 0 and st.building_on(PID, 0).type == "field_wheat" and st.building_on(PID, 0).level == 1, "D01 emplacement conservé et équipe libérée")
	check(int(st.society.xp) == xp and a.submit(cmd).replayed, "D03 rejeu local sans récompense")
	var back := LocalAuthority.new()
	back.setup(rs, 2026, a.save_path, world)
	check(back.submit(cmd).replayed and back.state.cash() == q.balance and back.state.energy_pool == 100000, "D03 redémarrage sans double effet")
	rs.work_materials.erase("field_wheat:1")
	check(D.quote(rs, st, PID, 0, false, null, "orchard").reason == "insufficient_funds", "D03 fonds insuffisants")
	st.plot_state(PID).level = 1
	check(D.quote(rs, st, PID, 1, false, null, "field_wheat").reason == "slot_locked", "D04 emplacement verrouillé")
	check(D.quote(rs, st, PID, 0, false, null, "warehouse").reason != "", "D04 catégorie incompatible")
	a = setup()
	st = a.state
	work(a, "warehouse", 0, true)
	finish(a, st.service(PID, "warehouse"), "warehouse")
	q = D.quote(rs, st, PID, 0, true, null, "management")
	check(q.reason == "" and a.submit(command(q)).accepted and st.service(PID, "warehouse").is_empty(), "D01 remplacement de service")
	check(st.service(PID, "management").upgrade_to == 1 and st.service(PID, "management").slot == 0, "D01 nouveau chantier de service")
	a = setup()
	st = a.state
	work(a, "orchard")
	work(a, "field_wheat", 1)
	work(a, "orchard", 2)
	st.energy_pool = 31000
	st.solar_pool = 12000
	st.natural_remainder = 2473
	st.solar_remainder = 829
	q = D.quote(rs, st, PID, 0, false, null, EnergyRules.PLANT)
	check(q.reason == "" and q.work.cost == 320000 and q.solar_gain_milli == 12000 and q.final_capacity_milli == 300000, "D01 devis solaire sans emplacement libre")
	check(a.submit(command(q)).accepted and st.building_on(PID, 0).type == EnergyRules.PLANT, "D01 remplacement par une centrale")
	check([st.energy_pool, st.solar_pool, st.natural_remainder, st.solar_remainder] == [31000, 12000, 2473, 829], "D02 énergie et fractions conservées sans remplissage offert")
	check(D.quote(rs, st, PID, 1, false, null, EnergyRules.PLANT).reason == "solar_exists", "D04 pas de doublon solaire")
	print("EW-072 D01–D04 · solde net, écrêtage intermédiaire, échec disque, redémarrage et services")
