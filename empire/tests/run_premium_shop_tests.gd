extends "res://empire/tests/gameplay_ui_test.gd"

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless":
		# Le serveur sans écran ignore l’option moteur --resolution : fenêtre simulée 740x360, ou 844x390 avec -- --844x390,
		# ou 1920x1080 avec -- --1920x1080 (grand écran).
		root.size = Vector2i(844, 390) if "--844x390" in args else (Vector2i(1920, 1080) if "--1920x1080" in args else Vector2i(740, 360))
	if "--captures" in args:
		output = args[args.find("--captures") + 1]
	var bus := root.get_node("Authority")
	bus.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	for frame in 1800:
		if game.is_ready:
			break
		await process_frame
	if not game.is_ready:
		check(false, "chargement du jeu")
		quit(1)
		return
	var auth: LocalAuthority = bus.current
	auth.save_path = ""
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	auth.state.society.cash = 164403
	auth.state.empire_tokens = 120
	game._refresh_all()
	await settle()
	await press(game._hud._shop_tab)
	var shop := game._info_panel as PremiumShop
	if shop == null:
		check(false, "ouverture depuis la carte")
		quit(1)
		return
	await _check_shop(game, auth, shop)
	await _check_works(game, auth)
	print("EW028 boutique ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)


## EW-072 · achat indépendant, choix d’un terrain et confirmation explicite.
func _check_skins(game: Node, auth: LocalAuthority, shop: PremiumShop, size_tag: String) -> void:
	check(shop._buttons.keys() == ["skin_original", "skin_palais_dore", "skin_station_orbitale", "skin_hiver", "skin_cerisiers"], "l’original et quatre skins")
	check(shop._buttons.skin_original.disabled, "sans terrain, pas de pose")
	check(shop._buttons.values().slice(1).map(func(b: Button) -> String: return b.text) == ["350 jetons", "300 jetons", "200 jetons", "150 jetons"], "prix des skins")
	check("tous les biomes" in texts(shop.window).to_lower(), "tous les climats")
	await snap("skins-" + size_tag)
	await press(shop._buttons.skin_palais_dore)
	check(shop._confirm.disabled and "insuffisant" in shop._notice.text, "skin trop cher")
	await press(shop.find_child("CancelPurchase", true, false))
	auth.state.empire_tokens += 200
	auth.state.society.cash = 100000000
	auth.submit(GameCommand.make("AcquireParcel", {"parcel_id": 570, "price_cents": auth._rs.purchase_price(auth._parcels[570], 0)}))
	var ids := [570]
	for climate: String in ["desert","ice"]:
		for parcel: Dictionary in auth._parcels.values():
			if str(parcel.get("biome_key","")) == climate and int(parcel.id) not in ids:
				ids.append(int(parcel.id))
				auth._grant_plot(int(parcel.id), {"enterprise_id":auth.state.company_id()}, 0)
				break
	check(auth.state.owners.size() == 3, "trois terrains")
	for pid: int in ids:
		auth.state.plot_state(pid).level = 10
	game._refresh_all()
	await settle()
	await press(shop._buttons.skin_hiver)
	check("sans aucun bonus" in texts(shop.dialog) and "Jetons après achat | 120" in texts(shop.dialog), "devis d’un skin")
	await snap("skin-devis-" + size_tag)
	await press(shop._confirm)
	check(auth.state.owned_skins == ["hiver"] and auth.state.empire_tokens == 120 and auth.state.parcel_skin(570) == "", "acheté, débité une fois, pas encore posé")
	check(shop._confirm.visible and shop._confirm.text == "Utiliser", "accès depuis le reçu")
	await press(shop._confirm)
	check(shop.wardrobe.active and shop.dialog == null, "aperçu après achat")
	var selected := shop.find_child("Look_hiver",true,false) as Button
	check(shop.window._side_scroll.get_global_rect().grow(1.0).encloses(selected.get_global_rect()), "skin choisi entièrement visible")
	await snap("skin-apercu-" + size_tag)
	for i in 3:
		var preview := shop.find_child("SkinPreview", true, false) as ParcelScene
		check(preview != null and preview._worn == "hiver" and preview._plot_level == 10, "aperçu à niveau réel")
		check(auth.state.parcel_skin(shop.wardrobe.pid) == "", "aperçu sans pose")
		await press(shop.find_child("NextPlot", true, false))
	await press(shop.find_child("NextPlot", true, false))
	var second: int = shop.wardrobe.pid
	await press(shop.find_child("ApplyHere", true, false))
	check(auth.state.parcel_skin(second) == "hiver" and auth.state.public_plots().values().filter(func(p):return p.has("skin")).size() == 1, "pose locale uniquement")
	var sold: Array = auth._rs.premium_offers
	auth._rs.premium_offers = sold.filter(func(offer: Dictionary) -> bool: return offer.id != "skin_hiver")
	game._refresh_all()
	await settle()
	check(shop._buttons.has("skin_hiver"), "hors saison, le skin acheté reste proposé")
	await press(shop._buttons.skin_hiver)
	await press(shop.find_child("ApplyAll", true, false))
	if output != "":
		await create_timer(2.4).timeout
	await snap("skin-toutes-" + size_tag)
	await press(shop.find_child("CancelAll", true, false))
	check(auth.state.public_plots().values().filter(func(p):return p.has("skin")).size() == 1, "annulation collective")
	await press(shop.find_child("ApplyAll", true, false))
	auth.state.plot_state(570).epoch += 1
	game._refresh_all()
	await settle()
	await press(shop.find_child("ConfirmAll", true, false))
	check(not shop.wardrobe.warning.is_empty() and auth.state.public_plots().values().filter(func(p):return p.has("skin")).size() == 1, "nouveau périmètre à confirmer")
	await press(shop.find_child("ApplyAll", true, false))
	await press(shop.find_child("ConfirmAll", true, false))
	check(auth.state.public_plots()[570].get("skin") == "hiver" and auth.state.public_plots().values().all(func(p):return p.skin == "hiver"), "visiteurs à jour")
	await press(shop._buttons.skin_original)
	var target: int = shop.wardrobe.pid
	await press(shop.find_child("ApplyHere", true, false))
	check(auth.state.parcel_skin(target) == "" and not auth.state.public_plots()[target].has("skin"), "retour individuel à l’original")
	check(auth.state.empire_tokens == 120, "poses gratuites")
	auth._rs.premium_offers = sold
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	auth.state.society.cash = 164403
	auth.state.empire_tokens = 120
	game._refresh_all()
	await settle()


func _check_shop(game: Node, auth: LocalAuthority, shop: PremiumShop) -> void:
	var size_tag := "%dx%d" % [root.size.x, root.size.y]
	var camera: Vector2 = game._map._view
	check(shop._buttons.keys() == ["fondateur", "releve_1", "bourse_imperiale"], "trois offres à la une")
	await snap("packs-" + size_tag)
	check(shop._buttons.fondateur.disabled and shop._buttons.bourse_imperiale.disabled, "paiements en euros indisponibles")
	await press(shop.window.tab_button("Skins"))
	await _check_skins(game, auth, shop, size_tag)
	await press(shop.window.tab_button("Jetons"))
	check(shop._buttons.keys() == ["jetons_80", "bourse_imperiale", "jetons_550", "jetons_1200"], "quatre offres de jetons")
	if DisplayServer.get_name() != "headless":
		await _swipe_cards(shop)
		var fourth: Control = shop._cards.get_child(3)
		check(shop._scroll.get_global_rect().grow(2).encloses(fourth.get_global_rect()) and shop.dialog == null, "quatrième offre accessible sans achat après glissement")
	await press(shop.window.tab_button("Employés"))
	for qty in range(1, 4):
		await press(shop._selector.button_at(qty - 1))
		check(shop._buttons.keys() == ["releve_%d" % qty, "specialistes_%d" % qty, "elite_%d" % qty], "trois garanties pour %d recrue(s)" % qty)
		await snap("employes-%d-" % qty + size_tag)
		for card: Control in shop._cards.get_children():
			var deck: Control = card.find_child("Art",true,false)
			check(deck != null and deck.size.y >= UiTheme.sp(24) and card.get_global_rect().grow(1).encloses(deck.get_global_rect()),"visuel visible dans la carte")
			if deck == null:
				continue
			if qty == 1:   # EW-069 : un employé, le médaillon de la gamme en grand ; plusieurs, autant de sachets
				check(deck is PremiumShop.Cover and floori(deck._part.get_center().x * 3.0) == card.get_index(), "médaillon de la gamme")
			else:
				check(deck is PremiumShop.Deck and deck.get_child_count()==qty+1,"nombre de sachets et fond")
				var pack := deck.get_child(-1) as TextureRect
				var atlas := pack.texture as AtlasTexture
				check(atlas != null and atlas.region.position.x==card.get_index()*atlas.region.size.x,"illustration de la gamme")
			check(card.get_global_rect().grow(1).encloses(shop._buttons[str(card.name)].get_global_rect()),"bouton dans la carte")
	check(shop._scroll.get_global_rect().end.x + 2 >= shop._cards.get_child(2).get_global_rect().end.x, "trois cartes visibles ensemble")
	await snap("recrutement-" + size_tag)
	await press(shop._buttons.elite_3)
	check(shop._confirm.disabled and "insuffisant" in shop._notice.text, "fonds insuffisants")
	await press(shop.find_child("CancelPurchase", true, false))
	await press(shop._buttons.releve_3)
	var quote := texts(shop.dialog)
	check("33,33 %" in quote and "22,73 %" in quote and "10,61 %" in quote and "Jetons après achat | 45" in quote, "probabilités et solde avant le débit")
	await snap("probabilites-" + size_tag)
	auth.state.empire_tokens -= 1
	game._refresh_all()
	var team := auth.state.employees.size()
	await press(shop._confirm)
	check(auth.state.employees.size() == team and "Jetons après achat | 44" in texts(shop.dialog), "devis défavorable présenté à nouveau")
	await press(shop._confirm)
	shop._confirm_purchase()
	check(auth.state.empire_tokens == 44 and auth.state.employees.size() == team + 3, "double appui, trois recrues et un seul débit")
	check(game._hud._tokens_label.text == "44" and shop._tokens == 44, "soldes synchronisés")
	var reveal = game._reward_view
	check(is_instance_valid(reveal), "ouverture après attribution du pack")
	if not is_instance_valid(reveal):
		return
	if reveal.phase == "opening":
		await press(reveal.primary)
	var roster: Button = reveal.roster_button
	check(is_instance_valid(roster), "résultat et accès à l’effectif")
	if is_instance_valid(roster):
		var labels: Array = reveal.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
		for emp: Dictionary in auth.state.employees.slice(team):
			check(labels.has(emp.name) and labels.has("%s, rang %s" % [auth._rs.family_name(emp.spec), emp.rarity]), "identité et spécialité de la recrue")
		await snap("recrues-" + size_tag)
		await press(roster)
		check(is_instance_valid(game._emp_panel), "ouverture de l’effectif")
		game._close_employees()
	game._open_shop()
	await settle()
	shop = game._info_panel
	await press(shop.window.tab_button("Ducats"))
	check(shop._buttons.keys() == ["ducats_1000", "ducats_5000", "ducats_10000"], "trois offres de ducats")
	await press(shop._buttons.ducats_1000)
	quote = texts(shop.dialog)
	check("Jetons après achat | 19" in quote and "Ducats après achat | " + Money.amount(264403) in quote, "deux soldes après échange")
	await press(shop._confirm)
	check(auth.state.empire_tokens == 19 and auth.state.cash() == 264403, "argent crédité en centimes")
	await press(shop.find_child("CancelPurchase", true, false))
	await press(shop.window.close_button)
	check(game._info_panel == null and game._map._view == camera, "retour à la carte")
	await press(game._hud.find_child("EmpireTokens", true, false))
	check(game._info_panel._tokens == 19, "fermeture et reprise")


## Textes visibles, dans l'ordre de lecture.
func texts(where: Control) -> String:
	return " | ".join(where.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.is_visible_in_tree()).map(func(l: Label) -> String: return l.text))


