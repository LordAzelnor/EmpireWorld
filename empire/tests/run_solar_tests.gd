extends "res://empire/tests/run_energy_tests.gd"
## EW-072 · réserve d’entreprise, quantité réellement renouvelable et intégrité des échanges.

func _initialize() -> void:
	rs.world.starting_cash_cents = 900000000
	world = WorldGenerator.generate(rs, 2026, 4200)
	var a := Neutral.new()
	a.setup(rs, 2026, "", world)
	a.submit(GameCommand.make("FoundSociety", {"name":"Méridien", "family":"agriculture"}))
	for p: Dictionary in world.parcels:
		if p.rarity == "H" and AcquisitionRules.check(rs, a.state, p).ok:
			field = int(p.id)
			check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id":field, "price_cents":rs.purchase_price(p, 0)})).accepted, "terrain")
			break
	var price := a.state.cash()
	var build := {"building_id":EnergyRules.PLANT, "parcel_id":field, "slot":0}
	var r := a.submit(GameCommand.make("BuildBuilding",build))
	check(r.accepted, "E11 · construction sur case 1 " + r.reason_code)
	if not r.accepted:
		quit(1)
		return
	same(price-a.state.cash(), 320000, "E11 · coût en centimes")
	same(a.state.energy_pool, 0, "E11 · première pose sans remplissage")
	a.state.plot_state(field).level = 7
	build = build.duplicate()
	build.slot = 1
	same(a.submit(GameCommand.make("BuildBuilding",build)).reason_code,"solar_exists","E11 · doublon")
	same(EnergyRules.total_cap_milli(rs,a.state),100000,"E04 · plafond")
	check(a.state.buildings[0].lines.is_empty(), "E04 · aucune ligne interactive")
	same(a.submit(GameCommand.make("AssignEmployee",{"employee_id":1000000,"building_id":a.state.buildings[0].id})).reason_code, "solar_passive", "E04 · affectation exclue")
	a.advance(4)
	same([a.state.energy_pool,a.state.solar_pool],[58500,48000],"E04 · quatre heures")
	a = reload(a)
	check(a.state.buildings[0].lines.is_empty(), "E12 · rechargement sans fausse ligne")
	a.state.energy_pool = 97000
	a.state.solar_pool = 2000
	a.advance(1)
	same([a.state.energy_pool,a.state.solar_pool],[100000,5000],"E05 · solaire prioritaire")
	a.advance(10)
	same([a.state.energy_pool,a.state.solar_pool],[100000,5000],"E05 · saturation")
	a.state.energy_pool = 60000
	a.state.solar_pool = 25000
	a._energy_take(30000)
	same([a.state.energy_pool,a.state.solar_pool],[30000,25000],"E06 · naturel d’abord")
	a._energy_take(10000)
	same([a.state.energy_pool,a.state.solar_pool],[20000,20000],"E06 · puis solaire")
	for q: int in [1,20,21,100]:
		same(EnergyRules.sale_cost(rs,a.state,[],q), ((q+19)/20)*1000, "E02 · livraison %d" % q)
	var old := a.state.to_dict()
	old.erase("solar_pool")
	same(GameState.from_dict(old).solar_pool,0,"E12 · provenance inconnue")
	_exchange(a)
	_transfer(a)
	_intervals()
	_legacy()
	_payments()
	print("EW-072 solaire · %d vérifications · %d échecs" % [checks,failures])
	quit(1 if failures else 0)


func _exchange(a: Neutral) -> void:
	a.state.energy_pool = 10000
	a.state.solar_pool = 0
	var config: Dictionary = rs.levels.energy.solar_market
	var kept := config.duplicate()
	config.merge({"base_price_cents":120,"volatility_permille":0,"market_depth":2000},true)
	var cost := a.state.cash()
	var q := TradeRules.energy_quote(rs,a.state,2026,true,25)
	var buy := GameCommand.make("TradeEnergy",q.request)
	check(a.submit(buy).accepted,"E07 · achat")
	same([cost-a.state.cash(),a.state.energy_pool,a.state.solar_pool],[3030,35000,0],"E07 · frais inclus")
	for side: bool in [true,false]:
		q = TradeRules.energy_quote(rs,a.state,2026,side,80)
		check(not a.submit(GameCommand.make("TradeEnergy",q.request)).accepted,"E09 · stock ou capacité insuffisants")
	var again := reload(a)
	check(again.submit(buy).replayed and again.state.cash()==a.state.cash(),"E09 · rejeu durable")
	config.base_price_cents = 109
	config.market_depth = 1000
	a.state.energy_pool = 80000
	a.state.solar_pool = 25000
	# La liquidité fait passer le cours de 109 à 107, soit 108 c en moyenne.
	q = TradeRules.energy_quote(rs,a.state,2026,false,25)
	same([q.gross,q.fee,q.delta],[2700,27,2673],"E08 · net à 1,08")
	config.base_price_cents = 99
	same(a.submit(GameCommand.make("TradeEnergy",q.request)).reason_code,"quote_changed","E09 · devis périmé")
	config.base_price_cents = 109
	var n := a.state.cash_entries.size()
	cost = a.state.cash()
	a.save_path = "user://absent/invalid/solar.save"
	same(a.submit(GameCommand.make("TradeEnergy",q.request)).reason_code,"save_failed","E09 · sauvegarde refusée")
	same([a.state.energy_pool,a.state.solar_pool,a.state.cash(),a.state.cash_entries.size()],[80000,25000,cost,n],"E09 · aucune écriture partielle")
	a.save_path = ""
	check(a.submit(GameCommand.make("TradeEnergy",q.request)).accepted,"E08 · vente")
	same([a.state.energy_pool,a.state.solar_pool,a.state.cash()-cost,a.state.cash_entries.size()],[55000,0,2673,n+1],"E08 · règlement avec saturation")
	check(not a.submit(GameCommand.make("TradeEnergy",q.request)).accepted,"E10 · seconde vente impossible")
	same(a.state.stock("energy"),0,"E08 · pas de stock")
	rs.levels.energy.solar_market = kept
	var bill := TradeRules.settlement(rs,104*6709)
	same([bill.gross,bill.buyer_fee,bill.debit],[697736,6977,704713],"E14 · facture")
	same(TradeRules.affordable(rs,6709,700000,104),103,"E14 · maximum réel")


