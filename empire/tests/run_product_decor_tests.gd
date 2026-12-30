extends "res://empire/tests/gameplay_ui_test.gd"

var a: LocalAuthority
var game: Node
var rs: Ruleset
const PRODUCTS := ["aluminium", "consoles", "washers"]
const BUILDINGS := ["orchard", "components_plant", "supermarket"]


func _initialize() -> void:
	_run.call_deferred()


func command(kind: String, data: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " " + result.reason_code)



func market_test() -> void:
	a.state.listings.clear()
	for i in PRODUCTS.size():
		var id: String = PRODUCTS[i]
		var unit := int(game._product_cours(rs, a.state, id).price)
		a.state.listings.append({"id": 8000 + i, "kind":"product", "seller":"npc", "seller_name":["Azelcorp","Atlas","Boréal"][i],
			"product":id, "qty":10, "unit_cents":unit, "employee":{}})
	StockRules.deposit(a.state, int(a.state.enterprises[0].id), "aluminium", 30)
	command("ListProduct", {"product":"aluminium", "qty":10, "unit_cents":game._product_cours(rs, a.state, "aluminium").price})
	game._open_market()
	await settle()
	var market: MarketPanel = game._market_panel
	# EW-069 : le portrait du produit est un médaillon ivoire, à gauche de son nom dans chaque ligne.
	for i in PRODUCTS.size():
		var row := market.window.left.find_child("Offer%d" % (8000 + i), true, false) as NightKit.Row
		var medal := row.find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n is NightMedallion)[0] as NightMedallion
		if UiTheme.compact_mode() and game._chat._tab.is_visible_in_tree() and not UiNight.phone():
			check(medal.get_global_rect().position.x >= game._chat._tab.get_global_rect().end.x, "portrait dégagé de la languette du tchat")
		check(row.title.text == rs.product_name(PRODUCTS[i]), "portrait auprès du nom dans l’offre")
		check(pictures(row).has(PRODUCTS[i]), "texture partagée")
	check(pictures(market.window.left).size() == PRODUCTS.size(), "trois offres de référence")
	market.set_mode("sell")
	check(pictures(market.window.left).has("aluminium"), "portrait dans le stock du vendeur")
	market.set_tab("listings")
	check(pictures(market.window.left).has("aluminium"), "portrait dans son annonce")
	market.set_mode("buy")
	await settle()
	await snap("01-marche")
	# Faire défiler jusqu’à la dernière offre puis contrôler sa position : l'achat, lui, reste visible à droite.
	var scroller := market.window._left_scroll
	var last_row := market.window.left.find_child("Offer8002", true, false) as NightKit.Row
	scroller.ensure_control_visible(last_row)
	await settle()
	check(root.get_visible_rect().grow(1.0).encloses(market.window._panel.get_global_rect()), "les deux colonnes tiennent dans la fenêtre")
	check(scroller.get_global_rect().grow(1.0).encloses(last_row.get_global_rect()) and market._go.is_visible_in_tree(), "actions visibles jusqu’à la dernière ligne")
	scroller.scroll_vertical = 0
	var family := rs.product_family("aluminium", true)
	await choose(market.tools.category, rs.family_name(family))
	check(market.tools.state.category == family and pictures(market.window.left).has("aluminium"), "filtre de famille")
	for id: String in pictures(market.window.left):
		check(rs.product_family(id, true) == family, "filtre appliqué à la bonne vignette")
	await choose(market.tools.category, "Catégories")
	await choose(market.tools.order, "Moins cher")
	var prices := market.shown().map(func(item: Dictionary) -> int: return int(item.price_cents))
	var sorted := prices.duplicate()
	sorted.sort()
	check(prices == sorted and pictures(market.window.left).size() == PRODUCTS.size(), "tri des trois produits")
	market.tools.search.text = "Aluminium"
	market.tools.search.text_changed.emit("Aluminium")
	await settle()
	check(market.shown().size() == 1 and pictures(market.window.left).has("aluminium"), "recherche et identité")
	var stock_before := a.state.stock("aluminium")
	var cash_before := a.state.cash()
	var charge := TradeRules.settlement(rs, int(a.state.listing(8000).unit_cents) * 10)
	market._set_qty("10")
	await press(market._go)
	check(a.state.stock("aluminium") == stock_before + 10 and a.state.cash() == cash_before - charge.debit, "bouton d’achat, stock et débit")
	game._close_market()
	game._on_search_go("stock", {"enterprise_id":a.state.enterprises[0].id,"product_id":"aluminium"})
	await settle()
	check(pictures(game._stocks).has("aluminium"), "même portrait dans Stocks")
	game._close_all_screens()


