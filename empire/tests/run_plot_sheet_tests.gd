extends "res://empire/tests/run_blueprint_navigation_tests.gd"
## Fiche d’une parcelle sur la carte (EW-068) : chaque état, prix du jeu, achat, visite et place à l’écran.

class SharedWorld extends LocalAuthority:
	var neighbours := {}
	var sales := {}

	func snapshot() -> Dictionary:
		var data := super()
		data.world_owners = neighbours
		data.world_sales = sales
		return data


func texts() -> Array:
	return game._hud._card.find_children("*", "Label", true, false).map(func(label: Label) -> String: return label.text)


func buttons() -> Array:
	return game._hud._card.find_children("*", "Button", true, false).filter(func(button: Button) -> bool:
		return button.has_meta("atlas_action")).map(func(button: Button) -> String: return button.text)


## Touche la parcelle sur la carte, comme un joueur, et contrôle la place de la fiche.
func touch(pid: int) -> void:
	map.show_continent(str(a._parcels[pid].continent), map._ranks[pid])
	await rest()
	var count := selections
	await tap(screen_for(map._points[map._ranks[pid]]))
	check(selections == count + 1 and game._selected_parcel == pid and game._hud.is_card_open(), "toucher la parcelle %d" % pid)
	await settle()
	var card: Rect2 = game._hud._card.get_global_rect()
	check(card.position.y >= game._hud.top_inset() and card.end.y <= game._hud.nav_top(), "fiche entre les deux barres")
	check(root.get_visible_rect().encloses(card), "fiche dans l’écran")
	for button: Button in game._hud._card.find_children("*", "Button", true, false):
		check(card.encloses(button.get_global_rect()), "bouton dans la fiche · " + button.text)
		check(button.size.y >= UiTheme.tap() - 1.0 or not UiTheme.compact_mode(), "cible tactile · " + button.text)
	var seen: Rect2 = game._hud._card._scroll.get_global_rect()
	for label: Label in game._hud._card.find_children("*", "Label", true, false):
		if label.text.ends_with(" ducats"):
			var at := label.get_global_rect()
			check(card.encloses(at) and (seen.encloses(at) or not seen.intersects(at)), "prix visible sans défiler · %s · %s dans %s" % [label.text, at, seen])
	for control: Control in [game._hud.parcel_filter()._continent_row, game._hud.parcel_filter()._button]:
		check(not UiTheme.compact_mode() or not card.intersects(control.get_global_rect()), "sélecteur et filtre dégagés")


