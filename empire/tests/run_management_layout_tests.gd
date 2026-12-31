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
	if not UiTheme.narrow_layout():   # EW-069 : entre les deux barres au lieu de 80 % de l'écran
		var frame := panel.window._panel.get_global_rect()
		var bars := panel.window.bar_limits()
		check(frame.position.y >= bars.x - 1 and frame.end.y <= bars.y + 1 and absf(frame.get_center().x - panel.size.x * 0.5) < 3.0, "liste centrée entre les deux barres")
	check(is_instance_valid(panel) and panel.tab == "companies", "entrée Entreprises depuis le HUD")
	var id := int(a.state.owners[field_plot])
	var plots := panel._box.find_children("Plot*", "PanelContainer", true, false)
	check(plots.size() == a.state.owned_count() and (UiNight.phone() or _has_label(panel._box, "multi-activités")), "une rangée par parcelle")
	var wheat := panel._box.find_child("Plot%d" % field_plot, true, false)
	var line := wheat.find_child("Line0_0", true, false) as NightKit.Chip
	check(line != null and _has_label(line, "Blé") and line.button.tooltip_text.contains("Champ de blé niv. 1"), "ligne du champ dans la rangée")
	var picture := wheat.find_children("*", "TextureRect", true, false).filter(func(shown: TextureRect) -> bool: return shown.get_parent() is NightKit.Vignette)
	check(picture.size() == 1 and picture[0].texture.resource_path.contains("field_wheat"), "visuel du bâtiment")
	# EW-069 : le solde se lit dans la barre du haut, visible au-dessus de la fenêtre sur PC, et dans l'en-tête sur téléphone (Employés).
	await snap("entreprises")
	await press(panel.window.tab_button("employees"))
	check(game._panel == panel and (panel.window.find_child("Purse", true, false) != null) == UiNight.phone(), "même fenêtre, solde près de la croix sur téléphone")
	await snap("employes")
	await _employees(panel)
	await _destinations(id)
	await _long_lists()
	print("EW-032 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func _employees(panel: CompaniesPanel) -> void:
	var staff: EmployeesPanel = game._emp_panel
	var eid := int(a.state.owners[field_plot])
	# EW-069 : la liste est à gauche, la fiche et ses actions à droite ; affecter et former remplacent la liste.
	var window := panel.window
	await choose(window.left.find_child("Filter", true, false), "Managers")
	check(_people(window).size() == 1 and _has_label(window.side, "Manager niveau") and _has_label(window.side, "Coûts"), "filtre et bonus du manager")
	await press(_button(window.foot, "Affecter"))
	await press((window.left.find_child("Post_*", true, false) as NightKit.Row).button)
	check(_has_label(window.side, a.state.enterprise(eid).name), "entreprise proposée")
	await press(_button(window.foot, "Affecter ici"))
	check(a.state.employee(manager).enterprise == eid, "manager affecté à la bonne entreprise")
	await press(_button(window.foot, "Libérer"))
	check(a.state.employee(manager).enterprise == 0, "manager libéré")
	await choose(window.left.find_child("Filter", true, false), "Extraction")
	await press((window.left.find_child("Employee%d" % second, true, false) as NightKit.Row).button)
	await press(_button(window.foot, "Affecter"))
	var quarry := window.left.find_children("Post_*", "PanelContainer", true, false).filter(func(row: NightKit.Row) -> bool: return row.title.text.contains("Carrière") or row.sub.text.contains("Carrière"))
	check(not quarry.is_empty(), "carrière proposée")
	await press(quarry[0].button)
	await press(_button(window.foot, "Affecter ici"))
	check(a.state.employee(second).assigned != 0 and a.state.employee(second).assigned != field, "affectation du salarié au bâtiment choisi")
	await press(_button(window.foot, "Libérer"))
	check(a.state.employee(second).assigned == 0, "salarié libéré")
	await press(_button(window.foot, "Former"))
	var confirm := _button(window.foot, "Lancer la formation")
	check(root.get_visible_rect().encloses(confirm.get_global_rect()), "confirmation de formation dans la fenêtre")
	check(_has_label(window.side, "Coût") and _has_label(window.side, "Durée"), "devis de formation")
	await press((window.left.find_child("Skill_commerce", true, false) as NightKit.Row).button)
	var cost := EmployeeRules.training_cost_cents(a._rs, a.state.employee(second))
	var cash := a.state.cash()
	await press(_button(window.foot, "Lancer la formation"))
	check(a.state.cash() == cash - cost and _has_label(window.side, "En formation") and _button(window.foot, "Former").disabled and _button(window.foot, "Vendre").disabled, "formation en cours et coût exact")
	# Licencier : confirmation, avertissement sur la formation, renoncement, puis départ.
	var pay := a.state.cash()
	await press(window.find_child("Dismiss", true, false))
	var ask: NightDialog = game._info_panel.dialog
	check(_has_label(ask, "Sa formation en cours sera perdue.") and _has_label(ask, "sans contrepartie"), "ce que coûte un licenciement est dit")
	check(root.get_visible_rect().encloses(ask._panel.get_global_rect()), "confirmation entière à l’écran")
	await snap("licencier")
	await press(_button(ask.foot, "Annuler"))
	check(game._info_panel == null and not a.state.employee(second).is_empty(), "renoncer garde l’employé")
	await press(window.find_child("Dismiss", true, false))
	game._go_back()
	await settle()
	check(game._info_panel == null and not a.state.employee(second).is_empty() and is_instance_valid(game._panel), "Retour ferme la confirmation, pas la fenêtre")
	await press(window.find_child("Dismiss", true, false))
	await press(_button(game._info_panel.dialog.foot, "Licencier"))
	check(a.state.employee(second).is_empty() and a.state.cash() == pay and game._info_panel == null, "licencié, sans mouvement de ducats")
	await choose(window.left.find_child("Filter", true, false), "Tous les métiers")
	staff.focus_employee(LocalAuthority.STARTER_ID)
	await settle()
	for action: Button in window.foot.find_children("*", "Button", true, false):
		if action.is_visible_in_tree():
			var face := action.get_theme_stylebox("normal")
			var words := action.get_theme_font("font").get_string_size(action.text, HORIZONTAL_ALIGNMENT_LEFT, -1, action.get_theme_font_size("font_size")).x
			check(root.get_visible_rect().encloses(action.get_global_rect()) and words + face.get_minimum_size().x <= action.size.x + 1.0, "bouton entier : " + action.text)
	check(window._aside.size.x <= window._aside.custom_minimum_size.x + 1.0, "les actions de la fiche n’élargissent pas sa colonne")
	if UiNight.phone():
		var full := root.size
		for size: Vector2i in [Vector2i(740, 360), Vector2i(667, 320), Vector2i(640, 320), full]:
			root.size = size
			for i in 10:
				await process_frame
			var recruit: Control = window.left.find_child("Recruit", true, false)
			check(window._left_scroll.get_global_rect().grow(2.0 * window.k).encloses(recruit.get_global_rect()), "« Recruter » entier en %d × %d" % [size.x, size.y])
	(window.find_child("Dismiss", true, false) as Control).grab_focus(true)
	await settle()
	await snap("fiche-au-travail")
	await press(window.find_child("Dismiss", true, false))
	check(game._info_panel == null and not a.state.employee(LocalAuthority.STARTER_ID).is_empty(), "production en cours : refus sans confirmation")
	await choose(window.left.find_child("Filter", true, false), "Managers")
	await press(_button(window.foot, "Vendre"))
	await press(staff._form._go)
	check(a.state.employee(manager).is_empty() and _people(window).is_empty() and _has_label(window.left, "Personne dans ce métier"), "mise en vente et liste filtrée vide")
	await press(window.left.find_child("Recruit", true, false))
	check(not is_instance_valid(game._panel) and game._market_panel.tab == "employees", "recrutement au marché Employés")
	game._go_back()
	await settle()
	check(not is_instance_valid(panel), "fermeture de la modale précédente")


func _destinations(eid: int) -> void:
	await press(game._hud._nav_buttons.companies)
	var panel: CompaniesPanel = game._panel
	var field_row := panel._box.find_child("Plot%d" % field_plot, true, false)
	var bare_row := panel._box.find_child("Plot%d" % bare_plot, true, false)
	check(bare_row.find_child("Warehouse", true, false) == null and _has_label(bare_row, "Construire"), "pas d’entrepôt sur le terrain nu, invitation à construire")
	await press(field_row.find_child("Warehouse", true, false).button)
	check(game._parcel_view_id == field_plot and game._parcel_view.hq_slot == 2 and game._parcel_view.section == "hq", "entrepôt du bon terrain")
	game._close_parcel_view()
	game._open_inventory(eid)
	await settle()
	check(is_instance_valid(game._stocks) and game._stocks.tab == "inventory", "stocks consolidés accessibles")
	game._go_back()
	await settle()
	await press(game._hud._nav_buttons.finance)
	check(game._panel.tab == "evolution" and game._panel.report.active and game._panel.report.chart.is_visible_in_tree(), "Finance · Évolution")
	game._go_back()
	await settle()
	game._on_search_go("stock", {"enterprise_id":eid, "product_id":"wheat"})
	await settle()
	var target: Control = game._stocks.find_child("Item_wheat", true, false)
	check(is_instance_valid(target) and game._stocks.desk.product == "wheat" and game._stocks.window._left_scroll.get_global_rect().intersects(target.get_global_rect()), "recherche vers le stock exact")
	game._go_back()
	await settle()
	a.state.parcel_development[str(field_plot)].level = 4
	_command("BuildBuilding", {"parcel_id":field_plot, "slot":1, "building_id":"orchard"})
	for index in 3:
		var pid := bare_plot if index == 2 else field_plot
		await press(game._hud._nav_buttons.companies)
		var plot_row: Control = game._panel._box.find_child("Plot%d" % pid, true, false)
		await press(plot_row.find_child("Terrain", true, false) if index == 2 else plot_row.find_child("Line%d_0" % index, true, false).button)
		if index == 2:
			await create_timer(0.8).timeout   # fondu entre la liste et le bourg
		check(is_instance_valid(game._parcel_view) and game._parcel_view_id == pid, "Voir ouvre la parcelle %d" % pid)
		if index == 1:
			check(game._activity_slot == 1, "Voir conserve le second bâtiment de la parcelle")
		game._close_parcel_view(true)
		game._close_panel()   # EW-069 : en quittant la parcelle on retrouve la liste d'où l'on venait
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
	check((UiNight.phone() or _has_label(panel._box, tail.name)) and _has_label(panel._box, "Terrain nu"), "ciblage de l’entreprise et terrains nus")
	var saved := panel._scroll.scroll_vertical
	await press(panel.window.tab_button("employees"))
	var staff: EmployeesPanel = game._emp_panel
	await staff.focus_employee(int(last.id))
	await settle()
	var card := staff._box.find_child("Employee%d" % last.id, true, false) as Control
	check(panel._scroll.scroll_vertical > 0 and _has_label(card, "Suspendu") and panel._scroll.get_global_rect().intersects(card.get_global_rect()), "effectif long, dernier employé ciblé et suspension")
	var staff_saved := panel._scroll.scroll_vertical
	await press(panel.window.tab_button("companies"))
	check(absi(panel._scroll.scroll_vertical - saved) <= 2, "position Entreprises mémorisée")
	await press(panel.window.tab_button("employees"))
	await settle()
	check(absi(panel._scroll.scroll_vertical - staff_saved) <= 2, "position Employés mémorisée")
	# États vides dans la même vue interactive, sans altérer la sauvegarde du joueur.
	var empty := game._employees_info(a.state) as Dictionary
	empty.team = []
	empty.count = 0
	staff.refresh(empty)
	check(_has_label(staff._box, "Personne dans ton équipe"), "effectif vide")
	await press(panel.window.tab_button("companies"))
	var bare := game._companies_info(a.state) as Dictionary
	bare.plots = []
	bare.pending = {}
	panel.refresh(bare)
	check(_has_label(panel._box, "Aucune parcelle") and _button(panel._box, "Trouver ma première parcelle") != null, "liste de parcelles vide")


func _people(window: NightWindow) -> Array:
	return window.left.find_children("Employee*", "PanelContainer", true, false)
