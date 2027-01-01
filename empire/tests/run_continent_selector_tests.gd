extends "res://empire/tests/run_blueprint_navigation_tests.gd"
## Recette EW-011 avec injection de gestes dans la fenêtre et possessions de test locales.

var panel: ParcelFilter


func check_header(title: String, counts: String) -> void:
	var strip := panel._continent_row
	check(strip.is_visible_in_tree() and panel._continent_title.text == title, "continent visible : " + title)
	check(panel._possessions.text == counts, "possessions attendues %s · affichées %s" % [counts, panel._possessions.text])
	var row := strip.get_global_rect()
	var filter := panel._button.get_global_rect()
	check(absf(row.get_center().x - map.size.x * 0.5) <= 1, "cartouche centré")
	check(filter.position.x > row.end.x and not filter.intersects(row) and absf(filter.get_center().y - map.size.y * 0.5) <= 1, "filtre latéral, sélecteur dégagé")
	check(row.position.y >= game._hud.top_inset(), "séparation du HUD")
	check(panel._continent_title.get_minimum_size().x <= panel._continent_title.size.x + 1, "titre entier")
	var left: Rect2 = strip.get_node("Previous").get_global_rect()
	var right: Rect2 = strip.get_node("Next").get_global_rect()
	check(left.size.is_equal_approx(right.size) and not left.intersects(right), "flèches symétriques")
	if root.size.x == 844:
		check(minf(left.size.x, left.size.y) * root.get_final_transform().get_scale().x >= 43.9, "cibles tactiles de 44 pixels")


func select_destination_parcel() -> void:
	var visible_area := Rect2(map.size * Vector2(0.23, 0.5), map.size * Vector2(0.5, 0.25))
	for entry: Array in map._shown:
		var at := map._world_to_screen(map._points[entry[0]])
		if visible_area.has_point(at) and map._parcel_at_screen(at) == entry[0]:
			await tap(map.get_global_transform_with_canvas() * at)
			check(game._selected_parcel == int(map._index.parcels[entry[0]].id), "parcelle sélectionnable sur le continent d’arrivée")
			game._go_back()
			return
	check(false, "présence d’une parcelle visible sur le continent d’arrivée")


func return_to_world() -> void:
	map.go_home()
	await rest()
	check(not panel._continent_row.visible and map.continent.is_empty(), "retour Monde")


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	await start_game()
	panel = game._hud.parcel_filter()
	var strip := panel._continent_row
	for old_name in ["ZoomIn", "ZoomOut", "WorldHome", "MapLegend"]:
		check(game._hud.find_child(old_name, true, false) == null, "commande de carte retirée · " + old_name)
	var next: Button = strip.get_node("Next")
	var prev: Button = strip.get_node("Previous")
	var africa: Array[int] = []
	var europe: Array[int] = []
	for plot: Dictionary in map._index.parcels:
		if plot.rarity != "H":
			continue
		if plot.continent == "Afrique" and africa.size() < 3:
			africa.append(int(plot.id))
		if plot.continent == "Europe" and europe.size() < 2:
			europe.append(int(plot.id))
	a.state.society.level = 30
	a.state.society.cash = 300000000
	for pid in africa + europe:
		var quote := AcquisitionRules.check(a._rs, a.state, a._parcels[pid])
		check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id":pid, "rank":a.state.owned_count() + 1, "price_cents":quote.price})).accepted, "acquisition du terrain témoin")
	game._refresh_all()
	check(not strip.visible, "monde initial dégagé")
	await open_from_world()
	check_header("Afrique", "3 parcelles · 1 entreprise")
	await snap("01-continent")
	var selections_before := selections
	await press(panel._button)
	await settle()
	check(panel.is_open() and strip.visible and panel._panel.get_global_rect().end.y <= map.size.y, "filtre ouvert et accessible")
	await press(panel._rows["state:owned"].button)
	await press(panel._tab_buttons["rarity"])
	await press(panel._rows["rarity:S"].button)
	await press(panel._tab_buttons["family"])
	check(panel._pages["family"].is_visible_in_tree(), "onglet Type disponible")
	await press(panel._button)
	var saved := panel.hidden()
	check(panel.hidden_count() == 2, "filtres État et Rareté")
	check_header("Afrique", "3 parcelles · 1 entreprise")

	await press(next)
	await rest()
	check_header("Amérique du Nord", "0 parcelle · 0 entreprise")
	await snap("02-continent-suivant")
	check(saved == panel.hidden() and selections_before == selections, "filtre conservé et aucun clic à travers la flèche")
	await select_destination_parcel()
	for i in 5:
		await press(next)
		await rest()
		if map.continent == "Europe":
			check_header("Europe", "2 parcelles · 1 entreprise")
			await snap("03-europe")
	check_header("Afrique", "3 parcelles · 1 entreprise")
	await press(prev)
	await rest()
	check_header("Océanie", "0 parcelle · 0 entreprise")
	await press(next)
	await rest()
	check_header("Afrique", "3 parcelles · 1 entreprise")
	for pid in africa.slice(1):
		check(a.submit(GameCommand.make("CedeParcel", {"parcel_id":pid, "price_cents":a._rs.parcel_price_cents("H")})).accepted, "cession du terrain témoin")
	game._refresh_all()
	check_header("Afrique", "1 parcelle · 1 entreprise")
	await return_to_world()
	check(not strip.visible and panel.hidden() == saved, "retour Monde avec filtres conservés")
	panel.show_all()
	print("EW-011 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
