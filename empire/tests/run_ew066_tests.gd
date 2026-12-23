extends SceneTree
## Recette croisée hors réseau. Les trois sociétés sont recréées à chaque cas.
const Fixture = preload("res://empire/tests/auction_fixture.gd")
var checks := 0
var failures := 0
var rs: Ruleset
var world: Dictionary


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("ÉCHEC · ", what)


func _initialize() -> void:
	rs = Ruleset.load_from_dir()
	world = ParcelAtlas.world(2026)
	rs.sales.seller_fee_bps = 100
	rs.levels.xp.sale_xp = 1
	rs.levels.xp.cents_per_xp_sold = 1000
	for payments in [1,2,10]:
		test_market(payments)
	test_fraction()
	test_margin()
	test_payroll()
	test_filter()
	test_auction()
	print("EW066 · %d vérifications · %d échecs" % [checks,failures])
	quit(1 if failures else 0)


func test_market(parts: int) -> void:
	var f := Fixture.new(rs,world)
	var a: LocalAuthority = f.host.engines[1]
	var st := a.state
	var start := st.cash()
	st.society.xp = 0
	var old: Array = st.listings
	st.listings = [{"kind":"employee","seller":"player"}]
	check(not TutorialRules.is_done("sold", st, {}, -1), "une annonce employé ne valide pas le guide")
	st.listings = old
	check(StockRules.give(rs,st,"wheat",100), "100 blés")
	var ad := {"product":"wheat","qty":100,"unit_cents":60}
	var id := st.next_listing_id
	check(a._list_product(ad).accepted and TutorialRules.is_done("sold", st, {}, -1), "publication")
	check(a._cancel_listing({"listing_id":id}).accepted and st.stock("wheat")==100 and st.society.xp==0 and st.cash()==start,"annulation sans gain")
	id = st.next_listing_id
	check(a._list_product(ad).accepted,"remise en vente")
	var first := 0
	for i in parts:
		var qty := 100 / parts
		var settlement := TradeRules.settlement(rs,qty * 60)
		for event: GameEvent in a.apply_player_sale(id,qty,settlement.credit,settlement.gross,"Recette"):
			if event.type == "FirstSaleReceived":
				first += 1
		if i == 0:
			st = HoldingCodec.from_rows(JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(1,st))))
			a.state = st
	check(st.cash()-start == 5940 and st.society.xp == 6, "%d fractions · même net et même XP" % parts)
	check(first == 1 and TutorialRules.is_done("sold", st, {}, -1), "publication vendue et reprise du tutoriel")
	check(a.apply_player_sale(id,100,5940,6000,"Recette").is_empty() and st.society.xp==6 and st.cash()-start==5940,"sans double crédit")


func test_fraction() -> void:
	var f := Fixture.new(rs,world)
	var a: LocalAuthority = f.host.engines[1]
	var st := a.state
	st.society.erase("sale_xp_fraction")
	check(rs.xp_for_sale(999,st.society)==0,"9,99 sur sauvegarde ancienne")
	st = GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	check(rs.xp_for_sale(1,st.society)==1,"+0,01 après reprise")
	check(rs.xp_for_sale(600,st.society)==0,"reliquat de 0,6 XP")
	rs.levels.xp.sale_xp = 2
	rs.levels.xp.cents_per_xp_sold = 3000
	check(rs.xp_for_sale(599,st.society)==0 and rs.xp_for_sale(1,st.society)==1,"0,6 XP conservée au nouveau taux")
	rs.levels.xp.sale_xp = 1
	rs.levels.xp.cents_per_xp_sold = 1000
	a.state = st
	st.society.xp = 0
	var gross := int(st.society.get("sales_total",0))
	StockRules.give(rs,st,"wheat",100)
	var id := st.next_listing_id
	check(a._list_product({"product":"wheat","qty":100,"unit_cents":60}).accepted,"annonce automatique")
	for i in 200:
		if st.listing(id).is_empty():
			break
		a._npc_buyers()
	check(st.listing(id).is_empty() and st.society.xp > 0 and st.society.xp == (int(st.society.sales_total)-gross)/1000,"vente automatique sur le brut")


func test_margin() -> void:
	var bread := rs.recipe_at(rs.building("bakery"),0)
	var rates := {"flour":97,"bread":84}
	var full := ProductionRules.material_margin(bread,120,rates)
	check(full.get("value")==10080 and full.cost==7760 and full.margin==2320,"120 pains, 80 farines, marge 23,20 hors frais")
	check(ProductionRules.material_margin(bread,1,rates).get("cost")==97,"arrondi au produit consommé")
	check(ProductionRules.material_margin(bread,120,{"bread":84}).is_empty(),"cours introuvable")


func test_payroll() -> void:
	var f := Fixture.new(rs,world)
	var a: LocalAuthority = f.host.engines[1]
	var st := a.state
	var manager := EmployeeRules.starter(rs,"agriculture",345,"Manager")
	manager.role = "manager"
	manager.enterprise = st.company_id()
	st.employees.append(manager)
	var before := EmployeeRules.payroll(rs,st)
	var staff := EmployeeRules.starter(rs,"agriculture",346,"Libre")
	var delta := EmployeeRules.hiring_delta(rs,before,staff)
	st.employees.append(staff)
	var roll := EmployeeRules.payroll(rs,st)
	check(roll.cut>0 and delta>0 and roll.total==before.total+delta and roll.employees.size()==st.employees.size(),"variation nette et remise du manager")
	st.society.cash = roll.total - 1
	check(EmployeeRules.payroll(rs,st).balance == -1,"alerte à un centime")
	a._pay_wages()
	check(st.cash()==roll.total-1 and staff.suspended and manager.suspended,"suspension sans prélèvement partiel")
	st.society.cash = EmployeeRules.payroll(rs,st).total
	a._pay_wages()
	check(st.cash()==0 and not staff.suspended and not manager.suspended,"reprise sur paie couverte")


func test_filter() -> void:
	var center := NotificationCenter.new()
	var snapshot := {}
	for i in 60:
		snapshot[i] = {"parcel":1+i/2,"id":i,"sales":false,"name":"Champ","place":"Lieu","lines":{0:"Arrêtée",2:"Stock plein"}}
	center.sync_idle(snapshot)
	center.sync_idle(snapshot)
	check(center.alert_unread_total()==60 and center.pending_plots().size()==30 and center.pending_plots()[30].size()==4,"30 terrains, deux bâtiments, quatre lignes sans rappel")
	snapshot = snapshot.duplicate(true)
	snapshot[59].lines.erase(0)
	center.sync_idle(snapshot)
	var entries: Array = center.pending_plots()[30]
	check(entries.size()==3 and entries.back().caption.contains("Ligne 3 · Stock plein"),"reprise partielle")


func test_auction() -> void:
	var f := Fixture.new(rs,world)
	f.give(1,570)
	var seller := f.st(1).cash()
	var buyer := f.st(2).cash()
	check(f.publish(1,570,1000000).accepted and f.bid(2,570).accepted and f.st(2).cash()==buyer-1000000,"réservation unique 10 000 Ducats")
	f.expire(570)
	check(f.st(2).owners.has(570) and f.st(1).cash()==seller+1000000 and f.st(2).cash()==buyer-1000000,"règlement 10 000 Ducats")
