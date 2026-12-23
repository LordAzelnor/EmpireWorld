extends SceneTree
const Fixture = preload("res://empire/tests/auction_fixture.gd")
const Rules = preload("res://empire/core/game/parcel_auction.gd")
var f: Fixture
var checks := 0
var failures := 0
var rs: Ruleset

func check(ok: bool, name: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("ÉCHEC · ",name)


func snapshot() -> String:
	var states := []
	for i in [1,2,3]:
		states.append(f.st(i).to_dict())
	return JSON.stringify(states)


func _initialize() -> void:
	rs = Ruleset.load_from_dir()
	var world := ParcelAtlas.world(2026)
	var journal: FileAccess
	if OS.get_cmdline_user_args().has("--trace"):
		journal = FileAccess.open("user://ew058.jsonl",FileAccess.WRITE)
		check(journal != null,"journal de recette")
	f = Fixture.new(rs,world,journal)
	blocks()
	f = Fixture.new(rs,world,journal)
	f.give(1,570,5,0,1)
	var service := Rules.lot(f.st(1),570)
	check(f.publish(1,570).accepted and f.bid(2,570).accepted,"vente avec un seul service")
	f.expire(570)
	check(f.st(2).owners.has(570) and f.st(2).buildings.is_empty() and Rules.lot(f.st(2),570)==service,"transfert du seul service")
	f = Fixture.new(rs,world,journal)
	capacity()
	f = Fixture.new(rs,world,journal)
	prices()
	f = Fixture.new(rs,world,journal)
	transfer()
	f = Fixture.new(rs,world,journal)
	tied()
	f = Fixture.new(rs,world,journal)
	reloaded()
	if journal != null:
		journal.close()
	print("EW058 · %d vérifications · %d échecs" % [checks,failures])
	quit(1 if failures else 0)


func blocks() -> void:
	f.give(1,570,5,0)
	var st := f.st(1)
	check(not f.publish(1,570).accepted,"terrain nu")
	check(not Rules.blocked(st,570).is_empty(),"motif terrain nu")
	var price := rs.parcel_price_cents(str(f.host.engines[1]._parcels[570].rarity))
	check(f.act(1,"CedeParcel",{"parcel_id":570,"price_cents":price}).accepted,"cession nue")
	f.give(1,570,5,1,1)
	var b := st.building_on(570)
	var line: Dictionary = b.lines[0]
	var plot := st.plot_state(570)
	for item in [[plot,"upgrade_to",6],[plot.services.management,"upgrade_to",2],[b,"upgrade_to",2],
		[line,"queue",[{"left":1}]],[line,"running",true],[line,"sale",{"left":5}],
		[line,"taken",[{"qty":4}]],[line,"e_paid",5]]:
		var prev: Variant = item[0].get(item[1])
		item[0][item[1]] = item[2]
		var before := snapshot()
		var result := f.publish(1,570)
		check(not result.accepted and result.detail != "" and before==snapshot(),"blocage atomique "+item[1])
		if prev == null:
			item[0].erase(item[1])
		else:
			item[0][item[1]] = prev
	var original_staff := st.employees.size()
	for i in rs.max_employees(st.level()) + 1 - original_staff:
		var extra: Dictionary = st.employees[0].duplicate(true)
		extra.id = i+101
		st.employees.append(extra)
	var before_overflow := snapshot()
	check(f.publish(1,570).detail.contains("1 employé") and before_overflow==snapshot(),"effectif excédentaire sans mutation")
	st.employees.resize(original_staff)
	var trainee: Dictionary = st.employees[0].duplicate(true)
	trainee.id = 202
	trainee.training = {"assigned":b.id,"line":1,"skill":"agriculture","end":500}
	st.employees.append(trainee)
	var manager: Dictionary = st.employees[0].duplicate(true)
	manager.id = 203
	manager.role = "manager"
	manager.enterprise = st.company_id()
	st.employees.append(manager)
	check(Rules.preview(rs,st,570).people.size()==1,"retour de formation annoncé au vendeur")
	var quote := Rules.preview(rs,st,570)
	var copy := st.employees[0] as Dictionary
	copy.assigned = b.id
	var payload := {"parcel_id":570,"confirmed":true,"price_cents":10,"quote":quote.quote}
	check(not f.act(1,"PublishParcelSale",payload).accepted and copy.assigned==b.id,"équipe modifiée")
	payload.quote=Rules.preview(rs,st,570).quote
	payload.confirmed=false
	check(not f.act(1,"PublishParcelSale",payload).accepted and copy.assigned==b.id,"accord explicite")
	check(f.publish(1,570).accepted and copy.assigned==0,"détachement")
	check(trainee.training.assigned==0 and trainee.training.end==500 and st.manager_of(st.company_id()).id==203,"formation et manager préservés")
	var locked := snapshot()
	for kind in ["BuildBuilding","StartProduction","UpgradeHq","UpgradeParcel","UpgradeBuilding","StartSale","AssignEmployee","CedeParcel"]:
		var res := f.act(1,kind,{"parcel_id":570,"employee_id":copy.id,"building_id":b.id})
		check(not res.accepted and res.reason=="parcel_for_sale" and snapshot()==locked,"verrou "+kind)
	check(not f.publish(1,570).accepted and snapshot()==locked,"double publication")


func capacity() -> void:
	f.give(1,570,5,0,2)
	var s := f.st(1)
	check(StockRules.capacity(rs,s)==1810,"base et entrepôt")
	StockRules.set_total(rs,s,"wheat",1001)
	var view := Rules.preview(rs,s,570)
	check(view.capacity==1000 and view.reason.contains("1 place") and not f.publish(1,570).accepted,"déficit exact")
	StockRules.set_total(rs,s,"wheat",820)
	check(f.publish(1,570).accepted and StockRules.capacity(rs,s)==1000,"services seuls")
	var previous: String = f.sale(570).id
	check(not StockRules.give(rs,s,"wheat",181),"pas de remplissage promis")
	f.give(1,1,5,1,2)
	check(StockRules.capacity(rs,s)==1810 and f.publish(1,1).accepted and StockRules.capacity(rs,s)==1000,"deux immobilisations")
	StockRules.give_back(rs,s,"fruit",[{"eid":s.company_id(),"qty":200,"parcel":570}])
	check(StockRules.used(s)==1020 and StockRules.room(rs,s)==0,"restitution au-delà du plafond")
	check(f.withdraw(1,570).accepted and StockRules.capacity(rs,s)==1810,"retrait")
	check(f.withdraw(1,1).accepted and f.publish(1,570).accepted and previous!=f.sale(570).id,"identité distincte")
	f.expire(570)
	check(not s.for_sale(570) and StockRules.capacity(rs,s)==2620 and s.owners.has(570),"invendue")
	check(f.host.view(1).world_sales[previous].status=="withdrawn","état retiré conservé")


func prices() -> void:
	f.give(1,570,7,3,3)
	for bad in ["0","-1","1.333","0.001","1e4","3+5","90071992547409,92","NaN"]:
		check(Rules.amount(bad)<0,"montant invalide "+bad)
	check(Rules.amount("8450,00")==845000 and Rules.amount("1.2")==120,"centimes")
	check(f.publish(1,570,845000).accepted,"lot complet")
	var sale := f.sale(570)
	check(sale.end_ms==86400000,"24 heures")
	check(not f.bid(1,570).accepted,"propriétaire")
	f.st(2).society.level=1
	check(not f.bid(2,570).accepted,"niveau insuffisant")
	f.st(2).society.level=30
	var initial := f.st(2).cash()
	f.st(2).society.cash=10
	check(not f.bid(2,570).accepted and f.st(2).cash()==10,"fonds insuffisants")
	f.st(2).society.cash=initial
	check(not f.bid(2,570,844999).accepted,"un centime trop peu")
	var stale := f.payload(3,570,940000)
	f.now = 86000000
	check(f.bid(2,570).accepted and sale.end_ms==86400000,"première offre exacte sans prolongation")
	check(not f.act(3,"BidParcelSale",stale).accepted,"ancien prix")
	check(not f.withdraw(1,570).accepted and not f.bid(2,570).accepted,"vente engagée")
	# Calibrage de l’exemple du kit sur le deuxième rang de cet acheteur
	# dans le seul monde de test. L’autorité calcule et réserve le droit.
	f.give(3,1,1,0)
	var parcel: Dictionary = f.host.engines[3]._parcels[570]
	var schedule: Array = rs.land_class(parcel).prices
	var original_price: Variant = schedule[1]
	schedule[1] = rs.parcel_price_cents(str(parcel.rarity)) + 125000
	var funds := f.st(3).cash()
	var offer := f.payload(3,570)
	check(offer.bid_cents==853450 and offer.duty_cents==125000,"exemple minimum et droit illustratif")
	var region := str(f.host.engines[3]._parcels[570].region)
	var floors: Dictionary = rs.atelier.regional_bid_min_cents
	var old: Variant = floors.get(region)
	floors[region] = 10000
	check(f.payload(3,570).bid_cents==855000 and not f.act(3,"BidParcelSale",offer).accepted,"plancher régional")
	if old==null:
		floors.erase(region)
	else:
		floors[region]=old
	check(f.bid(3,570).accepted and f.st(2).cash()==initial and f.st(2).auction_reserve()==0,"remboursement intégral")
	check(f.st(3).auction_reserve()==978450 and f.st(3).cash()==funds-978450,"total réellement immobilisé")
	schedule[1] = original_price
	check(sale.end_ms==87000000,"prolongation")
	for i in range(37):
		f.now=int(sale.end_ms)-1
		check(f.bid(2 if i%2==0 else 3,570).accepted,"surenchère")
	check(sale.end_ms==108000000,"plafond 6 h")
	f.now=sale.end_ms
	var before := snapshot()
	check(not f.bid(3,570).accepted and snapshot()==before,"échéance stricte")
	f.give(2,2,1,0)
	f.expire(570)
	check(f.st(2).cash()==initial and f.st(1).owners.has(570) and sale.status=="cancelled","changement de rang intégralement remboursé")


func transfer() -> void:
	f.give(1,570,7,3,3)
	f.give(2,1)
	var s := f.st(1)
	var b := f.st(2)
	s.employees[0].assigned = s.building_on(570).id
	StockRules.set_total(rs,s,"wheat",650)
	StockRules.set_total(rs,b,"fruit",89)
	var pending := StockRules.take(s,"wheat",40)
	var goods := [StockRules.totals(s),StockRules.totals(b)]
	var balances := [s.cash(),b.cash()]
	var original := Rules.lot(s,570)
	var xp := int(b.society.xp)
	check(f.publish(1,570).accepted,"mise en vente")
	var offered := f.payload(2,570)
	check(f.act(2,"BidParcelSale",offered).accepted,"engagement")
	check(s.cash()+b.cash()+b.auction_reserve()==balances[0]+balances[1],"patrimoine avec réserve")
	var events := f.expire(570).events as Array
	check(not events.any(func(e):return e.type=="ParcelOwnerChanged" and e.payload.holding_id==0),"jamais libre")
	check(not s.owners.has(570) and b.owners.has(570) and Rules.lot(b,570)==original,"six emplacements et niveaux")
	check(s.buildings.is_empty() and b.buildings.size()==4 and s.employees.size()==1 and int(s.employees[0].assigned)==0,"personnel et bâtiments")
	check(s.cash()==balances[0]+offered.bid_cents and b.cash()==balances[1]-offered.bid_cents-offered.duty_cents,"règlement unique")
	check(b.auction_reserve()==0 and int(b.society.xp)==xp,"ni reliquat ni cadeau")
	check(goods==[StockRules.totals(s),StockRules.totals(b)] and not s.plot_stocks.has("570"),"produits conservés")
	StockRules.give_back(rs,s,"wheat",pending)
	check(StockRules.total(s,"wheat")==650 and not s.plot_stocks.has("570"),"ancienne réservation restituée")
	var ids := []
	for site: Dictionary in b.buildings:
		check(not ids.has(site.id) and site.lines.size()==rs.lines_for(rs.building(site.type),site.level),"identifiants et lignes")
		ids.append(site.id)
	var restored := HoldingCodec.from_rows(JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(2,b))))
	check(Rules.lot(restored,570)==original and restored.cash()==b.cash(),"sauvegarde")


