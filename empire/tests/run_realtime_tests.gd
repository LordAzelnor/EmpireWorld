extends SceneTree
## Horloge contrôlée. Les quantités, réservations, paies et règles restent celles du jeu.
const H := GameTime.HOUR_MS
const M := GameTime.MINUTE_MS

class Neutral extends LocalAuthority:
	func production_mult(_b: Dictionary, _li: int) -> int:
		return 1000

	func _npc_buyers() -> void:
		pass # Observer l'expiration sans acheteur.

var rs := Ruleset.load_from_dir()
var checks := 0
var failures := 0
var world: Dictionary
var pid := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("ÉCHEC : ", label)


func farm(work_minutes := 0) -> Neutral:
	var a := Neutral.new()
	a.setup(rs, 2026, "", world)
	check(a.submit(GameCommand.make("FoundSociety", {"name":"Méridien", "family":"agriculture"})).accepted, "société")
	for p: Dictionary in world.parcels:
		if p.family == "agriculture" and p.rarity == "H" and AcquisitionRules.check(rs, a.state, p).ok:
			pid = int(p.id)
			check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id":pid,"price_cents":rs.purchase_price(p,0)})).accepted, "acquisition")
			break
	a.state.tick = 14
	a.state.phase_ms = 7 * M
	rs.world.work_minutes = {"field_wheat":{"1":work_minutes}}
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id":pid,"building_id":"field_wheat"})).accepted, "construction")
	if work_minutes == 0:
		check(a.submit(GameCommand.make("AssignEmployee", {"employee_id":1000000, "building_id":a.state.building_on(pid).id})).accepted, "embauche")
	return a


func harvest(minutes: int) -> Neutral:
	var a := farm()
	var raw: Dictionary = rs.recipes_of(rs.building("field_wheat"))[0]
	if minutes:
		raw.cycle_minutes = minutes
	else:
		raw.erase("cycle_minutes")
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id":pid, "line":0, "recipe":0, "count":100})).accepted, "lancement")
	return a


func restore(a: Neutral) -> Neutral:
	var copy := Neutral.new()
	copy.setup(rs,2026,"",world)
	copy.state = HoldingCodec.from_rows(JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(1,a.state))))
	copy.restore_holding()
	return copy


func production() -> void:
	var a := harvest(10)
	var offline := restore(a)
	check(a.line_delay(a.state.building_on(pid),0)==6000, "première unité de 100 en six secondes")
	a.advance_ms(221111)
	a = restore(a)
	a.advance_ms(10 * M - 221112)
	check(a.state.stock("wheat")==99, "juste avant 14 h 17")
	a.advance_ms(1)
	check(a.state.stock("wheat")==100 and GameTime.elapsed(a.state)==14*H+17*M, "à 14 h 17 exactement")
	offline.state.society.last_seen = 100000.0
	offline.apply_offline(100600.0)
	check(offline.state.stock("wheat")==100 and a.state.energy_pool == offline.state.energy_pool, "absence courte et énergie")
	offline.apply_offline(100600.0)
	check(offline.state.stock("wheat")==100, "retour sans doublon")
	a = harvest(0)
	offline = restore(a)
	a.advance_ms(4*H-1)
	check(a.state.stock("wheat")==99, "catalogue inchangé juste avant quatre heures")
	a.advance_ms(1)
	offline.advance_ms(4*H)
	check(a.state.stock("wheat")==100 and a.state.energy_pool==offline.state.energy_pool, "lot de quatre heures")
	var raw: Dictionary = rs.recipes_of(rs.building("field_wheat"))[0]
	var cost := rs.energy_cycle_cost("agriculture",raw)
	raw.cycle_minutes = 10
	check(cost==rs.energy_cycle_cost("agriculture",raw), "coût indépendant de la cadence")
	raw.erase("cycle_minutes")


func grouped_events() -> void:
	var a := harvest(10)
	var b := a.state.building_on(pid)
	# Deux lignes identiques arrivent à échéance simultanément.
	b.lines.append(b.lines[0].duplicate(true))
	var batches := []
	var completed := []
	a.event_emitted.connect(func(event: GameEvent) -> void:
		if event.type == "ProductionDone":
			batches.append(event.payload.batches)
		if event.type == "ProductionOrderDone":
			completed.append(event.payload.units))
	a.advance_ms(10*M)
	check(batches.size()==1 and batches[0].size()==2,"un lot de notifications avec deux lignes")
	check(batches[0][0].units==100 and batches[0][1].units==100 and a.state.stock("wheat")==200, "unités agrégées conformes au stock")
	a.advance_ms(H)
	check(completed==[100,100] and batches.size()==1, "une seule fin de commande par ligne")


