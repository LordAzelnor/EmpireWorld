extends "res://empire/tests/gameplay_ui_test.gd"
## EW-043 · fenêtre Paramètres : onglets Général / Compte, soldes réels, sélecteur de taille, interrupteurs, réglages « Bientôt »,
## actions du compte, confirmation « Nouvelle partie », Échap / retour système, mise en page.
##   godot --headless --path . --script res://empire/tests/run_settings_tests.gd -- --1280x720 | --1920x1080 | --667x320 | --844x390 | --915x412 [--phone]
## --phone active l'aperçu téléphone (UiTheme.preview_phone). Les tailles ≤ 915 px de large doivent être lancées avec --phone.
## Avec rendu graphique, --captures DOSSIER enregistre les vues testées.

var changes: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--captures" in args and args.find("--captures") + 1 < args.size():
		output = args[args.find("--captures") + 1]
	var sizes := {"--1280x720": Vector2i(1280, 720), "--1920x1080": Vector2i(1920, 1080), "--667x320": Vector2i(667, 320), "--844x390": Vector2i(844, 390), "--915x412": Vector2i(915, 412)}
	var size := Vector2i(1280, 720)
	for key: String in sizes:
		if key in args:
			size = sizes[key]
	if DisplayServer.get_name() == "headless":
		root.size = size
	if "--phone" in args:
		UiTheme.preview_phone = true
	var bus := root.get_node("Authority")
	bus.online_default = false
	var settings := root.get_node("GameSettings")
	var saved: Dictionary = settings.values.duplicate()
	settings.values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	for frame in 1800:
		if game.is_ready:
			break
		await process_frame
	if not game.is_ready:
		check(false, "chargement du jeu")
		quit(1)
		return
	var auth: LocalAuthority = bus.current
	auth.save_path = ""
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name": "Recette", "family": "agriculture"}))
	game._refresh_all()
	await settle()
	await _scenarios(game, root.size)
	# l'état d'origine des réglages est rétabli (le fichier de l'utilisateur n'est pas laissé modifié)
	for key: String in saved:
		if settings.values.get(key) != saved[key]:
			settings.set_value(key, saved[key])
	settings.apply_ui_scale(root)
	print("EW043 paramètres ", root.size, " phone=", UiTheme.phone_layout(), " · ", errors, " échec(s)")
	quit(1 if errors else 0)


func _tap(control: Control) -> void:
	var point := control.get_global_transform_with_canvas() * (control.size * 0.5)
	var screen := root.get_final_transform() * point
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.position = screen
		mouse.global_position = screen
		root.push_input(mouse)
	await settle()


func _tap_at(screen: Vector2) -> void:
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.position = screen
		mouse.global_position = screen
		root.push_input(mouse)
	await settle()


func _escape() -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.physical_keycode = KEY_ESCAPE
		key.pressed = down
		root.push_input(key)
	await settle()


