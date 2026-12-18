extends SceneTree

const Admin := preload("res://empire/server/admin_world.gd")
var checks := 0
var failures := 0
var rs := Ruleset.load_from_dir()
var host := WorldHost.new(rs,2026)


func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("EW-056 Échec · "+label)


func _initialize() -> void:
	catalogue()
	orders()
	unlocks()
	rewards()
	economy()
	communications()
	print("EW-056 · %d vérifications · %d échecs" % [checks,failures])
	quit(1 if failures>0 else 0)


func entry(key: String, data: Dictionary, category := "production", version := 1) -> Dictionary:
	return {"item":key,"value":data,"category":category,"version":version}


func bread(qty: int) -> Dictionary:
	return entry("bakery:bread",{"inputs":[{"product":"flour","qty":qty}],"qty":120,"hours":4})


func catalogue() -> void:
	var all := WorldContent.recipes(rs)
	check(all.size()==87 and rs.products.size()==82,"A23 catalogue canonique")
	check(WorldContent.dependencies(rs).get("error","")=="","A26 monde de référence productible")
	for n in [1,120,121]:
		var expected := (int(n)*80+119)/120
		var sim := WorldContent.simulation(rs,"bakery:bread",{"units":n},150000)
		check(sim.inputs[0].qty==expected and sim.cost==expected*rs.product_price_cents("flour"),"A25 besoins ×%d" % n)
		if n==120:
			check(sim.duration==4000 and sim.energy==52000,"A25 durée et énergie du lot entier")
	var resume := WorldContent.simulation(rs,"bakery:bread",{"units":1,"previous":120},150000)
	check(resume.inputs[0].qty==1,"A25 reprise")
	var preview := Admin.preview(host,{"entry":bread(90),"records":[bread(90)],"params":{"units":121,"stock":{"flour":45}}})
	check(preview.get("ok",false) and preview.after.inputs[0].missing==46 and preview.before.inputs[0].qty==81,"A24/25 brouillon isolé et stock simulé")
	check(WorldContent.recipes(rs)==all,"A24 aucune mutation")
	var fresh := Ruleset.load_from_dir()
	var loop := entry("field_wheat:wheat",{"inputs":[{"product":"bread","qty":1}],"hours":4,"qty":100})
	WorldContent.apply(fresh,[loop])
	var error: String=WorldContent.dependencies(fresh).get("error","")
	check(error.contains("Blé") and error.contains("Pain") and error.contains("Farine"),"A26 chemin du cycle")
	loop.item="corn_field:corn"
	var veg := entry("field_wheat:vegetables",{"inputs":[{"product":"corn","qty":1}],"hours":4,"qty":62})
	loop.value.inputs[0].product="vegetables"
	WorldContent.apply(fresh,[loop,veg])
	check(not WorldContent.dependencies(fresh).get("warnings",[]).is_empty(),"A26 boucle à source alternative")
	var variants := WorldContent.recipes(fresh)
	var count := 0
	for key: String in all:
		if all[key].out=="vegetables" and all[key]==variants[key]:
			count+=1
	check(count==2,"A23 les deux autres sources ne bougent pas")
	for bad in [0,-1,100001,0.25,1.0e20]:
		check(WorldContent.check_recipe(rs,"bakery:bread",{"hours":1,"qty":bad,"inputs":[]})!="","A26 quantité invalide")
	for materials in [[{"product":"bread","qty":1}],[{"product":"wheat","qty":1},{"product":"wheat","qty":2}]]:
		check(WorldContent.check_recipe(rs,"bakery:bread",{"hours":1,"qty":10,"inputs":materials})!="","A26 doublon ou auto-référence")
	var factors := WorldContent.economy(rs)
	factors.capital=1
	WorldContent.apply(fresh,[entry("world",factors,"economy")])
	check(WorldContent.dependencies(fresh).has("error"),"A26 capital initial insuffisant")
	factors.capital=rs.starting_cash()
	factors.duration=150
	factors.energy=200
	WorldContent.apply(fresh,[entry("world",factors,"economy")])
	var sim := WorldContent.simulation(fresh,"bakery:bread",{"units":120},150000)
	check(sim.energy==104000 and sim.duration==6000,"A25 coefficients de production")