## Produits de référence dont le médaillon est affiché sous `node`.
func pictures(node: Node) -> Array:
	var found := []
	for medal: Node in node.find_children("*", "Control", true, false):
		if medal is NightMedallion and not medal.is_queued_for_deletion():
			for id: String in PRODUCTS:
				if medal.picture == ParcelArtCatalog.texture(id) and not found.has(id):
					found.append(id)
	return found


func visual_decor(scene: ParcelScene) -> Dictionary:
	var entries := {}
	# Si le climat du kit manque, les décors du plateau historique restent disponibles.
	var info: Dictionary = game._parcel_view._info
	check(scene._roads != null and not scene._legacy, "terrain illustré et chemins")
	var art := preload("res://empire/ui/parcel_visuals.gd")
	var climate: Dictionary = art._climates[info.biome_key]
	art._climates.erase(info.biome_key)
	var fallback := ParcelScene.new()
	fallback.configure(info, 0)
	art._climates[info.biome_key] = climate
	check(fallback._legacy and fallback._ground != null, "plateau de secours")
	for layer: Dictionary in fallback._layers:
		if layer.has("decor"):
			entries[layer.rect.position] = layer.decor
	fallback.free()
	return entries


func tap_scene(scene: ParcelScene, point: Vector2) -> void:
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * point)
		touch.pressed = down
		root.push_input(touch)
		await process_frame
	await settle()


