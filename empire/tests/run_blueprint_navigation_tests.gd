extends "res://empire/tests/gameplay_ui_test.gd"

## Données visuelles de recette. Aucune connexion au monde des joueurs.
class ChatFixture extends RemoteAuthority:
	func chat_request(path: String, _data: Variant = null) -> Dictionary:
		if path == "inbox":
			return {"threads": [], "total": 0}
		return {"messages": [], "more": false}


var game: Node
var map: WorldMapView
var a: LocalAuthority
var selections := 0


func _initialize() -> void:
	run.call_deferred()


func _finger(i: int, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = i
	event.position = root.get_final_transform() * point
	event.pressed = down
	Input.parse_input_event(event)
	await process_frame


func _drag(i: int, start: Vector2, end: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = i
	event.position = root.get_final_transform() * end
	event.relative = event.position - root.get_final_transform() * start
	Input.parse_input_event(event)
	await process_frame


func tap(point: Vector2) -> void:
	await _finger(0, point, true)
	await _finger(0, point, false)
	await settle()


## Attend la fin du fondu, de l’arrivée sur le continent et de l’élan.
func rest() -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline:
		var fading: bool = game._veil_tween != null and game._veil_tween.is_running()
		if not fading and (map._frame == null or map._entry >= 1.0 and map._velocity == Vector2.ZERO):
			break
		await process_frame
	check(map._frame == null or map._entry >= 1.0, "fin de l’arrivée sur " + map.continent)
	await settle()


## Bouton de la fiche ouverte sur la carte.
func action_button(action: String) -> Button:
	for button: Button in game._hud._card.find_children("*", "Button", true, false):
		if button.get_meta("atlas_action", "") == action:
			return button
	check(false, "bouton « %s » de la fiche" % action)
	return null


func screen_for(point: Vector2) -> Vector2:
	return map.get_global_transform_with_canvas() * map._world_to_screen(point)


func open_from_world() -> void:
	# Le monde est un globe (EW-068) : toucher l’Afrique y conduit.
	var globe: GlobeView = game._globe
	globe._idle = false
	globe._lon = 22.9
	globe._lat = 18.0
	var point := Vector2(globe.to_screen(Vector2(22.0, 8.0)).x, globe.to_screen(Vector2(22.0, 8.0)).y)
	await tap(globe.get_global_transform_with_canvas() * point)
	await create_timer(GlobeView.LEAVE_SECONDS + 0.8).timeout
	check(map.continent == "Afrique" and map.visible and not globe.visible, "entrée continentale depuis le globe")
	await rest()


func check_faces(button: Button) -> void:
	for state: String in ["normal", "pressed", "focus", "disabled"]:
		check(button.has_theme_stylebox_override(state), "%s · état %s" % [button.accessibility_name, state])


func views() -> void:
	var nav: Dictionary = game._hud._nav_buttons
	check(nav.keys() == ["map", "companies", "stocks", "market", "finance", "ranking"], "six commandes dans l’ordre")
	for button: Button in nav.values():
		check_faces(button)
	await snap("01-monde")
	await press(game._hud._nav_buttons.market)
	check(is_instance_valid(game._market_panel), "ouverture du Marché")
	if is_instance_valid(game._market_panel):
		for pill: Button in game._market_panel.window.left.find_child("Tabs", true, false).get_children():
			check_faces(pill)
	await snap("02-marche")
	game._go_back()
	await settle()
	await press(game._hud._nav_buttons.companies)
	check(is_instance_valid(game._panel) and game._panel.tab == "companies", "ouverture des Entreprises")
	await snap("03-entreprises")
	game._go_back()
	await settle()
	var chat: ChatDock = game._chat
	var fixture := ChatFixture.new(game, "")
	fixture.username = "Camille"
	fixture.profiles = {101: {"avatar": 15}, 102: {"avatar": 37}, 103: {"avatar": 42}}
	fixture.status = "online"
	chat.remote = fixture
	chat._display_status("online")
	await press(chat._tab)
	await create_timer(0.35).timeout
	for m: Array in [
		[101, "Éloïse", "Salut ! Quelqu’un sait où échanger du riz contre du bois ?"],
		[102, "Marc", "Oui ! J’ai 200 planches en stock."],
		[103, "Benoît", "@Camille, je t’en parle en privé."]
	]:
		chat._event({"type": "chat_message", "message": {
			"id": m[0], "author_id": m[0], "author_username": m[1], "body": m[2], "recipient_id": null,
			"time_ms": int(Time.get_unix_time_from_system() * 1000), "is_own": false
		}})
	await snap("04-tchat")
	check(chat._global._messages.size() == 3 and chat._global._messages[103].mention, "portraits et mention du tchat")
	chat.close_top()
	await create_timer(0.35).timeout
	chat.remote = null
	chat._display_status("solo")
	chat._global.remote = null
	fixture.dispose()


func navigation() -> void:
	var filter: ParcelFilter = game._hud.parcel_filter()
	var strip := filter._continent_row
	check(not strip.is_visible_in_tree() and map._index.parcels.size() == ParcelAtlas.COUNT, "monde initial sans bandeau")
	filter.set_hidden({"rarity":["S"]})
	var saved := filter.hidden()
	await open_from_world()
	var next := strip.get_node("Next") as Button
	var prev := strip.get_node("Previous") as Button
	check_faces(next)
	check_faces(prev)
	check(absf(strip.get_global_rect().get_center().x - map.size.x * 0.5) <= 1, "bandeau centré")
	if root.size.x == 844:
		var physical_size := root.get_final_transform().get_scale() * next.size
		check(physical_size.x >= 43.9 and physical_size.y >= 43.9, "cible de la flèche au doigt")
	var visited := {}
	for i in 6:
		var name := map.continent
		check(strip.is_visible_in_tree() and name == filter._continent_title.text, "titre continental " + name)
		if name.is_empty():
			return
		check(map._scale().is_equal_approx(map.continents.frames[name].scale * map._unit), "échelle fixe " + name)
		check(map._view.is_equal_approx(map._frame.clamp_view(map._view, map._limits)) and not map._shown.is_empty(), "parcelles visibles à l’arrivée " + name)
		check(not visited.has(name) and saved == filter.hidden(), "continent unique et filtre conservé")
		visited[name] = true
		if name in ["Europe", "Océanie"]:
			await snap("05-europe" if name == "Europe" else "06-oceanie")
		await press(next)
		await rest()
	check(visited.size() == 6 and map.continent == "Afrique" and a.state.owners.is_empty(), "six continents sans propriété")
	await press(prev)
	await rest()
	check(map.continent == "Océanie", "flèche précédente")
	await press(next)
	await rest()
	check(map.continent == "Afrique" and selections == 0, "flèches sans sélection sous le bandeau")
	var title_center := filter._continent_title.get_global_rect().get_center()
	var before := map._view
	await _finger(0, title_center, true)
	await _drag(0, title_center, title_center + Vector2(70, 30))
	await _finger(0, title_center + Vector2(70, 30), false)
	check(not map._view.is_equal_approx(before) and selections == 0, "le titre laisse glisser la carte")
	var members := 0
	var region_of := {}
	for name: String in map.continents.names:
		members += map.continents.frames[name].members.size()
		for i in map.continents.frames[name].members:
			check(map._index.parcels[i].continent == name, "appartenance continentale individuelle")
			region_of.get_or_add(int(map._index.parcels[i].region), {})[name] = true
	check(members == ParcelAtlas.COUNT and region_of.size() == 32 and region_of.values().all(func(names: Dictionary) -> bool: return names.size() == 1), "chaque région appartient à un seul continent")
	await rest()
	for i in 2:
		await press(next)
		await rest()
	check(map.continent == "Amérique du Sud", "arrivée en Amérique du Sud")
	var start := map.size * Vector2(0.31,0.65)
	var end := start + Vector2(55,24)
	var cam := map._view
	await _finger(0,start,true)
	await _drag(0,start,end)
	await _finger(0,end,false)
	check(not cam.is_equal_approx(map._view), "glisser sur le continent")
	await rest()
	var scale := map._scale()
	await _finger(0,start,true)
	await _finger(1,end,true)
	await _drag(1,end,end+Vector2(12,0))
	await _finger(1,end+Vector2(12,0),false)
	await _finger(0,start,false)
	check(map._scale() == scale, "deux doigts ne changent pas l’échelle")
	var plot: Dictionary = a._parcels[570]
	check(a.submit(GameCommand.make("AcquireParcel",{"parcel_id":570, "rank":1, "price_cents":a._rs.purchase_price(plot,0)})).accepted,"première acquisition")
	check(a.submit(GameCommand.make("BuildBuilding",{"parcel_id":570, "slot":0, "building_id":"orchard"})).accepted,"verger")
	map.show_continent("Amérique du Sud")   # l’arrivée se fait sur la première parcelle du joueur
	await rest()
	await tap(screen_for(map._points[map._ranks[570]]))
	check(game._selected_parcel == 570, "toucher Fonte Boa")
	await press(action_button("open"))
	check(game._parcel_view_id == 570,"ouvrir la parcelle bâtie")
	if game._parcel_view != null:
		var scene: ParcelScene = game._parcel_view._scene
		await tap(scene.get_global_transform_with_canvas() * (scene._origin()+scene.site_center(0)*scene._scale_factor()))
		check(game._parcel_view.section == "building_card","fiche du bâtiment touché")
		await press(sheet_button(game._parcel_view._plot_sheet, "manage"))
		check(game._parcel_view.section == "production" and game._activity_slot == 0,"ouvrir le verger")
		await press(game._parcel_view._screen.close_button)
		await press(game._hud._nav_buttons["p:back"])   # « Monde » : directement au globe
	await create_timer(0.8).timeout   # fondu vers le globe
	await rest()
	check(map.continent.is_empty() and not strip.is_visible_in_tree(),"retour Monde")
	check(filter.hidden() == saved,"filtres après le retour")


func start_game() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true   # sans fondu entre la carte et une parcelle : même parcours en fenêtre que sans écran
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = authority.current
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame",{}))
	a.submit(GameCommand.make("FoundSociety",{"name":"Atelier du Nord","family":"agriculture"}))
	map = game._map
	map.parcel_selected.connect(func(_plot: Dictionary) -> void: selections += 1)
	await settle()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	await start_game()
	await views()
	a.state.society.level = 25
	a.state.society.cash = 100000000
	await navigation()
	print("EW-010 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