func find_plot(state: String, families := 1) -> int:
	for plot: Dictionary in map._index.parcels:
		if map._states[int(plot.id)] == state and (1 if str(plot.family2).is_empty() else 2) == families:
			return int(plot.id)
	check(false, "parcelle « %s » disponible" % state)
	return int(map._index.parcels[0].id)


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(740, 360) if "--740x360" in OS.get_cmdline_user_args() else Vector2i(844, 390)
	await start_game()
	var rs := a._rs
	# Première parcelle.
	var first := find_plot("buyable")
	await touch(first)
	var price := rs.purchase_price(a._parcels[first], 0)
	check(texts().has(Money.grouped(roundi(price / 100.0)) + " ducats"), "prix du jeu")
	check(buttons() == ["Choisir cette parcelle", "Voir la parcelle"], "choix de la première parcelle %s" % [buttons()])
	await snap("fiche-libre")
	var cash := a.state.cash()
	await press(action_button("acquire"))
	check(a.state.owners.has(first) and a.state.cash() == cash - price, "achat au prix affiché")
	check(texts().has("C’est ta première parcelle") and buttons() == ["Voir la parcelle", "Rester sur la carte"], "annonce de la première parcelle")
	await snap("fiche-achat")
	var stay := action_button("stay")
	game._refresh_all()
	check(is_instance_valid(stay) and stay == action_button("stay"), "bouton conservé pendant une mise à jour du monde")
	await press(action_button("stay"))
	check(not game._hud.is_card_open() and map.continent == a._parcels[first].continent, "rester sur la carte")
	await touch(first)
	check(texts().has("Toi") and buttons() == ["Voir la parcelle"], "parcelle possédée")
	await press(action_button("open"))
	check(game._parcel_view_id == first, "voir sa parcelle")
	game._close_parcel_view(true)
	await settle()
	check(game._map.visible and map.continent == a._parcels[first].continent and not game._hud.is_card_open(), "retour au continent")
	# Ducats insuffisants : la parcelle reste signalée libre, son bouton est grisé.
	a.state.society.cash = 5000
	game._refresh_all()
	var second := find_plot("buyable")
	await touch(second)
	check(buttons() == ["Ducats insuffisants", "Voir la parcelle"] and action_button("locked").disabled, "ducats insuffisants")
	check(texts().has("Tu as 50,00 ducats."), "solde affiché")
	a.state.society.cash = 900000000
	game._refresh_all()
	check(buttons() == ["Acheter", "Voir la parcelle"], "la fiche ouverte suit le solde")
	# Niveau requis, avec une et deux spécialités.
	for families in [1, 2]:
		var locked := find_plot("locked", families)
		await touch(locked)
		var level := game._required_level(a._parcels[locked]) as int
		check(buttons() == ["Niveau %d requis" % level, "Voir la parcelle"] and texts().has("Tu es niveau 1."), "niveau requis")
		a.state.society.level = level - 1
		check(level == 1 or not AcquisitionRules.eligible(rs, a.state, a._parcels[locked]).ok, "verrou juste avant ce niveau")
		a.state.society.level = level
		check(AcquisitionRules.eligible(rs, a.state, a._parcels[locked]).ok, "ouverture à ce niveau")
		a.state.society.level = 1
	await press(action_button("view"))
	check(game._parcel_view != null, "visite d’un terrain verrouillé")
	game._close_parcel_view(false)
	# Vente aux enchères du monde.
	a.state.society.level = 100
	game._refresh_all()
	var bid := find_plot("auction")
	await touch(bid)
	check(texts().has(Money.grouped(roundi(rs.parcel_price_cents(str(a._parcels[bid].rarity)) / 100.0)) + " ducats"), "réserve de l’enchère")
	check(buttons() == ["Enchérir", "Voir la parcelle"], "enchère")
	await snap("fiche-enchere")
	await press(action_button("bid"))
	check(is_instance_valid(game._info_panel), "mise dans la fenêtre du jeu")
	game._close_info()
	# Parcelle d’un autre joueur.
	var shared := SharedWorld.new()
	for property: Dictionary in a.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not property.name in ["neighbours", "sales"]:
			shared.set(property.name, a.get(property.name))
	shared.neighbours = {second: {"holding": 7, "name": "Compagnie du Nord", "display": {"sites": [["orchard", 1, 2], ["field_wheat", 0, 3]]}}}
	root.get_node("Authority").current = shared
	game._refresh_all()
	check(map._states[second] == "taken" and map._lands[second].art.contains("field_wheat"), "bâtiment du premier emplacement")
	await touch(second)
	check(texts().has("Compagnie du Nord") and buttons() == ["Voir la parcelle"], "parcelle occupée")
	game._hud.parcel_filter().toggle()
	check(not game._hud.is_card_open(), "ouvrir le filtre ferme la fiche")
	game._hud.parcel_filter().close()
	map.reselect(second)
	map.set_filter({"state": {"locked": true}})
	check(not map._is_hidden(map._ranks[second]), "parcelle de la fiche visible malgré le filtre")
	game._hud.hide_card()
	check(map._selected == -1 and map._is_hidden(map._ranks[second]) and map._masked[map._ranks[second]] == 1, "parcelle occupée rangée avec « Verrouillé »")
	map.set_filter({})
	# Cette parcelle est mise en vente par son propriétaire, sans offre puis avec une offre.
	for count in 2:
		shared.sales = {"7-1": {"id": "7-1", "pid": second, "status": "open", "start": 4000000, "bid": 4500000 * count, "count": count}}
		game._refresh_all()
		check(map._states[second] == "player_auction", "vente entre joueurs signalée comme une enchère")
		await touch(second)
		check(texts().has(Money.grouped(45000 if count else 40000) + " ducats") and texts().has("Compagnie du Nord"), "mise de la vente")
		check(buttons() == ["Enchérir", "Voir la parcelle"], "enchérir sur une vente entre joueurs")
	print("EW-068 FICHES ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
