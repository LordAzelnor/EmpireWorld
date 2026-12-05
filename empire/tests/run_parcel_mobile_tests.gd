extends SceneTree
## Lancer en paysage avec --resolution 740x360 ou 844x390. -- --captures enregistre les trois vues.
## Pour le cas Android haute densité : --resolution 2400x1080 -- --android-480dpi.
## En mode headless, la fenêtre simulée fait 740x360 par défaut ou 844x390 avec -- --844x390.

var failures := PackedStringArray()
var game: Node
var authority: LocalAuthority


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("ÉCHEC · ", message)


func command(kind: String, data: Dictionary) -> void:
	var result := authority.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " · " + result.reason_code)


func settle() -> void:
	for i in 4:
		await process_frame


func click(b: Button) -> void:
	check(b.is_visible_in_tree(), "bouton visible · " + b.text)
	var point := root.get_final_transform() * (b.get_global_transform_with_canvas() * (b.size / 2))
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event)
	await settle()


func touch(scene: ParcelScene, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * point)
	event.pressed = down
	root.push_input(event)


func tap(scene: ParcelScene, point: Vector2) -> void:
	touch(scene, point, true)
	touch(scene, point, false)
	await settle()


func site(scene: ParcelScene, slot: int) -> Vector2:
	return scene._origin() + scene.site_center(slot) * scene._scale_factor()


func capture(stem: String) -> void:
	if "--captures" in OS.get_cmdline_user_args() and ((stem == "terrain-libre") == (root.size.x == 740)):
		await RenderingServer.frame_post_draw
		var dir := ProjectSettings.globalize_path("res://captures/ew-015")
		DirAccess.make_dir_recursive_absolute(dir)
		var img := root.get_texture().get_image()
		check(img.get_size() == root.size, "dimensions de la capture")
		check(img.save_png("%s/%s-%dx%d.png" % [dir, stem, root.size.x, root.size.y]) == OK, "capture " + stem)


func details(view: ParcelView) -> void:
	var pid := int(view._info.id)
	var slot := int(view._info.activity_slot)
	for b: Button in view._mobile.find_children("*", "Button", true, false):
		if b.text == "Détails":
			await click(b)
			break
	check(view._sheet_open and view._section_title.text == "Détails du terrain", "fiche Détails")
	check(view._right.get_child(0).text == view._info.title, "nom complet dans la fiche")
	var fixed := view._close_sheet.global_position
	view._scroll.scroll_vertical = 250
	await settle()
	check(view._scroll.scroll_vertical > 0 and view._close_sheet.global_position == fixed, "seule la fiche défile")
	await click(view._close_sheet)
	check(not view._sheet_open and view._info.id == pid and view._info.activity_slot == slot, "retour à la parcelle et à la sélection")


func layout(view: ParcelView) -> void:
	var mobile := view._mobile
	var zoom := root.get_final_transform().get_scale() / UiTheme.pixel_ratio()
	for b: Button in mobile.find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			var real_size := b.size * zoom
			check(real_size.x >= 43.9 and real_size.y >= 43.9, "cible de 44 px · " + b.text)
			check(get_root().get_visible_rect().encloses(b.get_global_rect()), "bouton dans la fenêtre · " + b.text)
	check(mobile.get_global_rect().end.y <= game._hud._nav_row.get_global_rect().position.y, "navigation dégagée")
	check(view._scene.size.y * zoom.y >= 100, "terrain tactile")

