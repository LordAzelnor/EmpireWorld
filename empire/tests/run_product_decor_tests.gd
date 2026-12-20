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


func portraits(node: Node) -> Dictionary:
	var found := {}
	if node is ProductPortrait:
		found[node.product_id] = node._texture
	for child in node.get_children():
		if not child.is_queued_for_deletion():
			found.merge(portraits(child))
	return found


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
	for i in PRODUCTS.size():
		var row := market._left.get_child(i)
		var portrait: ProductPortrait = row.find_children("*","ProductPortrait",true,false)[0]
		var names := portrait.get_parent().find_children("*", "Label", true, false).filter(func(label: Label) -> bool: return label.text == rs.product_name(portrait.product_id))
		if UiTheme.compact_mode() and game._chat._tab.is_visible_in_tree():
			check(portrait.get_global_rect().position.x >= game._chat._tab.get_global_rect().end.x, "portrait dégagé de la languette du tchat")
		check(names.size() == 1, "portrait auprès du nom dans l’offre")
		check(portrait._texture == ParcelArtCatalog.texture(portrait.product_id), "texture partagée")
	check(portraits(market._left).has_all(PRODUCTS), "trois offres de référence")
	market.set_mode("sell")
	check(portraits(market._left).has("aluminium"), "portrait dans le stock du vendeur")
	market.set_tab("listings")
	check(portraits(market._left).has("aluminium"), "portrait dans son annonce")
	market.set_mode("buy")
	await settle()
	await snap("01-marche")
	# Faire défiler jusqu’à la dernière offre puis contrôler la position du bouton d’achat.
	var scroller := market._left.get_parent() as ScrollContainer
	var last_card := market._left.get_child(2)
	var last_buy: Button = last_card.find_children("*","Button",true,false)[0]
	scroller.ensure_control_visible(last_buy)
	await settle()
	check(root.get_visible_rect().grow(1.0).encloses(market._frame.get_global_rect()), "les deux colonnes tiennent dans la fenêtre")
	check(scroller.get_global_rect().grow(1.0).encloses(last_buy.get_global_rect()), "actions visibles jusqu’à la dernière ligne")
	scroller.scroll_vertical = 0
	var family := rs.product_family("aluminium", true)
	for i in market._category.item_count:
		if market._category.get_item_metadata(i) == family:
			market._category.select(i)
			market._category.item_selected.emit(i)
	check(market.filter == family and portraits(market._left).has("aluminium"), "filtre de famille")
	for id: String in portraits(market._left):
		check(rs.product_family(id, true) == family, "filtre appliqué à la bonne vignette")
	market._category.select(0)
	market._category.item_selected.emit(0)
	await settle()
	await press(market._heads.find_children("*","Button",true,false)[2])
	check(market.sort_mode == "price_cents" and portraits(market._left).has_all(PRODUCTS), "tri des trois produits")
	market._search_edit.text = "Aluminium"
	market._search_edit.text_changed.emit("Aluminium")
	await settle()
	check(market._left.get_child_count() == 1 and portraits(market._left).has("aluminium"), "recherche et identité")
	var stock_before := a.state.stock("aluminium")
	var cash_before := a.state.cash()
	var charge := TradeRules.settlement(rs, int(a.state.listing(8000).unit_cents) * 10)
	var buy: Button = market._left.get_child(0).find_children("*","Button",true,false)[0]
	await press(buy)
	await press(market._dialog._go)
	check(a.state.stock("aluminium") == stock_before + 10 and a.state.cash() == cash_before - charge.debit, "bouton d’achat, stock et débit")
	game._close_market()
	game._on_search_go("stock", {"enterprise_id":a.state.enterprises[0].id,"product_id":"aluminium"})
	await settle()
	check(portraits(game._stocks).get("aluminium") == ParcelArtCatalog.texture("aluminium"), "même portrait dans Stocks")
	game._close_all_screens()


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


func photograph_plot(label: String) -> void:
	var scene: ParcelScene = game._parcel_view._scene
	var center := scene.size / 2
	scene._zoom_at(center, center, 1.34 / scene._zoom)
	await snap(label)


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
	await photograph_plot("02-taiga-d")
	var pid := int(ids.C)
	game._open_parcel_view(pid)
	await settle()
	var upper := visual_decor(game._parcel_view._scene)
	check(upper.size() == 5 and "puits_couvert" in upper.values() and "panneau_direction" in upper.values(), "taïga C avant achat")
	await photograph_plot("03-taiga-c")
	command("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":rs.purchase_price(a._parcels[pid], a.state.owned_count())})
	a.state.parcel_development[str(pid)].level = 7 # Ancienne parcelle déjà débloquée, prête à construire.
	game._open_parcel_view(pid)
	await settle()
	var previous := visual_decor(game._parcel_view._scene)
	check(previous == upper, "acquisition et trois emplacements disponibles sans décor d’activité")
	await photograph_plot("04-parcelle-0")
	for slot in BUILDINGS.size():
		command("BuildBuilding", {"parcel_id":pid,"slot":slot,"building_id":BUILDINGS[slot]})
		game._open_parcel_view(pid)
		await settle()
		var current := visual_decor(game._parcel_view._scene)
		check(current.size() == previous.size()+1, "une pièce supplémentaire au site %d" % slot)
		for point in previous:
			check(current.get(point) == previous[point], "décor précédent immobile")
		previous = current
		await photograph_plot("0%d-parcelle-%d" % [5 + slot, slot + 1])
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
		check(game._parcel_view.section == "building_card" and scene._inspected_slot == slot, "sélection du site %d" % slot)
		await press(game._parcel_view._footer.get_child(0))
		check(game._activity_slot == slot and game._parcel_view.section == "production", "Gérer le site %d" % slot)
		await press(game._parcel_view._screen.close_button)
		if game._parcel_view.mobile_landscape():
			await press(game._parcel_view._close_sheet)
	a.advance(12)
	game._open_parcel_view(pid)
	await settle()
	check(visual_decor(game._parcel_view._scene).size() == previous.size()+1, "le nouvel entrepôt achevé ajoute sa réserve")
	command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":a.state.building_on(pid,1).id})
	game._open_parcel_view(pid,1)
	await settle()
	var info: Dictionary = game._parcel_view._info.building
	game._parcel_view._open_production_dialog(info, info.lines[0])
	await settle()
	var dialog := root.get_node_or_null("OrderLayer/OrderDialog") as OrderDialog
	check(dialog != null, "modale de recette")
	if dialog != null:
		var recipe_icons := portraits(dialog)
		var result_art := dialog.find_child("RecipePortrait", true, false) as TextureRect
		if result_art != null:
			recipe_icons["components"] = result_art.texture
		for id in ["aluminium","copper","plastic","components"]:
			check(recipe_icons.get(id) == ParcelArtCatalog.texture(id), "portrait de recette " + id)
		dialog.close_dialog()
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
