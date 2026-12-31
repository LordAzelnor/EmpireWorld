extends SceneTree
## Test du CLIENT en ligne : deux RemoteAuthority (deux joueurs) contre un vrai service (Node + PostgreSQL + Godot serveur).
## Lancé par server/test/client.test.js (qui démarre la pile) :
##   godot --headless --path . --script res://empire/tests/run_client_tests.gd -- --server http://127.0.0.1:PORT --run ID
## Vérifie : connexion, commandes en attente puis acceptées/refusées (motifs), état = dernier état validé, événements WSS,
## annonce publique visible chez l'autre joueur, achat, rejeu du même command_id, perte puis reprise de la connexion, horloge serveur.

var _checks: int = 0
var _fails: int = 0


func _initialize() -> void:
	if _arg("--server").is_empty():
		print("ÉCHEC : --server manquant. Lancer cette suite par server/test/client.test.js.")
		quit(1)
		return
	_run()


func _arg(name: String) -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("ÉCHEC : ", label)


func _wait(cond: Callable, timeout_s: float = 40.0) -> bool:
	var waited: float = 0.0
	while waited < timeout_s:
		if bool(cond.call()):
			return true
		await create_timer(0.1).timeout
		waited += 0.1
	return false


func _send(auth: RemoteAuthority, cmd: GameCommand) -> CommandResult:
	var box: Dictionary = {"res": null}
	auth.submit_async(cmd, func(r: CommandResult) -> void: box["res"] = r)
	await _wait(func() -> bool: return box["res"] != null, 60.0)
	return box["res"]


func _cmd(auth: RemoteAuthority, type: String, payload: Dictionary = {}) -> CommandResult:
	return await _send(auth, GameCommand.make(type, payload))


func _st(auth: RemoteAuthority) -> GameState:
	return GameState.from_dict(auth.snapshot())


func _free_parcel(auth: RemoteAuthority, rs: Ruleset, skip: Array) -> int:
	var st: GameState = _st(auth)
	for p in auth.world()["parcels"]:
		var d: Dictionary = p
		if str(d["family"]) != "agriculture" or str(d["family2"]) != "" or skip.has(int(d["id"])) or not ["E", "F", "G", "H"].has(str(d["rarity"])):
			continue
		if bool(AcquisitionRules.check(rs, st, d)["ok"]):
			return int(d["id"])
	return -1


