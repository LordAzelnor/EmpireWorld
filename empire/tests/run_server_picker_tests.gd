extends "res://empire/tests/run_blueprint_navigation_tests.gd"
## Choix du serveur (EW-068) : cartes, textes, boutons, aller et retour, adresse retenue avec la session.

const DEMO := [
	{"id": 1, "name": "Serveur 1", "url": "", "here": true, "speed": 1.0, "opened": "2026-03-04", "players": 1248, "plots": 4200, "free": 1616, "me": {"level": 4, "parcels": 3, "cash_cents": 133463}},
	{"id": 2, "name": "Serveur 2", "url": "https://deux.example.test", "here": false, "speed": 2.0, "opened": "2026-09-01", "players": 412, "plots": 4200, "free": 3439, "me": null},
	{"id": 3, "name": "Serveur 3", "url": "http://exemple.fr", "here": false, "speed": 0.5, "opened": "2026-12-20", "players": 61, "plots": 4200, "free": 4110, "me": null},
]


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	texts()
	await start_game()
	var picker: ServerPicker = game._picker
	var chip: Button = game._hud._server_chip
	check(not picker.visible and chip.visible and chip.text == "Serveur 1 · changer", "le globe porte le nom du serveur")
	await _open(picker, chip)
	check(picker.visible and not game._hud.visible and not game._search_layer.visible and not game._missions_dock.visible, "le choix occupe tout l’écran")
	check(game._globe.find_child("GlobeHint", true, false) == null and game._globe._labels.all(func(l: Control) -> bool: return not l.visible), "globe sans étiquettes ni message")
	check(not game._map_only_view(), "le clavier ne déplace pas le globe derrière le choix")
	check(picker.worlds.size() == 1 and picker.worlds[0].free == 4200 - game._state().owners.size() - game._state().world_owners.size(), "sans liste du serveur : le monde joué, avec ses vraies parcelles libres")
	check(_labels(picker).has(ServerPicker.progress_text(game._this_world().me)), "progression réelle du joueur : %s" % str(_labels(picker)))
	check(not _labels(picker).has("Joueurs"), "aucun chiffre inventé quand le serveur ne le donne pas")
	picker.show_worlds(DEMO)
	await process_frame
	await process_frame
	cards(picker)
	picker.wait(true, "Connexion à Serveur 2…")
	check(_buttons(picker).all(func(b: Button) -> bool: return b.disabled) and _labels(picker).has("Connexion à Serveur 2…"), "attente visible, boutons en pause")
	game._on_world_chosen(DEMO[2])
	check(not _buttons(picker)[0].disabled and _labels(picker).has("Ce serveur ne peut pas être rejoint depuis cet appareil."), "adresse non chiffrée refusée, message lisible")
	_buttons(picker)[0].pressed.emit()
	await create_timer(0.8).timeout
	check(not picker.visible and game._hud.visible and game._search_layer.visible and game._globe.visible, "Continuer ramène au globe")
	check(absf(game._globe._lat - 18.0) < 0.5 and game._globe._distance == GlobeView.DISTANCE, "globe face à l’Europe")
	game._map.show_continent("Europe")
	await process_frame
	check(chip.visible and chip.text == "Serveur 1" and not chip.get_global_rect().intersects(game._hud._back_button.get_global_rect()), "nom du serveur sous « Monde » sur un continent")
	await _open(picker, chip)
	check(picker.visible and game._globe.visible, "le choix s’ouvre aussi depuis un continent, devant le globe")
	check(game._go_back(), "Échap referme le choix")
	await create_timer(0.8).timeout
	check(not picker.visible and game._hud.visible, "retour au globe par Échap")
	print("EW-068 SERVEURS %s (%d échec(s))" % ["OK" if errors == 0 else "ÉCHEC", errors])
	quit(1 if errors else 0)


func texts() -> void:
	check(ServerPicker.speed_text(1.0) == "Vitesse ×1" and ServerPicker.speed_text(0.5) == "Vitesse ×0,5", "vitesse")
	check(ServerPicker.opening_text("2026-08-04") == "Ouvert en août 2026" and ServerPicker.opening_text("") == "", "date d’ouverture")
	check(ServerPicker.progress_text({"level": 2, "parcels": 0, "cash_cents": 100}) == "Tu joues ici : niveau 2, aucune parcelle, 1,00 ducats.", "société sans parcelle")
	for url: String in ["https://a.fr", "http://127.0.0.1:8080", "http://localhost"]:
		check(ServerPicker.trusted(url), "adresse acceptée : " + url)
	for url: String in ["", "https://", "http://a.fr", "http://localhost.a.fr", "ws://a.fr", "javascript:alert(1)"]:
		check(not ServerPicker.trusted(url), "adresse refusée : " + url)


func cards(picker: ServerPicker) -> void:
	var texts_seen := _labels(picker)
	for wanted: String in ["Serveur 1", "Vitesse ×2", "Vitesse ×0,5", "Ouvert en mars 2026", "Joueurs", Money.grouped(1248), "%s / %s" % [Money.grouped(3439), Money.grouped(4200)], ServerPicker.progress_text(null)]:
		check(texts_seen.has(wanted), "carte : « %s »" % wanted)
	var buttons := _buttons(picker)
	check(buttons.map(func(b: Button) -> String: return b.text) == ["Continuer", "Rejoindre", "Rejoindre"], "Continuer ou Rejoindre")
	var safe := UiTheme.safe_rect(picker.size)
	for b: Button in buttons:
		check(b.size.y * UiTheme.window_size().y / picker.size.y >= (43.5 if UiTheme.compact_mode() else 36.0), "bouton au format du doigt")
		check(picker.size.aspect() < 1 or safe.encloses(b.get_global_rect()), "bouton dans l’écran : %s" % b.get_global_rect())
	var first := (picker.find_child("World0", true, false) as Control).get_global_rect()
	var last := (picker.find_child("World2", true, false) as Control).get_global_rect()
	check(picker.size.aspect() < 1 or is_equal_approx(first.position.y, last.position.y) and not first.intersects(last), "trois cartes côte à côte")
	if not UiTheme.compact_mode() and picker.size.is_equal_approx(Vector2(1920, 1080)):
		check(first.position.distance_to(Vector2(220, 310)) < 3 and absf(first.size.x - 472) < 1.5, "cartes à la place de la maquette : %s" % first)


func _open(picker: ServerPicker, chip: Button) -> void:
	chip.pressed.emit()
	await create_timer(0.8).timeout
	await process_frame


func _labels(at: Node) -> Array:
	return at.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)


func _buttons(at: Node) -> Array:
	return at.find_children("Enter", "Button", true, false)
