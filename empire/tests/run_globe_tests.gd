extends "res://empire/tests/run_blueprint_navigation_tests.gd"
## Globe du monde (EW-068) : projection, continents, compteurs, gestes, aller et retour.

var globe: GlobeView


func still(lon: float, lat: float, distance: float = GlobeView.DISTANCE) -> void:
	globe._idle = false
	globe._velocity = Vector2.ZERO
	globe._fly = {}
	globe._lon = lon
	globe._lat = lat
	globe._distance = distance


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	await start_game()
	globe = game._globe
	check(globe.visible and not map.visible, "le monde s’ouvre sur le globe")
	check(globe.names == ["Afrique", "Amérique du Nord", "Amérique du Sud", "Asie", "Europe", "Océanie"], "ordre des continents du masque")
	projection()
	plots()
	await labels()
	await gestures()
	await there_and_back()
	print("EW-068 GLOBE %s (%d échec(s))" % ["OK" if errors == 0 else "ÉCHEC", errors])
	quit(1 if errors else 0)


func projection() -> void:
	for view: Vector3 in [Vector3(12, 20, 3.35), Vector3(-85, -55, 3.1), Vector3(179, 62, 4.2)]:
		still(view.x, view.y, view.z)
		for shift: Vector2 in [Vector2.ZERO, Vector2(25, 10), Vector2(-30, -15)]:
			var place := Vector2(view.x, view.y) + shift
			var at := globe.to_screen(place)
			var back := globe.to_world(Vector2(at.x, at.y))
			check(at.z > 0.0 and absf(wrapf(back.x - place.x, -180, 180)) < 0.01 and absf(back.y - place.y) < 0.01, "aller-retour écran et globe %s" % place)
		check(globe.to_screen(Vector2(view.x + 180.0, -view.y)).z < 0.0, "face cachée")
		check(globe.continent_at(Vector2(2, 2)) == -1, "ciel sans continent")


## Une parcelle placée face à nous désigne son continent, même sur un littoral plus fin que le masque.
func plots() -> void:
	var right := 0
	for plot: Dictionary in map._index.parcels:
		still(float(plot.x), clampf(-float(plot.y), GlobeView.SOUTH, GlobeView.NORTH))
		var at := globe.to_screen(Vector2(float(plot.x), -float(plot.y)))
		if globe.continent_at(Vector2(at.x, at.y)) == globe.names.find(plot.continent):
			right += 1
	print("parcelles reconnues sur le globe : %d / %d" % [right, map._index.parcels.size()])
	check(right == map._index.parcels.size(), "parcelles sur leur continent : %d / %d" % [right, map._index.parcels.size()])


	for id in [1123, 4986]:
		var place: Dictionary = game._parcels_by_id[id]
		var point := Vector2(place.get("display_x", place.x), -float(place.get("display_y", place.y)))
		for distance in [GlobeView.NEAREST, GlobeView.FARTHEST]:
			still(point.x + 3, point.y + 2, distance)
			var screen := globe.to_screen(point)
			check(globe.continent_at(Vector2(screen.x, screen.y)) == globe.names.find(place.continent), "îlot n° %d au zoom %s" % [id, distance])
	for ocean: Vector2 in [Vector2(-140, 0), Vector2(179.99, -42), Vector2(-179.99, -42)]:
		still(ocean.x, ocean.y)
		check(globe.continent_at(globe.size * 0.5) == -1, "pleine mer, aucun continent %s" % ocean)


func labels() -> void:
	var free := {}
	for plot: Dictionary in map._index.parcels:
		free[plot.continent] = int(free.get(plot.continent, 0)) + 1
	for pid: int in a.state.owners:
		free[game._parcels_by_id[pid].continent] -= 1
	for i in globe.names.size():
		check(globe._labels[i].detail.begins_with("%s libres" % Money.grouped(int(free[globe.names[i]]))), "parcelles libres · " + globe.names[i])
	still(12, 20)
	await settle()
	var first: Control = globe._labels[globe.names.find("Europe")]
	var filter: Rect2 = game._hud.parcel_filter()._button.get_global_rect()
	check(first.visible and not first.get_global_rect().intersects(filter), "Europe lisible sous le filtre")
	check(not globe._labels[globe.names.find("Océanie")].visible, "continent de l’autre côté masqué")
	check(globe.find_child("GlobeHint", true, false) == null, "aucun bandeau d’aide")
	check(is_equal_approx(globe._label_bottom, game._hud.nav_top() - UiTheme.sp(4)), "aucune hauteur réservée au bandeau")


func gestures() -> void:
	still(12, 20)
	var middle := globe.size * 0.5
	await _finger(0, middle, true)
	for step in 6:
		await _drag(0, middle + Vector2(20 * step, 0), middle + Vector2(20 * step + 20, 0))
	await _finger(0, middle + Vector2(120, 0), false)
	check(globe._lon < 11.0 and globe.visible and not globe._busy, "glisser tourne le globe sans ouvrir de continent")
	still(12, 20)
	for i in 40:
		globe.zoom_by(0.9)
	check(is_equal_approx(globe._distance, GlobeView.NEAREST), "zoom le plus proche")
	for i in 40:
		globe.zoom_by(1.1)
	check(is_equal_approx(globe._distance, GlobeView.FARTHEST), "zoom le plus éloigné")
	still(-140, 0)
	await tap(globe.get_global_transform_with_canvas() * middle)
	check(not globe._busy and globe.visible, "toucher l’océan ne fait rien")


func there_and_back() -> void:
	await open_from_world()
	await press(game._hud._nav_buttons.map)
	await create_timer(GlobeView.FLY_SECONDS + 0.9).timeout
	check(globe.visible and not map.visible and map.continent.is_empty(), "Monde ramène au globe")
	check(is_equal_approx(globe._distance, GlobeView.DISTANCE) and absf(globe._lon - globe._centers[0].x) < 0.01, "retour au-dessus du continent quitté")
	map.focus_parcel_by_id(int(map._index.parcels[0].id))
	await settle()
	check(map.visible and not globe.visible, "une parcelle cherchée s’ouvre sur son continent")
	game._go_globe()
	await create_timer(0.9).timeout
	game._open_parcel_view(int(map._index.parcels[0].id))
	await settle()
	game._close_parcel_view(true)
	await settle()
	check(map.visible and not globe.visible and game._hud.is_card_open(), "quitter une parcelle ouverte depuis le globe montre sa fiche sur la carte")
