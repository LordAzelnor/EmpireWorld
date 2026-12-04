extends "res://empire/tests/gameplay_ui_test.gd"
## Client d'intégration pour le monde de recette de server/test/finance.test.js.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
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
	check(nav.keys() == ["map","companies","market","finance","ranking"], "cinq commandes")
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
	for i in 4:
		await press(report._periods.get_child(i))
		var n: int = [5,15,30,90][i]
		check(report._points.size() == n and report.period == n, "période %d" % n)
		check(int(report._points.back().cents) == game._state().cash(), "clôture = solde du HUD")
		check(game._hud._money_label.text == Money.format_short(report._points.back().cents), "montant visible du HUD")
	await press(report._periods.get_child(2))
	await press(report.chart)
	check(report.chart.chosen >= 0 and report.chart.chosen < 29, "toucher un point historique")
	await snap("02-finance")
	await press(panel._tabs.stocks)
	check(panel.tab == "stocks" and panel == game._panel, "inventaire dans Finance")
	game._go_back()
	await press(nav.companies)
	panel = game._panel
	await press(panel._tabs.employees)
	check(is_instance_valid(game._emp_panel) and game._emp_panel.is_visible_in_tree() and panel == game._panel, "employés dans la même fenêtre")
	await press(panel._tabs.companies)
	game._go_back()
	game._on_notification_activated({"target":{"type":"menu","id":"employees","employee_id":1000000}})
	await settle()
	check(game._panel.tab == "employees" and game._emp_panel._box.has_node("Employee1000000"), "notification vers l'employé")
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
		var eid: int = game._state().enterprises[0].id
		check(game._panel.tab == "stocks" and game._panel._focus == {"eid":eid,"product":"wheat"}, "entreprise et produit sélectionnés")
		var row: Control = game._panel.find_child("stock_%d_wheat" % eid,true,false)
		await press(row.find_children("*","Button",true,false)[0])
		check(game._sell_from_eid == eid and is_instance_valid(game._sale_overlay), "action de vente sur le stock sélectionné")
	print("EW-005 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
