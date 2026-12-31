extends "res://empire/tests/gameplay_ui_test.gd"
## Client d'intégration pour le monde de recette de server/test/finance.test.js.

class HistoryStub extends RemoteAuthority:
	signal replied(data: Dictionary)

	func cash_history() -> Dictionary:
		return await replied


# Utilise la position rendue du point, y compris dans les séries denses.
func _pick(chart: FinanceChart, i: int) -> void:
	var local := chart._point(i, chart._area())
	var screen := root.get_final_transform() * (chart.get_global_transform() * local)
	for down in [true, false]:
		if root.size.x < 1100 and DisplayServer.get_name() != "headless":
			var finger := InputEventScreenTouch.new()
			finger.position = screen
			finger.pressed = down
			Input.parse_input_event(finger)
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = down
			mouse.position = screen
			mouse.global_position = screen
			root.push_input(mouse)
		await process_frame
	await settle()
	check(chart.chosen == i, "point %d sélectionné dans la série de %d" % [i + 1, chart.points.size()])


## Licencier depuis la fiche, sur le vrai serveur : la confirmation annonce le bureau, puis l'équipe et le marché se mettent à jour.
func _dismiss_online(game: Node) -> void:
	game._go_back()
	game._on_notification_activated({"target":{"type":"menu","id":"employees","employee_id":1000000}})
	await settle()
	var person: Dictionary = game._state().employee(1000000).duplicate()
	await press(game._panel.window.find_child("Dismiss", true, false))
	var ask: NightDialog = game._info_panel.dialog
	check(ask.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return "bureau de recrutement" in l.text), "le retour au bureau est annoncé")
	await press(ask.foot.find_child("DismissConfirm", true, false))
	for i in 100:
		if game._state().employee(1000000).is_empty():
			break
		await create_timer(0.1).timeout
	check(game._state().employee(1000000).is_empty() and game._info_panel == null, "employé licencié en ligne")
	var office: Array = game._state().listings.filter(func(l: Dictionary) -> bool: return int(l.id) < -1 and l.kind == "employee" and l.employee.name == person.name and l.employee.talent == person.talent)
	check(office.size() == 1, "proposé au bureau de recrutement")


func _exceptional_history(panel: CompaniesPanel) -> void:
	var report := panel.report
	var stub := HistoryStub.new(root, "")
	report.set_history({})
	check(report._status.text == "Aucun solde disponible." and not report.chart.visible, "série vide")
	report.refresh(stub, 17)
	check(report._loading and report._status.text == "Chargement de la trésorerie…", "historique en cours")
	stub.replied.emit({"error": "indisponible"})
	await settle()
	check(report._retry.is_visible_in_tree() and report._status.text == "Historique indisponible.", "échec de récupération")
	await press(report._retry)
	check(report._loading and not report._retry.visible, "nouvelle requête au toucher de Réessayer")
	var large := 123456789012345
	var point := {"day":"2026-01-08", "cents":large}
	stub.replied.emit({"since":point.day, "points":[point]})
	await settle()
	check(report._peak.text == FinanceReport.money(large) and report._variation.text == "–", "un point sans ouverture et grand montant")
	check(report._status.visible and report._status.text.ends_with("08/01/2026"), "indication de l’historique partiel")
	var second := {"day":"2026-01-09", "cents":large}
	point.opening_cents = large + 83
	report.set_history({"since":point.day, "points":[point,second]})
	panel.update_wallet(large, 9876543)
	await settle()
	check(report.chart.high == report.chart.low and report._variation.text == FinanceReport.money(-83), "série plate et ouverture supérieure au maximum tracé")
	var bounds := panel.get_global_rect()
	for target: Control in [report._peak, report._variation, report._balance, report._pay, panel.window.tab_button("transactions"), report._periods.get_child(3)]:   # EW-069 : soldes dans la barre du haut
		check(bounds.encloses(target.get_global_rect()), "grand montant contenu dans l’écran · " + str(target.name))
	await _pick(report.chart, 0)
	stub.dispose()