func _texts(node: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for label: Label in node.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			out.append(label.text)
	return out


func _screen_rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _inside(inner: Control, outer: Control, label: String) -> void:
	check(_screen_rect(outer).grow(1.5).encloses(_screen_rect(inner)), label + " : dans la fenêtre")


func _panel(game: Node) -> SettingsPanel:
	return game._info_panel as SettingsPanel if game._info_panel is SettingsPanel else null


func _open(game: Node) -> SettingsPanel:
	game.call("_open_settings")
	await settle()
	await settle()
	var panel := _panel(game)
	check(panel != null and is_instance_valid(panel), "la roue dentée ouvre les paramètres")
	if panel != null:
		changes.clear()
		panel.setting_changed.connect(func(key: String, value: Variant) -> void: changes.append([key, value]))
	return panel


func _close(game: Node) -> void:
	var panel := _panel(game)
	if panel != null:
		await _tap(panel.window.close_button)
	await settle()


func _scenarios(game: Node, view: Vector2i) -> void:
	var tag := "[%dx%d] " % [view.x, view.y]
	var gs := root.get_node("GameSettings")
	var state: GameState = game._state()
	var phone := UiTheme.phone_layout()
	var soon_before := {}
	for key: String in ["notifications", "language"]:
		soon_before[key] = gs.get_value(key)

	# 1. Ouverture : onglet Général, en-tête complet, soldes réels, repère du tutoriel.
	gs.set_value("ui_scale", 0.0)
	gs.set_value("reduced_motion", false)
	gs.set_value("show_tutorial", false)
	game._refresh_all()
	check(not _texts(game._hud).has(AppVersion.label()), tag + "version retirée du HUD")
	var panel := await _open(game)
	check(panel.page() == "general", tag + "ouvre sur Général")
	var window: Control = panel.window._panel
	check(window.find_child("Close", true, false).get_meta("tut") == "modal_close", tag + "repère du tutoriel modal_close conservé")
	check(panel.window._shade.mouse_filter != Control.MOUSE_FILTER_IGNORE and window.mouse_filter == Control.MOUSE_FILTER_STOP, tag + "la carte derrière est bloquée")
	var win_rect := _screen_rect(window)
	# EW-069 : la fenêtre tient entre les deux barres sur PC et prend l'écran utile sur téléphone ; les soldes sont dans la barre
	# du haut, et dans l'onglet Compte.
	var bars := panel.window.bar_limits()
	if phone:
		var avail := UiTheme.available_rect(panel.window.size)
		check(avail.grow(1.0).encloses(win_rect) and win_rect.size.x >= avail.size.x * 0.9 and win_rect.size.y >= avail.size.y * 0.9, tag + "téléphone : presque tout l'écran, dans la zone sûre")
	else:
		check(win_rect.position.y >= bars.x and win_rect.end.y <= bars.y and win_rect.size.y >= (bars.y - bars.x) * 0.9, tag + "PC : entre les deux barres")
		check(absf(win_rect.get_center().x - panel.window.size.x * 0.5) < 2.0, tag + "PC : centrée")
	var tab_general := panel.window.tab_button("general")
	var tab_account := panel.window.tab_button("account")
	var tabs_center := (_screen_rect(tab_general).position.x + _screen_rect(tab_account).end.x) * 0.5
	check(absf(tabs_center - win_rect.get_center().x) < win_rect.size.x * 0.05, tag + "onglets centrés")
	for part: Control in [tab_general, tab_account, window.find_child("Close", true, false)]:
		_inside(part, window, tag + "en-tête")
	if phone:
		check(_screen_rect(window.find_child("Close", true, false)).size.y >= 43.0 * (view.y / float(UiTheme.window_size().y)) - 0.5, tag + "croix tactile ≥ 44")
	var version := window.find_child("Version", true, false) as Label
	check(version != null and version.text == AppVersion.label() and version.is_visible_in_tree(), tag + "version du client dans Général en solo")
	if version != null:
		_inside(version, window, tag + "version lisible")
		check(_screen_rect(version).position.y >= _screen_rect(window.find_child("Hints", true, false)).end.y, tag + "version sous les raccourcis")
	await snap("general-" + _size_tag(view))

	# 2. Général : le contenu vient du schéma ; les réglages absents sont sous « Bientôt », inactifs.
	for key: String in ["ui_scale", "reduced_motion", "show_tutorial", "music", "sound"]:
		check(window.find_child("Setting_" + key, true, false) != null, tag + "ligne " + key)
	check(window.find_child("Setting_language", true, false) == null and window.find_child("Soon_language", true, false) == null, tag + "aucun réglage Langue tant que le jeu n’est qu’en français")
	for key: String in ["notifications"]:
		check(window.find_child("Soon_" + key, true, false) != null and window.find_child("Switch_" + key, true, false) == null and window.find_child("Choice_" + key, true, false) == null, tag + "« Bientôt » : " + key + " grisé et sans commande")
	var shown := " ".join(_texts(window))
	check(shown.contains("Bientôt") and shown.contains("Raccourcis" if not phone else "Commandes tactiles"), tag + "titres « Bientôt » et raccourcis")
	check(not (phone and shown.contains("Échap")) and (phone or shown.contains("Échap")), tag + "raccourcis clavier sur PC, commandes tactiles sur téléphone")
	for scroll: ScrollContainer in [panel.window._left_scroll, panel.window._side_scroll]:
		check(not scroll.get_h_scroll_bar().visible, tag + "aucun défilement horizontal")
		check((scroll.get_child(0) as Control).size.x <= scroll.size.x + 1.0, tag + "contenu à la largeur de la fenêtre")
	for key: String in ["ui_scale", "reduced_motion", "show_tutorial", "music", "sound"]:
		var row: Control = window.find_child("Setting_" + key, true, false)
		_inside(row, window, tag + "ligne " + key)
		if phone:
			check(_screen_rect(row).size.y >= 43.0 * (view.y / float(UiTheme.window_size().y)) - 0.5, tag + "ligne tactile ≥ 44 : " + key)

	# 3. Sélecteur exclusif Auto / Normale / Réduite.
	var picked := func() -> Array:
		return range(3).filter(func(i: int) -> bool: return bool(panel._segments["ui_scale"].button_at(i).get_meta("on", false)))
	check(picked.call() == [0], tag + "Auto sélectionné par défaut")
	await _tap(panel._segments["ui_scale"].button_at(1))
	panel = _panel(game)
	window = panel.window._panel
	check(changes.size() == 1 and changes[0] == ["ui_scale", 1.0] and is_equal_approx(float(gs.get_value("ui_scale")), 1.0), tag + "Normale : une seule émission, valeur enregistrée")
	check(picked.call() == [1], tag + "sélection exclusive : Normale")
	await _tap(panel._segments["ui_scale"].button_at(1))
	check(changes.size() == 1, tag + "re-choisir la valeur active n'émet rien")
	await _tap(panel._segments["ui_scale"].button_at(2))
	panel = _panel(game)
	window = panel.window._panel
	check(changes.size() == 2 and is_equal_approx(float(gs.get_value("ui_scale")), 0.85) and is_equal_approx(root.content_scale_factor, 0.85), tag + "Réduite : appliquée tout de suite à l'échelle de la fenêtre")
	check(panel.page() == "general" and window.find_child("Setting_ui_scale", true, false) != null and _screen_rect(window).size.x > 100.0, tag + "fenêtre intacte après le changement d'échelle")
	check(_texts(window).count(AppVersion.label()) == 1, tag + "version unique après changement d'échelle")
	var detail := window.find_child("Setting_ui_scale", true, false).find_child("Detail", true, false) as Label
	check(detail != null and detail.text == "Affichage compact", tag + "texte d'aide de la taille réduite")
	await _tap(panel._segments["ui_scale"].button_at(0))
	panel = _panel(game)
	window = panel.window._panel
	check(is_equal_approx(float(gs.get_value("ui_scale")), 0.0) and is_equal_approx(root.content_scale_factor, 1.0), tag + "Auto : retour à l'échelle d'origine")

	# 4. Interrupteurs : toute la ligne s'active, une émission, valeur effective, progression du tutoriel intacte.
	var step_before := int(gs.get_value("tutorial_step"))
	changes.clear()
	await _tap(window.find_child("Switch_reduced_motion", true, false))
	check(changes.size() == 1 and changes[0] == ["reduced_motion", true] and bool(gs.get_value("reduced_motion")), tag + "Réduire les animations : activé, une émission")
	check(panel._switches["reduced_motion"].on, tag + "interrupteur affiché activé")
	await _tap(window.find_child("Switch_reduced_motion", true, false))
	check(changes.size() == 2 and changes[1] == ["reduced_motion", false] and not bool(gs.get_value("reduced_motion")), tag + "Réduire les animations : désactivé")
	await _tap(window.find_child("Switch_show_tutorial", true, false))
	check(changes.back() == ["show_tutorial", true] and bool(gs.get_value("show_tutorial")), tag + "Aide de jeu activée")
	await _tap(window.find_child("Switch_show_tutorial", true, false))
	check(not bool(gs.get_value("show_tutorial")) and int(gs.get_value("tutorial_step")) == step_before, tag + "Aide de jeu coupée sans toucher à la progression du tutoriel")
	for key: String in ["music", "sound"]:
		var before := bool(gs.get_value(key))
		await _tap(window.find_child("Switch_" + key, true, false))
		check(changes.back() == [key, not before] and bool(gs.get_value(key)) != before, tag + "interrupteur " + key)
		await _tap(window.find_child("Switch_" + key, true, false))
		check(bool(gs.get_value(key)) == before, tag + "interrupteur " + key + " remis")
	for pair: Array in changes:
		check(pair[0] in ["reduced_motion", "show_tutorial", "music", "sound"], tag + "aucun réglage indisponible modifié")
	for key: String in ["notifications", "language"]:
		check(gs.get_value(key) == soon_before[key], tag + "« Bientôt » non modifié : " + key)
	# clavier : un interrupteur et un choix répondent à Entrée / Espace
	var hit := window.find_child("Switch_reduced_motion", true, false) as Button
	hit.grab_focus()
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.physical_keycode = KEY_ENTER
	enter.pressed = true
	root.push_input(enter)
	enter = enter.duplicate()
	enter.pressed = false
	root.push_input(enter)
	await settle()
	check(bool(gs.get_value("reduced_motion")), tag + "interrupteur au clavier (Entrée)")
	await _tap(window.find_child("Switch_reduced_motion", true, false))
	# persistance : recharger le fichier restitue les valeurs effectives
	gs.set_value("reduced_motion", true)
	gs.set_value("ui_scale", 1.0)
	gs.load_settings()
	check(bool(gs.get_value("reduced_motion")) and is_equal_approx(float(gs.get_value("ui_scale")), 1.0), tag + "réglages conservés après relance")
	gs.set_value("ui_scale", 0.0)
	gs.set_value("reduced_motion", false)
	gs.apply_ui_scale(root)

	# 5. Rafraîchissement : onglet actif et défilement conservés quand un réglage change.
	await _tap(panel.window.tab_button("account"))
	check(panel.page() == "account", tag + "onglet Compte")
	check(not _texts(panel.window._panel).has(AppVersion.label()), tag + "aucune version dans Compte")
	gs.set_value("reduced_motion", true)
	panel.show_settings(gs.SCHEMA, gs.values, game._settings_buttons())
	await settle()
	check(panel.page() == "account", tag + "le rafraîchissement garde l'onglet actif")
	gs.set_value("reduced_motion", false)
	panel.show_settings(gs.SCHEMA, gs.values, game._settings_buttons())

	# 6. Compte : identité réelle, actions conditionnelles, profil.
	window = panel.window._panel
	var known := _texts(window.find_child("Identity", true, false).get_parent())
	check(known.has(game._hud_pseudo()) and known.has("Niveau %d" % state.level()) and known.has("Recette"), tag + "pseudo, niveau et compagnie réels")
	check(known.has(Money.amount(state.cash())) and known.has(Money.grouped(state.empire_tokens)), tag + "soldes réels en ducats et en jetons")
	check(not window.find_child("Row_account", true, false).visible and not window.find_child("Row_switch_account", true, false).visible, tag + "solo : compte et changement de compte masqués")
	check(window.find_child("Action_reset", true, false).is_visible_in_tree() and window.find_child("Warning", true, false).is_visible_in_tree(), tag + "Nouvelle partie isolée avec son avertissement")
	var danger_rect := _screen_rect(window.find_child("Action_reset", true, false))
	var profile_rect := _screen_rect(window.find_child("Row_profile", true, false))
	check(danger_rect.position.y > profile_rect.end.y or phone, tag + "Nouvelle partie en bas de la colonne de droite")
	panel.show_settings(gs.SCHEMA, gs.values, [["account", "Compte et confidentialité", UiTheme.BLUE], ["switch_account", "Changer de compte", UiTheme.BLUE], ["reset", "Nouvelle partie", UiTheme.RED]])
	await settle()
	check(window.find_child("Row_account", true, false).visible and window.find_child("Row_switch_account", true, false).visible, tag + "en ligne : les deux actions apparaissent")
	panel.show_settings(gs.SCHEMA, gs.values, [["account", "Compte et confidentialité", UiTheme.BLUE], ["reset", "Nouvelle partie", UiTheme.RED]])
	await settle()
	check(window.find_child("Row_account", true, false).visible and not window.find_child("Row_switch_account", true, false).visible, tag + "session imposée : pas de changement de compte")
	panel.show_settings(gs.SCHEMA, gs.values, game._settings_buttons())
	await settle()
	for id: String in ["Row_profile", "Action_reset"]:
		_inside(window.find_child(id, true, false), window, tag + id)
	await _tap(window.find_child("Action_profile", true, false))
	check(game._info_panel != null and not game._info_panel is SettingsPanel and game._info_panel.title_text() == "Mon profil" and (not is_instance_valid(panel) or panel.is_queued_for_deletion()), tag + "« Modifier mon profil » ouvre la fiche existante")
	game.call("_close_info")
	await settle()

	# 7. Soldes énormes et noms longs : rien ne déborde.
	panel = await _open(game)
	window = panel.window._panel
	panel.set_wallet("123 456 789 012 345,67", "9 999 999 999 999")
	panel.set_identity({"username": "UnPseudoVraimentTresLongQuiDepasseLaLargeurDisponible", "company": "La Compagnie Impériale des Très Grandes Exploitations Agricoles Réunies", "avatar": 12, "level": 87})
	await settle()
	await _tap(panel.window.tab_button("account"))
	for label: Label in window.find_child("Identity", true, false).get_parent().find_children("*", "Label", true, false):
		_inside(label, window, tag + "nom long et soldes énormes")
	check((panel.window._left_scroll.get_child(0) as Control).size.x <= panel.window._left_scroll.size.x + 1.0, tag + "noms longs : aucun défilement horizontal")
	await snap("compte-" + _size_tag(view))
	await _close(game)
	check(game._info_panel == null, tag + "la croix ferme la fenêtre")

	# 8. Réouverture : Général, valeurs à jour.
	gs.set_value("reduced_motion", true)
	panel = await _open(game)
	check(panel.page() == "general" and bool(panel._switches["reduced_motion"].on), tag + "réouverture sur Général avec les valeurs effectives")
	gs.set_value("reduced_motion", false)
	panel.show_settings(gs.SCHEMA, gs.values, game._settings_buttons())
	await _close(game)

	await _credits(game, view, tag)

	# Les métadonnées du monde sont fournies à l'ouverture, sans connexion réseau dans ce test.
	var saved_version := AppVersion._cache
	AppVersion._cache = {"version":"0.1", "build":"abc1234", "count":""}
	var online := SettingsPanel.new("0.1.42", "abc1234")
	game.add_child(online)
	online.show_settings(gs.SCHEMA, gs.values, game._settings_buttons())
	online.set_wallet(Money.amount(state.cash()), Money.grouped(state.empire_tokens))
	await settle()
	await settle()
	check(_texts(online.window._panel).count("v0.1.42 (abc1234) · serveur v0.1.42 (abc1234)") == 1, tag + "compteur Web manquant, même commit dans Général")
	check(AppVersion.label("0.1.43", "def5678").begins_with("v0.1.0 (abc1234)"), tag + "aucun compteur repris d'un autre commit")
	check(AppVersion.label("0.2.42", "abc1234").begins_with("v0.1.0 (abc1234)"), tag + "version mineure différente")
	AppVersion._cache["count"] = "41"
	check(AppVersion.label("0.1.42", "abc1234").begins_with("v0.1.41 (abc1234)"), tag + "compteur embarqué prioritaire")
	AppVersion._cache = saved_version
	_inside(online.window._panel.find_child("Version", true, false), online.window._panel, tag + "versions client et serveur lisibles")
	await snap("versions-" + _size_tag(view))
	online.queue_free()
	await settle()

	# 9. Nouvelle partie : ouverture, retour, annulation et Échap ne réinitialisent rien ; seule la confirmation le fait.
	var company_before: String = str(state.society.get("name", ""))
	panel = await _open(game)
	await _tap(panel.window.tab_button("account"))
	await _tap(panel.window._panel.find_child("Action_reset", true, false))
	check(panel.confirming(), tag + "Nouvelle partie demande confirmation")
	check(" ".join(_texts(panel._dialog)).contains("Recommencer une partie efface ta société et tes parcelles."), tag + "texte de la confirmation existante")
	check(str(game._state().society.get("name", "")) == company_before, tag + "l'ouverture de la confirmation ne réinitialise rien")
	await snap("confirmation-" + _size_tag(view))
	await _tap(panel._dialog.find_child("ResetCancel", true, false))
	check(not panel.confirming() and str(game._state().society.get("name", "")) == company_before and game._info_panel == panel, tag + "Annuler : fenêtre conservée, partie intacte")
	await _tap(panel.window._panel.find_child("Action_reset", true, false))
	await _escape()
	check(not panel.confirming() and is_instance_valid(panel) and game._info_panel == panel and str(game._state().society.get("name", "")) == company_before, tag + "Échap ferme d'abord la confirmation")
	await _tap(panel.window._panel.find_child("Action_reset", true, false))
	check(game._go_back() and not panel.confirming() and game._info_panel == panel, tag + "retour système : confirmation d'abord")
	await settle()
	check(game._go_back() and game._info_panel == null, tag + "retour système : puis la fenêtre")
	panel = await _open(game)
	await _escape()
	check(game._info_panel == null, tag + "Échap ferme la fenêtre")
	panel = await _open(game)
	await _tap(panel.window.close_button)
	panel = await _open(game)
	await _tap_at(Vector2(3, root.size.y * 0.5))   # le voile est entre les deux barres
	check(game._info_panel == null or not is_instance_valid(game._info_panel), tag + "un clic hors de la fenêtre la ferme")
	# confirmation : partie de test uniquement (autorité sans sauvegarde)
	panel = await _open(game)
	await _tap(panel.window.tab_button("account"))
	await _tap(panel.window._panel.find_child("Action_reset", true, false))
	await _tap(panel._dialog.find_child("ResetConfirm", true, false))
	await settle()
	check(game._info_panel == null and not game._state().has_society(), tag + "confirmer remet la partie à zéro (partie de test)")


## « Crédits et licences » : l'entrée de Général, les sources exigées, chaque texte, puis le retour par étapes.
func _credits(game: Node, view: Vector2i, tag: String) -> void:
	var panel := await _open(game)
	var entry := panel.window._panel.find_child("Action_credits", true, false) as Button
	check(entry != null and entry.is_visible_in_tree(), tag + "entrée « Crédits et licences » dans Général")
	panel.window._side_scroll.ensure_control_visible(entry)
	await settle()
	_inside(entry, panel.window._panel, tag + "entrée des crédits")
	await _tap(entry)
	check(panel.page() == "credits", tag + "la page des crédits s'ouvre")
	var page: RefCounted = panel._credits
	var said := func() -> String: return " ".join(_texts(panel.window.side))
	var urls := func() -> Array: return panel.window.side.find_children("*", "Button", true, false).map(func(b: Button) -> String: return str(b.get_meta("url", "")))
	check(said.call().contains("GeoNames") and said.call().contains("CC BY 4.0") and "https://www.geonames.org/" in urls.call() and page.CC_BY in urls.call(), tag + "GeoNames, sa licence et ses liens")
	await snap("credits-" + _size_tag(view))
	for id: String in page.rows:
		var row: Control = page.rows[id]
		panel.window._left_scroll.ensure_control_visible(row)
		await settle()
		await _tap(row)
		check(page.chosen == id and row.picked and page.text_of(id).length() > 60 and said.call().contains(page.text_of(id)), tag + "texte affiché : " + id)
		check((panel.window._side_scroll.get_child(0) as Control).size.x <= panel.window._side_scroll.size.x + 1.0, tag + "texte à la largeur : " + id)
		if id in ["poppins", "components"]:
			await snap("credits-%s-%s" % [id, _size_tag(view)])
	for expected: Array in [["natural_earth", "domaine public"], ["avatars", "CC0"], ["poppins", "SIL OPEN FONT LICENSE"], ["playfair", "SIL OPEN FONT LICENSE"], ["dejavu", "Bitstream"], ["godot", "Juan Linietsky"], ["components", "FreeType"]]:
		check(page.text_of(expected[0]).contains(expected[1]), tag + "contenu exigé : " + expected[0])
	check(not page.text_of("dejavu").contains("GPL"), tag + "licence de l'empaquetage Debian écartée")
	for component: Dictionary in Engine.get_copyright_info():
		for part: Dictionary in component.parts:
			for id: String in str(part.license).replace(" or ", " and ").split(" and "):
				check(page.rows.has("license:" + id) or id == "Expat", tag + "licence « %s » lisible pour %s" % [id, component.name])
	await _escape()
	check(game._info_panel == panel and panel.page() == "general", tag + "Échap revient à Général")
	panel.select_page("credits")
	await settle()
	check(game._go_back() and game._info_panel == panel and panel.page() == "general", tag + "retour système : Général d'abord")
	await _close(game)


func _size_tag(view: Vector2i) -> String:
	return "%dx%d%s" % [view.x, view.y, "-tel" if UiTheme.phone_layout() else ""]
