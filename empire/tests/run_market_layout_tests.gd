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
	market._search_edit.text = value
	market._search_edit.text_changed.emit(value)
	await settle()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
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
	check(root.get_visible_rect().grow(1).encloses(market._frame.get_global_rect()), "cadre contenu dans la fenêtre")
	for tab_button in [market._tab_products, market._tab_employees, market._sort_btn]:
		check(market._frame.get_global_rect().encloses(tab_button.get_global_rect()), "commande accessible")
	await snap("produits")
	await press(market._tab_employees)
	await snap("employes")
	check(market._left.get_child_count() >= 50, "liste longue du Bureau")
	var last := market._left.get_child(-1)
	var sc := market._left.get_parent() as ScrollContainer
	sc.ensure_control_visible(last)
	await settle()
	check(sc.scroll_vertical > 0 and sc.get_global_rect().intersects(last.get_global_rect()), "dernière offre accessible")
	await _search("zzzz introuvable")
	check(market._left_title.text.ends_with("(0)") and market._left.get_child(0) is Label, "aucun résultat")
	await _search("")
	await press(market._tab_products)
	market.buy_pressed.connect(func(id: int, qty: int) -> void: receipts.append([id, qty]))
	await _purchase_product()
	await _product_sale()
	await _employee_trade()
	_check_sale_status()
	await _long_listing()
	a.state.listings.clear()
	a.state.foreign_listings.clear()
	market.refresh(game._market_info(a.state))
	check(market._left_title.text.ends_with("(0)"), "marché sans employé")
	await press(market._tab_products)
	check(market._left_title.text.ends_with("(0)"), "marché sans produit")
	await press(_button(market, "×"))
	check(not is_instance_valid(game._market_panel) and game._search_layer.visible, "fermeture et retour à la carte")
	print("EW-031 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func _purchase_product() -> void:
	var offer: Dictionary = market._sorted(market._info.offers_products, "price_cents")[0]
	var id := int(offer.listing_id)
	var pid := str(offer.product)
	# Lot assez petit pour entrer dans l'entrepôt de départ lors des deux achats.
	a.state.listing(id).qty = 27
	market.refresh(game._market_info(a.state))
	await settle()
	var cash := a.state.cash()
	var stock := a.state.stock(pid)
	await press(_button(market._left.get_child(0), "Acheter 10"))
	check(receipts.has([id, 10]) and int(a.state.listing(id).qty) == 17, "achat partiel, identifiant et quantité")
	await press(_button(market._left.get_child(0), "Tout ·"))
	check(receipts.has([id, 17]) and a.state.listing(id).is_empty(), "achat du reliquat et suppression")
	var partial := TradeRules.settlement(a._rs, 10 * int(offer.price_cents))
	var rest := TradeRules.settlement(a._rs, 17 * int(offer.price_cents))
	check(a.state.cash() == cash - int(partial.debit) - int(rest.debit) and a.state.stock(pid) == stock + 27, "stock et montants frais compris")


func _product_sale() -> void:
	await _search(a._rs.product_name("wheat"))
	await press(_button(market._right, "Vendre"))
	var sale: SaleOverlay = game._sale_overlay
	check(is_instance_valid(sale) and sale.pid() == "wheat", "accès au bon produit depuis le stock")
	if not is_instance_valid(sale):
		return
	var sheet := sale._sheet
	sheet._qty_edit.text = "3"
	sheet._qty_edit.text_changed.emit("3")
	await press(sheet._go)
	await press(_button(sale, "Fermer"))
	var listing := _own("product")
	check(not listing.is_empty() and listing.product == "wheat" and listing.qty == 3, "publication depuis la fiche de stock")
	if listing.is_empty():
		return
	var id := int(listing.id)
	var price := int(listing.unit_cents)
	await press(_button(market._right, "Prix"))
	await press(_button(game._price_dialog, "+10 %"))
	await press(_button(game._price_dialog, "Mettre en vente"))
	check(a.state.listing(id).unit_cents > price, "remise en vente du même lot au nouveau prix")
	var stock := a.state.stock("wheat")
	a.state.listing(id).expires = a.state.tick
	a._expire_listings()
	market.refresh(game._market_info(a.state))
	await settle()
	check(a.state.listing(id).is_empty() and a.state.stock("wheat") == stock + 3 and _button(market._right, "Retirer") == null, "annonce expirée et stock restitué")
	await _search("")


func _employee_trade() -> void:
	await press(market._tab_employees)
	await press(_button(market._bar_holder, "Managers"))
	check(market._left.get_child_count() >= 2 and _button(market._left, "Société niv.").disabled, "restriction des managers")
	await press(_button(market._bar_holder, "Extraction"))
	var worker: Dictionary = {}
	for e: Dictionary in market._sorted(market._info.offers_employees, "price_cents"):
		if e.affordable and int(e.listing_id) < -1:
			worker = e
			break
	check(not worker.is_empty(), "recrue disponible")
	if worker.is_empty():
		return
	await _search(worker.name)
	await press(_button(market._left, "Détails"))
	var expanded := market._left.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.is_visible_in_tree() and l.text.contains(worker.wage_text))
	check(expanded, "salaire et compétences de la fiche dépliée")
	var cash := a.state.cash()
	var count := a.state.employees.size()
	await press(_button(market._left, "Recruter"))
	check(receipts.has([int(worker.listing_id), 1]) and a.state.employees.size() == count + 1 and a.state.cash() == cash - int(worker.price_cents), "recrutement de la carte au prix affiché")
	await press(_button(market._right, "Vendre"))
	await press(_button(game._price_dialog, "Mettre en vente"))
	var listed := _own("employee")
	check(not listed.is_empty() and listed.employee.name == worker.name, "employé proposé par le joueur")
	if not listed.is_empty():
		var emp_id := int(listed.employee.id)
		await press(_button(market._right, "Retirer"))
		check(a.state.listing(listed.id).is_empty() and not a.state.employee(emp_id).is_empty(), "annulation et retour de la même carte")
	await _search("")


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
	# La projection multijoueur conserve le grand identifiant et accepte les raisons
	# sociales longues. Le montant doit rester lisible même pour un achat refusé.
	var source: Dictionary = a.state.listings.filter(func(l: Dictionary) -> bool: return l.kind == "product")[0].duplicate(true)
	source.id = 121
	source.qty = 73152
	source.unit_cents = 9876543
	var offer := TradeRules.public_listing(27, "Compagnie internationale des négociants de Saint-Laurent", source)
	a.state.foreign_listings.append(offer)
	market.refresh(game._market_info(a.state))
	await press(market._tab_products)
	await press(_button(market._bar_holder, "Toutes"))
	await _search("Saint-Laurent")
	var buttons := market._left.find_children("*", "Button", true, false)
	check(buttons.size() == 2, "offre multijoueur trouvée par sa raison sociale")
	for b: Button in buttons:
		check(b.disabled and market._frame.get_global_rect().encloses(b.get_global_rect()), "grand montant lisible et achat indisponible")
	var matches := market._sorted(market._info.offers_products, "price_cents")
	check(matches.size() == 1 and int(matches[0].listing_id) == TradeRules.view_id(27, 121), "identifiant multijoueur conservé")
	# L’autorité locale refuse une annonce étrangère. La carte transmet néanmoins
	# son identifiant public entier et la quantité demandée au gestionnaire normal.
	offer.unit_cents = 102
	offer.qty = 12
	market.refresh(game._market_info(a.state))
	await settle()
	var balance := a.state.cash()
	await press(_button(market._left, "Acheter 10"))
	check(receipts.has([TradeRules.view_id(27, 121), 10]) and a.state.cash() == balance, "identifiant public 64 bits, quantité et refus sans débit")
	await _search("")
	await press(market._tab_employees)
