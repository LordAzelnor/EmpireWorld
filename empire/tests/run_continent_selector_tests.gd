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
	check(absf(filter.get_center().x - row.get_center().x) <= 1 and filter.position.y >= row.end.y, "filtre centré sous le cartouche")
	check(row.position.y >= game._hud.top_inset(), "séparation du HUD")
	check(panel._continent_title.get_minimum_size().x <= panel._continent_title.size.x + 1, "titre entier")
	var left: Rect2 = strip.get_node("Previous").get_global_rect()
	var right: Rect2 = strip.get_node("Next").get_global_rect()
	check(left.size.is_equal_approx(right.size) and not left.intersects(right), "flèches symétriques")
	if root.size.x == 844:
		check(minf(left.size.x, left.size.y) * root.get_final_transform().get_scale().x >= 43.9, "cibles tactiles de 44 pixels")


func select_destination_parcel() -> void:
	var visible_area := Rect2(map.size * Vector2(0.23, 0.53), map.size * Vector2(0.41, 0.22))
	for i: int in map.continents.members[map.continent]:
		var plot: Dictionary = map._index.parcels[i]
		var point := screen_for(Vector2(plot.x, plot.y))
		if visible_area.has_point(point) and map._parcel_at_screen(map._world_to_screen(Vector2(plot.x, plot.y))) == i:
			await tap(point)
			check(game._selected_parcel == int(plot.id), "parcelle sélectionnable sur le continent d’arrivée")
			game._go_back()
			return
	check(false, "présence d’une parcelle visible sur le continent d’arrivée")


func wheel(direction: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = direction
	event.pressed = true
	event.position = map.size / 2.0
	map._gui_input(event)


func return_to_world() -> void:
	map.go_home()
	await rest()
	check(not panel._continent_row.visible and not map.parcels_visible(), "retour Monde")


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
	# Le monde est un globe (EW-068) : la molette, la pastille et le pincement s’exercent une fois sur le continent.
	await open_from_world()
	for i in 36:
		wheel(MOUSE_BUTTON_WHEEL_UP)
		if map.parcels_visible():
			break
	await settle()
	check(map._open_region >= 0, "la molette atteint les parcelles")
	check_header("Afrique", "3 parcelles · 1 entreprise")
	await return_to_world()

	# Le toucher d’une pastille en Afrique de l’Est ouvre la même échelle que la référence.
	var region: Dictionary
	for item: Dictionary in map._index.regions:
		if item.id == "afrique_est":
			region = item
	await open_from_world()
	var bubble: Dictionary = map.continents.regions["Afrique"][int(region.index)]
	var marker := screen_for(Vector2(bubble.cx, bubble.cy))
	await tap(marker)
	check(map._open_region == int(region.index), "pastille régionale du continent")
	check_header("Afrique", "3 parcelles · 1 entreprise")
	await rest()
	await snap("01-region")
	var zoom_before := map._zoom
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
	check(map.continent_parcels and map._zoom >= zoom_before - 0.01, "changement de continent à l’échelle des parcelles")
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
	await press(next)
	await rest()
	check_header("Afrique", "3 parcelles · 1 entreprise")
	for pid in africa.slice(1):
		check(a.submit(GameCommand.make("CedeParcel", {"parcel_id":pid, "price_cents":a._rs.parcel_price_cents("H")})).accepted, "cession du terrain témoin")
	game._refresh_all()
	check_header("Afrique", "1 parcelle · 1 entreprise")
	for i in 60:
		wheel(MOUSE_BUTTON_WHEEL_DOWN)
		if map.continent.is_empty():
			break
	check(not strip.visible and not map.parcels_visible() and panel.hidden() == saved, "dézoom vers Monde avec filtres conservés")
	panel.show_all()
	await return_to_world()

	# Deux doigts sur la terre ouvrent les parcelles sans commande ni recherche directe.
	await open_from_world()
	var mid := screen_for(Vector2(bubble.cx, bubble.cy))
	# Android doit livrer les déplacements même si le milieu des deux doigts reste fixe.
	check(bool(ProjectSettings.get_setting("input_devices/pointing/android/disable_scroll_deadzone")), "pincement symétrique Android")
	var spread := Vector2(26, 0)
	await _finger(0, mid - spread, true)
	await _finger(1, mid + spread, true)
	for i in 12:
		var wider := spread * 1.16
		await _drag(0, mid - spread, mid - wider)
		await _drag(1, mid + spread, mid + wider)
		spread = wider
		if map.parcels_visible():
			break
	await _finger(1, mid + spread, false)
	await _finger(0, mid - spread, false)
	check(map._open_region == int(region.index), "pincement sur le continent")
	check_header("Afrique", "1 parcelle · 1 entreprise")

	# Chaque région ne contient que les parcelles d’un continent : la sélection suit le continent de la parcelle.
	for pair: Array in [["Asie", "asie_centrale"], ["Europe", "russie_ouest"]]:
		var name: String = pair[0]
		var region_index := map._index.regions.find_custom(func(r: Dictionary) -> bool: return r.id == pair[1])
		var ids: PackedInt32Array = map.continents.regions[name][region_index].members
		map.focus_parcel(ids[0])
		check(map.continent == name and not map.continents.regions.get("Asie" if name == "Europe" else "Europe", {}).has(region_index), "région d’un seul continent : parcelle en " + name)
	# Une flèche reste une commande de navigation, même près du seuil d’entrée automatique.
	map.focus_parcel(map._selected, map.ENTER_ZOOM + 1)
	map._auto_latched = true
	game._hud.hide_card()
	await press(next)
	await rest()
	check(game._parcel_view == null and map.continent_parcels, "flèche au zoom maximal sans ouverture d’exploitation")
	print("EW-011 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