func terrain_test() -> void:
	var ids := {}
	for plot: Dictionary in a.world().parcels:
		if plot.biome_key == "taiga" and plot.rarity in ["D","C"] and not ids.has(plot.rarity) and AcquisitionRules.check(rs, a.state, plot).ok:
			ids[plot.rarity] = plot.id
	check(ids.size() == 2, "deux terrains de taïga")
	if ids.size() < 2:
		return
	game._open_parcel_view(ids.D)
	await settle()
	var natural := visual_decor(game._parcel_view._scene)
	check(natural.size() == 3 and "affleurement" in natural.values() and "lisiere_de_pins" in natural.values(), "taïga D nue")
	await snap("02-taiga-d")
	var pid := int(ids.C)
	game._open_parcel_view(pid)
	await settle()
	var upper := visual_decor(game._parcel_view._scene)
	check(upper.size() == 5 and "puits_couvert" in upper.values() and "panneau_direction" in upper.values(), "taïga C avant achat")
	await snap("03-taiga-c")
	command("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":rs.purchase_price(a._parcels[pid], a.state.owned_count())})
	a.state.parcel_development[str(pid)].level = 7 # Ancienne parcelle déjà débloquée, prête à construire.
	game._open_parcel_view(pid)
	await settle()
	var previous := visual_decor(game._parcel_view._scene)
	check(previous == upper, "acquisition et trois emplacements disponibles sans décor d’activité")
	await snap("04-parcelle-0")
	for slot in BUILDINGS.size():
		command("BuildBuilding", {"parcel_id":pid,"slot":slot,"building_id":BUILDINGS[slot]})
		game._open_parcel_view(pid)
		await settle()
		var current := visual_decor(game._parcel_view._scene)
		check(current.size() == previous.size()+1, "une pièce supplémentaire au site %d" % slot)
		for point in previous:
			check(current.get(point) == previous[point], "décor précédent immobile")
		previous = current
		await snap("0%d-parcelle-%d" % [5 + slot, slot + 1])
	command("UpgradeBuilding", {"parcel_id":pid,"building_id":a.state.building_on(pid,1).id})
	command("UpgradeHq", {"epoch":a.state.plot_state(pid).get("epoch",0), "enterprise_id":a.state.owners[pid], "kind":"warehouse", "target":1, "parcel_id":pid, "slot":0})
	game._open_parcel_view(pid)
	await settle()
	check(visual_decor(game._parcel_view._scene) == previous, "améliorations ou chantier initial de gestion sans nouveau décor")
	a.save_path = "user://ew007_test_reload.json"
	a._save()
	a.setup(rs, a._seed, a.save_path, a.world())
	game._open_parcel_view(pid)
	await settle()
	check(visual_decor(game._parcel_view._scene) == previous, "mêmes pièces et ancrages après sauvegarde et relecture")
	for slot in BUILDINGS.size():
		var scene: ParcelScene = game._parcel_view._scene
		await tap_scene(scene, scene._origin() + scene.site_center(slot) * scene._scale_factor())
		check(game._parcel_view.section == "building_card" and game._activity_slot == slot, "sélection du site %d" % slot)
		await press(sheet_button(game._parcel_view._plot_sheet, "manage"))
		check(game._activity_slot == slot and game._parcel_view.section == "production", "Gérer le site %d" % slot)
		await press(game._parcel_view._screen.close_button)
		game._parcel_view.set_section("")
	a.advance(12)
	game._open_parcel_view(pid)
	await settle()
	check(visual_decor(game._parcel_view._scene).size() == previous.size()+1, "le nouvel entrepôt achevé ajoute sa réserve")
	command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":a.state.building_on(pid,1).id})
	game._open_parcel_view(pid,1)
	await settle()
	game._parcel_view.focus_line(0)
	await settle()
	# EW-069 : le formulaire est dans la fenêtre du bâtiment ; matières et produit y sont des médaillons.
	var dialog: OrderDialog = game._parcel_view._desk.form
	check(dialog != null, "modale de recette")
	if dialog != null:
		var recipe_icons := {}
		for medal: NightMedallion in dialog.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is NightMedallion):
			if medal.has_meta("product"):
				recipe_icons[medal.get_meta("product")] = medal.picture
		var choice: Button = dialog._choices.find_children("*", "Button", true, false)[0]
		recipe_icons["components"] = choice.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is NightMedallion)[0].picture
		for id in ["aluminium","copper","plastic","components"]:
			check(recipe_icons.get(id) == ParcelArtCatalog.texture(id), "portrait de recette " + id)
	print("Taïga D n° ", ids.D, " · taïga C n° ", pid, " · 0 à 3 bâtiments")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = authority.current
	rs = a._rs
	a.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Atelier du Nord","family":"agriculture"})
	a.state.society.level = 25
	a.state.society.cash = 1000000000
	check(rs.products.size() == 82, "catalogue complet")
	for product: Dictionary in rs.products:
		var tex := ParcelArtCatalog.texture(str(product.id))
		check(tex != null and tex.get_width() == 128, "SVG importé de " + str(product.id))
	check(ParcelArtCatalog.texture("copper") != ParcelArtCatalog.texture("copper_ore"), "cuivre raffiné et minerai distincts")
	await market_test()
	if args.has("--market-only"):
		print("EW-007 Marché ", root.size, " · ", errors, " échec(s)")
		quit(0 if errors == 0 else 1)
		return
	if output != "":
		await create_timer(2.3).timeout # Laisser disparaître le reçu de l’achat du marché.
	await terrain_test()
	print("EW-007 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
