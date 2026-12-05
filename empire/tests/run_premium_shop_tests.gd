extends "res://empire/tests/gameplay_ui_test.gd"

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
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
	var map_center: Vector2 = game._map._camera
	var map_zoom: float = game._map._zoom
	await press(game._hud._shop_tab)
	var shop := game._info_panel as PremiumShop
	if shop == null:
		check(false, "ouverture depuis la carte")
		quit(1)
		return
	check(shop._tab == "Packs" and shop._cards.get_child_count() == 3, "trois offres sur Packs")
	check(shop._cash_balance.text == Money.amount(164403) and shop.token_balance.text == "120", "soldes réels")
	check(shop._buttons.fondateur.disabled and shop._buttons.bourse_imperiale.disabled and "Bientôt disponible" in shop._buttons.fondateur.text, "offres en euros en aperçu")
	await snap("boutique-%dx%d" % [root.size.x, root.size.y])
	if root.size.x <= 600 and DisplayServer.get_name() != "headless":
		await _swipe_cards(shop)
		check(shop._scroll.scroll_horizontal > 0 and shop._overlay == null, "glisser jusqu’aux offres suivantes sans achat")
		await snap("boutique-defilee-%dx%d" % [root.size.x, root.size.y])
	var keys := [["fondateur","atelier_art_deco","bourse_imperiale"], ["fondateur"], ["fondateur"], ["atelier_art_deco"], ["fondateur","bourse_imperiale"]]
	for i in keys.size():
		await press(shop._tabs.get_child(i))
		check(shop._buttons.keys() == keys[i], "filtre " + str(shop._tab))
		for card: Control in shop._cards.get_children():
			var art: TextureRect = card.find_children("*", "TextureRect", true, false)[0]
			check(art.texture != null and art.size.y >= UiTheme.sp(45), "illustration visible · " + str(card.name))
			check(card.get_global_rect().encloses((shop._buttons[str(card.name)] as Button).get_global_rect()), "prix dans la carte")
	await press(shop.find_child("CloseShop", true, false))
	check(game._info_panel == null and game._map._camera == map_center and is_equal_approx(game._map._zoom, map_zoom), "fermeture sur la même carte")
	await press(game._hud.find_child("EmpireTokens", true, false))
	shop = game._info_panel
	check(shop._tab == "Packs", "compteur de jetons vers Packs")
	await press(shop._buttons.atelier_art_deco)
	check(is_instance_valid(shop._confirm) and auth.state.empire_tokens == 120, "récapitulatif avant débit")
	await press(shop.find_child("CancelPurchase", true, false))
	check(shop._overlay == null and auth.state.owned_skins.is_empty(), "annulation sans achat")
	auth.state.empire_tokens = 89
	game._refresh_all()
	await press(shop._buttons.atelier_art_deco)
	check(shop._confirm.disabled and "insuffisant" in shop._notice.text, "solde insuffisant expliqué")
	check(game._go_back() and shop._overlay == null, "retour depuis la confirmation")
	auth.state.empire_tokens = 120
	game._refresh_all()
	await press(shop._buttons.atelier_art_deco)
	await snap("confirmation-%dx%d" % [root.size.x, root.size.y])
	await press(shop._confirm)
	shop._confirm_purchase()
	check(auth.state.empire_tokens == 30 and auth.state.owned_skins == ["atelier_art_deco"], "double appui, un achat")
	check(game._hud._tokens_label.text == "30" and shop.token_balance.text == "30", "HUD et boutique à jour")
	await press(shop.find_child("CancelPurchase", true, false))
	await press(shop.find_child("CloseShop", true, false))
	await press(game._hud._shop_tab)
	shop = game._info_panel
	check(shop.token_balance.text == "30" and shop._buttons.atelier_art_deco.disabled and shop._buttons.atelier_art_deco.text == "Déjà possédé", "réouverture et inventaire")
	auth.state.society.cash = 123456789012
	auth.state.empire_tokens = 123456789
	game._refresh_all()
	await settle()
	var safe := UiTheme.safe_rect(shop.size)
	for counter: Label in [shop._cash_balance, shop.token_balance]:
		check(safe.encloses(counter.get_global_rect()) and counter.size.x >= counter.get_minimum_size().x, "grands soldes entièrement lisibles")
	check(safe.encloses(shop.find_child("CloseShop", true, false).get_global_rect()), "fermeture accessible avec de grands soldes")
	_test_authority(auth)
	print("EW027 ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)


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


func _test_authority(game: LocalAuthority) -> void:
	var rs := Ruleset.load_from_dir()
	var saved := "user://premium-test-" + GameCommand.new_id() + ".json"
	var a := LocalAuthority.new()
	a.setup(rs, 2026, saved, game.world())
	a.submit(GameCommand.make("FoundSociety", {"name":"Boutique", "family":"agriculture"}))
	var cmd := GameCommand.make("BuyPremiumOffer", {"offer_id":"atelier_art_deco","price":90})
	check(a.submit(cmd).reason_code == "insufficient_tokens" and a.state.owned_skins.is_empty(), "autorité refuse le solde insuffisant")
	a.state.empire_tokens = 140
	for offer_id in ["fondateur", "bourse_imperiale", "inconnu"]:
		var forged := GameCommand.make("BuyPremiumOffer", {"offer_id":offer_id, "price":0, "paid":true})
		check(a.submit(forged).reason_code == "offer_unavailable", "aucune récompense sur demande client · " + offer_id)
	check(a.submit(GameCommand.make("BuyPremiumOffer", {"offer_id":"atelier_art_deco","price":1})).reason_code == "offer_changed", "devis périmé")
	var mix: Dictionary = rs.premium_offers[0].duplicate(true)
	mix.merge({"id":"recette", "currency":"tokens", "price":90}, true)
	mix.rewards.append({"type":"skin","id":"atelier_art_deco","qty":1})
	rs.premium_offers.append(mix)
	cmd = GameCommand.make("BuyPremiumOffer", {"offer_id":"recette","price":90})
	var cash := a.state.cash()
	var team := a.state.employees.size()
	var real_path := a.save_path
	a.save_path = "user://absent-" + GameCommand.new_id() + "/save.json"
	check(a.submit(cmd).reason_code == "save_failed" and a.state.cash() == cash and a.state.empire_tokens == 140 and a.state.employees.size() == team, "échec de sauvegarde sans mutation")
	a.save_path = real_path
	check(a.submit(cmd).accepted, "achat de récompenses combinées")
	var restored := LocalAuthority.new()
	restored.setup(rs, 2026, saved, game.world())
	var st := restored.state
	check(st.cash() == cash + 200000 and st.empire_tokens == 100 and st.employees.size() == team + 1 and st.owned_skins == ["atelier_art_deco"], "quatre récompenses après rechargement")
	var replay := restored.submit(cmd)
	check(replay.accepted and replay.replayed and st.empire_tokens == 100 and st.employees.size() == team + 1, "reprise après redémarrage sans double attribution")
	var duplicate := restored.submit(GameCommand.make("BuyPremiumOffer", cmd.payload))
	check(duplicate.reason_code == "skin_owned" and st.cash() == cash + 200000 and st.empire_tokens == 100 and st.employees.size() == team + 1, "skin déjà possédé, aucun débit ni récompense partielle")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(saved))
