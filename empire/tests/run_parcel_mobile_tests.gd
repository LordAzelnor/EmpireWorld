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


## Fermeture de la fiche de gestion : croix de la fenêtre plein écran (production) ou du volet latéral (autres rubriques).
func close_sheet(view: ParcelView) -> void:
	await click(view._screen.close_button if view._use_screen() else view._close_sheet)


## Onglet « Production / Stock et vente / Vue des flux » : dans l'en-tête de la fenêtre de production, sinon dans le volet.
func sheet_tab(view: ParcelView, text: String) -> Button:
	if view._use_screen():
		for b: Button in view._screen.find_children("*", "Button", true, false):
			if b.text == text:
				return b
	return button_named(view._right, text)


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


func check_resource_destinations() -> void:
	var energy: Button = game._hud.find_child("EnergyPill", true, false)
	var pin: Button = game._hud.find_child("ParcelPill", true, false)
	var count := [0]
	var hit := func() -> void: count[0] += 1
	game._hud.energy_pressed.connect(hit)
	game._hud.properties_pressed.connect(hit)
	var border := Vector2((energy.get_global_rect().end.x + pin.global_position.x) / 2, pin.get_global_rect().get_center().y)
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = root.get_final_transform() * border
		event.pressed = down
		root.push_input(event)
	await settle()
	check(count[0] <= 1, "une seule destination à la jonction des raccourcis")
	game._hud.energy_pressed.disconnect(hit)
	game._hud.properties_pressed.disconnect(hit)
	if game._info_panel is PropertyPanel:
		game._go_back()
		await settle()
	for name_text: String in ["EnergyPill", "ParcelPill"]:
		await click(game._hud.find_child(name_text, true, false))
		var panel := game._info_panel as PropertyPanel
		check(panel != null and panel.energy_only == (name_text == "EnergyPill"), "destination du bandeau %s · parcelle %d" % [name_text, game._parcel_view_id])
		if panel != null:
			check(panel.title_text() == ("Énergie" if panel.energy_only else "Mes parcelles"), "titre unique")
			game._go_back()
			await settle()


func check_width(content: Control, bounds: Rect2) -> void:
	for node: Control in content.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and (node is Label or node is Button):
			var rect := node.get_global_rect()
			check(rect.position.x >= bounds.position.x - 2 and rect.end.x <= bounds.end.x + 2, "largeur · " + str(node.get("text")))