func find_button(panel: Control, prefix: String) -> Button:
	for button: Button in panel.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text.begins_with(prefix):
			return button
	return null


func _check_works(game: Node, auth: LocalAuthority) -> void:
	game._close_info()
	auth.state.society.cash = 3000000
	for p: Dictionary in auth.world().parcels:
		if p.family != "agriculture" or not AcquisitionRules.check(auth._rs, auth.state, p).ok:
			continue
		auth.submit(GameCommand.make("AcquireParcel", {"parcel_id":p.id,"price_cents":auth._rs.purchase_price(p,0)}))
		auth.submit(GameCommand.make("BuildBuilding", {"parcel_id":p.id,"building_id":"field_wheat"}))
		var building := auth.state.building_on(p.id)
		building.upgrade_to = 2
		GameTime.begin_work(building, 30) # 30 minutes réelles, deux tranches de 15 minutes.
		game._open_parcel_view(p.id, 0)
		game._parcel_view.set_section("building_upgrade")
		await settle()
		await press(find_button(game._parcel_view, "Accélérer"))
		if not game._info_panel is InfoPanel:
			check(false, "accès au devis depuis le chantier")
			return
		check(find_button(game._info_panel, "Terminer") != null, "choix de terminer")   # EW-069 : choix, devis et action dans la même fenêtre
		await press(find_button(game._info_panel, "Gagner 15 min"))
		check(find_button(game._info_panel, "Accélérer pour") != null, "devis avant accélération")
		await snap("acceleration-%dx%d" % [root.size.x,root.size.y])
		await press(find_button(game._info_panel, "Accélérer pour"))
		var left := GameTime.work_left(auth.state.building_on(p.id))
		check(game._info_panel == null and auth.state.empire_tokens == 16 and left <= 15*GameTime.MINUTE_MS and left > 14*GameTime.MINUTE_MS, "accélération depuis la parcelle")
		await press(find_button(game._parcel_view, "Accélérer"))
		await press(find_button(game._info_panel, "Terminer pour"))
		check(auth.state.empire_tokens == 13 and auth.state.building_on(p.id).level == 2, "fin du chantier pour trois Jetons")
		var bid := int(auth.state.building_on(p.id).id)
		auth.submit(GameCommand.make("AssignEmployee", {"employee_id":1000000, "building_id":bid}))
		auth.submit(GameCommand.make("StartProduction", {"parcel_id":p.id, "line":0, "recipe":0, "count":10}))
		game._refresh_all()
		game._parcel_view.open_activity()
		await settle()
		await press(find_button(game._parcel_view, "Accélérer"))
		if not game._info_panel is InfoPanel:
			check(false, "accès au devis depuis la production")
			return
		await press(find_button(game._info_panel, "Terminer"))
		check(game._info_panel.find_children("*","Label",true,false).any(func(l:Label)->bool: return "10 unité" in l.text), "unités livrables dans le devis")
		await press(find_button(game._info_panel, "Terminer pour"))
		check(auth.state.stock("wheat") == 10 and game._info_panel == null, "livraison depuis la fiche de production")
		return
	check(false, "parcelle de recette")


func _swipe_cards(shop: PremiumShop) -> void:
	var rect := shop._scroll.get_global_rect()
	var transform := root.get_final_transform()
	var start := transform * (rect.position + rect.size * Vector2(0.85, 0.35))
	var end := transform * (rect.position + rect.size * Vector2(0.2, 0.35))
	var touch := InputEventScreenTouch.new()
	touch.position = start
	touch.pressed = true
	Input.parse_input_event(touch)
	await process_frame
	for i in range(1, 13):
		var drag := InputEventScreenDrag.new()
		drag.position = start.lerp(end, i / 12.0)
		drag.relative = (end - start) / 12.0
		drag.screen_relative = drag.relative
		Input.parse_input_event(drag)
		await process_frame
	var release := InputEventScreenTouch.new()
	release.position = end
	Input.parse_input_event(release)
	await settle()
