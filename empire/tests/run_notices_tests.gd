extends "res://empire/tests/gameplay_ui_test.gd"
## EW-070 · Notifications Android : ce qui est programmé, regroupé, retiré ; interrupteur ; autorisation demandée à la première production.
## Un faux plugin remplace celui du téléphone.
##   godot --headless --path . --script res://empire/tests/run_notices_tests.gd


class FakePlugin extends Object:
	var allowed := false
	var asked := 0
	var channels: Array = []
	var waiting := {}
	func initialize() -> void: pass
	func create_notification_channel(data: Dictionary) -> int:
		channels.append(data)
		return OK
	func has_post_notifications_permission() -> bool: return allowed
	func request_post_notifications_permission() -> int:
		asked += 1
		return OK
	func schedule(data: Dictionary) -> int:
		waiting[data.notification_id] = data
		return OK
	func cancel(id: int) -> int:
		waiting.erase(id)
		return OK


func _initialize() -> void:
	_run.call_deferred()


func _row(kind: String, left: float, building := "Ferme", total := 20) -> Dictionary:
	return {"kind": kind, "building_id": roundi(left), "line": 0, "product": "wheat", "name": "Blé", "building": building, "left": left, "done": 0, "total": total, "ratio": 0.0, "rank": 0, "endless": false}


func _run() -> void:
	# Regroupement et textes.
	var one := LocalNotices.merge([_row("prod", 3600.0), _row("prod", 20.0), _row("prod", -1.0), {"kind": "free", "left": -1.0}])
	check(one == [{"delay": 3600, "title": "Production terminée", "body": "Ferme · 20 × Blé"}], "une fin proche, en pause ou libre ne prévient pas : " + str(one))
	check(LocalNotices.merge([_row("sale", 700.2, "Épicerie")]) == [{"delay": 701, "title": "Vente terminée", "body": "Épicerie · Blé"}], "vente")
	var same := LocalNotices.merge([_row("prod", 500.0, "Moulin"), _row("prod", 100.0), _row("prod", 130.0)])
	check(same == [{"delay": 500, "title": "3 productions terminées", "body": "Ferme, Moulin"}], "trois productions proches : " + str(same))
	var works := LocalNotices.merge([LocalNotices._row("works", 1, 100.0, "Ferme · niveau 2"), LocalNotices._row("works", 2, 200.0, "Siège · niveau 3")])
	check(works == [{"delay": 200, "title": "2 chantiers terminés", "body": "Ferme, Siège"}], "deux chantiers : " + str(works))
	var mixed := LocalNotices.merge([_row("prod", 100.0), _row("prod", 400.0), _row("sale", 300.0), LocalNotices._row("training", 3, 600.0, "Zoé a fini sa formation.")])
	check(mixed == [{"delay": 600, "title": "4 activités terminées", "body": "2 productions, 1 vente, 1 formation"}], "plusieurs sortes : " + str(mixed))
	check(LocalNotices.merge([_row("prod", 100.0), _row("prod", 701.0)]).size() == 2, "au-delà de dix minutes, deux notifications")
	var many := range(60).map(func(i: int) -> Dictionary: return _row("prod", 3600.0 * (i + 1)))
	check(LocalNotices.merge(many).size() == LocalNotices.LIMIT, "vingt-quatre au plus")

	# Sans plugin : rien ne se passe.
	var nothing := LocalNotices.new()
	nothing.ask()
	nothing.track([_row("prod", 100.0)], 0.0)
	nothing.plan(0.0)
	check(not nothing.available() and not nothing.allowed(), "PC et web : indisponible")

	# Avec le plugin.
	var plugin := FakePlugin.new()
	Engine.register_singleton(LocalNotices.PLUGIN, plugin)
	var notices := LocalNotices.new()
	check(plugin.channels.size() == 1 and plugin.channels[0].channel_id == LocalNotices.CHANNEL, "un canal")
	notices.track([_row("prod", 1000.0)], 0.0)
	notices.plan(0.0)
	check(plugin.waiting.is_empty(), "rien sans autorisation")
	plugin.allowed = true
	notices.track([_row("prod", 1000.0)], 300.0)   # même état du jeu, cinq minutes plus tard
	notices.plan(400.0)
	check(plugin.waiting.size() == 1 and plugin.waiting[1].delay == 600 and plugin.waiting[1].channel_id == LocalNotices.CHANNEL, "le temps écoulé depuis le dernier état est retiré : " + str(plugin.waiting))
	notices.track([], 500.0)
	notices.plan(500.0)
	check(plugin.waiting.is_empty(), "une production annulée ne prévient plus")

	# Dans le jeu : première production, arrière-plan, retour, interrupteur.
	plugin.allowed = false
	var settings := root.get_node("GameSettings")
	settings.set_value("notifications", true)
	settings.set_value("notices_asked", false)
	settings.set_value("show_tutorial", false)
	settings.set_value("music", false)
	root.get_node("Authority").online_default = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	for i in 600:
		if game.is_ready:
			break
		await process_frame
	check(game.is_ready, "partie ouverte")
	check(game._settings_schema().any(func(spec: Array) -> bool: return spec[0] == "notifications"), "le réglage Notifications apparaît sur Android")
	var authority: Node = root.get_node("Authority")
	var solo: LocalAuthority = authority.current
	solo.submit(GameCommand.make("FoundSociety", {"name": "Atlas", "family": "agriculture"}))
	await settle()
	var st: GameState = solo.state
	var pid := 570
	check(solo.submit(GameCommand.make("AcquireParcel", {"parcel_id": pid, "price_cents": solo._rs.purchase_price(solo._parcels[pid], st.owned_count())})).accepted, "une parcelle")
	check(solo.submit(GameCommand.make("BuildBuilding", {"parcel_id": pid, "building_id": "field_wheat"})).accepted, "un champ")
	check(plugin.asked == 0, "aucune demande avant la première production")
	game._ask_notices()
	game._ask_notices()
	check(plugin.asked == 1 and bool(settings.get_value("notices_asked")), "autorisation demandée une seule fois")
	plugin.allowed = true
	var b: Dictionary = st.building_on(pid)
	b.upgrade_to = 2
	b.work_left_ms = 2 * GameTime.HOUR_MS
	b.upgrade_left = 2
	game._refresh_all()
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var texts := plugin.waiting.values().map(func(n: Dictionary) -> String: return n.title)
	check(texts.has("Travaux terminés"), "travaux annoncés au passage en arrière-plan : " + str(plugin.waiting))
	game.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(plugin.waiting.is_empty(), "retirées au retour dans le jeu")
	settings.set_value("notifications", false)
	game.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(plugin.waiting.is_empty(), "interrupteur coupé : rien n'est programmé")
	game.notification(Node.NOTIFICATION_APPLICATION_RESUMED)

	# Formation : même calcul de fin que la fiche de l'employé.
	if not st.employees.is_empty():
		var e: Dictionary = st.employees[0]
		e.training = {"skill": "agriculture", "from": 1, "to": 2, "start": st.tick, "end": st.tick + 3, "cost": 0}
		var rows := LocalNotices.other_rows(root.get_node("DataRegistry").ruleset, st, 0.001)
		check(rows.any(func(r: Dictionary) -> bool: return r.kind == "training" and r.left > 0.0 and r.text.begins_with(str(e.name))), "formation : " + str(rows))
	Engine.unregister_singleton(LocalNotices.PLUGIN)
	game.queue_free()
	await settle()
	plugin.free()
	print("DONE notices ", errors, " échec(s)")
	quit(errors)
