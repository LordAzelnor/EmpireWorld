extends "res://empire/tests/gameplay_ui_test.gd"

var a: LocalAuthority
var game: Node


func _initialize() -> void:
	_run.call_deferred()


func command(kind: String, payload: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " " + result.reason_code)


func key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event)
		await process_frame
	await settle()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = authority.current
	a.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Atelier des rives", "family":"agriculture"})
	a.state.society.level = 15
	a.state.society.cash = 100000000
	command("AcquireParcel", {"parcel_id":46, "price_cents":71493, "rank":1})
	command("AcquireParcel", {"parcel_id":570, "price_cents":193633, "rank":2})
	a.state.parcel_development["570"].level = 4
	command("BuildBuilding", {"parcel_id":570, "slot":0, "building_id":"orchard"})
	command("BuildBuilding", {"parcel_id":570, "slot":1, "building_id":"supermarket"})
	command("BuildBuilding", {"parcel_id":46, "slot":0, "building_id":"field_wheat"})
	var farm: int = a.state.building_on(46).id
	command("AssignEmployee", {"employee_id":1000000, "building_id":farm})
	command("StartProduction", {"parcel_id":46, "building_id":farm, "line":0, "recipe":0, "count":240})
	game._refresh_all()
	await settle()
	var energy: Button = game._hud.find_child("EnergyPill", true, false)
	var pin: Button = game._hud.find_child("ParcelPill", true, false)
	var count := [0, 0]
	game._hud.energy_pressed.connect(func() -> void: count[0] += 1)
	game._hud.properties_pressed.connect(func() -> void: count[1] += 1)
	check(not pin.get_global_rect().intersects(energy.get_global_rect()), "cibles séparées")
	await press(energy)
	check(game._info_panel is PropertyPanel and game._info_panel.energy_only and count == [1,0], "éclair vers Énergie, une action")
	game._close_info()
	await settle()
	for child: Control in pin.get_child(0).get_child(0).get_children():
		var previous := int(count[1])
		await press(child)
		check(game._info_panel is PropertyPanel and not game._info_panel.energy_only and count == [1,previous+1], "icône et compteur vers Mes parcelles")
		game._close_info()
		await settle()
	if root.size.x >= 1100:
		energy.grab_focus()
		await key(KEY_TAB)
		check(root.gui_get_focus_owner() == pin, "Tab de l’éclair au pointeur")
		var previous_activations := int(count[1])
		await key(KEY_ENTER)
		check(count == [1,previous_activations + 1] and game._info_panel is PropertyPanel, "Entrée active le pointeur une fois")
		game._close_info()
		await settle()
	await press(pin)
	var panel: PropertyPanel = game._info_panel
	if panel == null:
		check(false, "liste ouverte")
		quit(1)
		return
	check(panel.works.is_empty(), "production et emplacement libre dans le classement habituel")
	command("UpgradeBuilding", {"parcel_id":570, "building_id":a.state.building_on(570,1).id})
	await settle()
	check(panel._work_rows.has(570) and panel.works[570][0].name == "Supermarché", "chantier au deuxième emplacement, liste ouverte")
	command("UpgradeHq", {"epoch":a.state.plot_state(570).get("epoch",0), "enterprise_id":a.state.owners[570], "kind":"warehouse", "target":1, "parcel_id":570, "slot":0})
	await settle()
	if not panel._work_rows.has(570) or panel.works[570].size() != 2:
		check(false, "deux chantiers localisés")
		quit(1)
		return
	var jobs: Array = panel.works[570]
	var row: Button = panel._work_rows[570]
	check(panel._box.get_child(0).text == "▾ En travaux (1)" and int(jobs[0].left) <= int(jobs[1].left), "une parcelle, chantier le plus proche en tête")
	check(row.text.contains(jobs[0].action) and row.text.contains(jobs[0].name) and row.text.contains("+1 autre chantier"), "opération, bâtiment et second chantier")
	check(not panel.works.has(46), "production seule maintenue dans le classement")
	await snap("03-chantiers")
	await press(row)
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570, "ouvrir la bonne exploitation")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._info_panel
	check(panel._work_rows.has(570), "retour depuis le chantier")
	row = panel._work_rows[570]
	var previous_text := row.text
	a.advance(1)
	await settle()
	check(panel._work_rows.get(570) == row and row.text != previous_text, "décompte actualisé sur la même ligne")
	a.advance(int(jobs[1].left)-1)
	await settle()
	check(panel.works.is_empty() and not panel._box.get_child(0).text.contains("En travaux"), "fin du dernier chantier liste ouverte")
	var normal: Array = panel._groups["Amérique du Sud"].families["Agriculture"]
	check(normal.filter(func(plot: Dictionary) -> bool: return plot.id == 570).size() == 1, "une seule occurrence dans le groupe d’origine")
	print("EW-006 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