func construction() -> void:
	var a := farm(10)
	var b := a.state.building_on(pid)
	check(b.level==0 and GameTime.work_left(b)==10*M, "chantier configurable")
	var target := {"kind":"building","id":int(b.id),"level":1}
	a.state.empire_tokens = 5000
	var quote := LocalAuthority.boost_simulator(rs,a.state,H).project_boost(target,"finish",a.state.phase_ms,[])
	check(quote.get("price")==2 and quote.get("remaining_ms")==10*M and a.state.empire_tokens==5000, "devis court")
	rs.world.work_minutes.field_wheat["1"] = 100
	a.state.phase_ms = H-1
	a.advance_ms(1)
	check(GameTime.work_left(b)==10*M-1 and b.level==0, "pas de crédit à l'heure ronde ni de conversion lors d'une publication")
	a = restore(a)
	a.advance_ms(10*M-1)
	check(a.state.building_on(pid).level==1, "chantier terminé après redémarrage")
	b = a.state.building_on(pid)
	b.upgrade_to = 2
	GameTime.begin_work(b,240)
	target.level = 2
	quote = LocalAuthority.boost_simulator(rs,a.state,H).project_boost(target,"finish",a.state.phase_ms,[])
	check(quote.get("price")==48 and quote.get("remaining_ms")==4*H, "devis long")
	check(a.submit(GameCommand.make("AccelerateTask",quote)).accepted and a.state.empire_tokens==4952 and a.state.building_on(pid).level==2,"débit conforme au devis")


func training() -> void:
	var a := farm()
	rs.world.training_minutes = 10
	var old := int(a.state.employee(1000000).skills.agriculture)
	check(a.submit(GameCommand.make("TrainEmployee", {"employee_id":1000000,"skill":"agriculture"})).accepted, "formation sous-horaire")
	a.advance_ms(10*M-1)
	a = restore(a)
	check(int(a.state.employee(1000000).skills.agriculture)==old and EmployeeRules.is_training(a.state.employee(1000000)), "formation en cours après reprise")
	a.advance_ms(1)
	check(int(a.state.employee(1000000).skills.agriculture)==old+1 and not EmployeeRules.is_training(a.state.employee(1000000)), "formation de dix minutes")
	rs.world.erase("training_minutes")


func old_save() -> void:
	var a := harvest(0)
	var path := "user://realtime-" + GameCommand.new_id() + ".json"
	var old := a.state.to_dict()
	old.erase("phase_ms")
	var writer := FileAccess.open(path,FileAccess.WRITE)
	writer.store_string(JSON.stringify({"version":6,"world_seed":2026,"state":old}))
	writer.close()
	var previous := FileAccess.get_sha256(path)
	for i in 2:
		a = Neutral.new()
		a.setup(rs,2026,path,world)
		check(a.load_error=="" and a.line_delay(a.state.building_on(pid),0)==150000,"première échéance de la sauvegarde ×24, reprise %d" % i)
	check(FileAccess.get_sha256(path+".pre-ew066")==previous,"sauvegarde de restauration intacte")
	a.advance_ms(150000-1)
	check(a.state.stock("wheat")==0, "avant l’ancienne échéance")
	a.advance_ms(1)
	check(a.state.stock("wheat")==25, "premier cycle historique, sans crédit anticipé")


func calendar() -> void:
	var a := farm()
	a.state.tick = 23
	a.state.phase_ms = 0
	a.state.energy_pool = 0
	var hourly := EnergyRules.total_regen_milli(rs, a.state)
	a.advance_ms(H-1)
	check(a.state.energy_pool == 0, "versement naturel différé jusqu’à la borne horaire")
	var pay := int(EmployeeRules.payroll(rs,a.state).total)
	var before := a.state.cash()
	a.advance_ms(1)
	check(a.state.tick==24 and a.state.phase_ms==0 and a.state.cash()==before-pay,"paie à minuit")
	check(a.state.energy_pool==hourly,"régénération unique au taux avant minuit")
	a.advance_ms(7*M)
	check(a.state.cash()==before-pay,"aucun second salaire")
	check(a.submit(GameCommand.make("ClaimDaily",{"date":"2026-12-01"})).accepted,"récompense")
	check(not a.submit(GameCommand.make("ClaimDaily",{"date":"2026-12-01"})).accepted,"récompense unique")
	var daily := a._new_deal("buyer","Rive","wheat",1,40,"proposed","sim","daily")
	var weekly := a._new_deal("buyer","Vallée","wheat",1,40,"proposed","sim","weekly")
	check(a._activate_deal(daily)=="" and a._activate_deal(weekly)=="" and a.state.stock("wheat")>=2, "premières livraisons immédiates")
	check(a._list_product({"product":"wheat","qty":1,"unit_cents":60}).accepted, "annonce")
	a.advance_ms(24*H-1)
	check(daily.delivered==1, "avant 24 h")
	a.advance_ms(1)
	check(daily.delivered==2 and weekly.delivered==1,"24 h")
	a.advance_ms(48*H-1)
	check(a.state.player_listing_count()==1, "avant 72 h")
	a.advance_ms(1)
	check(a.state.player_listing_count()==0, "72 h")
	a.advance_ms(96*H-1)
	check(weekly.delivered==1,"avant sept jours")
	a.advance_ms(1)
	check(weekly.delivered==2 and daily.delivered==8, "sept jours")


func _initialize() -> void:
	world = WorldGenerator.generate(rs,2026,4200)
	check(rs.time_scale()==1 and GameTime.tick_real_seconds(rs.time_scale())==3600.0, "une heure réelle")
	production()
	grouped_events()
	construction()
	training()
	old_save()
	calendar()
	print("EW066 temps · %d vérifications · %d échec(s)" % [checks, failures])
	quit(1 if failures else 0)
