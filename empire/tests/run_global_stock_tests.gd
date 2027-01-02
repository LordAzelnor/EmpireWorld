extends "res://empire/tests/gameplay_ui_test.gd"
## Recette du stock unique. Les montants, produits et parcelles viennent du monde de test.
var game: Node
var a: LocalAuthority

func _initialize() -> void:
	run.call_deferred()

## Lignes de produits affichées dans l'inventaire.
func rows(panel: Node) -> int:
	return panel.window.left.find_children("Item_*", "PanelContainer", true, false).filter(func(row: Node) -> bool: return not row.is_queued_for_deletion() and not str(row.name).begins_with("Item_l_") and not str(row.name).begins_with("Item_s_")).size()


func run() -> void:
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	var screen := Vector2(844,390)
	for safe: Rect2 in [Rect2(45,0,799,390), Rect2(0,0,792,390)]:
		var bounds := NightWindow.phone_area(screen, safe, 1.0)   # EW-069 : cadre commun des grandes fenêtres, à 6 px des bords
		check(safe.encloses(bounds) and bounds.position.y == 6 and bounds.end.y == 384, "zone sûre en paysage")
		check(bounds.position.x == maxf(8,safe.position.x) and bounds.end.x == minf(836,safe.end.x), "aucune marge doublée au poinçon")
	var keyboard := Rect2(0,0,844,235)
	check(NightWindow.phone_area(screen, keyboard, 1.0).end.y == keyboard.end.y, "clavier virtuel déduit une seule fois")
	var fees := Ruleset.new()
	fees.sales = {"buyer_fee_bps":100, "seller_fee_bps":100}
	var purchase := TradeRules.settlement(fees, 10 * 51)
	var sale := TradeRules.settlement(fees, 250 * 56)
	check(purchase.buyer_fee == 5 and purchase.debit == 515 and sale.credit == 13860, "exemples de frais par exécution, en centimes")
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir") and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame"))
	a.submit(GameCommand.make("FoundSociety", {"name":"Réserve commune", "family":"agriculture"}))
	var st := a.state
	var rs := a._rs
	var eid := st.company_id()
	var ids := []
	for p: Dictionary in a.world().parcels:
		if p.rarity == "H" and not ids.has(int(p.id)):
			ids.append(int(p.id))
		if ids.size() == 4:
			break
	var base := rs.warehouse_capacity(0)
	var expected := base
	var levels := [6,4,3,2]
	for i in ids.size():
		var id := int(ids[i])
		st.owners[id] = eid
		st.parcel_development[str(id)] = GameState.Land.fresh()
		var plot := st.plot_state(id)
		plot.level = levels[i]
		var warehouse := 3-i
		if warehouse > 0:
			plot.services.warehouse = {"level":warehouse,"slot":1,"upgrade_to":0,"upgrade_left":0}
		var addition := (rs.warehouse_capacity(warehouse) - base) * GameState.Land.factor(plot.level) / 10000
		expected += addition
		check(StockRules.contribution(rs,st,id) == addition, "apport réel du niveau et de la parcelle")
	check(StockRules.capacity(rs,st) == expected, "base unique et somme des apports")
	var start_stock := StockRules.used(st)
	StockRules.deposit(st,eid,"wheat",expected - start_stock - 1,ids[0])
	check(StockRules.room(rs,st,eid,"ore",ids[3]) == 1, "dernière place pour un autre produit sur une parcelle sans entrepôt")
	StockRules.deposit(st,eid,"ore",1,ids[3])
	check(StockRules.room(rs,st,eid,"fruit",ids[1]) == 0, "tous les produits partagent le plafond")
	var reserved := StockRules.take(st,"wheat",9,eid,ids[0])
	StockRules.deposit(st,eid,"fruit",9,ids[1])
	StockRules.give_back(rs,st,"wheat",reserved)
	check(StockRules.used(st) == expected + 9 and StockRules.room(rs,st) == 0,"restitution intégrale même en excédent")
	var old := GameState.from_dict(st.to_dict())
	check(StockRules.used(old) == expected + 9, "quantités préservées à la reprise")
	check(StockRules.take(st,"fruit",5).size() > 0, "sorties possibles en excédent")
	st.plot_state(ids[3]).services.warehouse = {"level":1,"slot":1,"upgrade_to":0,"upgrade_left":0}
	check(StockRules.capacity(rs,st) > expected and StockRules.room(rs,st) > 0, "l’entrepôt supplémentaire libère la réserve globale")
	st.plot_state(ids[3]).services.erase("warehouse")
	for pid in StockRules.totals(st):
		StockRules.set_total(rs,st,pid,0)
	var sample := 0
	for p: Dictionary in rs.products:
		if sample == 12:
			break
		StockRules.deposit(st,eid,p.id, maxi(1, floori(float(expected) / (5 + sample * 4))),ids[sample%4])
		sample += 1
	if expected == 5845:
		var supplement := 4488 - StockRules.used(st)
		StockRules.deposit(st, eid, "wheat", supplement, ids[0])
		check(StockRules.room(rs,st) == 1357 and roundi(100.0 * StockRules.used(st) / expected) == 77, "jeu d’essai du kit : 4 488 unités, 1 357 places, 77 %")
	game._refresh_all()
	await settle()
	await snap("20_Monde")
	game._on_nav_pressed("stocks")
	await settle()
	var panel = game._stocks
	check(is_instance_valid(panel) and panel.tab == "inventory","Stocks ouvre Inventaire")
	check(rows(panel) == sample,"une seule ligne par produit")
	check(root.get_visible_rect().grow(1).encloses(panel.window._panel.get_global_rect()),"cadre Stocks dans la fenêtre")
	for label in ["frame","head","tools","scroll"]:
		var control: Control = {"frame":panel.window._panel,"head":panel._head,"tools":panel.tools,"scroll":panel.window._left_scroll}[label]
		print("RECT ",label," ",root.get_final_transform()*control.get_global_rect())
	await snap("07_Inventaire")
	# EW-069 : le solde se lit dans la barre du haut ; l'en-tête du stock porte les places et la valeur au cours.
	check(panel._head._used.text == "%s sur %s places" % [Money.grouped(StockRules.used(st)), Money.grouped(StockRules.capacity(rs,st))], "places occupées et totales, montant complet")
	check(not panel._head._used.get_global_rect().intersects(panel._head._free.get_global_rect()), "places occupées et libres séparées")
	var active_search: LineEdit = panel.tools.search
	active_search.grab_focus()
	active_search.edit()
	game._refresh_all()
	await settle()
	check(panel.tools.search == active_search and active_search.has_focus() and active_search.is_editing(), "la saisie reste active pendant un rafraîchissement")
	active_search.text = "introuvable"
	active_search.text_changed.emit("introuvable")
	check(rows(panel) == 0 and says(panel.window.left, "Aucun produit ne correspond"),"recherche vide")
	active_search.text = ""
	active_search.text_changed.emit("")
	check(rows(panel) == sample, "recherche effacée")
	var wheat := st.stock("wheat")
	var price := MarketRules.price_cents(rs, st, 2026, "wheat")
	var order := a.submit(GameCommand.make("ListProduct", {"product":"wheat", "qty":wheat, "unit_cents":price}))
	check(order.accepted, "U04 tout le blé mis en réserve")
	if order.accepted:
		game._refresh_all()
		await settle()
		var sheet: Dictionary = panel._data.sale.sheets.wheat
		check(rows(panel) == sample and sheet.stock == 0 and sheet.reserved_market == wheat, "U04 produit entièrement réservé toujours listé")
		check(says(panel.window.left, "0 libres · %s réservés" % Money.grouped(wheat)), "U04 quantités libres et réservées")
		await snap("07b-reserve")
		check(a.submit(GameCommand.make("CancelListing", {"listing_id":order.events[0].payload.listing.id})).accepted and st.stock("wheat") == wheat, "U04 retour du stock commun")
	await press(panel.window.tab_button("warehouses"))
	check(panel.tab == "warehouses" and panel.window.left.find_children("Plot*", "PanelContainer", true, false).size() == ids.size(),"parcelles avec et sans entrepôt")
	await snap("08_Entrepots")
	var desktop := root.size.x > 1100
	if not output.is_empty() and desktop:
		await press(game._hud._nav_buttons.finance)
		check(is_instance_valid(game._panel) and game._panel.finance and not is_instance_valid(game._stocks), "navigation mondiale directe Stocks vers Finance")
		game._go_back()
		await settle()
		game._open_inventory()
		await settle()
		panel = game._stocks
		var old_size := root.size
		root.size = Vector2i(740,360)
		for frame_index in 90:
			await process_frame
			if panel.window.small and root.get_visible_rect().grow(1).encloses(panel.window._panel.get_global_rect()):
				break
		check(panel.window.small and root.get_visible_rect().grow(1).encloses(panel.window._panel.get_global_rect()),
			"redimensionnement pendant la consultation · fenêtre %s, panneau %s" % [root.get_visible_rect(),panel.window._panel.get_global_rect()])
		root.size = old_size
	game._go_back()
	await settle()
	check(not is_instance_valid(game._stocks) and game._search_layer.visible,"retour à la carte")
	print("Stocks : ", errors, " écart(s)")
	quit(1 if errors else 0)
