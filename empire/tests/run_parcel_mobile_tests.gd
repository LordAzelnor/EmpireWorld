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


## Croix de ce qui est ouvert : grande fenêtre (production, employés) ou fiche du bourg.
func close_sheet(view: ParcelView) -> void:
	if view.section == "":
		return
	await click(view._screen.close_button if view._use_screen() else sheet_cross(view))


func sheet_cross(view: ParcelView) -> Button:
	for b: Button in view._plot_sheet.find_children("*", "Button", true, false):
		if b.accessibility_name == "Fermer" and not b.is_queued_for_deletion():
			return b
	return null


## Bouton de la fiche ouverte, retrouvé par son action, amené dans la partie visible.
func act(view: ParcelView, action: String) -> Button:
	for b: Button in view._plot_sheet.find_children("*", "Button", true, false):
		if str(b.get_meta("atlas_action", "")) == action and not b.is_queued_for_deletion():
			if view._plot_sheet._scroll.is_ancestor_of(b):
				view._plot_sheet._scroll.ensure_control_visible(b)
				await settle()
			return b
	check(false, "bouton « %s » de la fiche" % action)
	return null


## Onglet « Production / Stock et ventes / Vue des flux » de l'en-tête de la fenêtre de production.
func sheet_tab(view: ParcelView, text: String) -> Button:
	return button_named(view._screen, text)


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


## Fiche ouverte par le titre : lignes du terrain, contenu qui défile sous un titre fixe, retour au bourg.
func details(view: ParcelView) -> void:
	var pid := int(view._info.id)
	var slot := int(view._info.activity_slot)
	await click(view._town._title)
	check(view.section == ("details" if view._info.owned else "zone") and view._plot_sheet.visible, "fiche du terrain")
	check(view._plot_sheet._title.text == view._info.place_name, "nom complet dans la fiche")
	var fixed := sheet_cross(view).global_position
	view._plot_sheet._scroll.scroll_vertical = 250
	await settle()
	check(view._plot_sheet._scroll.scroll_vertical > 0 and sheet_cross(view).global_position == fixed, "seul le contenu de la fiche défile")
	await close_sheet(view)
	check(view.section == "" and view._info.id == pid and view._info.activity_slot == slot, "retour au bourg et à la sélection")


func layout(view: ParcelView) -> void:
	var zoom := root.get_final_transform().get_scale() / UiTheme.pixel_ratio()
	var bars := view._bars()
	for b: Button in view._town.find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			var real_size := b.size * zoom
			check(real_size.x >= 43.9 and real_size.y >= 43.9, "cible de 44 px · " + b.accessibility_name + b.text)
			var rect := b.get_global_rect()
			check(rect.position.x >= 0 and rect.end.x <= view.size.x and rect.position.y >= bars.x - 1 and rect.end.y <= bars.y + 1, "bouton entre les deux barres · " + b.accessibility_name + b.text)
	var tags := view._town._labels.get_children().filter(func(b: Button) -> bool: return b.is_visible_in_tree())
	for i in tags.size():
		for j in i:
			check(not Rect2(tags[i].position, tags[i]._box.size).intersects(Rect2(tags[j].position, tags[j]._box.size)), "étiquettes séparées · %s, %s" % [tags[i].accessibility_name, tags[j].accessibility_name])