func holding(hid: int, family: String) -> LocalAuthority:
	var a := host.ensure_holding(hid)
	check(a.submit(GameCommand.make("FoundSociety",{"name":"Atelier %d"%hid,"family":"agriculture"})).accepted,"Fondation")
	a.state.society.level=15
	for plot: Dictionary in host.world.parcels:
		if plot.family==family and plot.rarity=="H" and not host.owners_all.has(int(plot.id)):
			var q := AcquisitionRules.check(rs,a.state,plot)
			if not q.ok:
				continue
			var result := a.submit(GameCommand.make("AcquireParcel",{"parcel_id":plot.id,"price_cents":q.price}))
			check(result.accepted,"Achat "+result.reason_code)
			host._rebuild_owners()
			return a
	check(false,"Parcelle introuvable")
	return a


func owned(a: LocalAuthority) -> int:
	return int(a.state.owners.keys()[0])


func orders() -> void:
	var ids := [1,2]
	for hid in ids:
		var a := holding(hid,"agriculture")
		var pid := owned(a)
		var build := a.submit(GameCommand.make("BuildBuilding",{"parcel_id":pid,"building_id":"bakery"}))
		check(build.accepted,"Boulangerie "+build.reason_code)
		var b := a.state.building_on(pid)
		check(a.submit(GameCommand.make("AssignEmployee",{"employee_id":LocalAuthority.STARTER_ID,"building_id":b.id})).accepted,"Équipe")
		if hid==1:
			StockRules.give(rs,a.state,"flour",80)
		var sim := WorldContent.simulation(rs,"bakery:bread",{"units":120,"building_id":b.id},host.tick_milliseconds,a.state)
		var energy := EnergyRules.now_milli(rs,a.state)
		var order := a.submit(GameCommand.make("StartProduction",{"parcel_id":pid,"line":0,"recipe":0,"count":120}))
		check(order.accepted and b.lines[0].running==(hid==1),"A27 en cours et en pause "+order.reason_code)
		check(energy-EnergyRules.now_milli(rs,a.state)==(ProductionRules.ceil_share(sim.cycle,120,1) if hid==1 else 0),"A25 premier prélèvement exact")
		if hid==2:
			b.lines[0].queue[0].erase("recipe_snapshot")
	var before := GameState.from_dict(host.view(1)).to_dict()
	var req := {"entry":bread(90),"records":[bread(90)]}
	var change := Admin.apply(host,req)
	check(change.ok and host.revert(change.token) and rs.recipe_revision==0,"A29 échec transactionnel")
	var after := GameState.from_dict(host.view(1)).to_dict()
	check(before==after,"A29 état canonique identique après annulation")
	change=Admin.apply(host,req)
	check(change.ok and host.confirm(change.token) and rs.recipe_revision==1,"A27 publication")
	var restart := WorldHost.new(rs,2026,host.world)
	for hid in ids:
		var original: LocalAuthority=host.engines[hid]
		var rows := HoldingCodec.to_rows(hid,original.state)
		check(restart.load_holding(JSON.parse_string(JSON.stringify(rows)))=="","A27 rechargement")
		var a: LocalAuthority=restart.engines[hid]
		var b := a.state.building_on(owned(a))
		var recipe := ProductionRules.order_recipe(rs,b,b.lines[0].queue[0])
		check(recipe.inputs[0].qty==80,"A27 version conservée")
		if hid==2:
			StockRules.give(rs,a.state,"flour",80)
		a.advance(24)
		check(a.state.stock("bread")==120 and a.state.stock("flour")==0,"A27 reprise hors ligne de la commande %d" % hid)
		StockRules.give(rs,a.state,"flour",90)
		var payload := {"parcel_id":owned(a),"line":0,"recipe":0,"count":120}
		var energy := EnergyRules.now_milli(rs,a.state)
		check(a.submit(GameCommand.make("StartProduction",payload)).reason_code=="recipe_changed" and energy==EnergyRules.now_milli(rs,a.state) and a.state.stock("flour")==90,"A27 confirmation périmée sans débit")
		payload.recipe_revision=1
		check(a.submit(GameCommand.make("StartProduction",payload)).accepted,"A27 commande nouvelle version")
		a.advance(24)
		check(a.state.stock("bread")==240 and a.state.stock("flour")==0,"A27 consommation de 90 farines")
	host=restart


