extends "res://empire/tests/gameplay_ui_test.gd"
## EW-032. Navigation et transactions dans le vrai client, sur une partie locale isolée.

var game: Node
var a: LocalAuthority
var field_plot: int
var bare_plot: int
var field: int
var manager: int
var second: int


func _initialize() -> void:
	_run.call_deferred()


func _button(node: Node, prefix: String) -> Button:
	for b: Button in node.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion() and b.text.begins_with(prefix):
			return b
	return null


func _has_label(node: Node, part: String) -> bool:
	for l: Label in node.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text.contains(part):
			return true
	return false


func _command(kind: String, data: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " " + result.reason_code)


func _acquire(family: String) -> int:
	for plot: Dictionary in a.world().parcels:
		if plot.family != family or plot.rarity != "H" or not str(plot.family2).is_empty():
			continue
		var quote := AcquisitionRules.check(a._rs, a.state, plot)
		if quote.ok:
			_command("AcquireParcel", {"parcel_id":plot.id, "rank":a.state.owned_count()+1, "price_cents":quote.price})
			return int(plot.id)
	check(false, "terrain disponible pour " + family)
	return -1


func _hire(role: String, family: String = "") -> int:
	for l: Dictionary in a.state.listings:
		if int(l.id) > -2 or l.employee.role != role or (family != "" and l.employee.spec != family):
			continue
		_command("BuyListing", {"listing_id":l.id, "qty":1})
		return int(a.state.employees.back().id)
	check(false, "recrue de test disponible")
	return -1


func _setup_state() -> void:
	_command("ResetGame", {})
	_command("FoundSociety", {"name":"des Rives", "family":"agriculture"})
	a.state.society.level = 25
	a.state.society.cash = 30000000
	field_plot = _acquire("agriculture")
	bare_plot = _acquire("agriculture")
	var mine := _acquire("extraction")
	_command("BuildBuilding", {"parcel_id":field_plot, "building_id":"field_wheat"})
	_command("BuildBuilding", {"parcel_id":mine, "building_id":"quarry"})
	a.state.plot_state(field_plot).services["warehouse"] = {"slot":2, "level":1, "upgrade_to":0, "upgrade_left":0}
	field = int(a.state.building_on(field_plot).id)
	_command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":field})
	_command("StartProduction", {"parcel_id":field_plot,"line":0,"recipe":0,"count":40})
	a.advance(1)
	second = _hire("worker", "extraction")
	manager = _hire("manager")
	StockRules.deposit(a.state, int(a.state.owners[field_plot]), "wheat", 17)
	await settle()