func button_named(parent: Node, caption: String) -> Button:
	for b: Button in parent.find_children("*", "Button", true, false):
		if b.text == caption and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _run() -> void:
	var options := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless":
		# Le serveur sans écran ignore l’option moteur --resolution.
		root.size = Vector2i(844, 390) if "--844x390" in options else Vector2i(740, 360)
		if "--android-480dpi" in options:
			root.size = Vector2i(2400, 1080)
	if "--android-480dpi" in options:
		# Même modèle de métriques que l’APK en paysage : le moteur annonce 1,8,
		# mais le système utilise 480 dpi, soit 3 pixels par unité logique.
		UiTheme._pixel_ratio = UiTheme._android_density_ratio(480, 1.8)
		check(UiTheme.window_size().is_equal_approx(Vector2(800, 360)), "Android 2400 × 1080 à 480 dpi → 800 × 360")
		check(is_equal_approx(UiTheme._android_density_ratio(420, 1.8), 2.625), "densité Android intermédiaire")
		check(is_equal_approx(UiTheme._android_density_ratio(0, 1.8), 1.8), "repli si la densité est indisponible")
	root.get_node("Authority").online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	authority = root.get_node("Authority").current
	authority.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Levant", "family":"agriculture"})
	game._refresh_all()
	var locked_id := 1645
	game._on_action_pressed("view", locked_id)
	await settle()
	var v: ParcelView = game._parcel_view
	check(v._info.action == "blocked" and v._info.blocked_text == v._mobile._status.text, "verrou réel à Mopti")
	check(v._mobile._title.text == v._info.price_text, "prix du terrain verrouillé")
	layout(v)
	await capture("terrain-libre")
	await click(v._mobile._primary)
	check(v._sheet_open, "le cartouche verrouillé donne les détails")
	var quote := button_named(v._right, "Devis de travaux")
	v._scroll.ensure_control_visible(quote)
	await settle()
	await click(quote)
	check(is_instance_valid(game._info_panel), "devis du terrain verrouillé")
	game._go_back()
	await settle()
	await click(v._close_sheet)
	var free_id := -1
	authority.state.society.level = 15
	authority.state.society.cash = 3000000
	for p: Dictionary in authority.world().parcels:
		if p.biome_key == "rainforest" and game._acquire_action(authority._rs, authority.state, p).action == "acquire":
			if free_id < 0 or str(p.name).begins_with("Équateur ·"):
				free_id = p.id
			if free_id == p.id and str(p.name).begins_with("Équateur · Forêt au nord"):
				break
	if free_id < 0:
		check(false, "terrain tropical achetable pour le scénario agricole")
		quit(1)
		return
	game._on_action_pressed("view", free_id)
	await settle()
	v = game._parcel_view
	check(v._mobile._action == "acquire" and v._mobile._title.text == v._info.price_text, "terrain achetable et prix réel")
	check(game._hud._nav_buttons.size() == 3, "navigation du terrain libre")
	await details(v)
	var balance := authority.state.cash()
	var price := int(v._info.price)
	await click(v._mobile._primary)
	check(authority.state.cash() == balance and not authority.state.owners.has(free_id), "aucun achat avant confirmation")
	game._go_back()
	await settle()
	check(not authority.state.owners.has(free_id), "annulation sans débit")
	await click(v._mobile._primary)
	await click(button_named(game._info_panel, "Confirmer l’achat"))
	check(authority.state.owners.has(free_id) and balance - authority.state.cash() == price, "achat confirmé au prix affiché")
	check(v._mobile._action == "build" and v._info.activity_slot == 0, "premier emplacement constructible")
	await tap(v._scene, site(v._scene, 0))
	check(v.section == "build" and v._sheet_open, "ouverture de la construction depuis le terrain")
	var build: Button
	for card in v._right.get_children():
		if button_named(card, "Champ de blé"):
			for b: Button in card.find_children("*", "Button", true, false):
				if b.text.begins_with("Construire"):
					build = b
	check(is_instance_valid(build), "construction de champ accessible")
	if not is_instance_valid(build):
		quit(1)
		return
	v._scroll.ensure_control_visible(build)
	await settle()
	await click(build)
	var field := authority.state.building_on(free_id, 0)
	check(field.get("type") == "field_wheat", "première construction par le bouton du jeu")
	if field.is_empty():
		quit(1)
		return
	await click(v._close_sheet)
	field.level = 3
	command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":field.id})
	command("StartProduction", {"parcel_id":free_id, "building_id":field.id, "line":0, "recipe":0, "count":80})
	authority.advance(1)
	v.refresh(game._parcel_view_info(authority.state, free_id, 0))
	await create_timer(2.7).timeout
	var scene := v._scene
	await tap(scene, site(scene, 0))
	check(scene._inspected_slot == 0 and scene._outline.visible and scene._open_button.visible and not v._sheet_open, "premier toucher et silhouette")
	check(v._mobile._progress.visible, "progression réelle visible")
	layout(v)
	await capture("batiment-selectionne")
	var origin := scene._origin()
	var scale_factor := scene._scale_factor()
	await click(game._hud._nav_buttons["p:stats"])
	check(v._sheet_open and v._section_title.text == "Entreprise", "volet Entreprise")
	check(scene._origin() == origin and scene._scale_factor() == scale_factor, "cadrage constant sous le volet")
	check(absf(v._actions.size.x / v.size.x - 0.42) < 0.03 and v._actions.get_global_rect().end.x >= v.size.x - UiTheme.sp(2), "volet superposé à droite")
	await capture("entreprise")
	await click(button_named(v._right, "Société"))
	check(v._expanded_stats.get("Société", false), "rubrique Société dépliée")
	await click(v._close_sheet)
	check(not v._sheet_open and scene._inspected_slot == 0, "croix conserve la sélection")
	await tap(scene, site(scene, 1))
	check(game._hud._toast_label.text == authority.state.site_requirement(authority._rs,free_id,1), "premier cadenas")
	field.level = 7
	authority.state.record_site_progress(field)
	command("BuildBuilding", {"parcel_id":free_id, "building_id":"supermarket", "slot":1})
	var eid := int(field.enterprise_id)
	StockRules.deposit(authority.state, eid, "wheat", StockRules.room(authority._rs, authority.state, eid, "wheat"))
	authority.advance(2)
	v.refresh(game._parcel_view_info(authority.state, free_id, 0))
	await settle()
	await tap(scene, site(scene, 1))
	check(v._info.activity_slot == 1 and scene._inspected_slot == 1 and not v._sheet_open, "sélection du supermarché")
	await tap(scene, site(scene, 0))
	check(v._info.activity_slot == 0 and scene._inspected_slot == 0, "déplacement de la sélection au champ")
	check(v._mobile._action == "stock" and v._mobile._status.text.contains("Voir le stock"), "priorité au stock réel")
	check(game._hud._nav_buttons.size() == 6, "six destinations de la parcelle achetée")
	await details(v)
	var bubble := scene._open_button.get_rect().get_center()
	touch(scene, bubble, true)
	var end := bubble + Vector2(UiTheme.sp(24), UiTheme.sp(8))
	var drag := InputEventScreenDrag.new()
	drag.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * end)
	root.push_input(drag)
	touch(scene, end, false)
	await settle()
	check(not v._sheet_open and scene._inspected_slot == 0, "glisser sur Ouvrir conserve la sélection")
	await tap(scene, scene._open_button.get_rect().get_center())
	check(v._sheet_open and v.section == "production" and v._view == "prod", "Ouvrir affiche la gestion")
	for tab_name in ["Stock et vente", "Vue des flux", "Production"]:
		await click(button_named(v._right, tab_name))
		check(v._section_title.text == tab_name, "onglet de gestion · " + tab_name)
	game._go_back()
	await settle()
	await tap(scene, site(scene, 2))
	check(game._hud._toast_label.text == authority.state.site_requirement(authority._rs,free_id,2), "deuxième cadenas et bâtiment requis au niveau 7")
	await click(v._mobile._primary)
	check(v._sheet_open and v._view == "sale" and v._prod == "wheat", "stock du produit du champ")
	game._go_back()
	await settle()
	check(not v._sheet_open and v._scene == scene and scene._inspected_slot == 0 and scene._open_button.visible, "retour du stock sur le bâtiment sélectionné")
	await click(game._hud._nav_buttons["p:parcels"])
	var listing: Dictionary = game._parcel_view_info(authority.state, free_id, 0)
	listing.parcels[0].title = "Équateur · Forêt au nord (3.88°N, 21.38°E) · n° 1774"
	listing.parcels[0].current = false
	v.refresh(listing)
	await settle()
	var open_plot := button_named(v._right, "Ouvrir")
	var safe := UiTheme.safe_rect(v.size)
	check(open_plot != null and safe.encloses(open_plot.get_global_rect()), "nom long : bouton Ouvrir dans la zone sûre")
	check(safe.encloses(v._close_sheet.get_global_rect()), "nom long : fermeture du volet accessible")
	check(v._actions.size.x <= clampf(safe.size.x * 0.42, UiTheme.sp(300), UiTheme.sp(510)) + 2, "le nom ne repousse pas le bord du volet")
	print("EW-015 ", root.size, " · ", failures.size(), " échec(s)")
	quit(1 if not failures.is_empty() else 0)