func _transfer(seller: Neutral) -> void:
	var buyer := Neutral.new()
	buyer.setup(rs, 2026, "", world)
	buyer.submit(GameCommand.make("FoundSociety", {"name":"Horizon","family":"agriculture"}))
	seller.state.energy_pool = 60000
	seller.state.solar_pool = 25000
	buyer.advance_ms(H/2)
	seller.advance_ms(H/2)
	seller = reload(seller)
	var sale := {"id":"1-1", "pid":field, "lot":{"level":7,"pads":[],"sites":[[EnergyRules.PLANT,0,1]]}}
	preload("res://empire/server/parcel_exchange.gd").transfer(rs, seller.state, buyer, sale)
	same([seller.state.energy_pool,seller.state.solar_pool],[0,0],"E13 · départ de la dernière centrale")
	same([buyer.state.energy_pool,buyer.state.solar_pool],[0,0],"E13 · rien de la réserve ne suit la parcelle")
	buyer = reload(buyer)
	var split := reload(buyer)
	buyer.advance_ms(H/2)
	for i in 30:
		split.advance_ms(H/60)
	same([buyer.state.energy_pool,buyer.state.solar_pool],[7312,6000],"E13 · seule la seconde moitié produit chez l’acquéreur")
	same([split.state.energy_pool,split.state.solar_pool],[7312,6000],"E13 · même crédit après 30 pas")
	seller.advance_ms(3*H/2)
	same([seller.state.energy_pool,seller.state.solar_pool],[0,0],"E13 · aucun crédit différé au vendeur")
	check(not Economics.work_catalog(rs).has("work:solar_plant:2"),"E11 · pas de travaux de niveau fictif")


func _intervals() -> void:
	var a := company()
	a.state.buildings = [a.state.building_on(field)]
	a.state.energy_pool = 0
	var b := reload(a)
	a.advance(8)
	for i in 480:
		b.advance_ms(H/60)
		if i == 214:
			b = reload(b)
	same([a.state.energy_pool,b.state.energy_pool],[21000,21000],"E03 · 8 h et 480 pas avec reprise")
	a.state.energy_pool = 0
	a.advance_ms(H/2)
	rs.levels.energy.regen_speed_permille = 2000
	a.advance_ms(H/2)
	same(a.state.energy_pool,3937,"E13 · demi-heure de chaque côté du changement")
	a.advance(1)
	same(a.state.energy_pool,9187,"E13 · vitesse une seule fois")
	rs.levels.energy.regen_speed_permille = 1000


func _legacy() -> void:
	var a := company()
	a.state.energy_pool = 60000
	check(launch(a,100).accepted, "E12 · production avant migration")
	a.advance_ms(H-1)
	var path := "user://avant-072-%d.json" % Time.get_ticks_usec()
	var data := a.state.to_dict().duplicate(true)
	var order: Dictionary = data.buildings[0].lines[0].queue[0]
	order.energy_paid = 40000
	order.erase("solar_paid")
	data.energy_pool = 20000
	for key in ["energy_schema","solar_pool","natural_remainder","solar_remainder","appearance_schema"]:
		data.erase(key)
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify({"version":LocalAuthority.SAVE_VERSION,"world_seed":2026,"state":data}))
	file.close()
	var digest := FileAccess.get_sha256(path)
	for i in 2:
		a = Neutral.new()
		a.setup(rs,2026,path,world)
		check(a.load_error == "" and FileAccess.file_exists(path+".pre-ew072") and FileAccess.get_sha256(path+".pre-ew072") == digest, "E12 · sauvegarde antérieure identique")
		same([a.state.energy_pool,a.state.solar_pool],[20000,0],"E12 · reprise sans revalorisation")
		check(int(JSON.parse_string(FileAccess.get_file_as_string(path)).state.energy_schema)==1,"E12 · migration versionnée")
	check(stop(a).accepted, "E12 · arrêt après deux reprises")
	same([a.state.energy_pool,a.state.solar_pool],[20000+40000*int(order.left)/100,0],"E12 · prorata au tarif antérieur")
	data.energy_schema = 2
	check(not GameState.from_dict(data).migration_error.is_empty(),"E12 · schéma futur refusé")


func _payments() -> void:
	var a := company()
	a.state.energy_pool = 25000
	a.state.solar_pool = 20000
	var due := cost(a,100)
	check(launch(a,100).accepted,"E01 · débit au lancement")
	var g := a.state.solar_pool
	var order: Dictionary = a.state.building_on(field).lines[0].queue[0]
	same([int(order.solar_paid),a.state.energy_pool],[due-5000,25000-due],"E12 · provenance au lancement")
	a = reload(a)
	check(stop(a).accepted,"E12 · annulation")
	same([a.state.energy_pool,a.state.solar_pool],[25000,20000],"E12 · restitution de la part réelle")
	stock(a,100)
	check(sell(a,100).accepted,"E01 · vente")
	same(a.state.energy_pool,20000,"E01 · exactement cinq")
	check(unshelve(a).accepted and a.state.solar_pool==20000 and g<=20000,"E12 · retour des invendus")
