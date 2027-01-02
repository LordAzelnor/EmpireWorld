extends "res://empire/tests/gameplay_ui_test.gd"
## EW-031. Parcours du marché avec l'autorité locale et les mêmes signaux qu'en ligne.

var game: Node
var a: LocalAuthority
var market: MarketPanel
var receipts: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _button(node: Node, prefix: String) -> Button:
	for b: Button in node.find_children("*", "Button", true, false):
		if (b.text.begins_with(prefix) or b.accessibility_name == prefix) and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _own(kind: String) -> Dictionary:
	for item: Dictionary in a.state.listings:
		if item.seller == "player" and item.kind == kind:
			return item
	return {}


func _search(value: String) -> void:
	market.tools.search.text = value
	market.tools.search.text_changed.emit(value)
	await settle()


## EW-069 : une ligne se choisit, la fiche et l'action sont à droite.
func _rows() -> Array:
	return market._list.find_children("*", "PanelContainer", true, false).filter(func(n: Node) -> bool: return n is NightKit.Row and not n.is_queued_for_deletion())


func _open(id: String) -> void:
	await press((market.window.left.find_child(id, true, false) as NightKit.Row).button)


func _tab(id: String) -> void:
	await press(market.window.left.find_child("Tabs", true, false).get_node(id))