func check_preview(pid: int, expected: String) -> void:
	game._map.focus_parcel_by_id(pid)
	game._on_parcel_selected(authority._parcels[pid])
	await create_timer(0.35).timeout
	var hud = game._hud
	var preview := hud._terrain_scroll as ParcelLandscape.PreviewScroll
	var plot: Dictionary = authority._parcels[pid]
	var expected_art := ParcelLandscape.for_parcel(pid, int(plot.biome))
	check(expected_art != null and preview != null and preview.landscape == expected_art, "paysage du biome dans le fond de l’aperçu")
	var rect: Rect2 = hud._card.get_global_rect()
	check(rect.size.x <= hud.size.x * 0.36, "aperçu compact n° %d" % pid)
	check(rect.end.y <= hud._nav_row.global_position.y, "aperçu au-dessus du menu")
	var filter: ParcelFilter = hud.parcel_filter()
	for control: Control in [filter._continent_row, filter._button]:
		check(not rect.intersects(control.get_global_rect()), "sélecteur et filtre entièrement accessibles")
	for b: Button in hud._card_box.find_children("*", "Button", true, false):
		if b.get_meta("atlas_action", "") == expected:
			check(preview.get_global_rect().end.y <= b.global_position.y, "la photo s’arrête au-dessus des actions")
			check(b.is_visible_in_tree() and rect.encloses(b.get_global_rect()), "action de la carte " + expected)
			var toggle := button_named(hud._card_box, "Détails du terrain ›")
			if toggle:
				await click(toggle)
				var fixed := b.get_global_rect()
				hud._terrain_scroll.scroll_vertical = 250
				await settle()
				check(hud._terrain_scroll.scroll_vertical > 0 and b.get_global_rect().is_equal_approx(fixed), "action fixe durant le défilement")
			else:
				check(false, "accès aux détails du terrain")
			return
	check(false, "action attendue " + expected)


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
	game._refresh_all()
	await settle()
	await check_resource_destinations()
	for old_name in ["ZoomIn", "ZoomOut", "WorldHome", "MapLegend"]:
		check(game._hud.find_child(old_name, true, false) == null, "commande de carte retirée · " + old_name)
	for pass_index in 2:
		if pass_index == 1:
			await click(game._chat._tab)
			check(game._chat._open, "languette de tchat distincte")
			game._chat.close_top()
			await create_timer(0.3).timeout
		var initial_zoom: float = game._map._zoom
		var wheel := InputEventMouseButton.new()
		wheel.position = game._map.size / 2.0
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		game._map._gui_input(wheel)
		check(game._map._zoom > initial_zoom, "zoom avant à la molette")
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		game._map._gui_input(wheel)
		check(is_equal_approx(game._map._zoom, initial_zoom), "zoom arrière à la molette")
		game._map.go_home()
		await settle()
	var locked_id := 1645
	await check_preview(locked_id, "locked")
	game._hud.hide_card()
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
		if p.biome_key == "rainforest" and "agriculture" in [p.family, p.family2] and game._acquire_action(authority._rs, authority.state, p).action == "acquire":
			if free_id < 0 or str(p.name).begins_with("Équateur ·"):
				free_id = p.id
			if free_id == p.id and str(p.name).begins_with("Équateur · Forêt au nord"):
				break
	if free_id < 0:
		check(false, "terrain tropical achetable pour le scénario agricole")
		quit(1)
		return
	await check_preview(free_id, "acquire")
	authority.state.society.level = 100
	var saw_auction := false
	for plot: Dictionary in authority.world().parcels:
		if game._acquire_action(authority._rs, authority.state, plot).action == "bid":
			await check_preview(int(plot.id), "bid")
			saw_auction = true
			break
	check(saw_auction, "parcelle aux enchères disponible")
	authority.state.society.level = 15
	game._hud.hide_card()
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
	check(authority.state.building_on(free_id, 0).is_empty(), "le devis ne lance rien")
	await click(button_named(game._info_panel, "Confirmer"))
	var field := authority.state.building_on(free_id, 0)
	check(field.get("type") == "field_wheat", "première construction par le bouton du jeu")
	if field.is_empty():
		quit(1)
		return
	await close_sheet(v)
	field.level = 3
	command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":field.id})
	command("StartProduction", {"parcel_id":free_id, "building_id":field.id, "line":0, "recipe":0, "count":80})
	authority.advance(1)
	v.refresh(game._parcel_view_info(authority.state, free_id, 0))
	await create_timer(2.7).timeout
	var scene := v._scene
	await tap(scene, site(scene, 0))
	check(scene._inspected_slot == 0 and scene._outline.visible and v._sheet_open and v.section == "building_card", "premier toucher et silhouette")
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
	v._scroll.ensure_control_visible(button_named(v._right, "Société"))
	await settle()
	await click(button_named(v._right, "Société"))
	check(v._expanded_stats.get("Société", false), "rubrique Société dépliée")
	await click(v._close_sheet)
	check(not v._sheet_open and scene._inspected_slot == 0, "croix conserve la sélection")
	await tap(scene, site(scene, 1))
	check(game._hud._toast_label.text == authority.state.site_requirement(authority._rs,free_id,1), "premier cadenas")
	await close_sheet(v)
	field.level = 7
	authority.state.parcel_development[str(free_id)].level = 4
	command("BuildBuilding", {"parcel_id":free_id, "building_id":"supermarket", "slot":1})
	var eid := int(field.enterprise_id)
	StockRules.deposit(authority.state, eid, "wheat", StockRules.room(authority._rs, authority.state, eid, "wheat", free_id), free_id)
	authority.advance(2)
	v.refresh(game._parcel_view_info(authority.state, free_id, 0))
	await settle()
	await tap(scene, site(scene, 1))
	check(v._info.activity_slot == 1 and scene._inspected_slot == 1 and v.section == "building_card" and v._sheet_open, "sélection du supermarché")
	await close_sheet(v)
	await tap(scene, site(scene, 0))
	check(v._info.activity_slot == 0 and scene._inspected_slot == 0, "déplacement de la sélection au champ")
	check(v._mobile._action == "stock" and v._mobile._status.text.contains("Voir le stock"), "priorité au stock réel")
	check(game._hud._nav_buttons.size() == 6, "six destinations de la parcelle achetée")
	await close_sheet(v)
	await details(v)
	var bubble := site(scene, 0)
	touch(scene, bubble, true)
	var end := bubble + Vector2(UiTheme.sp(24), UiTheme.sp(8))
	var drag := InputEventScreenDrag.new()
	drag.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * end)
	root.push_input(drag)
	touch(scene, end, false)
	await settle()
	check(not v._sheet_open and scene._inspected_slot == 0, "glisser sur le bâtiment conserve la sélection")
	await tap(scene, site(scene, 0))
	await click(v._footer.get_child(0))
	check(v._sheet_open and v.section == "production" and v._view == "prod", "Ouvrir affiche la gestion")
	check(v._use_screen() and v._screen.visible, "la gestion de production s'ouvre en fenêtre plein écran")
	var panel_rect: Rect2 = v._screen._panel.get_global_rect()
	var expected := UiTheme.modal_rect(v._screen.size)
	check(panel_rect.is_equal_approx(expected), "dimensions natives de la fenêtre de production")
	check(v._screen.body.find_children("Line*", "PanelContainer", true, false).size() == authority._rs.building_lines(authority._rs.building_max_level()), "une carte par ligne de production, débloquée ou non")
	for tab_name in ["Stock et vente", "Vue des flux", "Production"]:
		await click(sheet_tab(v, tab_name))
		check(v._section_title.text == tab_name, "onglet de gestion · " + tab_name)
	game._go_back()
	await settle()
	if v._sheet_open:
		await close_sheet(v)
	await tap(scene, site(scene, 2))
	check(game._hud._toast_label.text == authority.state.site_requirement(authority._rs,free_id,2), "deuxième cadenas et bâtiment requis au niveau 7")
	await close_sheet(v)
	# Parcelle possédée : la fiche du bâtiment donne accès au stock.
	await tap(scene, site(scene, 0))
	await click(v._footer.get_child(0))
	await click(sheet_tab(v, "Stock et vente"))
	for product: Button in v._right.find_children("*", "Button", true, false):
		if product.text.begins_with("Blé ·"):
			await click(product)
			break
	check(v._sheet_open and v._view == "sale" and v._prod == "wheat", "stock du produit du champ")
	game._go_back()
	await settle()
	check(v._prod.is_empty(), "retour à la liste des produits")
	game._go_back()
	await settle()
	check(v._sheet_open and v.section == "building_card", "retour à la fiche depuis le stock")
	await close_sheet(v)
	check(not v._sheet_open and v._scene == scene and scene._inspected_slot == 0 and scene._outline.visible, "retour du stock sur le bâtiment sélectionné")
	await click(game._hud._nav_buttons["p:parcels"])
	var listing: Dictionary = game._companies_info(authority.state)
	listing.enterprises[0].plots[0].name = "Équateur et plaines des hauts plateaux · Forêt au nord (3.88°N, 21.38°E) · n° 1774"
	var panel: CompaniesPanel = game._panel
	panel.refresh(listing)
	await settle()
	var safe := UiTheme.safe_rect(v.size)
	var open_plot := panel._box.find_child("Terrain", true, false) as Button
	check(open_plot != null and safe.encloses(open_plot.get_global_rect()), "nom long : terrain dans la zone sûre")
	check_width(panel._box, panel._company_scroll.get_global_rect())
	var close_list := button_named(panel, "×")
	check(close_list != null and safe.encloses(close_list.get_global_rect()), "fermeture de Parcelles accessible")
	await click(close_list)
	await check_resource_destinations()
	check(game._parcel_view == v and not v._sheet_open and scene._inspected_slot == 0, "retour à la parcelle précédente")
	var second := EmployeeRules.starter(authority._rs, "services_tech", 1000001, "Camille Marchand")
	authority.state.employees.append(second)
	field.level = 2
	command("AssignEmployee", {"employee_id": 1000001, "building_id": field.id})
	game._refresh_all()
	v.set_section("team")
	await settle()
	check(v._info.building.team_text == "2/2 postes", "deux affectations réelles")
	check_width(v._right, v._scroll.get_global_rect())
	check(safe.encloses(v._close_sheet.get_global_rect()), "fermeture du volet Employés")
	v.set_section("stats")
	await settle()
	check_width(v._right, v._scroll.get_global_rect())
	v.set_section("upgrade")
	await settle()
	var up: Dictionary = (v._info.building as Dictionary).get("upgrade", {})
	if not up.is_empty():   # note longue (fonds insuffisants) : elle passe à la ligne au lieu d'élargir la fiche hors de l'écran
		up["note"] = "Production ×1.75 → ×2.00 · travaux 1 j 6 h · fonds insuffisants pour lancer les travaux de ce niveau"
		v._render()
		await settle()
	check_width(v._right, v._scroll.get_global_rect())
	check(safe.encloses(v._close_sheet.get_global_rect()) and v._actions.get_global_rect().end.x <= v.size.x + 1.0, "volet Améliorations dans l'écran avec une note longue")
	var fixture := options.find("--save-fixture")
	if fixture >= 0:
		authority.save_path = options[fixture + 1]
		authority._save()
		authority.save_path = ""
	await click(game._hud._nav_buttons["p:stats"])
	check(not is_instance_valid(game._panel) and v.section == "stats", "Entreprise affiche les statistiques locales")
	game._close_parcel_view(false)
	await check_preview(free_id, "open")
	game._hud.hide_card()
	authority.state.enterprises[0].name = "Compagnie agricole des grandes plaines et des hautes vallées équatoriales"
	game._on_nav_pressed("companies")
	await settle()
	check_width(game._panel._box, game._panel._scroll.get_global_rect())
	game._open_panel("employees")
	await settle()
	check_width(game._emp_panel._box, game._panel._scroll.get_global_rect())
	var train := button_named(game._emp_panel, "Former")
	if train:
		game._panel._scroll.ensure_control_visible(train)
		await settle()
		await click(train)
		check(game._emp_panel.is_training_open(), "action Former accessible depuis la fiche étroite")
	else:
		check(false, "action Former présente")
	print("EW-015 / EW-018 ", root.size, " · ", failures.size(), " échec(s)")
	quit(1 if not failures.is_empty() else 0)
