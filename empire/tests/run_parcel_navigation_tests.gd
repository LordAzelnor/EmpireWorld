extends "res://empire/tests/run_parcel_v3_tests.gd"
## EW-050 • navigation réelle, instantanés locaux et absence de mélange entre terrains.

func stats(group: String) -> Dictionary:
	for part: Dictionary in game._parcel_view._info.stats:
		if part.title == group:
			var values := {}
			for pair in part.rows:
				values[pair[0]] = pair[1]
			return values
	return {}


func check_list() -> void:
	var panel: CompaniesPanel = game._panel
	check(is_instance_valid(panel) and panel.tab == "companies", "annuaire ouvert depuis les deux menus")
	if not is_instance_valid(panel):
		return
	check(panel.window.tab_button("companies").text == "Parcelles" and panel.window.tab_button("employees").text == "Employés", "libellés des onglets")
	check(panel._info.plots.map(func(plot: Dictionary) -> int: return int(plot.id)) == game._companies_info(a.state).plots.map(func(plot: Dictionary) -> int: return int(plot.id)), "modèle identique")
	for pid in [plot_a, plot_b]:
		check(panel.find_child("Plot%d" % pid, true, false) != null, "parcelle %d présente" % pid)
	await create_timer(0.25).timeout   # la fenêtre a fini de glisser
	var frame := panel.window._panel.get_global_rect()
	var bars := panel.window.bar_limits()   # EW-069 : entre les deux barres sur PC, toute la hauteur utile sur téléphone
	check(root.get_visible_rect().grow(1).encloses(frame) and absf(frame.get_center().x - panel.size.x * 0.5) < 3 and (UiNight.phone() or frame.position.y >= bars.x - 1 and frame.end.y <= bars.y + 1), "dimensions et centrage de la fenêtre")


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport")+1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]),int(dims[1]))
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	UiTheme.preview_phone = root.size.y <= 500
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	rs = a._rs
	cmd("ResetGame", {})
	cmd("FoundSociety", {"name":"Recette des parcelles","family":"agriculture"})
	a.state.society.level = 30
	a.state.society.cash = 300000000
	var id := a.state.company_id()
	buy(plot_b)
	buy(plot_a)
	a.state.plot_state(plot_a).level = 6
	a.state.plot_state(plot_a).services["warehouse"] = {"slot":1,"level":3,"upgrade_to":0,"upgrade_left":0}
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"field_wheat","slot":0})
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"orchard","slot":1})
	var orchard := a.state.building_on(plot_a, 1)
	cmd("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":orchard.id})
	orchard.cycles = 12
	StockRules.deposit(a.state, id, "wheat", 37, plot_a)
	game._refresh_all()
	await settle()
	var mine: Array = game._profile_land({"is_player":true})
	check(mine.size()==2, "profil limité aux parcelles possédées")
	var first_plot: Dictionary = mine.filter(func(item: Dictionary)->bool: return int(item.id)==plot_a)[0]
	check(first_plot.level==6 and first_plot.buildings.has(["Entrepôt",3]) and not first_plot.has("stock"),"terrain de A sans ses stocks")
	var world: Button = game._hud._nav_buttons.companies
	check(world.find_child("Caption", true, false).text == "Parcelles" and world.accessibility_name.begins_with("Parcelles"), "libellé sur la carte")
	await press(world)
	await check_list()
	var panel: CompaniesPanel = game._panel
	await press(panel.window.tab_button("employees"))
	check(is_instance_valid(game._emp_panel) and panel.tab == "employees", "onglet Employés préservé")
	await press(panel.window.tab_button("companies"))
	var row := panel.find_child("Plot%d" % plot_a, true, false)
	await press(row.find_child("Line1_0", true, false).button)
	check(game._parcel_view_id == plot_a and game._activity_slot == 1, "verger de la première parcelle")
	var view: ParcelView = game._parcel_view
	if UiNight.phone():   # EW-069 : la fenêtre de la ligne prend tout l'écran du téléphone
		game._go_back()
		await settle()
	await press(game._hud._nav_buttons["p:stats"])
	check(view.section == "stats" and view._plot_sheet.visible and not is_instance_valid(game._panel), "Entreprise ouvre la fiche locale")
	var here := stats("Cette parcelle")
	check(here.get("Bâtiments d’activité") == "2 / 2" and here.get("Employés affectés") == "1" and here.get("Cycles terminés") == "12", "totaux locaux sur deux bâtiments")
	var capacity_a := GameState.Land.capacity(rs, 6, 3) - rs.warehouse_capacity(0)
	check(StockRules.total(a.state,"wheat") == 37 and capacity_a > 0, "blé dans le stock commun")
	check(here.get("Places apportées au stock commun") == Money.grouped(capacity_a) and stats("Services de la parcelle").get("Entrepôt") == "Niv. 3", "contribution de l’entrepôt de A au stock commun")
	check(stats("Ce bâtiment").get("Type") == "Verger", "bâtiment sélectionné")
	await press(game._hud._nav_buttons["p:parcels"])
	await check_list()
	game._go_back()
	await settle()
	check(game._parcel_view == view and view.section == "stats" and game._activity_slot == 1 and not is_instance_valid(game._panel), "retour au même endroit")
	await press(game._hud._nav_buttons["p:parcels"])
	panel = game._panel
	row = panel.find_child("Plot%d" % plot_b, true, false)
	await press(row.find_child("Terrain", true, false))
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == plot_b, "changement de terrain")
	await press(game._hud._nav_buttons["p:stats"])
	here = stats("Cette parcelle")
	check(here.get("Bâtiments d’activité") == "0 / 1" and here.get("Employés affectés") == "0" and here.get("Cycles terminés") == "0", "terrain nu sans chiffres du verger")
	check(StockRules.total(a.state,"wheat") == 37, "même stock commun depuis B")
	check(here.get("Places apportées au stock commun") == "0" and stats("Services de la parcelle").get("Entrepôt") == "Non construit", "B ne contribue pas via l’entrepôt de A")
	check(stats("Ce bâtiment").is_empty() and stats("Toute l’entreprise").get("Parcelles") == "2", "totaux globaux séparés")
	await press(game._hud._nav_buttons["p:parcels"])
	row = game._panel.find_child("Plot%d" % plot_a, true, false)
	await press(row.find_child("Warehouse", true, false).button)
	check(game._parcel_view_id == plot_a and game._parcel_view.hq_slot == 1, "accès à l’entrepôt de la parcelle choisie")
	game._open_parcel_view(1629)
	await settle()
	check(not game._hud._nav_buttons.has("p:stats"), "aucun accès aux statistiques d’un terrain libre")
	await press(game._hud._nav_buttons["p:parcels"])
	await check_list()
	game._go_back()
	await settle()
	check(game._parcel_view_id == 1629, "retour au terrain libre")
	print("EW-050 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
