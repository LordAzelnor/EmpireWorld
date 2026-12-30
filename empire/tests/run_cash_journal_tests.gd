extends "res://empire/tests/gameplay_ui_test.gd"
## Parcours local et reprise d’un journal sur plusieurs jours UTC.
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var a: LocalAuthority = authority.current
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame"))
	var now := roundi(Time.get_unix_time_from_system()*1000)
	a.cash_time_ms = now-4*86400000
	a.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Levant","family":"agriculture"}))
	for day in 3:
		a.cash_time_ms = now-(3-day)*86400000
		a.submit(GameCommand.make("ClaimDaily", {"date":Time.get_date_string_from_unix_time(a.cash_time_ms/1000)}))
	a.cash_time_ms = now
	var purchased: GameCommand
	for listing: Dictionary in a.state.listings.duplicate():
		if listing.kind == "employee" and a.state.employees.size() < 3:
			a.submit(GameCommand.make("BuyListing", {"listing_id":listing.id}))
		elif listing.kind == "product" and listing.qty > 0:
			purchased = GameCommand.make("BuyListing", {"listing_id":listing.id,"qty":1})
			a.submit(purchased)
	a.cash_mode = "away"
	a._pay_wages()
	a.cash_mode = "hand"
	a.cash_time_ms = 0
	var count := a.state.cash_entries.size()
	check(count > 3, "journal des opérations réelles")
	var latest: Dictionary = a.state.cash_entries.back()
	check(latest.reason == "Salaires" and latest.has("details") and latest.details.employees.size() == a.state.employees.size(), "paie historique détaillée")
	var payroll := 0
	for person: Dictionary in latest.details.employees:
		payroll += int(person.wage)
	check(payroll == -int(latest.net), "détail de paie au centime")
	check(int(latest.after_cents) == a.state.cash(), "solde de clôture")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(a.state.to_dict())))
	var restarted := LocalAuthority.new()
	restarted.setup(a._rs, a._seed, "", a._world)
	restarted.state = restored
	restarted.restore_holding()
	var again := restarted.submit(purchased)
	check(again.replayed and again.accepted and restored.cash_entries.size()==count and restored.cash()==a.state.cash(), "rejeu après reprise sans deuxième débit")
	check(restored.cash_entries.size() == count and int(restored.cash_entries.back().seq)==int(latest.seq), "persistance du journal en solo")
	# Une vente suit la paie pour montrer deux reçus différents sur ordinateur.
	for pid: String in StockRules.totals(a.state):
		var offer := a.submit(GameCommand.make("ListProduct", {"product":pid,"qty":1,"unit_cents":a._ref_price(pid)}))
		if offer.accepted:
			for listing: Dictionary in a.state.listings:
				if listing.seller == "player" and listing.product == pid:
					listing.acc = 999
					break
			a.advance(1)
			break
	check(int(a.state.cash_entries.back().net)>0, "encaissement après la paie")
	await settle()
	await press(game._hud._nav_buttons.finance)
	var panel: CompaniesPanel = game._panel
	check(is_instance_valid(panel), "accès Finance")
	if not is_instance_valid(panel):
		quit(1)
		return
	await snap("17_Evolution")
	await _chart(panel.report)
	await press(panel.window.tab_button("transactions"))
	check(panel.tab == "transactions", "onglet Transactions")
	var journal := panel.journal
	await snap("18_Transactions")
	var i := journal._income
	var e := journal._expenses
	journal._filter("flow","out")
	check(i==journal._income and e==journal._expenses, "totaux indépendants du sens")
	journal._filter("mode","auto")
	check(journal.entries.any(func(tx: Dictionary) -> bool: return tx.seq == latest.seq), "paiement hors ligne dans Automatiques")
	journal._reset()
	check(journal._buttons.has(int(latest.seq)), "paiement visible")
	if journal._buttons.has(int(latest.seq)):
		await press(journal._buttons[int(latest.seq)])
		await snap("19_Salaires")
		check(journal.selected == latest.seq, "sélection de la paie")
		# EW-069 : le reçu est à droite de la liste, sur PC et sur téléphone, au lieu d'une seconde fenêtre sur téléphone.
		var receipt := panel.window.side
		check(says(receipt, "Salaires") and says(receipt, "Solde avant") and says(receipt, "Solde après") and says(receipt, FinanceReport.money(int(latest.after_cents))), "reçu complet à côté de la liste")
		for person: Dictionary in latest.details.employees:
			check(says(receipt, str(person.name)) and says(receipt, FinanceReport.money(-int(person.wage))), "salaire de %s dans le reçu" % person.name)
	print("EW-052 Finance ",root.size," · ",errors," échec(s)")
	quit(0 if errors==0 else 1)


class HistoryStub extends RemoteAuthority:
	signal replied(data: Dictionary)

	func cash_history() -> Dictionary:
		return await replied


## États de la courbe que le monde local ne produit pas : chargement, échec, un seul point, grands montants, série plate.
func _chart(report: FinanceReport) -> void:
	var kept := report._history
	var since := report._since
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
	stub.replied.emit({"since": "2026-01-08", "points": [{"day": "2026-01-08", "cents": large}]})
	await settle()
	check(report._peak.text == FinanceReport.money(large) and report._variation.text == "–", "un point sans ouverture et grand montant")
	check(report._status.visible and report._status.text.ends_with("08/01/2026"), "indication de l’historique partiel")
	report.set_history({"since": "2026-01-08", "points": [{"day": "2026-01-08", "opening_cents": large + 83, "cents": large}, {"day": "2026-01-09", "cents": large}]})
	await settle()
	check(report.chart.high == report.chart.low and report._variation.text == FinanceReport.money(-83), "série plate et ouverture supérieure au maximum tracé")
	var bounds := root.get_visible_rect()
	for target: Control in [report._peak, report._variation, report._balance, report._pay, report._periods.get_child(3)]:
		check(bounds.encloses(target.get_global_rect()), "grand montant contenu dans l’écran · " + str(target.name))
	report.chart.selected.emit(0)
	check(report.chart.chosen == 0 and report.chart.bubble.begins_with("08/01/2026 UTC"), "bulle du jour choisi")
	stub.dispose()
	report.set_history({"since": since, "points": kept})
