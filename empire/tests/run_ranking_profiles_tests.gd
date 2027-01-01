extends "res://empire/tests/gameplay_ui_test.gd"

var game: Node
var authority: Node


func _initialize() -> void:
	run.call_deferred()


func _button(area: Node, title: String) -> Button:
	for b: Button in area.find_children("*", "Button", true, false):
		if b.text == title and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		root.push_input(key)
	await settle()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	await settle()
	UiTheme.preview_phone = root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	authority = root.get_node("Authority")
	var connected := args.has("--server")
	authority.online_default = connected
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	if connected:
		var remote: RemoteAuthority = authority.current
		check(remote.holding_id > 0 and game._state().world_players.size() == 7, "huit comptes du serveur de recette")
		await remote.refresh_profiles()
	else:
		var local: LocalAuthority = authority.current
		local.save_path = ""
		local.submit(GameCommand.make("ResetGame", {}))
		local.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Lac","family":"agriculture"}))
	await settle()
	await press(game._hud._nav_buttons.ranking)
	var panel: InfoPanel = game._info_panel
	check(panel != null and panel.ranking != null,"classement depuis le HUD")
	var view := panel.ranking
	for entry: Array in RankingRules.METRICS:
		var id := str(entry[0])
		await press(view.tabs[id])
		check(view.tabs[id].button_pressed, "critère actif " + id)
		var ordered := RankingRules.ranked(game._all_rank_entries(game._state()),id)
		check(view.rows.size() == ordered.size() and view.rows.size() == 8,"huit joueurs, " + id)
		for index in ordered.size():
			var row: Dictionary = view.rows[index]
			check(row.id == ordered[index].id and row.rank == index+1,"tri et départage " + id)
			check(view.players[row.id].tooltip_text.contains(row.value_text),"valeur publique exacte")
			if connected:
				var profile: Dictionary = authority.current.profiles[authority.current.holding_id if row.is_player else row.id]
				check(row.name == profile.username and row.avatar_texture == AvatarAtlas.texture(AvatarAtlas.index_in(profile)),"pseudo et portrait publics")
	await press(_button(view,"Ma position"))
	check(_button(view,"Proposer un contrat") == null and _button(view,"Message") == null and _button(view,"Voir mon profil") != null,"profil personnel : ni contrat ni message, mais le profil")
	check(_button(view, "Ajouter en ami") == null, "pas d’invitation à soi-même")
	if connected and args.has("--verify-friends"):
		await _visit_field(view)
	await _key(KEY_HOME)
	await press(view.tabs.level)
	var peer: Dictionary = view.rows[1 if not view.rows[1].is_player else 0]
	if args.has("--partner"):
		var pid := int(args[args.find("--partner")+1])
		peer = view.rows[view.rows.find_custom(func(row: Dictionary) -> bool: return int(row.id) == pid)]
	await press(view.players[peer.id])
	check(view.window._aside.get_global_rect().position.x + 1.0 >= view.scroll.get_global_rect().end.x,"fiche et liste côte à côte")
	check(_button(view,"Mes contrats") == null,"aucun raccourci de classement obsolète")
	await snap("01_Profil")
	if connected and args.has("--verify-friends"):
		await _wait_friends(view)
		await _visit_field(view)
		await press(_button(view,"Ajouter en ami"))
		await _wait_friends(view)
		check(view._relations.get(int(peer.id),{}).get("state","") == "sent","demande enregistrée sur le serveur")
		await press(view.window.tab_button("friends"))
		await press(view.window.left.find_child("sent",true,false))
		check(view.players.has(int(peer.id)),"bon profil dans les demandes envoyées")
		await snap("Demande_envoyee")
		await press(_button(view,"Annuler la demande"))
		await _wait_friends(view)
		check(not view._relations.has(int(peer.id)),"annulation persistée")
		await press(view.window.tab_button("players"))
		await press(view.players[peer.id])
	if connected:
		await press(_button(view,"Message"))
		check(game._chat._open and game._chat._thread.channel == str(peer.id),"conversation privée du bon joueur")
		game._go_back()
		check(not game._chat._open, "Retour referme le tchat privé en un geste")
		while game._chat._drawer.visible:
			await process_frame
		await settle()
		check(view._profile_data.id == peer.id, "retour du tchat")
	else:
		var authority_local: LocalAuthority = authority.current
		var stock := authority_local.state
		stock.society.deals = []
		var rec := authority_local._new_deal("buyer",peer.name,"wheat",7,70,"proposed","sim")
		rec.simulated_id = peer.id
		var active := authority_local._new_deal("seller",peer.name,"wheat",10,70,"active","player")
		active.merge({"simulated_id":peer.id,"next":stock.tick+24})
		var ended := authority_local._new_deal("seller",peer.name,"wheat",1,70,"ended","player")
		ended.merge({"simulated_id":peer.id,"end_reason":"done"})
	var before := JSON.stringify(game._state().society.get("deals",[]))
	var cash: int = game._state().cash()
	await press(_button(view,"Proposer un contrat"))
	# EW-069 : les contrats sont un onglet de la fenêtre Marché ; la proposition s'écrit dans la fiche de droite.
	if not is_instance_valid(game._market_panel) or game._market_panel.mode != "contracts":
		check(false, "ouverture des contrats")
		quit(1)
		return
	var contracts: MarketContracts = game._market_panel.contracts
	var shell: NightWindow = game._market_panel.window
	check(int(contracts.target.id) == int(peer.id),"partenaire stable transmis")
	check(not contracts.proposing and game._info_panel == null,"une seule fenêtre, formulaire fermé")
	check(JSON.stringify(game._state().society.get("deals",[])) == before and game._state().cash() == cash,"navigation sans mutation")
	await snap("02_Contrats_profil")
	await press(_button(shell,"Proposer à %s" % peer.name))
	check(contracts.proposing and is_instance_valid(contracts._submit),"formulaire explicite")
	await snap("03_Proposition")
	await press(_button(shell.foot,"Annuler"))
	check(not contracts.proposing and game._state().cash() == cash,"annulation sans mutation")
	await press(shell.left.find_child("ClearTarget",true,false))
	check(contracts.target.is_empty(),"sélecteur de partenaire effaçable")
	await snap("04_Contrats")
	for spec: Array in [["Actifs","active","05_Actifs"],["Historique","ended","06_Historique"]]:
		await press(shell.left.find_child(spec[1],true,false))
		check(contracts.tab == spec[1],"filtre " + str(spec[0]))
		await snap(spec[2])
	await press(_button(shell,"Proposer un contrat"))
	view = game._info_panel.ranking
	check(view != null, "choix de partenaire dans Social")
	for id: String in ["sales_total","wealth"]:
		await press(view.tabs[id])
		view.tabs[id].grab_focus()
		await _key(KEY_HOME)
		check(view.metric == "level","Début au clavier")
		await _key(KEY_END)
		check(view.metric == "sales_total","Fin au clavier")
	if args.has("--verify-proposal"):
		await press(view.players[peer.id])
		await press(_button(view,"Proposer un contrat"))
		contracts = game._market_panel.contracts
		await press(_button(game._market_panel.window,"Proposer à %s" % peer.name))
		await press(contracts._submit)
		var deadline := Time.get_ticks_msec()+8000
		while Time.get_ticks_msec() < deadline and contracts.proposing:
			await process_frame
		check(not contracts.proposing and game._deal_error.is_empty(),"envoi depuis le formulaire")
		var sent := false
		for d: Dictionary in game._state().society.deals:
			if int(d.get("peer_id",0)) == int(peer.id) and d.proposer == "player" and d.status == "proposed":
				sent = true
		check(sent and game._state().cash() == cash,"envoi explicite en attente sans débit")
		game._go_back()
		await settle()
		view = game._info_panel.ranking
	if args.has("--verify-owner"):
		await press(view.window.close_button)
		await _received_visit(args[args.find("--verify-owner")+1], args[args.find("--password")+1])
		view = game._info_panel.ranking
	if not connected:
		check(_button(view, "Ajouter en ami") == null, "pas d’invitation à un rival simulé")
		await _edge_cases(view)
	await press(view.window.close_button)
	check(game._info_panel == null,"fermeture du classement")
	print("EW-052 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)

func _edge_cases(view: Control) -> void:
	var all: Array = []
	for n in 125:
		var row: Dictionary = view.rows[0].duplicate()
		row.id = n
		row.rank = n+1
		row.is_player = false
		row.name = "Comptoir international des marchandises longues %d" % n
		row.compact = game._ranking_amount(9876543210123)
		row.value_text = Money.format_short(9876543210123)
		all.append(row)
	for count in [0,1,2,125]:
		view.show_ranking(RankingRules.METRICS,"wealth",all.slice(0,count))
		await settle()
		check(view.players.size() == mini(view.PAGE_SIZE,count),"pagination de %d joueurs" % count)
	check(game._ranking_amount(9876543210123) == "98,76 Md","abréviation en centimes")
	view._change_page(3)
	check(view.players.has(124),"dernière ligne accessible")
	check(view.players[124].tooltip_text.contains(all[124].name) and view.players[124].tooltip_text.contains(all[124].value_text),"nom et montant complets")

func _wait_friends(view: Control) -> void:
	var deadline := Time.get_ticks_msec()+8000
	await settle()
	while (view._loading or view._busy or view._reload) and Time.get_ticks_msec()<deadline:
		await process_frame
	await settle()
	check(view._loaded and view._problem.is_empty(),"connexion au service d’amis")

func _visit_field(view: Control) -> void:
	var plots: Array = view._profile_data.land
	check(plots.size() == 1, "terrain attribué à la fiche")
	if plots.is_empty():
		return
	var plot: Dictionary = plots[0]
	check(plot.level == 1 and plot.sites[0].get("type") == "field_wheat", "champ et niveau reçus du monde")
	var cash: int = game._state().cash()
	await press(_button(view, "Parcelles"))
	await press(_button(view, "Visiter la parcelle"))
	check(view._visit and view._parcel_id == int(plot.id), "visite du terrain sélectionné")
	await snap("Visite_personnelle" if view._origin == 0 else "Visite_autre_joueur")
	check(_button(view, "Améliorer") == null and _button(view, "Production") == null, "visite sans gestion")
	game._go_back()
	await settle()
	game._go_back()
	await settle()
	check(view._parcel_id == -1 and game._state().cash() == cash, "retour au profil sans dépense")


func _received_visit(username: String, password: String) -> void:
	var visitor: RemoteAuthority = authority.current
	var owner := RemoteAuthority.new(root, visitor.base_url)
	var session := await owner.login(username, password)
	check(session.ok, "connexion du propriétaire de recette")
	var sent := await owner.friend_request({"peer":visitor.holding_id,"action":"request"})
	check(sent.has("relations"), "envoi par le second compte")
	var center: NotificationCenter = game._notifications
	var limit := Time.get_ticks_msec() + 8000
	while center._invites.is_empty() and Time.get_ticks_msec() < limit:
		await process_frame
	check(center._invites.size() == 1, "une seule alerte d’invitation en direct")
	if center._invites.is_empty():
		owner.dispose()
		game._open_ranking("level")
		return
	var notice: Dictionary = center._invites.values()[0]
	check(int(notice.target.peer) == owner.holding_id, "auteur de la demande")
	await press(game._hud.find_child("NotificationsButton", true, false))
	await snap("Cloche_ami")
	await press(game._notif_panel.body.get_node("List/Row%d/Open" % notice.id))
	var view: Control = game._info_panel.ranking
	await _wait_friends(view)
	check(view._bucket == "received" and view._origin == owner.holding_id, "cloche vers la fiche de l’émetteur")
	check(center._invites.values()[0].read and view.window.tab_button("friends").get_node("IdleDot").visible, "lue et toujours en attente")
	await snap("Invitation_recue")
	visitor.resume_live()
	await visitor.chat_connected
	await _wait_friends(view)
	check(center._invites.size() == 1 and center._invites.values()[0].read, "lecture conservée à la reconnexion")
	await press(_button(view, "Accepter"))
	await _wait_friends(view)
	check(view._bucket == "friends" and center._invites.is_empty(), "amitié et disparition de l’alerte")
	await press(_button(view, "Parcelles"))
	await press(_button(view, "Visiter la parcelle"))
	var pid: int = view._parcel_id
	var land: Dictionary = game._parcels_by_id[pid]
	var price := (root.get_node("DataRegistry").ruleset as Ruleset).parcel_price_cents(land.rarity)
	var result := await owner._deliver(GameCommand.make("CedeParcel", {"parcel_id":pid,"price_cents":price}))
	check(result.accepted, "cession du terrain nu par son propriétaire")
	limit = Time.get_ticks_msec() + 8000
	while view._visit and Time.get_ticks_msec() < limit:
		await process_frame
	check(not view._visit and view._origin == owner.holding_id and _button(view, "Parcelles") == null, "après cession, retour à la fiche sans terrain")
	await snap("Apres_cession")
	await press(view.window.close_button)
	game._on_search_go("players", {"id":owner.holding_id})
	view = game._info_panel.ranking
	await _wait_friends(view)
	check(view._social == "players" and view._origin == owner.holding_id and view._relations[owner.holding_id].state == "friends",
		"réouverture depuis la recherche et amitié confirmée")
	var old_id := int(view._relations[owner.holding_id].id)
	await owner.friend_request({"peer":visitor.holding_id, "action":"remove", "id":old_id})
	await _wait_for_relation(view, owner.holding_id, "")
	var renewed := await owner.friend_request({"peer":visitor.holding_id, "action":"request"})
	await _wait_for_relation(view, owner.holding_id, "received")
	var new_id := int(renewed.relations[0].id)
	check(new_id != old_id and center._invites.has(new_id), "nouvelle demande et nouvelle alerte")
	await owner.friend_request({"peer":visitor.holding_id, "action":"cancel", "id":new_id})
	await _wait_for_relation(view, owner.holding_id, "")
	check(center._invites.is_empty() and _button(view, "Ajouter en ami") != null, "annulation à distance du nouvel envoi")
	await owner.logout()
	owner.dispose()
	print("EW-053 · cloche, reconnexion, visite et cession en direct vérifiées")

func _wait_for_relation(view: Control, peer: int, state: String) -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while view._relations.get(peer, {}).get("state", "") != state and Time.get_ticks_msec() < deadline:
		await process_frame
	await _wait_friends(view)
	check(view._relations.get(peer, {}).get("state", "") == state, "mise à jour de la relation en direct")
