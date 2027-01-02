extends "res://empire/tests/gameplay_ui_test.gd"
## Vraie fenêtre Marché avec profil jetable et deux demandes synthétiques.

func _initialize() -> void:
	run.call_deferred()


func _find(shell: Control, name: String) -> Control:
	return shell.find_child(name,true,false)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if DisplayServer.get_name()=="headless":
		root.size = Vector2i(640,300)
	UiTheme.preview_phone = root.size.x < 1100
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var local: LocalAuthority = authority.current
	local.save_path = ""
	local.submit(GameCommand.make("ResetGame", {}))
	local.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Lac","family":"agriculture"}))
	await settle()
	game._open_contracts()
	await settle()
	var contracts: MarketContracts = game._market_panel.contracts
	var shell: NightWindow = game._market_panel.window
	check(_find(shell,"QuotaActive").text=="Actifs 0/5","C01 actifs")
	check(_find(shell,"QuotaProposed").text=="En attente 0/2","C01 demandes")
	check(not contracts.model.products.any(func(p): return p.id=="energy"),"Pas d’énergie sous contrat")
	await snap("01-initial")
	var outgoing := local._new_deal("seller","Comptoir Est","wheat",20,95,"proposed","player")
	outgoing.merge({"peer_id":9,"peer_deal":2})
	local._new_deal("seller","Comptoir Ouest","wheat",5,94,"proposed","sim")
	game._refresh_contracts()
	contracts.address({"id":54,"name":"Comptoir Sud","simulated":true})
	await settle()
	check(contracts._deals().is_empty(),"C02 filtre sans ligne")
	check(_find(shell,"QuotaProposed").text=="En attente 2/2","C02 total non filtré")
	await press(_find(shell,"Propose"))
	check(contracts.proposing,"Formulaire")
	contracts._draft.qty = "37"
	contracts._update_form()
	await press(contracts._submit)
	await settle()
	check(contracts.proposing and contracts._draft.qty=="37","Saisie conservée")
	check(contracts._hint.text.contains("2 propositions en attente sur 2"),"C02 motif précis")
	await snap("02-refus")
	await press(_find(shell,"QuotaProposed"))
	check(contracts.tab=="proposed" and contracts.target.is_empty() and contracts._deals().size()==2,"C02 liste rétablie")
	await snap("03-demandes")
	await press(_find(shell,"Withdraw"))
	check(is_instance_valid(contracts._dialog),"Retrait confirmé")
	if is_instance_valid(contracts._dialog):
		await press(_find(contracts._dialog,"Confirm"))
	check(_find(shell,"QuotaProposed").text=="En attente 1/2","Retrait affiché immédiatement")
	await press(_find(shell,"ResumeProposal"))
	check(contracts.proposing and contracts._draft.qty=="37" and contracts.target.id==54,"Reprise après retrait")
	await press(_find(shell,"QuotaActive"))
	check(contracts.tab=="active" and contracts.target.is_empty(),"Liste des actifs")
	local._rs.sales.deals.merge({"max_active":3,"max_proposals":4},true)
	game._refresh_contracts()
	await settle()
	check(_find(shell,"QuotaActive").text=="Actifs 0/3","C10 mise à jour des actifs")
	check(_find(shell,"QuotaProposed").text=="En attente 1/4","C10 mise à jour des propositions avec filtre")
	await snap("04-plafonds")
	game.queue_free()
	await settle()
	print("EW-072 UI contrats ",root.size," · ",errors," échec(s)")
	quit(0 if errors==0 else 1)