func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--server"):   # le journal et les 90 clôtures viennent du monde de recette
		printerr("ÉCHEC : --server manquant. Lancer cette suite par server/test/finance.test.js.")
		quit(1)
		return
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
		UiTheme.preview_phone = true
	var pos := args.find("--capture-dir")
	if pos >= 0:
		output = args[pos + 1]
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	await settle()
	var nav: Dictionary = game._hud._nav_buttons
	check(nav.keys() == ["map","companies","stocks","market","finance","ranking"], "six commandes")
	await snap("01-navigation")
	await press(nav.finance)
	var panel: CompaniesPanel = game._panel
	var report := panel.report
	while report._loading:
		await process_frame
	check(panel.tab == "evolution" and report._history.size() == 90, "Évolution et historique privé du serveur")
	if report._history.size() != 90:
		quit(1)
		return
	check(report._balance.text == FinanceReport.money(game._state().cash()), "solde du compte")
	check(report.chart.chosen == 4, "sélection initiale de la dernière clôture")
	await _pick(report.chart, 0)
	await snap("17_Evolution")
	for i in 4:
		await press(report._periods.get_child(i))
		var n: int = [5,15,30,90][i]
		check(report._points.size() == n and report.period == n, "période %d" % n)
		check(int(report._points.back().cents) == game._state().cash(), "clôture = solde du HUD")
		var cash := int(report._points.back().cents)
		check(game._hud._money_label.text == (Money.grouped(cash / 100) if UiTheme.narrow_layout() else Money.amount(cash)), "montant visible du HUD")   # EW-069 : sans les centimes sur téléphone
		var peak := int(report._points.front().cents)
		for point: Dictionary in report._points:
			peak = maxi(peak, int(point.cents))
		var delta := int(report._points.back().cents) - int(report._points.front().opening_cents)
		var variation := FinanceReport.money(delta, true)
		check(report._period_label.text == "Sur %d jours" % n and report._variation.text == variation, "variation sur l’ouverture, %d jours" % n)
		check(report._peak.text == FinanceReport.money(peak) and report._balance.text == FinanceReport.money(game._state().cash()), "maximum des clôtures et solde")
		if n == 90:
			check(delta < 0, "variation négative sur le monde de recette")
			for index in [0, 1, 44, 88, 89]:
				await _pick(report.chart, index)
				check(report.chart.bubble.begins_with(FinanceChart.date_fr(report._points[index].day) + " UTC"), "cartouche du jour sélectionné")
	await press(report._periods.get_child(2))
	await press(report.chart)
	check(report.chart.chosen >= 0 and report.chart.chosen < 29, "toucher un point historique")
	await snap("02-finance")
	var chosen := report.chart.chosen   # la courbe est refaite à chaque retour sur l’onglet : retenir le choix avant de la quitter
	await press(panel.window.tab_button("transactions"))
	check(panel.tab == "transactions" and panel == game._panel, "journal dans Finance")
	while panel.journal._loading:
		await process_frame
	await snap("18_Transactions")
	var payroll := panel.journal.entries.filter(func(tx: Dictionary) -> bool: return tx.reason == "Salaires")
	check(not payroll.is_empty(), "paie disponible dans le journal")
	if not payroll.is_empty():
		await press(panel.journal._buttons[int(payroll[0].seq)])
		await snap("19_Salaires")
	await press(panel.window.tab_button("evolution"))
	check(panel.report == report and report.chart.chosen == chosen and report.period == 30, "retour au rapport et à sa sélection")
	await _exceptional_history(panel)
	game._go_back()
	await press(nav.companies)
	panel = game._panel
	await press(panel.window.tab_button("employees"))
	check(is_instance_valid(game._emp_panel) and game._emp_panel.active and panel == game._panel, "employés dans la même fenêtre")
	await press(panel.window.tab_button("companies"))
	game._go_back()
	game._on_notification_activated({"target":{"type":"menu","id":"employees","employee_id":1000000}})
	await settle()
	check(game._panel.tab == "employees" and game._emp_panel.person == 1000000 and game._emp_panel._box.find_child("Employee1000000", true, false) != null, "notification vers l'employé")
	game._go_back()
	var search: SearchBar = game._search
	search.set_text("blé")
	search.run_now()
	search.open_modal("stock")
	await settle()
	var buttons := search._modal._list.find_children("Go", "Button", true, false)
	check(not buttons.is_empty(), "recherche de blé dans un entrepôt")
	if not buttons.is_empty():
		await press(buttons[0])
		check(is_instance_valid(game._stocks) and game._stocks.is_visible_in_tree(), "inventaire depuis la recherche")
		# EW-069 : la fiche de vente du produit cherché est ouverte à droite, sans bouton « Vendre » à toucher d'abord.
		var sheet: ProductSheet = game._stocks.desk.sheet
		check(sheet != null and sheet._info.id == game._stocks.desk.product, "vente du produit de la recherche")
		check(sheet != null and sheet._go.is_visible_in_tree() and sheet._qty_edit.is_visible_in_tree(), "formulaire partagé de vente sur le stock sélectionné")

	if output.is_empty():   # EW-070 : en captures, les tailles suivantes relisent cet employé
		await _dismiss_online(game)
	print("EW-005 · EW-033 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
