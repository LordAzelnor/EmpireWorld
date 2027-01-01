extends "res://empire/tests/gameplay_ui_test.gd"
## EW-071 · onglets réels, autorité de jeu locale et transport de messagerie isolé.
## --viewport 740x360 [--capture-dir DOSSIER]

var game: Node
var dock: ChatDock
var authority: LocalAuthority
var reference := Rect2()
var measured: Dictionary = {}
var samples := 0


func _initialize() -> void:
	run.call_deferred()


func _command(kind: String, data: Dictionary) -> void:
	var result := authority.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " · " + result.reason_code)


func _capture(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await snap(name)


func _context() -> Array:
	var plot: ParcelView = game._parcel_view
	var section := plot.section if is_instance_valid(plot) else ""
	return [game._panel, game._market_panel, game._stocks, game._info_panel, game._emp_panel, game._popup(),
		game._parcel_view, section, game._activity_slot, game._map.continent, game._hud.is_card_open(),
		game._hud.filter_open(), game._search.is_open()]


func _physical(c: Control) -> Rect2:
	return root.get_final_transform() * c.get_global_rect()


func _measure(label: String) -> void:
	var rect := _physical(dock._tab)
	check(dock._tab.is_visible_in_tree() and not dock._tab.disabled, label + " · accès actif")
	check(get_nodes_in_group(ChatDock.GROUP).size() == 1, label + " · point d'entrée unique")
	check(rect.position.distance_to(reference.position) <= 1 and rect.end.distance_to(reference.end) <= 1,
		label + " · position stable " + str(rect))
	samples += 1


func _view(label: String, photo := false) -> void:
	await settle()
	_measure(label)
	check(not dock._open, label + " · fermé initialement")
	var rect := _physical(dock._tab)
	measured[label] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	print("Rectangle ", label, " ", rect)
	var context := _context()
	for shade: ModalBackdrop in get_nodes_in_group(&"modal_backdrops"):
		if shade.is_visible_in_tree() and is_instance_valid(shade.panel):
			check(not rect.intersects(_physical(shade.panel)), label + " · fenêtre dégagée")
			check(_physical(shade.panel).end.x <= root.size.x + 1, label + " · fenêtre dans l'écran")
	for control: Control in [game._hud._top_bar, game._hud._nav_row, game._hud._card, game._hud._back_button, game._hud._server_chip, game._hud.parcel_filter()._button]:
		if control.is_visible_in_tree():
			check(not rect.intersects(_physical(control)), label + " · hors de " + control.name)
	if photo:
		await _capture(label)
	await press(dock._tab)
	check(dock._open and dock._drawer.is_visible_in_tree(), label + " · ouverture au toucher")
	_measure(label + " · ouvert")
	check(not rect.intersects(_physical(dock._drawer)), label + " · fermeture dégagée")
	check(UiTheme.safe_rect(dock.size).grow(2).encloses(dock._drawer.get_global_rect()), label + " · tiroir dans la zone sûre")
	if photo:
		await _capture(label + "-ouvert")
	if label == "parametres":
		for down in [true, false]:
			var key := InputEventKey.new()
			key.keycode = KEY_ESCAPE
			key.pressed = down
			root.push_input(key)
	elif measured.size() % 2:
		game._go_back()
	else:
		await press(dock._tab)
	await settle()
	check(not dock._open and context == _context(), label + " · fermeture sans modifier la vue")
	_measure(label + " · après fermeture")


func _messages() -> void:
	dock._unread_total = 2
	dock._update_tab()
	check(dock._global_dot.visible, "non-lus privés")
	_measure("messages privés")
	dock._unread_total = 0
	dock._global_last = 8
	dock._update_tab()
	check(dock._global_dot.visible, "non-lus du monde")
	dock._set_mentioned(true)
	check(dock._mention_badge.visible and not dock._global_dot.visible, "mention prioritaire")
	_measure("mention")
	await _capture("mention")
	dock._set_mentioned(false)
	await press(dock._tab)
	check(not dock._global_dot.visible, "lecture du canal")
	var general := dock._global
	general._edit.text = "À demain !"
	general._edit.text_changed.emit(general._edit.text)
	if UiTheme.phone_layout():
		var keyboard := UiTheme.available_rect(dock.size)
		keyboard.size.y = UiNight.pixel() * 210
		dock._layout(keyboard)
		await settle()
		check(keyboard.encloses(general._edit.get_global_rect()) and keyboard.encloses(general._send.get_global_rect()), "saisie au-dessus du clavier simulé")
		_measure("clavier")
		dock._layout(UiTheme.available_rect(dock.size))
	dock.open_thread(42, "Atelier")
	await settle()
	var dm := dock._thread
	if UiTheme.phone_layout():
		var keyboard := UiTheme.available_rect(dock.size)
		keyboard.size.y = UiNight.pixel() * 210
		dock._layout(keyboard)
		await settle()
		check(keyboard.encloses(dm._edit.get_global_rect()) and keyboard.encloses(dm._send.get_global_rect()), "MP au-dessus du clavier simulé")
		dock._layout(UiTheme.available_rect(dock.size))
	dm._edit.text = "Stock réservé"
	dm._edit.text_changed.emit(dm._edit.text)
	game._go_back()
	check(not dock._open, "Retour ferme aussi le canal privé")
	await press(dock._tab)
	check(dock._thread == dm and dm._edit.text == "Stock réservé" and dock._page == "private", "conversation et brouillon conservés")
	dock._show_page("general")
	check(dock._global == general and general._edit.text == "À demain !", "canal général conservé")
	general._edit.clear()
	await press(dock._tab)
	check(not dock._open, "fermeture du tiroir")


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var dims := args[args.find("--viewport") + 1].split("x") if args.has("--viewport") else PackedStringArray(["844","390"])
	root.borderless = true
	root.size = Vector2i(int(dims[0]), int(dims[1]))
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	UiTheme.preview_phone = not OS.has_feature("mobile") and root.size.x < 1100
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	authority = auth.current
	authority.save_path = ""
	_command("ResetGame", {})
	_command("FoundSociety", {"name":"Camille","family":"agriculture"})
	authority.state.society.level = 30
	authority.state.society.cash = 300000000
	var pid := 570
	_command("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":authority._rs.purchase_price(authority._parcels[pid],0)})
	authority.state.plot_state(pid).level = 7
	_command("BuildBuilding", {"parcel_id":pid,"building_id":"field_wheat","slot":0})
	game._refresh_all()
	dock = game._chat
	check(not dock._tab.is_visible_in_tree(), "aucun accès en solo")
	preload("res://empire/tests/session_chat_fixture.gd").attach(dock)
	dock._layout_in = 0.0
	await settle()
	reference = _physical(dock._tab)
	if OS.has_feature("mobile"):
		# Sur appareil, une encoche ou une marge système peut déplacer le bord utilisable.
		var screen := Vector2(root.size)
		var safe := UiTheme.safe_rect(screen)
		var target := ChatDock.TARGET * UiTheme.pixel_ratio()
		var mid := safe.get_center().y
		var row := UiTheme.row_area(screen, safe, mid - target.y / 2, mid + target.y / 2)
		check(absf(reference.position.x - row.position.x) <= 1 and absf(reference.get_center().y - mid) <= 1, "bord gauche utilisable et centre vertical")
		check(reference.size.distance_to(target) <= 1, "cible de 72 × 50 unités logiques")
		for hole: Rect2 in UiTheme.window_cutouts():
			check(not reference.intersects(hole.grow(ceilf(4 * UiTheme.pixel_ratio()))), "aucune intersection avec la caméra")
		print("Zone sûre ", safe, " · découpes ", UiTheme.window_cutouts())
	else:
		check(reference.position.x == 0 and absf(reference.get_center().y - root.size.y * 0.5) <= 1, "bord gauche au centre vertical")
		check(reference.size.distance_to(ChatDock.TARGET) <= 1, "cible de 72 × 50")
	check(not _physical(game._hud._server_chip).intersects(_physical(game._hud.parcel_filter()._button)), "globe · serveur et filtre distincts")
	await _view("globe", true)
	await _messages()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.position = Vector2(root.size) * 0.5
	wheel.pressed = true
	root.push_input(wheel)
	await settle()
	_measure("zoom")
	game._map.show_continent(str(game._parcels_by_id[pid].continent))
	await _view("continent", true)
	game._hud.parcel_filter()._button.pressed.emit()
	check(game._hud.filter_open(), "filtre ouvert")
	await _view("filtre")
	game._hud.close_filter()
	await settle()
	var land: Dictionary = game._parcels_by_id[pid]
	game._hud.show_parcel(pid, land.name, game._plot_sheet(authority.state, land), false)
	await _view("fiche-carte", true)
	for part: Control in [game._hud._back_button, game._hud._server_chip, game._hud.parcel_filter()._continent_row, game._hud.parcel_filter()._button]:
		check(not _physical(part).intersects(_physical(game._hud._card)), "fiche à gauche hors de " + part.name)
	check(not _physical(game._map._mini).intersects(_physical(game._map._legend)), "mini-carte et légende distinctes")
	game._hud.hide_card()
	game._map.go_home()
	await settle()
	for id: String in ["companies", "employees", "stocks", "market", "auctions", "contracts", "finance", "ranking", "shop", "profile", "settings"]:
		if id in ["auctions", "contracts"]:
			game._open_market(id)
		else:
			game._on_nav_pressed(id)
		await settle()
		var label: String = {"ranking":"social","shop":"boutique","profile":"profil","settings":"parametres","companies":"parcelles","market":"marche","employees":"employes","auctions":"encheres","contracts":"contrats"}.get(id, id)
		check(get_nodes_in_group(NightWindow.GROUP).any(func(w: Control) -> bool: return w.is_visible_in_tree()), "fenêtre active · " + id)
		await _view(label, id in ["market", "settings"])
		game._close_all_screens()
		await settle()
	game._open_parcel_view(pid)
	await _view("bourg", true)
	var view: ParcelView = game._parcel_view
	await press(view._town.banner("activity:0"))
	check(view.section == "building_card", "ouverture de la fiche du bâtiment")
	await _view("batiment", true)
	view.set_section("production")
	check(view.screen_visible(), "accès à la gestion")
	await _view("production", true)
	view.set_section("team")
	await _view("equipe")
	view.set_section("")
	await settle()
	await press(view._town.banner("activity:1"))
	check(view.section == "build", "catalogue ouvert")
	await _view("catalogue", true)
	game._open_form("Confirmation", "Action définitive", func(dialog: NightDialog) -> void:
		dialog.add_action("Annuler", "neutral", game._close_info))
	await settle()
	check(dock._tab.is_visible_in_tree() and dock._tab.disabled, "languette désactivée pendant une confirmation")
	var dialog: NightDialog = game._info_panel.dialog
	check(dialog._shade._layer() > dock.get_canvas_layer_node().layer, "confirmation devant le tchat")
	check(not _physical(dialog._panel).intersects(reference), "commandes du devis dégagées")
	await press(dock._tab)
	check(not dock._open and is_instance_valid(dialog) and dialog.is_visible_in_tree(), "aucun contournement de la confirmation")
	game._go_back()
	await settle()
	check(view.section == "build" and not dock._tab.disabled, "retour au catalogue après annulation")
	game._close_all_screens()
	var other := 571
	authority.state.world_owners[other] = {"holding": 2, "name":"Comptoir du Sud", "display":authority.state.public_plots()[pid]}
	game._open_parcel_view(other)
	# Les terrains publics ne sont pas sérialisés par la sauvegarde solo.
	game._parcel_view.refresh(game._parcel_view_info(authority.state, other))
	check(game._parcel_view._info.foreign_owner, "visite publique")
	await _view("visite")
	await press(dock._tab)
	var history := []
	for i in 30:
		history.append({"id":200 + i, "author_id":2 + i % 2, "author_username":"Recette", "body":"Message " + str(i),
			"recipient_id":null, "time_ms":1767200000000 + 1000 * i, "is_own":false})
	await dock._global._merge(history, false)
	await settle()
	dock._global._scroll.scroll_vertical = 65
	await press(dock._tab)
	await press(dock._tab)
	check(dock._global._scroll.scroll_vertical == 65, "position de lecture conservée")
	_measure("historique")
	await press(dock._tab)
	dock.remote.status = "reconnecting"
	dock._display_status("reconnecting")
	check(dock._tab.disabled and dock._tab.is_visible_in_tree(), "reconnexion · languette visible et inactive")
	await press(dock._tab)
	check(not dock._open, "aucune ouverture pendant la reconnexion")
	dock.remote.status = "offline"
	dock._display_status("offline")
	check(not dock._tab.is_visible_in_tree(), "hors connexion")
	if output != "":
		var file := FileAccess.open(output.path_join("mesures.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"resolution":[root.size.x, root.size.y], "rectangles":measured, "mesures":samples, "echecs":errors}, "  "))
		file.close()
	print("EW-071 tchat ", root.size, " · ", measured.size(), " vues · ", samples, " mesures · ", errors, " échec(s)")
	quit(1 if errors else 0)
