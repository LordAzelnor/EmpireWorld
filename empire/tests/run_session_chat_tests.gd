extends "res://empire/tests/gameplay_ui_test.gd"
## EW-071 · onglets réels, autorité de jeu locale et transport de messagerie isolé.
## --viewport 740x360 [--capture-dir DOSSIER]

var game: Node
var dock: ChatDock
var authority: LocalAuthority
var reference := Rect2()
var opened := Rect2()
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
	if dock._open and not opened.has_area():
		opened = rect
	var expected := opened if dock._open else reference
	check(rect.position.distance_to(expected.position) <= 1 and rect.end.distance_to(expected.end) <= 1,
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
	var panel := _physical(dock._drawer)
	var tab := _physical(dock._tab)
	if label == "filtre":
		var pf: ParcelFilter = game._hud.parcel_filter()
		check(not pf.is_open() or (not _physical(pf._panel).intersects(tab) and not _physical(pf._panel).intersects(panel)), "filtre puis tchat sans recouvrement actif")
	measured[label + "-ouvert"] = [tab.position.x, tab.position.y, tab.size.x, tab.size.y]
	check(absf(panel.position.x) <= 1 and absf(tab.position.x - panel.end.x) <= 1, label + " · fermeture dégagée")
	check(UiTheme.safe_rect(dock.size).grow(2).encloses(dock._content.get_global_rect()), label + " · contenu dans la zone sûre")
	if photo:
		await _capture(label + "-ouvert")
	if label == "parametres":
		for down in [true, false]:
			var key := InputEventKey.new()
			key.keycode = KEY_ESCAPE
			key.pressed = down
			root.push_input(key)
	elif (measured.size() / 2) % 2:
		game._go_back()
	else:
		await press(dock._tab)
	await settle()
	check(not dock._open and context == _context(), label + " · fermeture sans modifier la vue")
	_measure(label + " · après fermeture")


func _joint(label: String) -> void:
	var tab := _physical(dock._tab)
	var panel := _physical(dock._drawer)
	var visual: float = tab.position.x - dock._tab.get_theme_stylebox("normal").expand_margin_left * root.get_final_transform().get_scale().x
	check(absf(visual - panel.end.x) <= 1, label + " · jonction du fond")
	check(absf(panel.position.x - (dock._slide - 1) * panel.size.x) <= 1, label + " · course du tiroir")
	check(absf(visual - panel.size.x * dock._slide) <= 1, label + " · course de la languette")
	check(dock._drawer.visible == (dock._open or dock._slide > 0) and dock._drawer.visible == dock._shield.visible, label + " · protection pendant la transition")
	print("Course ", label, " p=", snappedf(dock._slide, 0.001), " · tiroir ", panel, " · languette ", visual)


func _pause_slide() -> void:
	dock._tween.pause()


func _motion(channel: String) -> void:
	# Avancer le vrai Tween de façon reproductible, même sous capture à faible cadence.
	root.get_node("GameSettings").values.reduced_motion = false
	dock._tab.pressed.connect(_pause_slide)
	var thread := dock._global if channel == "general" else dock._thread
	var prefix := "course-" + channel + "-"
	_joint(prefix + "1-ferme")
	await _capture(prefix + "1-ferme")
	await press(dock._tab)
	dock._tween.custom_step(0.18 * (1.0 - sqrt(0.5)))
	await settle()
	var width := _physical(dock._drawer).size.x
	var text_width := _physical(thread._rows).size.x
	check(absf(dock._slide - 0.5) < 0.01, "ouverture à mi-course")
	_joint(prefix + "2-aller")
	await _capture(prefix + "2-aller")
	var position := _physical(dock._tab)
	var old := dock._tween
	await press(dock._tab)
	check(not old.is_valid() and not dock._open and position.is_equal_approx(_physical(dock._tab)), "inversion immédiate, sans saut")
	dock._tween.custom_step(0.02)
	_joint("inversion")
	check(dock._slide < 0.5 and dock._slide > 0, "course inversée")
	position = _physical(dock._tab)
	await press(dock._tab)
	check(dock._open and position.is_equal_approx(_physical(dock._tab)), "seconde inversion sans saut")
	dock._tween.custom_step(0.18)
	await settle()
	_joint(prefix + "3-ouvert")
	check(dock._tab.accessibility_name.begins_with("Fermer le tchat") and thread.is_visible_in_tree(), "fermeture accessible dans le canal")
	await _capture(prefix + "3-ouvert")
	await press(dock._tab)
	dock._tween.custom_step(0.18 * (1.0 - sqrt(0.5)))
	await settle()
	_joint(prefix + "4-retour")
	check(absf(text_width - _physical(thread._rows).size.x) <= 1, "largeur des lignes constante pendant le glissement")
	check(absf(dock._slide - 0.5) < 0.01 and absf(_physical(dock._drawer).size.x - width) <= 1, "fermeture à mi-course à largeur constante")
	await _capture(prefix + "4-retour")
	dock._tween.custom_step(0.18)
	_joint(prefix + "5-ferme")
	await _capture(prefix + "5-ferme")
	dock._tab.pressed.disconnect(_pause_slide)
	# Cette fois le Tween est actif lors de l'appui et pourrait éloigner la cible.
	dock._toggle(true)
	dock._tween.custom_step(0.055)
	var contact := InputEventMouseButton.new()
	contact.button_index = MOUSE_BUTTON_LEFT
	contact.position = _physical(dock._tab).get_center()
	contact.global_position = contact.position
	contact.pressed = true
	position = _physical(dock._tab)
	root.push_input(contact)
	await settle()
	check(position.is_equal_approx(_physical(dock._tab)), "la languette ne se dérobe pas sous le doigt")
	contact.pressed = false
	root.push_input(contact)
	check(not dock._open and dock._shield.visible, "inversion réelle au relâchement")
	await create_timer(0.25).timeout
	check(not dock._drawer.visible and not dock._shield.visible, "fermeture animée complète")
	root.get_node("GameSettings").values.reduced_motion = true
	await press(dock._tab)
	game.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not dock._open and not dock._shield.visible, "Retour Android simulé, animations réduites")


