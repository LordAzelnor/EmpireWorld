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


func jobs_of(panel: CompaniesPanel, pid: int) -> Array:
	for plot: Dictionary in panel._info.plots:
		if int(plot.id) == pid:
			return plot.works
	return []


## Pastilles de chantier affichées, dans l'ordre.
func work_chips(panel: CompaniesPanel) -> Array:
	return panel.parcels._works.map(func(work: Array) -> NightKit.Chip: return work[0])


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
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
	# EW-069 : l'énergie tient dans une petite fenêtre ancrée à l'éclair, les parcelles ont leur grande fenêtre.
	var popup: Node = game._popup()
	check(popup != null and popup._title == "Énergie" and count == [1,0], "éclair vers Énergie, une action")
	popup.close()
	await settle()
	for child: Control in pin.get_child(0).get_child(0).get_children():
		var previous := int(count[1])
		await press(child)
		check(is_instance_valid(game._panel) and game._panel.tab == "companies" and count == [1,previous+1], "icône et compteur vers Mes parcelles")
		game._close_panel()
		await settle()
	if root.size.x >= 1100:
		energy.grab_focus()
		await key(KEY_TAB)
		check(root.gui_get_focus_owner() == pin, "Tab de l’éclair au pointeur")
		var previous_activations := int(count[1])
		await key(KEY_ENTER)
		check(count == [1,previous_activations + 1] and is_instance_valid(game._panel), "Entrée active le pointeur une fois")
		game._close_panel()
		await settle()
	await press(pin)
	var panel: CompaniesPanel = game._panel
	if panel == null:
		check(false, "liste ouverte")
		quit(1)
		return
	check(jobs_of(panel, 570).is_empty() and jobs_of(panel, 46).is_empty(), "production et emplacement libre dans le classement habituel")
	command("UpgradeBuilding", {"parcel_id":570, "building_id":a.state.building_on(570,1).id})
	await settle()
	check(jobs_of(panel, 570).size() == 1 and jobs_of(panel, 570)[0].name == "Supermarché" and work_chips(panel).size() == 1, "chantier au deuxième emplacement, liste ouverte")
	command("UpgradeHq", {"epoch":a.state.plot_state(570).get("epoch",0), "enterprise_id":a.state.owners[570], "kind":"warehouse", "target":1, "parcel_id":570, "slot":0})
	await settle()
	if jobs_of(panel, 570).size() != 2 or work_chips(panel).size() != 2:
		check(false, "deux chantiers localisés")
		quit(1)
		return
	var jobs := jobs_of(panel, 570)
	var row := panel._box.find_child("Plot570", true, false) as Control
	check(row.global_position.y < (panel._box.find_child("Plot46", true, false) as Control).global_position.y and int(jobs[0].left) <= int(jobs[1].left), "parcelle en travaux d’abord, chantier le plus proche en tête")
	for i in 2:   # EW-069 : chaque chantier a sa pastille, au lieu de « +1 autre chantier »
		var said: String = work_chips(panel)[i].sub.text
		check(said.contains(str(jobs[i].name)) and said.contains(str(jobs[i].action).to_lower()), "opération et bâtiment du chantier %d" % (i + 1))
	check(jobs_of(panel, 46).is_empty(), "production seule maintenue dans le classement")
	await snap("03-chantiers")
	await press(row.find_child("Terrain", true, false))
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570, "ouvrir la bonne exploitation")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._panel
	check(is_instance_valid(panel) and work_chips(panel).size() == 2, "retour depuis le chantier")
	var previous_text: String = work_chips(panel)[0].title.text
	a.advance(1)
	await settle()
	check(work_chips(panel)[0].title.text != previous_text, "décompte actualisé, liste ouverte")
	a.advance(int(jobs[1].left)-1)
	await settle()
	check(jobs_of(panel, 570).is_empty() and work_chips(panel).is_empty(), "fin du dernier chantier liste ouverte")
	check(panel._box.find_children("Plot570", "PanelContainer", true, false).size() == 1, "une seule rangée pour la parcelle")
	print("EW-006 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
