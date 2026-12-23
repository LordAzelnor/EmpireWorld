extends SceneTree
## Recette EW-066 sur sociétés de test, sans service distant.
const Ledger := preload("res://empire/core/game/work_materials.gd")
const Fixture := preload("res://empire/tests/auction_fixture.gd")
const STOCK := {"bricks":100,"concrete":50,"windows":4,"doors":3,"tiles":80}
const NEEDS := [{"product":"bricks","qty":150},{"product":"concrete","qty":50},
	{"product":"windows","qty":6},{"product":"doors","qty":3},{"product":"tiles","qty":80}]
const BUILD := {"action":"BuildBuilding","building_id":"bakery","parcel_id":570,"slot":0}
var failures := 0
var checks := 0
var rs: Ruleset
var f: Fixture


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("ÉCHEC · ", label)
		failures += 1


func terms(action: Dictionary, quote: Dictionary) -> Dictionary:
	var p := action.duplicate(true)
	p.merge({"target":quote.target,"cost":quote.cost,"epoch":quote.epoch,"work_quote":quote.stamp,
		"basket":quote.basket,"confirmed":true})
	return p


func sale(hid: int, product: String, qty: int, price: int) -> void:
	var st := f.st(hid)
	StockRules.deposit(st, st.company_id(), product, qty)
	check(f.act(hid, "ListProduct", {"product":product,"qty":qty,"unit_cents":price}).accepted, "annonce " + product)


func setup(data: Dictionary) -> void:
	f = Fixture.new(rs, data)
	f.give(1,570,7,0)
	for id in [1,2,3]:
		f.st(id).listings.clear()
	var st := f.st(1)
	for p in STOCK:
		StockRules.deposit(st, st.company_id(), p, STOCK[p], 570)


func basket(p: Dictionary = BUILD) -> Dictionary:
	var qr := f.act(1,"QuoteMaterials",p)
	check(qr.accepted, "devis " + str(qr.reason))
	return qr.events[0].payload