func button_named(parent: Node, caption: String) -> Button:
	for b: Button in parent.find_children("*", "Button", true, false):
		if b.text == caption and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func act_disabled(view: ParcelView) -> bool:
	return view._plot_sheet.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return str(b.get_meta("atlas_action", "")) not in ["acquire", "bid"])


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
	if game._popup() != null or is_instance_valid(game._panel):
		game._go_back()
		await settle()
	for name_text: String in ["EnergyPill", "ParcelPill"]:
		await click(game._hud.find_child(name_text, true, false))
		# EW-069 : Énergie est une petite fenêtre ancrée, les parcelles s'ouvrent dans la grande fenêtre Parcelles.
		var energy_popup: Node = game._popup()
		var ok: bool = energy_popup != null and energy_popup._title == "Énergie" and not is_instance_valid(game._panel) if name_text == "EnergyPill" else energy_popup == null and is_instance_valid(game._panel) and game._panel.window.title_text() == "Parcelles"
		check(ok, "destination du bandeau %s · parcelle %d" % [name_text, game._parcel_view_id])
		if ok:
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
	var card: Control = hud._card
	var rect := card.get_global_rect()
	check(rect.position.y >= hud.top_inset() and rect.end.y <= hud._nav_row.global_position.y, "fiche entre les deux barres n° %d" % pid)
	var filter: ParcelFilter = hud.parcel_filter()
	for control: Control in [filter._continent_row, filter._button, game._chat._tab]:
		check(not rect.intersects(control.get_global_rect()), "sélecteur et filtre entièrement accessibles")
	for b: Button in card.find_children("*", "Button", true, false):
		if b.get_meta("atlas_action", "") == expected:
			check(b.is_visible_in_tree() and rect.encloses(b.get_global_rect()), "action de la carte " + expected)
			check(b.size.y >= UiTheme.tap() - 1.0, "cible tactile de l’action " + expected)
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
	root.get_node("GameSettings").values.reduced_motion = true   # sans fondu entre la carte et une parcelle : même parcours en fenêtre que sans écran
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
	preload("res://empire/tests/session_chat_fixture.gd").attach(game._chat)
	await check_resource_destinations()
	for old_name in ["ZoomIn", "ZoomOut", "WorldHome", "MapLegend"]:
		check(game._hud.find_child(old_name, true, false) == null, "commande de carte retirée · " + old_name)
	for pass_index in 2:
		if pass_index == 1:
			await click(game._chat._tab)
			check(game._chat._open, "languette de tchat distincte")
			game._chat.close_top()
			await create_timer(0.3).timeout
		var globe: GlobeView = game._globe
		var initial: float = globe._distance
		var wheel := InputEventMouseButton.new()
		wheel.position = globe.size / 2.0
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		globe._gui_input(wheel)
		check(globe._distance < initial, "zoom avant à la molette sur le globe")
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		globe._gui_input(wheel)
		check(is_equal_approx(globe._distance, initial), "zoom arrière à la molette sur le globe")
		game._map.go_home()
		await settle()
	var locked_id := 1645
	await check_preview(locked_id, "locked")
	game._hud.hide_card()
	game._on_action_pressed("view", locked_id)
	await settle()
	var v: ParcelView = game._parcel_view
	check(v._info.action == "blocked" and v.section == "", "verrou réel à Mopti, bourg seul à l’arrivée")
	layout(v)
	await capture("terrain-libre")
	await click(v._town._title)
	check(v.section == "zone" and v._plot_sheet.visible, "le titre du terrain verrouillé ouvre sa fiche")
	check(act_disabled(v), "aucune action d’achat sur un terrain verrouillé")
	await click(await act(v, "quote"))
	check(is_instance_valid(game._info_panel), "devis du terrain verrouillé")
	game._go_back()
	await settle()
	await close_sheet(v)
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
	check(v._info.action == "acquire" and v.section == "", "terrain achetable")
	check(game._hud._nav_buttons.size() == 3, "navigation du terrain libre")
	await details(v)
	var balance := authority.state.cash()
	var price := int(v._info.price)
	await click(v._town._title)
	check(v._plot_sheet.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == v._info.price_text), "prix réel dans la fiche")
	await click(await act(v, "acquire"))
	check(authority.state.cash() == balance and not authority.state.owners.has(free_id), "aucun achat avant confirmation")
	game._go_back()
	await settle()
	check(not authority.state.owners.has(free_id), "annulation sans débit")
	await click(await act(v, "acquire"))
	await click(button_named(game._info_panel, "Confirmer l’achat"))
	check(authority.state.owners.has(free_id) and balance - authority.state.cash() == price, "achat confirmé au prix affiché")
	check(v.section == "" and v._town.banner("activity:0")._spot.state == "free" and v._info.activity_slot == 0, "premier emplacement constructible")
	layout(v)
	await tap(v._scene, site(v._scene, 0))
	check(v.section == "build" and v._plot_sheet.visible, "ouverture de la construction depuis le terrain")
	await click(await act(v, "build:field_wheat"))
	check(authority.state.building_on(free_id, 0).is_empty(), "le devis ne lance rien")
	await click(button_named(game._info_panel, "Construire"))   # EW-069 : le bouton doré dit ce qu'il fait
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
	check(v.section == "building_card" and v._plot_sheet.visible, "premier toucher : fiche du champ")
	check(scene._active and scene._workers == 1, "activité réelle montrée sur le terrain")
	check(root.get_visible_rect().encloses(v._plot_sheet.get_global_rect()), "fiche entière dans l’écran")
	await capture("batiment-selectionne")
	var origin := scene._origin()
	var scale_factor := scene._scale_factor()
	await click(game._hud._nav_buttons["p:stats"])
	check(v.section == "stats" and v._plot_sheet._title.text == "Entreprise", "fiche Entreprise")
	check(scene._origin() == origin and scene._scale_factor() == scale_factor, "cadrage constant sous la fiche")
	await capture("entreprise")
	check(v._plot_sheet.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text == "Société"), "rubrique Société")
	await close_sheet(v)
	check(v.section == "" and v._info.activity_slot == 0, "croix conserve la sélection")
	layout(v)
	await tap(scene, site(scene, 1))
	check(v.section == "locked" and v._locked_need() == int(GameState.Land.rules.activity_levels[1]), "premier cadenas : niveau demandé")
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
	check(v._info.activity_slot == 1 and v.section == "building_card", "sélection du supermarché")
	await close_sheet(v)
	await tap(scene, site(scene, 0))
	check(v._info.activity_slot == 0, "déplacement de la sélection au champ")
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
	check(v.section == "" and v._info.activity_slot == 0, "glisser sur le bâtiment n’ouvre rien")
	await tap(scene, site(scene, 0))
	await click(await act(v, "manage"))
	check(v.section == "production" and v._view == "prod", "Ouvrir affiche la gestion")
	check(v._use_screen() and v._screen.visible, "la gestion de production s'ouvre en fenêtre plein écran")
	var panel_rect: Rect2 = v._screen._panel.get_global_rect()
	# EW-069 : la fenêtre occupe tout l'écran utile du téléphone ; sur PC elle se place entre les deux barres.
	var useful := ChatDock.reserve_left(v._screen, UiTheme.available_rect(v._screen.size))
	check(not panel_rect.intersects(game._chat._tab.get_global_rect()), "tchat hors de la fenêtre de production")
	var fits: bool = panel_rect.size.x > useful.size.x * 0.94 and panel_rect.size.y > useful.size.y * 0.92 if v._screen.small else panel_rect.position.y >= game._hud.status_bottom() and panel_rect.end.y <= game._hud.nav_top()
	check(useful.encloses(panel_rect) and fits, "dimensions natives de la fenêtre de production")
	check(v._screen.left.find_children("Line*", "PanelContainer", true, false).size() == authority._rs.building_lines(authority._rs.building_max_level()), "une carte par ligne de production, débloquée ou non")
	for tab_name in ["Stock et ventes", "Vue des flux", "Production"]:
		await click(sheet_tab(v, tab_name))
		check(v._view == {"Production":"prod","Stock et ventes":"sale","Vue des flux":"flow"}[tab_name], "onglet de gestion · " + tab_name)
	game._go_back()
	await settle()
	while v.section != "":
		await close_sheet(v)
	await tap(scene, site(scene, 2))
	check(v.section == "locked" and v._locked_need() == int(GameState.Land.rules.activity_levels[2]), "deuxième cadenas : niveau 7")
	await close_sheet(v)
	# Parcelle possédée : la fiche du bâtiment donne accès au stock.
	await tap(scene, site(scene, 0))
	await click(await act(v, "manage"))
	await click(sheet_tab(v, "Stock et ventes"))
	for product: Button in v._screen.left.find_children("*", "Button", true, false):
		if product.accessibility_name.begins_with("Blé"):
			await click(product)
			break
	check(v._view == "sale" and v._prod == "wheat", "stock du produit du champ")
	# EW-069 : la liste reste à côté de la fiche, il n'y a plus de retour intermédiaire entre les deux.
	check(v._sheet != null and v._sheet.is_visible_in_tree() and v._screen.left.is_visible_in_tree(), "liste des produits et fiche ensemble")
	game._go_back()
	await settle()
	check(v.section == "building_card", "retour à la fiche depuis le stock")
	await close_sheet(v)
	check(v.section == "" and v._scene == scene and v._info.activity_slot == 0, "retour du stock au bourg")
	await click(game._hud._nav_buttons["p:parcels"])
	var listing: Dictionary = game._companies_info(authority.state)
	listing.plots[0].name = "Équateur et plaines des hauts plateaux · Forêt au nord (3.88°N, 21.38°E) · n° 1774"
	var panel: CompaniesPanel = game._panel
	panel.refresh(listing)
	await settle()
	var safe := UiTheme.safe_rect(v.size)
	var open_plot := panel._box.find_child("Terrain", true, false) as Button
	check(open_plot != null and safe.encloses(open_plot.get_global_rect()), "nom long : terrain dans la zone sûre")
	check_width(panel._box, panel._scroll.get_global_rect())
	var close_list := panel.window.close_button
	check(close_list != null and safe.encloses(close_list.get_global_rect()), "fermeture de Parcelles accessible")
	await click(close_list)
	await check_resource_destinations()
	check(game._parcel_view == v and v.section == "" and v._info.activity_slot == 0, "retour à la parcelle précédente")
	var second := EmployeeRules.starter(authority._rs, "services_tech", 1000001, "Camille Marchand")
	authority.state.employees.append(second)
	field.level = 2
	command("AssignEmployee", {"employee_id": 1000001, "building_id": field.id})
	game._refresh_all()
	v.set_section("team")
	await settle()
	check(v._info.building.team_text == "2/2 postes", "deux affectations réelles")
	check_width(v._screen.left, v._screen._left_scroll.get_global_rect())
	check_width(v._screen.side, v._screen._side_scroll.get_global_rect())
	check(safe.encloses(v._screen.close_button.get_global_rect()), "fermeture de la fenêtre Employés")
	v.set_section("stats")
	await settle()
	check_width(v._plot_sheet, v._plot_sheet.get_global_rect())
	v.set_section("building_upgrade")
	await settle()
	var up: Dictionary = (v._info.building as Dictionary).get("upgrade", {})
	if not up.is_empty():   # note longue (fonds insuffisants) : elle passe à la ligne au lieu d'élargir la fiche hors de l'écran
		up["ok"] = false
		up["blocked"] = "Production ×1.75 → ×2.00 · travaux 1 j 6 h · fonds insuffisants pour lancer les travaux de ce niveau"
		v._render()
		await settle()
	check_width(v._plot_sheet, v._plot_sheet.get_global_rect())
	check(safe.encloses(sheet_cross(v).get_global_rect()) and safe.encloses(v._plot_sheet.get_global_rect()), "fiche Améliorations dans l'écran avec une note longue")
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
	var staff: NightWindow = game._panel.window
	check_width(staff.left, staff._left_scroll.get_global_rect())
	check_width(staff.side, staff._side_scroll.get_global_rect())
	check_width(staff.foot, staff._panel.get_global_rect())
	var train := button_named(staff.foot, "Former")
	if train:
		await click(train)
		check(game._emp_panel.is_training_open(), "action Former accessible depuis la fiche étroite")
	else:
		check(false, "action Former présente")
	print("EW-015 / EW-018 ", root.size, " · ", failures.size(), " échec(s)")
	quit(1 if not failures.is_empty() else 0)