func unlocks() -> void:
	var table := WorldContent.unlocks(rs)
	check(table.size()==118 and WorldContent.check_unlocks(rs,table)=="","A17 seuils actuels")
	table["family:extraction"]=9
	table["site:2"]=3
	table["lines:2"]=1
	table["staff_slots:2"]=1
	check(WorldContent.check_unlocks(rs,table)=="","A17 paliers valides")
	WorldContent.apply(rs,[bread(90),entry("world",table,"unlocks")],true)
	var a := holding(3,"extraction")
	var pid := owned(a)
	var cmd := {"parcel_id":pid,"building_id":"quarry"}
	a.state.society.level=8
	check(rs.building_required_level(rs.building("quarry"))==9 and not a.submit(GameCommand.make("BuildBuilding",cmd)).accepted,"A17 refus niveau 8")
	a.state.society.level=9
	check(a.submit(GameCommand.make("BuildBuilding",cmd)).accepted,"A17 construction niveau 9")
	var b := a.state.building_on(pid)
	check(GameState.Land.sites(2)==1 and GameState.Land.sites(3)==2 and b.lines.size()==2 and rs.staff_slots(1)==2,"A17 parcelle, lignes et postes")
	check(a.submit(GameCommand.make("AssignEmployee",{"employee_id":LocalAuthority.STARTER_ID,"building_id":b.id,"line":1})).accepted,"A17 occupation de la nouvelle ligne")
	WorldContent.apply(rs,[bread(90)],true)
	WorldContent.reconcile_lines(rs,a.state)
	check(b.lines.size()==2 and not a.state.team_of_line(int(b.id),1).is_empty(),"A17 ligne occupée conservée")


func rewards() -> void:
	var a: LocalAuthority=host.engines[3]
	var st := a.state
	var model := {"rank":"B","name":"Léa","trait":"economical","family":"extraction","job":"energy","wage":5500,"portrait":2,"pair":0}
	var items := [{"kind":"resource","product":"wheat","qty":10},{"kind":"person","model":model},
		{"kind":"pack","allowed":["E","D","C","B"],"qty":3},{"kind":"xp","qty":1},{"kind":"ducats","qty":1000},{"kind":"full"}]
	var day := entry("7",{"items":items},"daily")
	WorldContent.apply(rs,[day])
	st.society.streak=6
	st.society.last_checkin="2026-01-06"
	a.submit(GameCommand.make("CheckIn",{"date":"2026-01-07"}))
	var n := StockRules.room(rs,st)
	StockRules.give(rs,st,"wheat",n)
	var before := st.to_dict()
	var claim := a.submit(GameCommand.make("ClaimDaily",{"date":"2026-01-07"}))
	check(claim.reason_code=="warehouse_full" and before==st.to_dict(),"A14 stock plein, aucun mouvement")
	WorldContent.apply(rs,[])
	a.submit(GameCommand.make("CheckIn",{"date":"2026-01-08"}))
	StockRules.take(st,"wheat",10)
	var payload := {"date":"2026-01-08","entitlement_day":"2026-01-07"}
	var cash := st.cash()
	claim=a.submit(GameCommand.make("ClaimDaily",payload))
	check(claim.accepted and st.society.streak==8 and st.employees.size()==5 and st.cash()-cash==rs.daily_amount(1000,st.level(),200),"A13/14 jour 7 figé, versement tardif "+claim.reason_code)
	var frozen := st.to_dict()
	check(not a.submit(GameCommand.make("ClaimDaily",payload)).accepted and frozen==st.to_dict(),"A14 aucun second tirage")
	var recruits: Array=st.society.unseen_recruits["gift:daily:2026-01-07"]
	check(recruits.size()==4 and recruits[0].name=="Léa" and recruits[0].rarity=="B" and EmployeeRules.percent(recruits[0],"extraction","energy")==20,"A13 pack + modèle")
	check(Admin.staff(host).employees.size()==7,"A13 catalogue d’instances")
	var mission := entry("artisan",{"id":"artisan","level":1,"qty":3,"objective":"produce","product":"bread","items":[{"kind":"tokens","qty":8}]},"missions")
	WorldContent.apply(rs,[mission])
	WorldRewards.progress(rs,st,"produce",2,"bread")
	mission.value=mission.value.duplicate(true)
	mission.value.qty=100
	WorldContent.apply(rs,[mission])
	WorldRewards.progress(rs,st,"produce",1,"bread")
	WorldContent.apply(rs,[])
	var tokens:=st.empire_tokens
	check(a.submit(GameCommand.make("ClaimMission",{"mission_id":"artisan"})).accepted and st.empire_tokens==tokens+8,"A16 mission acquise et expirée")
	check(not a.submit(GameCommand.make("ClaimMission",{"mission_id":"artisan"})).accepted,"A16 mission non rejouable")