func _initialize() -> void:
	rs = Ruleset.load_from_dir()
	var data := ParcelAtlas.world(2026)
	var conf := [{"category":"works","item":"work:bakery:1","version":1,"value":{"minutes":10,"materials":NEEDS}}]
	WorldContent.apply(rs, conf)
	setup(data)
	var cash0 := f.st(1).cash()
	check(not f.act(1, "BuildBuilding", BUILD).accepted and f.st(1).cash()==cash0,"ancien client, devis requis")
	sale(1, "bricks", 50, 1)
	sale(2, "bricks", 20, 45)
	sale(2, "windows", 10, 98)
	var partial := basket()
	check(partial.missing == {"bricks":50,"windows":2} and partial.shortfall == {"bricks":30},"offres propres exclues, déficits exacts")
	check(not f.act(1,"BuyMaterials",terms(BUILD,partial)).accepted and f.st(1).cash()==cash0,"aucun achat partiel")
	sale(3,"bricks",40,62)
	var q := basket()
	check(q.cost == 300000 and q.minutes==10 and q.lines.size()==3 and q.lines[0].qty==20 and q.lines[1].qty==30, "prix initial et offres ordonnées")
	check(q.gross == 2956 and q.fees==30 and q.total==2986 and q.balance==cash0-302986,"frais arrondis par lot")
	var p := terms(BUILD,q)
	var no := p.duplicate()
	no.confirmed = false
	check(not f.act(1,"BuyMaterials",no).accepted and f.st(1).cash()==cash0,"consentement")
	f.st(1).society.cash = q.total + q.cost - 1
	check(f.act(1,"BuyMaterials",p).reason == "insufficient_funds", "un centime manquant")
	f.st(1).society.cash = cash0
	var space := StockRules.room(rs,f.st(1))
	StockRules.deposit(f.st(1),f.st(1).company_id(),"wheat",space-51)
	check(f.act(1,"BuyMaterials",p).reason == "warehouse_full" and f.st(1).cash()==cash0,"place pour le devis complet")
	StockRules.take(f.st(1),"wheat",space-51)
	f.st(3).listings[0].unit_cents += 1
	check(f.act(1,"BuyMaterials",p).reason == "quote_changed" and f.st(1).cash()==cash0,"prix périmé")
	f.st(3).listings[0].unit_cents -= 1
	var before := f.st(2).cash()
	var original_offer: Dictionary = f.st(3).listings[0].duplicate(true)
	GameTime.schedule(f.st(3), f.st(3).listings[0], "expires", 1000)
	var expired := f.host.process_command(1, {"type":"BuyMaterials","payload":p}, 1000)
	f.host.confirm(expired.token)
	check(not expired.result.accepted and f.st(1).cash()==cash0 and f.st(2).cash()==before, "expiration pendant le rattrapage")
	f.st(3).listings[0] = original_offer
	var tx := f.host.process_command(1,{"type":"BuyMaterials","payload":p})
	check(tx.result.accepted and tx.trade.parts.size()==3 and tx.rows.size()==3,"trois sociétés dans la transaction")
	check(f.host.revert(tx.token) and f.st(2).cash()==before and f.st(1).cash()==cash0,"annulation avant commit")
	check(f.act(1,"BuyMaterials",p).accepted and f.st(1).cash()==cash0-2986,"achats confirmés")
	check(f.st(2).cash()==before+891+194 and f.st(3).cash()==before+1841,"règlements nets")
	check(f.st(1).stock("bricks")==150 and f.st(1).stock("windows")==6 and f.st(1).buildings.is_empty(),"achat distinct du chantier")
	check(not f.act(1,"BuyMaterials",p).accepted and f.st(1).cash()==cash0-2986,"deuxième clic")
	rs.work_revision["bakery:1"] = 2
	check(f.act(1, "BuildBuilding",p).reason=="quote_changed" and f.st(1).stock("bricks")==150,"publication pendant la saisie")
	var fresh := terms(BUILD,basket())
	check(f.act(1,"BuildBuilding",fresh).accepted and f.st(1).cash()==cash0-302986,"chantier")
	check(StockRules.used(f.st(1))==0 and not f.act(1,"BuildBuilding",fresh).accepted,"consommation unique")
	var b := f.st(1).building_on(570)
	check(GameTime.work_left(b)==600000,"chantier de 10 minutes")
	WorldContent.apply(rs, [])
	check(GameTime.work_left(b)==600000,"maintien des travaux après publication")
	setup(data)
	var starter := {"parcel_id":570,"slot":0,"building_id":"field_wheat"}
	check(f.act(1,"BuildBuilding",starter).accepted, "démarrage en Ducats")
	rs.work_materials["field_wheat:2"] = [{"product":"doors","qty":2}]
	var upgrade := {"action":"UpgradeBuilding","parcel_id":570,"building_id":f.st(1).building_on(570).id}
	check(f.act(1,"UpgradeBuilding",terms(upgrade,basket(upgrade))).accepted and f.st(1).stock("doors")==1,"amélioration")
	rs.work_materials["warehouse:1"] = [{"product":"concrete","qty":40}]
	var service := {"action":"UpgradeHq","kind":"warehouse","parcel_id":570,"slot":1}
	check(f.act(1,"UpgradeHq",terms(service,basket(service))).accepted and f.st(1).stock("concrete")==10,"entrepôt")
	WorldContent.apply(rs,conf)
	setup(data)
	local_orders()
	print("EW-066 · matériaux · ", checks, " contrôles · ", failures, " échec(s)")
	quit(1 if failures else 0)


func local_orders() -> void:
	var local := LocalAuthority.new()
	var path := "user://materials-%d.json" % Time.get_ticks_usec()
	local.start(rs,2026,path)
	local.state = GameState.from_dict(f.st(1).to_dict())
	local.state.listings = [
		{"id":20,"seller":"npc","kind":"product","product":"bricks","qty":60,"unit_cents":20},
		{"id":21,"seller":"npc","kind":"product","product":"windows","qty":6,"unit_cents":50}]
	var q := Ledger.quote(rs,local.state,BUILD,[])
	var p := terms(BUILD,q)
	var buy := GameCommand.make("BuyMaterials",p)
	var before := local.state.cash()
	check(local.submit(buy).accepted and local.state.cash()==before-int(q.total),"achats PNJ")
	var resumed := LocalAuthority.new()
	resumed.start(rs,2026,path)
	check(resumed.submit(buy).replayed and resumed.state.cash()==local.state.cash() and resumed.state.stock("bricks")==150,"reprise achat")
	var order := GameCommand.make("BuildBuilding",p)
	check(resumed.submit(order).accepted,"construction après reprise")
	var end := LocalAuthority.new()
	end.start(rs,2026,path)
	check(end.submit(order).replayed and end.state.stock("windows")==0 and end.state.cash()==before-int(q.total)-300000,"chantier repris une fois")
