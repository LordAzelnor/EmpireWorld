extends "res://empire/tests/interface_scenario.gd"

var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("EW041 FAIL ", label)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless":   # la fenêtre simulée ne fait que 64 × 64 : aucun bouton n’y est visible
		get_window().size = Vector2i(844, 390)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport") + 1].split("x")
		get_window().borderless = true
		get_window().size = Vector2i(int(dims[0]), int(dims[1]))
		await settle()
		check(get_window().size == Vector2i(int(dims[0]), int(dims[1])), "résolution de fenêtre demandée")
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	if OS.has_feature("android"):
		output = "user://captures"
	if output != "":
		DirAccess.make_dir_recursive_absolute(output)
	UiTheme.preview_phone = UiTheme.phone_layout() or get_window().size.y <= 500
	var auth := get_node("/root/Authority")
	auth.online_default = false
	get_node("/root/GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.is_ready:
		await get_tree().process_frame
	a = auth.current
	a.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Atelier des Rives", "family":"agriculture"})
	a.state.society.level = 15
	a.state.society.cash = 100000000
	for candidate: Dictionary in a.world().parcels:
		if candidate.family == "agriculture" and candidate.rarity == "H":
			var q := AcquisitionRules.check(a._rs, a.state, candidate)
			if q.ok:
				plot = candidate.id
				command("AcquireParcel", {"parcel_id":plot, "rank":1, "price_cents":q.price})
				break
	command("BuildBuilding", {"parcel_id":plot,"building_id":"field_wheat"})
	var b := a.state.building_on(plot, 0)
	b.level = 7
	while b.lines.size() < a._rs.lines_for(a._rs.building(b.type), b.level):
		b.lines.append(b.lines[0].duplicate(true))
	a.state.parcel_development[str(plot)].level = 4
	command("BuildBuilding", {"parcel_id":plot,"building_id":"orchard","slot":1})
	var worker: Dictionary = a.state.employee(LocalAuthority.STARTER_ID)
	var miner: Dictionary
	for i in 300:
		miner = EmployeeRules.candidate(a._rs, 432, 0, i)
		if miner.spec == "extraction" and miner.talent.trait == "economical" and not EmployeeRules.is_manager(miner):
			break
	check(miner.spec == "extraction" and miner.talent.trait == "economical", "mineur économe")
	a.state.employees.append(miner)
	var other := EmployeeRules.starter(a._rs, "agriculture", 900000, "Ana")
	a.state.employees.append(other)
	command("AssignEmployee", {"employee_id":other.id,"building_id":b.id,"line":0})
	command("StartProduction", {"parcel_id":plot,"building_id":b.id,"line":0,"recipe":0,"count":100})
	var initial_order: Dictionary = b.lines[0].queue[0].duplicate(true)
	var effect := EmployeeRules.effects(miner, "agriculture")
	check(not effect[0].active and effect[1].active, "hors métier, trait compatible")
	var seen := {}
	for e: Dictionary in EmployeeRules.junior_roster(a._rs, 432, 0):
		seen[str(e.talent.origin)] = true
		for bonus: Dictionary in EmployeeRules.effects(e, "agriculture"):
			check(int(bonus.pct) > 0 and int(bonus.pct) <= 20, "plafond individuel")
	check(seen.size() == 50, "identités du Bureau")
	var legacy := miner.duplicate(true)
	legacy.erase("talent")
	var first := GameState._employee_from(legacy)
	var trained := first.duplicate(true)
	trained.train_level = 99
	trained.skills.agriculture = 100
	check(EmployeeRules.effects(first, "agriculture") == EmployeeRules.effects(trained, "agriculture"), "formation et plafond indépendants")
	var incompatible := miner.duplicate(true)
	incompatible.talent.trait = "methodical"
	check(not EmployeeRules.effects(incompatible, "services_tech")[1].active, "trait hors domaine")
	var frugal := miner.duplicate(true)
	frugal.talent.trait = "frugal"
	var raw_wage := EmployeeRules.value_cents(a._rs, frugal) * int(a._rs.employees.wage_permille_per_day) / 1000
	check(EmployeeRules.wage_cents_per_day(a._rs, frugal) == roundi(raw_wage * (100 - int(frugal.talent.trait_pct)) / 100.0), "salaire personnel relatif")

	check(first == GameState._employee_from(legacy) and first == GameState._employee_from(first), "migration stable")
	var ids := [worker.id, miner.id]
	var request := {"parcel_id":plot,"building_id":b.id,"line":1,"recipe":0,"count":2,"team":ids}
	var stale := request.duplicate(true)
	stale.expected_team = [miner.id]
	check(a.submit(GameCommand.make("StartProduction", stale)).reason_code == "team_changed", "concurrence sur l’équipe de destination")
	var old_energy := a.state.energy_pool
	for invalid in [[], [worker.id, worker.id], [other.id], [99999999]]:
		var bad := request.duplicate(true)
		bad.team = invalid
		check(not a.submit(GameCommand.make("StartProduction", bad)).accepted, "équipe refusée")
	check(a.state.energy_pool == old_energy and int(worker.assigned) == 0 and b.lines[1].queue.is_empty(), "refus sans mutation")
	var missing := request.duplicate(true)
	missing.count = 0
	check(a.submit(GameCommand.make("StartProduction", missing)).reason_code == "invalid_count", "quantité invalide")
	var energy_before := a.state.energy_pool
	a.state.energy_pool = 0
	check(a.submit(GameCommand.make("StartProduction", request)).reason_code == "no_energy", "énergie revérifiée")
	a.state.energy_pool = energy_before
	var at_cap := ids.duplicate()
	for i in a._rs.staff_slots(b.level):
		at_cap.append(1000 + i)
	check(ProductionRules.draft_team(a._rs, a.state, b, 1, at_cap).error == "team_full", "budget partagé des postes")
	var foreign_building := a.state.building_on(plot, 1)
	check(ProductionRules.draft_team(a._rs, a.state, foreign_building, 0, [miner.id]).has("team"), "second bâtiment indépendant")
	var snapshot := a.snapshot()
	var isolated := LocalAuthority.new()
	var path := "user://ew041-team-transaction.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	isolated.setup(a._rs, a._seed, path, a.world())
	isolated.state = GameState.from_dict(snapshot)
	var test_mill := isolated.state.building_by_id(int(b.id))
	test_mill.type = "mill"
	var no_inputs := isolated.submit(GameCommand.make("StartProduction", request))
	check(no_inputs.reason_code == "missing_inputs" and int(isolated.state.employee(miner.id).assigned) == 0, "intrants manquants sans affectation")
	isolated.state = GameState.from_dict(snapshot)
	var ticket := GameCommand.make("StartProduction", request)
	check(isolated.submit(ticket).accepted, "commande atomique enregistrée")
	var restored := LocalAuthority.new()
	restored.setup(a._rs, a._seed, path, a.world())
	var before_retry := restored.snapshot()
	check(restored.submit(ticket).replayed and restored.snapshot() == before_retry, "retry après redémarrage sans double débit")
	check(not restored.submit(GameCommand.make("StartProduction", request)).accepted, "second lancement refusé")
	DirAccess.remove_absolute(path)
	isolated.state = GameState.from_dict(snapshot)
	isolated.save_path = "user://ew041-missing-dir/no-save.json"
	var initial := isolated.snapshot()
	check(isolated.submit(GameCommand.make("StartProduction", request)).reason_code == "save_failed", "échec de sauvegarde")
	check(initial == isolated.snapshot(), "annulation complète du débit et de l’affectation")
	game._refresh_all()
	await settle()
	await snap("carte")
	if not UiTheme.phone_layout():
		await pc_menus()
	game._open_parcel_view(plot)
	var view: ParcelView = game._parcel_view
	view.focus_line(1)
	await settle()
	check(view.screen_visible(), "gestion du bâtiment")
	await snap("lignes")
	await open_order(view)
	var dlg: OrderDialog = view._desk.form
	if not is_instance_valid(dlg):
		finish()
		return
	await compose(dlg, miner, ids)
	await snap("production")
	await hit(view._screen.close_button)
	check(int(worker.assigned) == 0 and int(miner.assigned) == 0, "annulation sans mutation")
	view.focus_line(1)
	await open_order(view)
	dlg = view._desk.form
	await compose(dlg, miner, ids)
	dlg._set_qty(2)
	var expected := game._project_line_team(ids, 1, 0, b.id) as Dictionary
	var full_cost := ProductionRules.order_energy_milli(expected.e_cycle_milli, int(dlg._item().batch), 2)
	old_energy = a.state.energy_pool
	await hit(dlg._go)
	check(int(worker.assigned) == int(b.id) and int(miner.assigned) == int(b.id) and int(miner.line) == 1, "équipe engagée ensemble")
	check(old_energy - a.state.energy_pool == full_cost, "aperçu et prélèvement identiques")
	# L’ordre voisin avance en temps réel (une unité en 72 s) : comparer ce qui l’identifie, pas son avancement.
	var near: Dictionary = b.lines[0].queue[0] if not b.lines[0].queue.is_empty() else {}
	check(near.get("task_id") == initial_order.task_id and near.get("qty0") == initial_order.qty0 and near.get("energy_paid") == initial_order.energy_paid and int(other.line) == 0, "ordre voisin inchangé")
	var reload := GameState.from_dict(JSON.parse_string(JSON.stringify(a.snapshot())))
	check(reload.employee(miner.id).talent == miner.talent and reload.team_of_line(b.id, 1).size() == 2, "rechargement de la ligne")
	check(reload.building_by_id(b.id).lines[1].queue.size() == 1, "un seul ordre rechargé")
	finish()


func pc_menus() -> void:
	for destination: String in ["companies", "finance", "employees", "market", "profile", "shop", "settings", "ranking", "notifications"]:
		game._on_nav_pressed(destination)
		await settle()
		var surface: Node   # EW-069 : les notifications sont une petite fenêtre sur leur propre couche
		match destination:
			"companies", "finance": surface = game._panel
			"employees": surface = game._panel if game._emp_panel.active else null
			"market": surface = game._market_panel
			"notifications": surface = game._notif_panel
			_: surface = game._info_panel
		check(is_instance_valid(surface) and (surface.visible if surface is CanvasLayer else surface.is_visible_in_tree()), "Accès PC " + destination)
		if destination == "notifications" and surface:
			surface.close()
		else:
			game._close_all_screens()
		await settle()


func open_order(view: ParcelView) -> void:
	# EW-069 : une ligne libre montre son formulaire dans le panneau de droite, sans employé et sans seconde fenêtre.
	await settle()
	check(view._desk is LinesView and is_instance_valid(view._desk.form) and view._desk.form.is_visible_in_tree(), "formulaire ouvert")


func compose(dlg: OrderDialog, miner: Dictionary, ids: Array) -> void:
	check(dlg._go.disabled, "un employé requis")
	dlg._set_qty(2)
	await hit(dlg._crew_open)
	var first := dlg._crew_box.find_child("Select%d" % int(ids[0]), true, false) as Button
	await hit(first)
	await hit(button(view_of(dlg), "Annuler"))
	check(dlg._crew.is_empty() and dlg._go.disabled, "fermeture de l’affectation sans modifier le brouillon")
	await hit(dlg._crew_open)
	for id in ids:
		var action := dlg._crew_box.find_child("Select%d" % int(id), true, false) as Button
		await hit(action)
	check(dlg._crew == ids and not dlg._crew_accept.disabled, "sélection par ligne")
	await snap("equipe")
	var portrait := dlg._crew_box.find_child("Portrait%d" % int(miner.id), true, false) as Control
	if portrait:
		await hit(portrait.find_children("*", "Button", true, false)[0])
	var profile := get_tree().root.get_node_or_null("EmployeeDetailLayer/EmployeeDetails")
	check(is_instance_valid(profile), "fiche du mineur")
	if profile:
		await snap("fiche")
		await hit(profile.close_button)
	await hit(dlg._crew_accept)
	check(dlg._crew == ids and dlg.parsed_qty() == 2 and dlg._go.is_visible_in_tree() and not dlg._go.disabled, "retour au brouillon intact")


## Fenêtre qui porte le formulaire : ses boutons sont au bas du panneau, hors du formulaire.
func view_of(dlg: OrderDialog) -> Control:
	return dlg.foot


func finish() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.ew041Result = %d" % failures, true)
	print("EW041 DONE ", failures, " / ", checks)
	get_tree().quit(1 if failures else 0)