func _run() -> void:
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	UiTheme.preview_phone = root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	await _setup_state()
	if errors:
		quit(1)
		return
	await press(game._hud._nav_buttons.companies)
	var panel: CompaniesPanel = game._panel
	if not UiTheme.narrow_layout():
		var frame: Control = panel.get_child(1)
		check(frame.get_global_rect().size.distance_to(panel.size * UiTheme.WINDOW_SHARE) < 3.0, "taille de la liste à 80 %")
	check(is_instance_valid(panel) and panel.tab == "companies", "entrée Entreprises depuis le HUD")
	var id := int(a.state.owners[field_plot])
	var company := panel._box.get_node("Company%d" % id)
	var plots := company.find_children("Plot*", "PanelContainer", true, false)
	check(plots.size() == a.state.owned_count() and _has_label(company, "Multi-activités"), "une rangée par parcelle")
	var wheat := company.find_child("Plot%d" % field_plot, true, false).find_child("Activity0", true, false) as Button
	check(wheat.text.contains("Champ") and wheat.text.contains("Niv."), "fiche compacte du bâtiment")
	if UiTheme.window_size().x > 740:
		check(wheat.icon is AtlasTexture and wheat.icon.atlas.resource_path.ends_with("/field_wheat.webp"), "visuel du bâtiment")
	check(panel._cash_label.text == Money.amount(a.state.cash()), "solde de la partie")
	await snap("entreprises")
	await press(panel._tabs.employees)
	check(game._panel == panel and panel._wallet.visible != UiTheme.narrow_layout(), "même modale, solde affiché sur PC et masqué sur téléphone")
	await snap("employes")
	await _employees(panel)
	await _destinations(id)
	await _long_lists()
	print("EW-032 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func _employees(panel: CompaniesPanel) -> void:
	var staff: EmployeesPanel = game._emp_panel
	var eid := int(a.state.owners[field_plot])
	await press(_button(staff._bar_holder, "Managers"))
	check(staff._box.get_child_count() == 1 and _has_label(staff._box, "Manager niv.") and _has_label(staff._box, "Coûts"), "filtre et bonus du manager")
	await press(_button(staff._box, "Affecter"))
	await press(_button(staff._picker, a.state.enterprise(eid).name))
	check(a.state.employee(manager).enterprise == eid, "manager affecté à la bonne entreprise")
	await press(_button(staff._box, "Libérer"))
	check(a.state.employee(manager).enterprise == 0, "manager libéré")
	await press(_button(staff._bar_holder, "Extraction"))
	var card := staff._box.get_node("Employee%d" % second)
	await press(_button(card, "Affecter"))
	await press(_button(staff._picker, "Carrière"))
	check(a.state.employee(second).assigned != 0 and a.state.employee(second).assigned != field, "affectation du salarié au bâtiment choisi")
	card = staff._box.get_node("Employee%d" % second)
	await press(_button(card, "Libérer"))
	check(a.state.employee(second).assigned == 0, "salarié libéré")
	card = staff._box.get_node("Employee%d" % second)
	await press(_button(card, "Former"))
	var sheet := staff._training
	var confirm := _button(sheet, "Lancer la formation")
	check(root.get_visible_rect().encloses(confirm.get_global_rect()), "confirmation de formation dans la fenêtre")
	check(_has_label(sheet, "Coût") and _has_label(sheet, "Durée"), "devis de formation")
	var skill := sheet.find_child("Skill_commerce", true, false) as Button
	await press(skill)
	var cost := EmployeeRules.training_cost_cents(a._rs, a.state.employee(second))
	var cash := a.state.cash()
	await press(_button(staff._training, "Lancer la formation"))
	card = staff._box.get_node("Employee%d" % second)
	check(a.state.cash() == cash - cost and _has_label(card, "En formation") and _button(card, "Former").disabled and _button(card, "Vendre").disabled, "formation en cours et coût exact")
	await press(_button(staff._bar_holder, "Managers"))
	await press(_button(staff._box, "Vendre"))
	await press(_button(game._price_dialog, "Publier l’annonce"))
	check(a.state.employee(manager).is_empty() and _has_label(staff._box, "Aucun employé"), "mise en vente et liste filtrée vide")
	await press(staff._market_btn)
	check(not is_instance_valid(game._panel) and game._market_panel.tab == "employees", "recrutement au marché Employés")
	game._go_back()
	await settle()
	check(not is_instance_valid(panel), "fermeture de la modale précédente")


func _destinations(eid: int) -> void:
	await press(game._hud._nav_buttons.companies)
	var panel: CompaniesPanel = game._panel
	var card := panel._box.get_node("Company%d" % eid)
	var field_row := card.find_child("Plot%d" % field_plot, true, false)
	var bare_row := card.find_child("Plot%d" % bare_plot, true, false)
	check(bare_row.find_child("Warehouse", true, false).disabled, "entrepôt indisponible sur le terrain nu")
	await press(field_row.find_child("Warehouse", true, false))
	check(game._parcel_view_id == field_plot and game._parcel_view.hq_slot == 2 and game._parcel_view.section == "hq", "entrepôt du bon terrain")
	game._close_parcel_view()
	game._open_inventory(eid)
	await settle()
	check(is_instance_valid(game._stocks) and game._stocks.tab == "inventory", "stocks consolidés accessibles")
	game._go_back()
	await settle()
	await press(game._hud._nav_buttons.finance)
	check(game._panel.tab == "evolution" and game._panel.report.is_visible_in_tree(), "Finance · Évolution")
	game._go_back()
	await settle()
	game._on_search_go("stock", {"enterprise_id":eid, "product_id":"wheat"})
	await settle()
	var target: Control = game._stocks.find_child("Productwheat", true, false)
	check(is_instance_valid(target) and game._stocks._scroll.get_global_rect().intersects(target.get_global_rect()), "recherche vers le stock exact")
	game._go_back()
	await settle()
	a.state.parcel_development[str(field_plot)].level = 4
	_command("BuildBuilding", {"parcel_id":field_plot, "slot":1, "building_id":"orchard"})
	for index in 3:
		var pid := bare_plot if index == 2 else field_plot
		await press(game._hud._nav_buttons.companies)
		card = game._panel._box.get_node("Company%d" % eid)
		var plot_row := card.find_child("Plot%d" % pid, true, false)
		await press(plot_row.find_child("Terrain" if index == 2 else "Activity%d" % index, true, false))
		check(is_instance_valid(game._parcel_view) and game._parcel_view_id == pid, "Voir ouvre la parcelle %d" % pid)
		if index == 1:
			check(game._activity_slot == 1, "Voir conserve le second bâtiment de la parcelle")
		game._close_parcel_view(true)
		await settle()


func _long_lists() -> void:
	for i in 9:
		_hire("worker")
	for family in ["transformation", "commerce", "services_tech"]:
		_acquire(family)
	var last: Dictionary = a.state.employees.back()
	last.name = "Alexandre de Saint-Laurent du Grand Atelier"
	last.suspended = true
	await press(game._hud._nav_buttons.companies)
	var panel: CompaniesPanel = game._panel
	var tail: Dictionary = a.state.enterprises.back()
	tail.name = "Compagnie des ateliers et comptoirs du Grand Est"
	game._refresh_management(a.state)
	await panel.focus_company(int(tail.id))
	await settle()
	check(_has_label(panel._box, tail.name) and _has_label(panel._box, "Aucun bâtiment d’activité"), "ciblage de l’entreprise et terrains nus")
	var saved := panel._scroll.scroll_vertical
	await press(panel._tabs.employees)
	var staff: EmployeesPanel = game._emp_panel
	await staff.focus_employee(int(last.id))
	await settle()
	var card := staff._box.get_node("Employee%d" % last.id)
	check(panel._scroll.scroll_vertical > 0 and _has_label(card, "Suspendu") and panel._scroll.get_global_rect().intersects(card.get_global_rect()), "effectif long, dernier employé ciblé et suspension")
	var staff_saved := panel._scroll.scroll_vertical
	await press(panel._tabs.companies)
	check(absi(panel._scroll.scroll_vertical - saved) <= 2, "position Entreprises mémorisée")
	await press(panel._tabs.employees)
	check(absi(panel._scroll.scroll_vertical - staff_saved) <= 2, "position Employés mémorisée")
	# États vides dans la même vue interactive, sans altérer la sauvegarde du joueur.
	var empty := game._employees_info(a.state) as Dictionary
	empty.team = []
	empty.count_text = "0/%d employés" % a._rs.max_employees(a.state.level())
	staff.refresh(empty)
	check(_has_label(staff._box, "Aucun employé"), "effectif vide")
	await press(panel._tabs.companies)
	panel.refresh({"cash_amount":Money.amount(a.state.cash()), "enterprises":[], "stock":[]})
	check(_has_label(panel._box, "Aucune entreprise"), "liste d’entreprises vide")
