extends "res://empire/tests/gameplay_ui_test.gd"
## EW-042 · fenêtre Notifications simplifiée : liste unique groupée par jour, messages privés isolés (Social), états vides, lecture
## individuelle et groupée, nouvelle alerte, réouverture, mise en page à 1280 × 720, 1920 × 1080, 844 × 390 et 915 × 412.
##   godot --headless --path . --script res://empire/tests/run_notifications_tests.gd -- --1280x720 | --1920x1080 | --844x390 | --915x412 [--phone] [--captures dossier]
## --phone active l'aperçu téléphone (UiTheme.preview_phone) : petite fenêtre aux mesures du téléphone.

var activations: Array = []
var account_taps := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var sizes := {"--1280x720": Vector2i(1280, 720), "--1920x1080": Vector2i(1920, 1080), "--844x390": Vector2i(844, 390), "--915x412": Vector2i(915, 412)}
	var size := Vector2i(844, 390)
	for key: String in sizes:
		if key in args:
			size = sizes[key]
	if DisplayServer.get_name() == "headless":
		root.size = size
	if "--phone" in args:
		UiTheme.preview_phone = true
	if "--captures" in args:
		output = args[args.find("--captures") + 1]
	var bus := root.get_node("Authority")
	bus.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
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
	game._notifications.clear_all()
	game._notifications.set_messages([])
	game._on_notifications_changed()
	await _scenarios(game, root.size)
	print("EW042 notifications ", root.size, " phone=", UiTheme.phone_layout(), " · ", errors, " échec(s)")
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


func _texts(node: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for label: Label in node.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			out.append(label.text)
	return out


func _rows(panel: Node) -> Array:
	var rows: Array = []
	if not panel.body.has_node("List"):
		return rows
	for row: Node in panel.body.get_node("List").get_children():
		if str(row.name).begins_with("Row"):
			rows.append(row)
	return rows


func _inside(inner: Control, outer: Control, label: String) -> void:
	var a := inner.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, inner.size)
	var b := outer.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, outer.size)
	check(b.grow(1.5).encloses(a), label + " : dans la fenêtre")


## La liste défile : ses lignes tiennent en largeur, pas forcément en hauteur.
func _across(inner: Control, outer: Control, label: String) -> void:
	var a := inner.get_global_rect()
	var b := outer.get_global_rect()
	check(a.position.x >= b.position.x - 1.5 and a.end.x <= b.end.x + 1.5, label + " : dans la largeur de la fenêtre")


func _tool(panel: Node, id: String) -> Button:
	return panel.bar.find_child(id, true, false)


func _empty(panel: Node) -> Node:
	return panel.body.get_node_or_null("Empty")


func _open(game: Node) -> Node:
	var bell: Button = game._hud.find_child("NotificationsButton", true, false)
	await _tap(bell)
	var panel: Node = game._notif_panel
	check(panel != null and is_instance_valid(panel), "la cloche ouvre la fenêtre")
	activations.clear()
	account_taps = 0
	if panel != null:
		panel.activated.connect(func(it: Dictionary) -> void: activations.append(it))
		panel.account_requested.connect(func() -> void: account_taps += 1)
	await settle()
	await settle()
	return panel