func _measure_text(thread: ChatThread) -> void:
	var sample := "@Camille Je cherche 120 unités de blé pour ma boulangerie. Peux-tu me les livrer avant ce soir ? Nous avons deux contrats à honorer avant la prochaine récolte."
	var batch := []
	for i in 3:
		batch.append({"id":100 + i, "author_id":12, "author_username":"Négoce", "recipient_id":null,
			"body":[sample, "D’accord !", "Deux lignes\nhttps://exemple.fr/" + "a".repeat(90)][i],
			"time_ms":1767200000000 + i * 1000, "is_own":false, "read_at":null})
	await thread._merge(batch, false)
	await settle()
	var body: RichTextLabel = thread._messages[100].find_children("*", "RichTextLabel", true, false)[0]
	check(body.get_theme_font_size("normal_font_size") == 14 and body.get_parsed_text() == sample, "corps et police conservés")
	check(body.text.contains("[b][color="), "mention mise en évidence")
	for id in [100, 101, 102]:
		var group: ChatThread.MessageRow = thread._messages[id]
		var text: RichTextLabel = group.find_children("*", "RichTextLabel", true, false)[0]
		var menu: Button = group.find_children("*", "Button", true, false).back()
		check(menu.is_visible_in_tree() and menu.get_global_rect().end.y <= text.global_position.y + 1, "actions accessibles en en-tête")
		check(absf(_physical(text).size.x - _physical(body).size.x) <= 1, "aucune colonne résiduelle")
		check(text.get_parsed_text() == batch[id - 100].body and text.size.y >= text.get_content_height() - 1, "texte intégral et lien replié")
	check(thread._scroll.get_h_scroll_bar().visible == false, "aucun défilement horizontal")
	var width := _physical(body).size.x
	var available := _physical(thread._rows).size.x
	check(width >= available * 0.9 and available <= _physical(thread._scroll).size.x + 1, "texte sur au moins 90 % de la zone défilable")
	print("Texte ", root.size, " ", thread.channel, " · ", width, "/", available, " px · ", body.get_line_count(), " lignes · hauteur ", body.get_content_height(), " · police ", body.get_theme_font_size("normal_font_size"))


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
	await _measure_text(general)
	var row: ChatThread.MessageRow = general._messages[100]
	row.heading.get_child(0).text = "LaCompagnieDesNégociantsDuGrandNord"
	general._scroll.scroll_vertical = 0
	await settle()
	check(_physical(row).size.x <= _physical(general._scroll).size.x + 1 and _physical(row).encloses(_physical(row.heading)), "pseudo long contenu dans l’en-tête")
	general._edit.text = "À demain !"
	general._edit.text_changed.emit(general._edit.text)
	if UiTheme.phone_layout():
		var keyboard := UiTheme.available_rect(dock.size)
		keyboard.size.y = UiNight.pixel() * 210
		dock._layout(keyboard)
		await settle()
		check(keyboard.encloses(general._edit.get_global_rect()) and keyboard.encloses(general._send.get_global_rect()), "saisie au-dessus du clavier simulé")
		check(keyboard.grow(1).encloses(dock._tab.get_global_rect()), "bouton de fermeture au-dessus du clavier simulé")
		check(absf(_physical(dock._tab).position.x - opened.position.x) <= 1, "clavier · jonction stable")
		var last: RichTextLabel = general._messages[102].find_children("*", "RichTextLabel", true, false)[0]
		var clip := _physical(general._scroll)
		check(_physical(last).end.y <= clip.end.y + 1 and _physical(last).end.y >= clip.position.y + 39, "fin du texte et deux dernières lignes lisibles · general")
		await _capture("clavier-general")
		dock._layout(UiTheme.available_rect(dock.size))
	await press(dock._tab)
	await _motion("general")
	await press(dock._tab)
	dock.open_thread(42, "Atelier")
	await settle()
	var dm := dock._thread
	await _measure_text(dm)
	if UiTheme.phone_layout():
		var keyboard := UiTheme.available_rect(dock.size)
		keyboard.size.y = UiNight.pixel() * 210
		dock._layout(keyboard)
		await settle()
		check(keyboard.encloses(dm._edit.get_global_rect()) and keyboard.encloses(dm._send.get_global_rect()), "MP au-dessus du clavier simulé")
		check(keyboard.grow(1).encloses(dock._tab.get_global_rect()), "fermeture du MP au-dessus du clavier")
		var last: RichTextLabel = dm._messages[102].find_children("*", "RichTextLabel", true, false)[0]
		var clip := _physical(dm._scroll)
		check(_physical(last).end.y <= clip.end.y + 1 and _physical(last).end.y >= clip.position.y + 39, "fin du texte et deux dernières lignes lisibles · prive")
		await _capture("clavier-prive")
		dock._layout(UiTheme.available_rect(dock.size))
	dm._scroll.scroll_vertical = 0
	dm._edit.text = "Stock réservé"
	dm._edit.text_changed.emit(dm._edit.text)
	game._go_back()
	check(not dock._open, "Retour ferme aussi le canal privé")
	await _motion("prive")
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
	var pf: ParcelFilter = game._hud.parcel_filter()
	pf._toggle("state", "owned")
	var choices := pf.hidden()
	var center: Vector2 = game._map._view
	await _view("filtre")
	check(pf.is_open() and pf.hidden() == choices, "filtre restauré après le tchat")
	pf.close()
	await press(dock._tab)
	await press(pf._button)
	check(pf.is_open() and not (dock._open and dock._crosses_filter()), "ouvrir le filtre depuis le tchat sans recouvrement actif")
	await press(pf._button)
	check(dock._open and not pf.is_open() and pf.hidden() == choices, "tchat restauré et critères conservés")
	await press(dock._tab)
	check(not pf.is_open() and not dock._open and game._map._view.is_equal_approx(center), "ni réouverture ni dérive de carte")
	pf.show_all()
	game._hud.close_filter()
	await settle()
	var land: Dictionary = game._parcels_by_id[pid]
	game._map.focus_parcel_by_id(pid)
	game._show_plot_sheet(land)
	await settle()
	var marker := Vector2(root.size) * 0.5
	check(not _physical(game._hud._card).intersects(Rect2(marker - Vector2(17, 0), Vector2(34, 34))), "fiche réelle hors du marqueur À toi")
	await _capture("fiche-centree")
	game._hud.hide_card()
	game._hud.show_parcel(pid, land.name, game._plot_sheet(authority.state, land), false)
	await _view("fiche-carte", true)
	for part: Control in [game._hud._back_button, game._hud._server_chip, game._hud.parcel_filter()._continent_row, game._hud.parcel_filter()._button]:
		check(not _physical(part).intersects(_physical(game._hud._card)), "fiche à gauche hors de " + part.name)
	check(not _physical(game._map._mini).intersects(_physical(game._map._legend)), "mini-carte et légende distinctes")
	check(not _physical(game._map._mini).intersects(_physical(game._hud._card)), "fiche à gauche hors de la mini-carte")
	game._hud.hide_card()
	game._hud.show_parcel(pid, land.name, game._plot_sheet(authority.state, land), true)
	await settle()
	for part: Control in [game._hud.parcel_filter()._continent_row, game._hud.parcel_filter()._button]:
		check(not _physical(part).intersects(_physical(game._hud._card)), "fiche à droite hors de " + part.name)
	await _capture("fiche-droite")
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
	check(not game._hud.parcel_filter()._button.is_visible_in_tree(), "aucun filtre dans le bourg")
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
	print("EW-071 tchat ", root.size, " · ", measured.size() / 2, " vues · ", samples, " mesures · ", errors, " échec(s)")
	quit(1 if errors else 0)