func economy() -> void:
	var a: LocalAuthority=host.engines[3]
	var st := a.state
	var b := st.building_on(owned(a))
	var staff: Dictionary=st.employees[0]
	var cash := st.cash()
	var wage := EmployeeRules.wage_cents_per_day(rs,staff)
	var xp := rs.xp_to_next(st.level())
	var base := rs.warehouse_capacity(0)
	var storage := rs.warehouse_capacity(1)-base
	var cost := rs.upgrade_cost_cents(rs.building("quarry"),2)
	var schedule := WorldContent.economy(rs)
	schedule.seller=300
	schedule.wages=200
	schedule.capital=2000000
	schedule.storage=50
	schedule.xp=200
	schedule.wheat=110
	schedule.upgrade=200
	check(TradeRules.settlement(rs,100000).credit==99000,"A11 versement net de référence")
	var records := [entry("world",schedule,"economy")]
	for i in 2:
		WorldContent.apply(rs,records,true)
		check(TradeRules.settlement(rs,100000).credit==97000,"A11 frais vendeur de 3 %")
		check(st.cash()==cash and rs.starting_cash()==2000000 and rs.product_price_cents("wheat")==110,"A12 capital réservé aux nouveaux joueurs")
		check(EmployeeRules.wage_cents_per_day(rs,staff)==2*wage and rs.xp_to_next(st.level())==xp*2,"A12 coefficient unique")
		check(rs.warehouse_capacity(1)==base+(storage+1)/2 and rs.upgrade_cost_cents(rs.building("quarry"),2)==2*cost,"A12 capacité et travaux")
	WorldContent.apply(rs,[],true)
	check(TradeRules.settlement(rs,100000).credit==99000 and rs.warehouse_capacity(1)==base+storage,"A11 restauration")
	var speed := ProductionRules.line_mult_permille(rs,st,b,1)
	var event := entry("festival",{"name":"Festival","family":"extraction","percent":30},"events")
	WorldContent.apply(rs,[event],true)
	check(ProductionRules.line_mult_permille(rs,st,b,1)>speed,"A16 événement sur une équipe active")
	WorldContent.apply(rs,[],true)
	check(ProductionRules.line_mult_permille(rs,st,b,1)==speed,"A16 fin de l’événement")
	var receipt := WorldRewards.grant(a,[{"kind":"boost","qty":10,"hours":4}],"avantage")
	check(not receipt.has("error") and ProductionRules.line_mult_permille(rs,st,b,1)>speed,"A16 bonus temporaire")
	st.tick+=4
	check(ProductionRules.line_mult_permille(rs,st,b,1)==speed,"A16 expiration du bonus")


func communications() -> void:
	var centre := NotificationCenter.new()
	var notice := {"reference":"n1","channel":"chat","title":"Aide","body":"Bonjour"}
	check(centre.admin_notice(notice) and not centre.admin_notice(notice) and centre.items.size()==1,"Notification dédupliquée")
	centre.reset_session()
	check(centre.items.is_empty(),"Aucun avis visible dans la session suivante")