func _mode(id: String) -> void:
	await press(market.window.tab_button(id))


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = authority.current
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame"))
	a.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Levant","family":"agriculture"}))
	a.state.society.cash = 2947000
	for offer: Dictionary in a.state.listings:
		if int(offer.id) < -1 and offer.employee.role == "worker" and offer.employee.spec == "commerce":
			check(a.submit(GameCommand.make("BuyListing", {"listing_id":offer.id,"qty":1})).accepted, "seconde carte de l’équipe")
			break
	var depot := int(a.state.enterprises[0].id)
	StockRules.deposit(a.state, depot, "wheat", 120)
	StockRules.deposit(a.state, depot, "fruit", 88)
	await settle()
	await press(game._hud._nav_buttons.market)
	market = game._market_panel
	check(is_instance_valid(market), "entrée Marché du HUD")
	if not is_instance_valid(market):
		quit(1)
		return
	check(root.get_visible_rect().grow(1).encloses(market.window._panel.get_global_rect()), "cadre contenu dans la fenêtre")
	await snap("10_Acheter")
	market.buy_pressed.connect(func(id: int, qty: int) -> void: receipts.append([id, qty]))
	await _purchase_product()
	await _tab("employees")
	await snap("12_Recruter")
	check(_rows().size() >= 50, "liste longue du Bureau")
	var last: Control = _rows().back()
	var sc := market.window._left_scroll
	sc.ensure_control_visible(last)
	await settle()
	check(sc.scroll_vertical > 0 and sc.get_global_rect().intersects(last.get_global_rect()), "dernière offre accessible")
	await _search("zzzz introuvable")
	check(_rows().is_empty() and says(market.window.left, "Aucun résultat"), "aucun résultat")
	await _search("")
	await _employee_trade()
	await _product_sale()
	_check_sale_status()
	await _long_listing()
	if args.has("--resize-test"):
		await _resize_form()
	a.state.listings.clear()
	a.state.foreign_listings.clear()
	var empty: Dictionary = game._market_info(a.state)
	check(empty.offers_products.size() == 1 and empty.offers_products[0].product == "energy", "énergie même sans annonce physique")
	empty.offers_products.clear()
	market.refresh(empty)
	await settle()
	check(_rows().is_empty() and says(market.window.left, "Aucune offre"), "marché vide")
	await press(market.window.close_button)
	check(not is_instance_valid(game._market_panel) and game._search_layer.visible, "retour carte")
	print("EW-052 Marché ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)

func _purchase_product() -> void:
	var offer: Dictionary = market.shown()[0]
	var id := int(offer.listing_id)
	var pid := str(offer.product)
	a.state.listing(id).qty = 27
	market.refresh(game._market_info(a.state))
	await settle()
	var cash := a.state.cash()
	var stock := a.state.stock(pid)
	await _open("Offer%d" % id)
	market._step.field.text = "10"
	market._step.field.text_changed.emit("10")
	await settle()
	await snap("11_Achat_lot")
	check(a.state.cash() == cash and a.state.stock(pid) == stock,"rien ne bouge avant l’achat")
	check(market._facts.total.text == Money.amount(TradeRules.settlement(a._rs,10*int(offer.price_cents)).debit),"total frais compris affiché avant l’achat")
	await press(market._go)
	check(receipts.has([id,10]) and int(a.state.listing(id).qty)==17,"achat partiel")
	await press(_button(market.window.side,"Max"))
	await press(market._go)
	check(receipts.has([id,17]) and a.state.listing(id).is_empty(),"achat du reliquat")
	var partial := TradeRules.settlement(a._rs,10*int(offer.price_cents))
	var rest := TradeRules.settlement(a._rs,17*int(offer.price_cents))
	check(a.state.cash()==cash-int(partial.debit)-int(rest.debit) and a.state.stock(pid)==stock+27,"frais réels et stock")

func _product_sale() -> void:
	await _mode("sell")
	await _tab("products")
	await snap("14_Vendre")
	await _search(a._rs.product_name("wheat"))
	await _open("Item_wheat")
	var sale: ProductSheet = market.desk.sheet
	check(is_instance_valid(sale) and sale._info.id=="wheat","fiche de vente commune")
	if not is_instance_valid(sale):
		return
	game._open_inventory()
	await settle()
	check(game._market_panel == null and game._stocks.desk.sheet is ProductSheet,"même fiche dans Stocks, une seule fenêtre")
	await press((game._stocks.window.left.find_child("Item_wheat", true, false) as NightKit.Row).button)
	sale = game._stocks.desk.sheet
	await snap("09_Vente")
	sale._qty_edit.text = "3"
	sale._qty_edit.text_changed.emit("3")
	var cash := a.state.cash()
	await press(sale._go)
	var listing := _own("product")
	check(not listing.is_empty() and listing.product=="wheat" and listing.qty==3 and a.state.cash()==cash,"réservation sans mouvement")
	if listing.is_empty():
		return
	game._close_stocks()
	game._open_market("sell")
	market = game._market_panel
	market.buy_pressed.connect(func(id: int, qty: int) -> void: receipts.append([id, qty]))
	await settle()
	await _tab("listings")
	await snap("16_Mes_annonces")
	var id := int(listing.id)
	var price := int(listing.unit_cents)
	await press(_button(market.window.foot,"Changer le prix"))
	market.form._unit_edit.text = Money.amount(price+1)
	market.form._unit_edit.text_changed.emit(Money.amount(price+1))
	await press(market.form._go)
	check(a.state.listing(id).unit_cents==price+1,"prix modifié")
	var stock := a.state.stock("wheat")
	a.state.listing(id).expires = a.state.tick
	a._expire_listings()
	a._expire_listings()
	market.refresh(game._market_info(a.state))
	check(a.state.listing(id).is_empty() and a.state.stock("wheat")==stock+3 and _button(market.window,"Retirer")==null,"expiration unique et restitution")


func _employee_trade() -> void:
	await choose(market.tools.category, "Managers")
	check(market._go.disabled and market._go.text.contains("niv."),"niveau des managers")
	await choose(market.tools.category, "Extraction")
	var worker: Dictionary = {}
	for e: Dictionary in market.shown():
		if e.affordable and int(e.listing_id)<-1:
			worker=e
			break
	check(not worker.is_empty(),"recrue disponible")
	if worker.is_empty():
		return
	await _search(worker.name)
	await _open("Employee%d" % int(worker.listing_id))
	await snap("13_Fiche_employe")
	check(says(market.window.side, Money.amount(EmployeeRules.wage_cents_per_day(a._rs, worker.person))),"salaire réel de la fiche")
	var cash := a.state.cash()
	var count := a.state.employees.size()
	await press(market._go)
	check(receipts.has([int(worker.listing_id),1]) and a.state.employees.size()==count+1 and a.state.cash()==cash-int(worker.price_cents),"recrutement au prix affiché")
	await _mode("sell")
	await _tab("employees")
	await snap("15_Vendre_employes")
	await _search(worker.name)
	await press(market._go)
	await press(market.form._go)
	var listed := _own("employee")
	check(not listed.is_empty() and listed.employee.name==worker.name,"annonce d’employé")
	if not listed.is_empty():
		var emp_id := int(listed.employee.id)
		await _tab("listings")
		await press(_button(market.window.foot,"Retirer"))
		check(a.state.listing(listed.id).is_empty() and not a.state.employee(emp_id).is_empty(),"annulation, même carte")

func _check_sale_status() -> void:
	var st := GameState.new()
	var order := {"made":0}
	var line := {"running":false, "queue":[order]}
	st.buildings.append({"id":80, "lines":[line]})
	var worker := {"assigned":80, "line":0}
	check(game._market_sale_status(st, worker) == "", "affectation sans commande commencée vendable")
	line.running = true
	check(game._market_sale_status(st, worker) == "Production en cours", "ouvrier en production indisponible")
	line.running = false
	order.made = 1
	check(game._market_sale_status(st, worker) == "Production en cours", "commande entamée en pause indisponible")
	worker.assigned = 0
	worker.training = {"end":12}
	check(game._market_sale_status(st, worker) == "En formation", "employé en formation indisponible")


func _long_listing() -> void:
	await _mode("buy")
	var source: Dictionary = a.state.listings.filter(func(l:Dictionary)->bool: return l.kind=="product")[0].duplicate(true)
	source.id=121
	source.qty=73152
	source.unit_cents=9876543
	var offer:=TradeRules.public_listing(27,"Compagnie internationale des négociants de Saint-Laurent",source)
	a.state.foreign_listings.append(offer)
	market.refresh(game._market_info(a.state))
	await _search("Saint-Laurent")
	var matches:=market.shown()
	check(matches.size()==1 and int(matches[0].listing_id)==TradeRules.view_id(27,121),"identifiant multijoueur")
	check(market._go.disabled and market.window._panel.get_global_rect().encloses(market._go.get_global_rect()),"grand montant et refus sans débit")
	offer.unit_cents=102
	offer.qty=12
	market.refresh(game._market_info(a.state))
	await settle()
	var balance:=a.state.cash()
	market._set_qty("10")
	await press(market._go)
	check(receipts.has([TradeRules.view_id(27,121),10]) and a.state.cash()==balance,"ID 64 bits, refus sans débit")
	await _search("")

func _resize_form() -> void:
	var start := root.size
	var id := "wheat"
	var original := UiTheme.preview_phone
	await _mode("sell")
	await _open("Item_" + id)
	var form: ProductSheet = market.desk.sheet
	form._qty_edit.text = "2"
	form._qty_edit.text_changed.emit("2")
	form._unit_edit.text = "0,58"
	form._unit_edit.text_changed.emit("0,58")
	for resolution: Vector2i in [Vector2i(640,320),Vector2i(1366,768),start]:
		UiTheme.preview_phone = resolution.y <= 500
		root.size = resolution
		await settle()
		await settle()
		form = market.desk.sheet
		check(market.window.small == (resolution.y <= 500) and form._qty_edit.text=="2" and form._unit_edit.text=="0,58","brouillon pendant le redimensionnement")
		check(market.window._panel.get_global_rect().grow(1).encloses(form._go.get_global_rect()),"confirmation visible après rotation")
	UiTheme.preview_phone = original
	await _mode("buy")