func _run() -> void:
	await process_frame   # la racine doit être dans l'arbre pour les requêtes HTTP
	await process_frame
	var url: String = _arg("--server")
	var rid: String = _arg("--run")
	var pw: String = "motdepasse-test"
	var rs: Ruleset = Ruleset.load_from_dir()
	var A := RemoteAuthority.new(root, url)
	var B := RemoteAuthority.new(root, url)

	# --- Connexion -----------------------------------------------------------------------------
	var bad: RemoteAuthority = RemoteAuthority.new(root, url)
	var lbad: Dictionary = await bad.login("inconnu" + rid, "pas-le-bon-mdp", false)
	_check(not bool(lbad["ok"]) and str(lbad["error"]) == "bad_credentials", "identifiants faux : refus avec motif bad_credentials (reçu %s)" % str(lbad))
	var unreachable: RemoteAuthority = RemoteAuthority.new(root, "http://127.0.0.1:1")
	var lun: Dictionary = await unreachable.login("x", "yyyyyyyy", false)
	_check(str(lun["error"]) == "server_unreachable", "serveur injoignable : motif server_unreachable")
	var agreed := {"terms": true, "terms_version": await A.terms_version()}
	var la: Dictionary = await A.login("ca" + rid, pw, true, {"email":"ca" + rid + "@example.test","company_name":"ca" + rid}.merged(agreed))
	var lb: Dictionary = await B.login("cb" + rid, pw, true, {"email":"cb" + rid + "@example.test","company_name":"cb" + rid}.merged(agreed))
	_check(bool(la["ok"]) and bool(lb["ok"]), "deux comptes créés et connectés (%s %s)" % [str(la), str(lb)])
	var dup: Dictionary = await RemoteAuthority.new(root, url).login("ca" + rid, pw, true, {"email":"ca" + rid + "@example.test","company_name":"ca" + rid}.merged(agreed))
	_check(str(dup["error"]) == "username_taken", "pseudo déjà pris : motif username_taken")
	var relog: RemoteAuthority = RemoteAuthority.new(root, url)
	_check(bool((await relog.login("ca" + rid, pw, false))["ok"]), "reconnexion du même compte par login")
	_check(A.server_version != "" and A.server_build != "", "le serveur annonce sa version et son build (%s %s)" % [A.server_version, A.server_build])
	_check(AppVersion.label(A.server_version, A.server_build).contains("serveur v" + A.server_version) and AppVersion.label().begins_with("v"), "texte de version du jeu : client + serveur")
	A.start(rs, 2026)
	B.start(rs, 2026)
	var a_events: Array = []
	var b_events: Array = []
	A.event_emitted.connect(func(e: GameEvent) -> void: a_events.append(e.type))
	B.event_emitted.connect(func(e: GameEvent) -> void: b_events.append(e.type))
	_check(await _wait(func() -> bool: return A.status == "online" and B.status == "online", 20.0), "WSS ouverte et authentifiée pour les deux joueurs")
	_check(not _st(A).has_society(), "compte neuf : pas encore de société")
	_check(A.world().parcels.size() == ParcelAtlas.COUNT and A.world().retired == B.world().retired, "les deux clients partagent l'atlas régional du serveur")
	if _arg("--retained") != "":
		var kept := int(_arg("--retained"))
		var removed := int(_arg("--retired"))
		_check(A._calc._parcels.has(kept) and not A._calc._parcels.has(removed), "terrains du monde migré à la connexion")
		var resumed := RemoteAuthority.new(root, url)
		var session := await resumed.resume(A.username, A.token)
		_check(bool(session.get("ok")), "reprise de session dans le monde migré")
		if session.get("ok"):
			resumed.start(rs, 2026)
			_check(resumed.world().retired == A.world().retired, "même cadastre à la reprise de session")
		resumed.dispose()

	# --- Commandes : en attente, puis acceptées / refusées ------------------------------------
	var pend: CommandResult = A.submit(GameCommand.make("FoundSociety", {"name": "Alpha", "family": "agriculture"}))
	_check(pend.pending and not pend.accepted, "submit() rend un résultat « en attente » sans bloquer")
	_check(A.pending_count() == 1, "une action en attente")
	await _wait(func() -> bool: return A.pending_count() == 0, 30.0)
	_check(_st(A).has_society() and str(_st(A).society["name"]) == "Alpha", "après la réponse, l'état affiché est la société validée par le serveur")
	var fb: CommandResult = await _cmd(B, "FoundSociety", {"name": "Beta", "family": "agriculture"})
	_check(fb.accepted, "B fonde sa société")
	var again: CommandResult = await _cmd(A, "FoundSociety", {"name": "Alpha2", "family": "agriculture"})
	_check(not again.accepted and again.reason_code == "society_exists", "refus avec motif : society_exists")

	var p1: int = _free_parcel(A, rs, [])
	var ra: CommandResult = await _cmd(A, "AcquireParcel", {"parcel_id": p1,"price_cents":rs.purchase_price(A._calc._parcels[p1],0)})
	_check(ra.accepted and _st(A).owners.has(p1), "A acquiert la parcelle %d et la voit à lui" % p1)
	var rb_taken: CommandResult = await _cmd(B, "AcquireParcel", {"parcel_id": p1,"price_cents":rs.purchase_price(B._calc._parcels[p1],0)})
	_check(not rb_taken.accepted and rb_taken.reason_code == "parcel_taken", "B ne peut pas prendre la parcelle de A : parcel_taken")
	_check(await _wait(func() -> bool: return _st(B).taken_by_other(p1), 15.0), "B voit la parcelle de A comme occupée (monde partagé)")
	_check(await _wait(func() -> bool: return _st(B).world_players.size() == 1, 15.0), "B voit le profil public de A (classement des vrais joueurs)")
	var pa_entry: Dictionary = _st(B).world_players[0]
	_check(str(pa_entry["name"]) == "Alpha" and int(pa_entry["parcels"]) == 1 and not bool(pa_entry["simulated"]), "profil de A : nom, 1 parcelle, joueur réel")
	_check(_st(A).world_players.size() == 1 and str(_st(A).world_players[0]["name"]) == "Beta", "A voit B, et pas lui-même")
	var p2: int = _free_parcel(B, rs, [p1])
	_check((await _cmd(B, "AcquireParcel", {"parcel_id": p2,"price_cents":rs.purchase_price(B._calc._parcels[p2],0)})).accepted, "B acquiert sa parcelle")

	# --- Production, annonce, achat --------------------------------------------------------------
	_check((await _cmd(A, "BuildBuilding", {"parcel_id": p1, "building_id": "field_wheat"})).accepted, "A construit un champ de blé")
	var bid: int = int((_st(A).buildings[0] as Dictionary)["id"])
	_check((await _cmd(A, "AssignEmployee", {"employee_id": 1000000, "building_id": bid})).accepted, "A affecte son employé")
	_check((await _cmd(A, "StartProduction", {"parcel_id": p1, "line": 0, "recipe": 0, "count": 100})).accepted, "A lance 100 blés à la main")
	_check(await _wait(func() -> bool: return _st(A).stock("wheat") >= 10, 90.0), "A produit au moins 10 blés (le serveur fait avancer le temps seul)")
	var list: CommandResult = await _cmd(A, "ListProduct", {"product": "wheat", "qty": 10, "unit_cents": 120})
	_check(list.accepted, "A publie 10 blés à 1,20 €")
	_check(await _wait(func() -> bool: return _st(B).foreign_listings.size() == 1, 15.0), "B voit l'annonce publique de A sans rien demander (WSS)")
	_check(b_events.has("RemoteSynced"), "B reçoit un signal de mise à jour (l'écran se rafraîchit)")
	var offer: Dictionary = _st(B).foreign_listings[0]
	_check(str(offer["seller"]) == "other" and int(offer["qty"]) == 10 and int(offer["unit_cents"]) == 120, "l'annonce vue par B : vendeur autre joueur, 10 × 120")
	_check(_st(B).listings.filter(func(l: Dictionary) -> bool: return str(l.get("seller", "")) == "player").is_empty(), "l'annonce de A n'apparaît pas parmi les annonces de B")
	var a_cash0: int = _st(A).cash()
	var b_cash0: int = _st(B).cash()
	var buy := GameCommand.make("BuyListing", {"listing_id": int(offer["id"]), "qty": 10})
	var rbuy: CommandResult = await _send(B, buy)
	_check(rbuy.accepted, "B achète les 10 blés (motif %s)" % rbuy.reason_code)
	_check(_st(B).stock("wheat") == 10 and _st(B).cash() == b_cash0 - 1212, "B : 10 blés en stock, débité de 12,00 € (avant %d, après %d)" % [b_cash0, _st(B).cash()])
	_check(await _wait(func() -> bool: return _st(A).cash() == a_cash0 + 1188, 15.0), "A voit son solde augmenter de 12,00 € sans rien demander (avant %d, après %d)" % [a_cash0, _st(A).cash()])
	_check(a_events.has("ListingSold"), "A reçoit l'événement de vente")
	_check(await _wait(func() -> bool: return _st(B).foreign_listings.is_empty(), 15.0), "l'annonce disparaît de l'écran de B")
	var rgone: CommandResult = await _cmd(B, "BuyListing", {"listing_id": int(offer["id"]), "qty": 10})
	_check(not rgone.accepted and rgone.reason_code == "listing_gone", "racheter une annonce épuisée : refus listing_gone (reçu %s)" % rgone.reason_code)
	var replay: CommandResult = await _send(B, buy)   # même command_id, même contenu
	_check(replay.accepted and replay.replayed, "même command_id rejoué : résultat d'origine restitué (replayed)")
	_check(_st(B).cash() == b_cash0 - 1212 and _st(B).stock("wheat") == 10, "rejeu : toujours un seul débit et une seule livraison")
	var conflict := GameCommand.make("BuyListing", {"listing_id": int(offer["id"]), "qty": 3})
	conflict.command_id = buy.command_id
	var rconf: CommandResult = await _send(B, conflict)
	_check(not rconf.accepted and rconf.reason_code == "command_conflict", "même command_id, contenu différent : command_conflict")

	# --- Coupure et reprise de la connexion ------------------------------------------------------
	A.net.close_ws()
	A._on_ws_closed(1006)
	_check(A.status == "reconnecting", "connexion perdue : état « reconnecting »")
	var rl: CommandResult = await _cmd(B, "ListProduct", {"product": "wheat", "qty": 3, "unit_cents": 130})
	_check(rl.accepted, "pendant la coupure de A, B publie une annonce")
	_check(await _wait(func() -> bool: return A.status == "online", 30.0), "A retrouve la connexion tout seul")
	_check(await _wait(func() -> bool: return _st(A).foreign_listings.size() == 1, 15.0), "A rattrape l'annonce publiée pendant la coupure (état frais au retour)")
	# Commande envoyée pendant que le serveur est injoignable : reste en attente puis aboutit (même command_id)
	var A2 := RemoteAuthority.new(root, "http://127.0.0.1:1")
	A2.token = "x"
	var held: Dictionary = {"res": null}
	A2.submit_async(GameCommand.make("Ping", {}), func(r: CommandResult) -> void: held["res"] = r)
	var retrying := await _wait(func() -> bool: return A2.status == "reconnecting", RemoteNet.HTTP_TIMEOUT_S + 2.0)
	_check(held["res"] == null and A2.pending_count() == 1 and retrying, "serveur injoignable : la commande reste en attente, jamais déclarée refusée")
	A2.dispose()

	# --- Horloge du serveur ----------------------------------------------------------------------
	_check(A.current_tick() >= _st(A).tick, "le tick affiché suit l'horloge du serveur")
	var nxt: float = A.seconds_to_next_tick()
	_check(nxt >= 0.0 and nxt <= 2.0, "compte à rebours du prochain tick sur l'heure du serveur (%.2f s)" % nxt)

	A.dispose()
	B.dispose()
	print("CLIENT_TESTS %s : %d vérifications, %d échec(s)" % ["OK" if _fails == 0 else "ÉCHEC", _checks, _fails])
	quit(0 if _fails == 0 else 1)