func _scenarios(game: Node, view: Vector2i) -> void:
	var tag := "[%dx%d] " % [view.x, view.y]
	var center: NotificationCenter = game._notifications
	var hud: Control = game._hud
	var badge: Label = hud.get("_unread_badge")
	var social: Button = hud.get("_nav_buttons")["ranking"]
	var size_tag := "%dx%d%s" % [view.x, view.y, "-tel" if UiTheme.phone_layout() else ""]

	# 1. Messages seuls : fenêtre vide, cloche muette, Social garde son badge, données intactes.
	center.set_messages([{"peer": 7, "username": "Anna", "body": "Salut", "unread": 2}, {"peer": 8, "username": "Bob", "body": "yo", "unread": 1}])
	await settle()
	check(not badge.visible, tag + "messages seuls : la cloche reste muette")
	var social_badge: Label = social.get_node_or_null("NavBadge")
	check(social_badge != null and social_badge.visible and social_badge.text == "2", tag + "messages seuls : Social compte 2 conversations")
	var panel := await _open(game)
	var shown := " ".join(_texts(panel))
	check(shown.contains("Aucune notification") and not shown.contains("Anna") and not shown.contains("Bob"), tag + "messages seuls : état vide, aucun message dans la liste")
	check(_rows(panel).is_empty() and not panel.bar.visible and panel._close.visible, tag + "état vide : seuls le titre, la croix et l'illustration")
	check(_empty(panel) != null and _empty(panel).find_child("SeeAll", true, false) == null, tag + "état vide : illustration sans bouton de retour")
	await snap("vide-" + size_tag)
	_inside(panel._close, panel.panel, tag + "croix")
	panel.close()
	await settle()
	check(center.items.size() == 2 and center.unread_for_menu("ranking") == 2 and center.unread_total() == 2, tag + "messages seuls : conversations intactes")

	# 2. Liste mixte : messages écartés, trois alertes groupées par jour, compteurs et chevrons.
	center.push("production", "Récolte de blé terminée", "Ferme · Ligne 2 · +100 unités en stock", {"type": "building", "id": 1})
	center.push("sale", "Vente de légumes", "70 unités · +65,84 ducats nets", {"type": "menu", "id": "market"})
	center.push("event", "Niveau 5 atteint", "De nouveaux bâtiments sont disponibles.")
	await settle()
	check(badge.visible and badge.text == "3", tag + "liste mixte : la cloche compte 3 alertes sans les messages")
	check(center.alerts().size() == 3 and center.alert_unread_total() == 3 and center.unread_total() == 5, tag + "filtre commun : 3 alertes, 5 non lus au total")
	panel = await _open(game)
	var rows := _rows(panel)
	shown = " ".join(_texts(panel))
	check(rows.size() == 3 and not shown.contains("Message de") and shown.contains("Aujourd’hui") and not shown.contains("Aucune notification"), tag + "liste mixte : 3 lignes sous « Aujourd’hui »")
	check(panel.bar.visible and not _tool(panel, "MarkAllRead").disabled and _tool(panel, "Unread").text.ends_with("3") and panel._sub.text == "3 non lues", tag + "en-tête complet, compteur 3")
	check((rows[0] as Node).name == "Row%d" % int(center.alerts()[0]["id"]), tag + "du plus récent au plus ancien")
	check(rows[0].value.text == "" and rows[1].value.text == "Voir" and rows[2].value.text == "Voir", tag + "« Voir » réservé aux destinations")
	await snap("liste-" + size_tag)
	for row: Control in rows:
		_across(row, panel.panel, tag + "ligne")
	for part: Control in [panel.bar, _tool(panel, "MarkAllRead"), panel._close, _tool(panel, "All"), _tool(panel, "Unread")]:
		_inside(part, panel.panel, tag + "en-tête")
	# l'ouverture seule ne marque rien comme lu
	check(center.alert_unread_total() == 3, tag + "l'ouverture ne marque rien comme lu")

	# 3. Filtre « Non lues » et lecture individuelle (ligne sans destination : reste ouvert).
	await _tap(_tool(panel, "Unread"))
	check(_rows(panel).size() == 3, tag + "Non lues : 3 lignes")
	var event_id := int(center.alerts()[0]["id"])
	await _tap(panel.body.find_child("Row%d" % event_id, true, false).find_child("Open", true, false))
	check(is_instance_valid(panel) and not panel.is_queued_for_deletion() and activations.is_empty(), tag + "ligne sans destination : lue, fenêtre ouverte")
	check(center.alert_unread_total() == 2 and badge.text == "2" and _tool(panel, "Unread").text.ends_with("2") and _rows(panel).size() == 2, tag + "lecture individuelle : compteurs à 2, ligne retirée du filtre")
	check(not (_texts(panel)).has("Niveau 5 atteint"), tag + "la ligne lue quitte « Non lues »")
	await _tap(_tool(panel, "All"))
	check(_rows(panel).size() == 3, tag + "Toutes : 3 lignes dont une lue")
	var read_row: Control = panel.body.find_child("Row%d" % event_id, true, false)
	var unread_row: Control = panel.body.find_child("Row%d" % int(center.alerts()[1]["id"]), true, false)
	check(read_row.title.get_theme_font("font") == UiNight.font(UiNight.POPPINS) and unread_row.title.get_theme_font("font") == UiNight.font(UiNight.SEMI), tag + "titre en gras seulement pour les non lues")

	# 4. Activation d'une destination : mark_read + routage existant + fermeture.
	var sale_id := int(center.alerts()[1]["id"])
	await _tap(panel.body.find_child("Row%d" % sale_id, true, false).find_child("Open", true, false))
	check(activations.size() == 1 and int(activations[0]["id"]) == sale_id, tag + "activation : activated(item) émis")
	await settle()
	check(game._notif_panel == null or not is_instance_valid(game._notif_panel), tag + "activation : la fenêtre se ferme")
	check(center.alert_unread_total() == 1 and badge.text == "1", tag + "activation : ligne lue, cloche à 1")
	if game.get("_market_panel") != null and is_instance_valid(game._market_panel):
		game._go_back()
		await settle()

	# 5. Lecture groupée : alertes lues, messages intacts, action désactivée, compteurs masqués.
	panel = await _open(game)
	await _tap(_tool(panel, "Unread"))
	check(_rows(panel).size() == 1 and _tool(panel, "Unread").text.ends_with("1"), tag + "Non lues : une seule ligne")
	await _tap(_tool(panel, "MarkAllRead"))
	check(center.alert_unread_total() == 0 and _tool(panel, "MarkAllRead").disabled and _tool(panel, "Unread").text == "Non lues" and not badge.visible, tag + "tout marquer comme lu : alertes lues, action grisée, compteurs masqués")
	check(center.unread_for_menu("ranking") == 2 and center.items.filter(func(it: Dictionary) -> bool: return str(it["kind"]) == "message" and not bool(it["read"])).size() == 2, tag + "tout marquer comme lu : les messages restent non lus")
	shown = " ".join(_texts(panel))
	check(shown.contains("Tout est lu") and _empty(panel).find_child("SeeAll", true, false) != null and _rows(panel).is_empty(), tag + "Non lues vide : « Tout est lu » et retour vers Toutes")
	check(panel.bar.visible, tag + "filtre vide : l'en-tête reste complet")
	await snap("tout-lu-" + size_tag)
	await _tap(_empty(panel).find_child("SeeAll", true, false))
	check(_rows(panel).size() == 3 and panel._scroll.visible, tag + "« Voir toutes les notifications » ramène à Toutes")
	social_badge = social.get_node_or_null("NavBadge")
	check(social_badge != null and social_badge.visible and social_badge.text == "2", tag + "Social garde son badge")

	# 6. Nouvelle alerte en direct, puis fermeture et réouverture.
	center.push("contract", "Nouvelle proposition de contrat", "Les Frères Garnier · 70 légumes", {"type": "menu", "id": "market"})
	await settle()
	check(_rows(panel).size() == 4 and _tool(panel, "Unread").text.ends_with("1") and not _tool(panel, "MarkAllRead").disabled and badge.text == "1", tag + "nouvelle alerte : ligne, compteurs et action réactivés")
	panel.close()
	await settle()
	var before := center.alert_unread_total()
	panel = await _open(game)
	check(_rows(panel).size() == 4 and center.alert_unread_total() == before, tag + "réouverture : liste complète, rien de lu en route")
	check(panel._close.get_meta("tut") == "modal_close", tag + "repère du tutoriel conservé")

	# 7. Rappel de compte conditionnel.
	panel.set_account_reminder("Confirme ton adresse e-mail pour sécuriser ton compte.")
	await settle()
	var reminder: Control = panel.body.get_node("Account")
	check(reminder.visible and " ".join(_texts(panel)).contains("Confirme ton adresse"), tag + "rappel de compte affiché")
	await snap("rappel-" + size_tag)
	await _tap(reminder.button)
	check(account_taps == 1 and (game._notif_panel == null or not is_instance_valid(game._notif_panel)), tag + "rappel de compte : account_requested puis fermeture")

	# 8. Mise en page (EW-069) : petite fenêtre ancrée à la cloche, entre les deux barres, dans la zone sûre.
	panel = await _open(game)
	await create_timer(0.3).timeout
	var rect: Rect2 = panel.panel.get_global_rect()
	var bell_rect := (hud.find_child("NotificationsButton", true, false) as Control).get_global_rect()
	var screen := root.get_visible_rect().size
	check(rect.position.y >= hud.status_bottom() and rect.end.y <= hud.nav_top(), tag + "entre les deux barres")
	check(UiTheme.available_rect(screen).grow(1.0).encloses(rect), tag + "dans la zone sûre %s dans %s" % [rect, UiTheme.available_rect(screen)])
	check(rect.end.x >= bell_rect.position.x and rect.position.x <= bell_rect.end.x, tag + "sous la cloche")
	panel.close()
	await settle()
	center.clear_all()
	center.set_messages([])
	await settle()
