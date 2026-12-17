extends "res://empire/tests/gameplay_ui_test.gd"
## Parcours local et reprise d’un journal sur plusieurs jours UTC.
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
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
	if root.size == Vector2i(1440,810):
		check(not panel.shell.phone, "deux colonnes sur PC")
	await snap("17_Evolution")
	await press(panel._tabs.transactions)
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
		if panel.shell.phone:
			check(is_instance_valid(journal._popup), "détail mobile ouvert")
			check(game._go_back() and not is_instance_valid(journal._popup) and panel.is_visible_in_tree(), "fermer le reçu en conservant la liste")
	print("EW-052 Finance ",root.size," · ",errors," échec(s)")
	quit(0 if errors==0 else 1)