func tied() -> void:
	f.give(1,570)
	f.give(1,1)
	for pid in [570,1]:
		check(f.publish(1,pid).accepted and f.bid(2,pid).accepted,"même échéance")
	var batch := f.expire(570)
	check(f.st(2).owners.has(570) and f.st(1).owners.has(1) and f.st(2).auction_reserve()==0,"ordre par identité et nouveau rang")
	check(batch.events.filter(func(e):return e.type=="ParcelAuctionNotice" and e.holding_id==2).size()==2,"une notification par résultat")


# Même aller-retour JSON que la passerelle au redémarrage : les entiers reviennent en flottants.
func restart() -> void:
	for hid in [1,2,3]:
		var rows: Dictionary = JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(hid,f.st(hid))))
		check(f.host.load_holding(rows).is_empty(),"relecture de la société %d" % hid)


func sale_events(batch: Dictionary) -> int:
	return batch.events.filter(func(e: Dictionary) -> bool: return e.type == "ParcelSalesChanged").size()


# Une vente relue après redémarrage doit quitter le catalogue à sa clôture, sinon elle est
# close de nouveau à chaque heure et la passerelle refuse toute avance du monde.
func reloaded() -> void:
	f.give(1,570,5,1)
	f.give(1,571,5,1)
	check(f.publish(1,570).accepted and f.publish(1,571).accepted and f.bid(2,571).accepted,"ventes avant redémarrage")
	restart()
	var closed := f.sale(570).duplicate(true)
	check(sale_events(f.expire(570)) == 2,"une seule clôture par vente")
	check(f.st(1).society.parcel_sales.is_empty(),"ventes closes retirées du catalogue")
	check(f.st(1).society.sale_history[closed.id].status == "unsold" and f.st(1).owners.has(570),"invendu rendu au vendeur")
	check(f.st(2).owners.has(571) and not f.st(1).owners.has(571),"lot vendu transféré")
	# Monde déjà bloqué par l'ancienne version : la vente close traîne encore au catalogue.
	var history: Dictionary = f.st(1).society.sale_history[closed.id]
	f.st(1).society.parcel_sales["570"] = history.duplicate(true)
	restart()
	var batch := f.host.advance_to(f.host.tick+2)
	f.host.confirm(batch.token)
	check(sale_events(batch) == 0 and f.st(1).society.parcel_sales.is_empty(),"reste de vente close retiré sans nouvelle clôture")
	check(int(f.st(1).society.sale_history[closed.id].version) == int(history.version),"historique conservé")
