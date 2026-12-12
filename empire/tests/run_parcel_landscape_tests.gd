extends "res://empire/tests/gameplay_ui_test.gd"

var game: Node
var a: LocalAuthority
var map: WorldMapView
var selected := 0


func _initialize() -> void:
	run.call_deferred()


func _button(area: Node, key: String, value: String) -> Button:
	for button: Button in area.find_children("*", "Button", true, false):
		if button.get_meta(key, "") == value and button.is_visible_in_tree():
			return button
	return null


func _finger(index: int, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * point
	event.pressed = down
	Input.parse_input_event(event)
	await process_frame


func _move(index: int, previous: Vector2, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * point
	event.relative = event.position - root.get_final_transform() * previous
	Input.parse_input_event(event)
	await process_frame


func _tap(point: Vector2) -> void:
	await _finger(0, point, true)
	await _finger(0, point, false)
	await settle()


func _selected_art() -> ParcelLandscape:
	return game._hud._card_box.find_children("*", "ParcelLandscape", true, false).front()


func _select(pid: int) -> void:
	map.focus_parcel_by_id(pid)
	game._hud.hide_card()
	await settle()
	var plot: Dictionary = map._index.parcels[map._selected]
	var screen := map._world_to_screen(Vector2(plot.x, plot.y))
	var count := selected
	await _tap(map.get_global_transform_with_canvas() * screen)
	check(selected > count and game._selected_parcel == pid and game._hud.is_card_open(), "toucher sur la carte n° %d" % pid)
	await create_timer(0.3).timeout


func _check_sheet(pid: int) -> void:
	var plot: Dictionary = a._parcels[pid]
	var path := "res://empire/atlas/paysages/%s_%02d.svg" % [plot.biome_key, posmod(pid, 3) + 1]
	var art := _selected_art()
	var texture := art.landscape
	var preview := game._hud._terrain_scroll as ParcelLandscape.PreviewScroll
	if UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1:
		texture = preview.landscape
		check(art.landscape == null, "un seul fond pour le résumé mobile")
	check(texture != null and texture.resource_path == path, "variante n° %d" % pid)
	var title := ParcelAtlas.title(plot)
	check(art.find_children("*", "Label", true, false).any(func(label): return label.text == title), title)
	var buy := _button(game._hud._card_box, "atlas_action", "acquire")
	if not a.state.owners.has(pid):
		check(buy != null and game._land_price_text(a._rs.purchase_price(plot, a.state.owned_count())) in buy.tooltip_text, "prix affiché n° %d" % pid)
	check(root.get_visible_rect().encloses(game._hud._card.get_global_rect()), "actions dans le cadre n° %d" % pid)
	print(pid, " ", path.get_file())


func _navigation() -> void:
	game._hud.hide_card()
	var start := map.size * Vector2(0.28, 0.53)
	var end := start + Vector2(110, 30)
	var cam := map._camera
	await _finger(0, start, true)
	await _move(0, start, end)
	await _finger(0, end, false)
	await settle()
	check(not cam.is_equal_approx(map._camera), "glisser la carte")
	var zoom := map._zoom
	await _finger(0, start, true)
	await _finger(1, end, true)
	await _move(1, end, end + Vector2(46, 0))
	await _finger(1, end + Vector2(46, 0), false)
	await _finger(0, start, false)
	check(map._zoom > zoom, "pincement à deux doigts")


func run() -> void:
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
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame", {}))
	a.submit(GameCommand.make("FoundSociety", {"name":"Atelier du Nord","family":"agriculture"}))
	a.state.society.level = 25
	a.state.society.cash = 1000000000
	map = game._map
	map.parcel_selected.connect(func(_plot): selected += 1)
	for biome: Dictionary in a._rs.biomes:
		if int(biome.id) == 0:
			continue
		for i in 3:
			var tex := ParcelLandscape.for_parcel(3 + i, int(biome.id))
			check(tex != null and tex.resource_path.ends_with("%s_%02d.svg" % [biome.key, i+1]), "catalogue " + str(biome.key))
	check(ParcelLandscape.for_parcel(0, 3) == null and ParcelLandscape.for_parcel(1, 0) == null and ParcelLandscape.for_parcel(1, 999) == null, "océan, biome ou identifiant inconnu")
	ParcelLandscape._variants[99] = [{}, {"svg":"paysages/absent.svg"}, {}]
	check(ParcelLandscape.for_parcel(3, 99) == null and ParcelLandscape.for_parcel(4, 99) == null, "variante absente ou indisponible")
	ParcelLandscape._variants.erase(99)
	for pid in [414, 4566, 570, 2359, 3941]:
		await _select(pid)
		_check_sheet(pid)
		await snap(str(pid))
	# Les trois signaux arrivent dans la même frame, avant l'effacement différé des fiches précédentes.
	for pid in [2359, 570, 414]:
		map.focus_parcel_by_id(pid)
	await create_timer(0.35).timeout
	_check_sheet(414)
	check(game._hud._card.get_child_count() == 1, "seule la dernière fiche reste attachée")
	var unknown: Dictionary = a._parcels[414].duplicate()
	unknown.erase("biome")
	game._on_parcel_selected(unknown)
	await settle()
	var preview := game._hud._terrain_scroll as ParcelLandscape.PreviewScroll
	check(_selected_art().landscape == null and preview.landscape == null and _button(game._hud._card_box, "atlas_action", "view") != null, "fiche sans illustration exploitable")
	await _navigation()
	var pid := 414
	var plot: Dictionary = a._parcels[pid]
	check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":a._rs.purchase_price(plot,0)})).accepted, "acquisition")
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id":pid,"slot":0,"building_id":"orchard"})).accepted, "construction du verger")
	await _select(pid)
	_check_sheet(pid)
	await press(_button(game._hud._card_box, "atlas_action", "open"))
	check(game._parcel_view_id == pid and game._parcel_view != null, "entrée sur l’exploitation")
	if game._parcel_view != null:
		var scene: ParcelScene = game._parcel_view._scene
		var point := scene._origin() + Vector2(scene.ACTIVITY_CENTERS[0]) * scene._scale_factor()
		await _tap(scene.get_global_transform_with_canvas() * point)
		check(game._parcel_view.section == "building_card" and scene._inspected_slot == 0, "sélection du verger")
		await press(game._parcel_view._footer.get_child(0))
		check(game._activity_slot == 0 and game._parcel_view.section == "production", "Ouvrir le bâtiment")
		await press(game._parcel_view._screen.close_button)
		await press(_button(game._hud, "tut", "nav_p:back"))
		check(game._parcel_view == null and game._hud.is_card_open(), "retour à la fiche sur la carte")
	print("EW-008 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
