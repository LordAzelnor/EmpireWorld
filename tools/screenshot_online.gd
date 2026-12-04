extends SceneTree
## Parcours en ligne joué par l'INTERFACE RÉELLE (main.tscn) : un script par joueur, lancés ensemble contre le même monde.
##   godot --path . --rendering-method gl_compatibility --script res://tools/screenshot_online.gd -- \
##         --role seller|buyer|login --server http://127.0.0.1:8080 --user NOM --password MDP --register --email NOM@example.test --company NOM --out-prefix /tmp/shots/seller --size 1280x720
## seller : fonde, acquiert une parcelle, construit un champ de blé, affecte l'employé, attend 10 blés, publie l'annonce, attend l'achat.
## buyer  : fonde, acquiert une parcelle, voit l'annonce de l'autre joueur au marché, l'achète, tente un second achat (refus), coupe sa connexion (bandeau).
## Les actions passent par les mêmes méthodes que les clics (main.gd) ; chaque étape clé est capturée.

var _args: PackedStringArray
var _prefix: String = "online"
var _scene: Node
var _fails: int = 0


func _arg(name: String) -> String:
	var i: int = _args.find(name)
	return _args[i + 1] if i >= 0 and i + 1 < _args.size() else ""


func _initialize() -> void:
	_args = OS.get_cmdline_user_args()
	var sz: String = _arg("--size")
	if sz != "":
		var wh: PackedStringArray = sz.split("x")
		root.size = Vector2i(int(wh[0]), int(wh[1]))
	else:
		root.size = Vector2i(1280, 720)
	_prefix = _arg("--out-prefix") if _arg("--out-prefix") != "" else "online"
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _until(cond: Callable, secs: float, what: String) -> bool:
	print("… attente : ", what)
	var t: float = 0.0
	while t < secs:
		if bool(cond.call()):
			return true
		await create_timer(0.2).timeout
		t += 0.2
	print("ATTENTE ÉCHOUÉE : ", what)
	_fails += 1
	return false


func _shot(name: String) -> void:
	await _frames(6)
	var img: Image = root.get_texture().get_image()
	img.save_png("%s_%s.png" % [_prefix, name])
	print("Capture : %s_%s.png" % [_prefix, name])


func _st() -> GameState:
	return GameState.from_dict((root.get_node("Authority") as Node).get("current").snapshot())


func _free_parcel(skip: Array) -> int:
	var rs: Ruleset = (root.get_node("DataRegistry") as Node).get("ruleset")
	var st: GameState = _st()
	var nth: int = 1 if _arg("--role") == "buyer" else 0   # les deux joueurs n'ont pas la même parcelle (pas de course)
	for p in (_scene.get("_world") as Dictionary)["parcels"]:
		var d: Dictionary = p
		if str(d["family"]) != "agriculture" or str(d["family2"]) != "" or skip.has(int(d["id"])) or not ["E", "F", "G", "H"].has(str(d["rarity"])):
			continue
		if bool(AcquisitionRules.check(rs, st, d)["ok"]):
			if nth == 0:
				return int(d["id"])
			nth -= 1
	return -1


func _act(type: String, payload: Dictionary) -> CommandResult:
	var box: Dictionary = {"r": null}
	(root.get_node("Authority") as Node).call("send", GameCommand.make(type, payload), func(r: CommandResult) -> void: box["r"] = r)
	await _until(func() -> bool: return box["r"] != null, 60.0, type)
	return box["r"]


func _run() -> void:
	var role: String = _arg("--role")
	_scene = load("res://main.tscn").instantiate()
	root.add_child(_scene)
	await _frames(4)
	if role == "login":
		await _frames(10)
		await _shot("0_connexion")
		print("ONLINE_SHOTS OK")
		quit(0)
		return
	await _until(func() -> bool: return bool(_scene.get("is_ready")), 120.0, "monde prêt")
	var authority: Node = root.get_node("Authority")
	root.get_node("GameSettings").set_value("show_tutorial", false)
	await _frames(4)
	if role == "resume":   # relance SANS identifiants : la session gardée sur l'appareil rouvre directement le monde
		await _until(func() -> bool: return _st().has_society(), 20.0, "société retrouvée sans reconnexion")
		await _shot("1_reprise_sans_connexion")
		var ra: Object = authority.get("current")
		print("REPRISE : compte %s, argent %d, blé %d, état %s" % [str(ra.get("username")), _st().cash(), _st().stock("wheat"), str(ra.get("status"))])
		print("ONLINE_SHOTS OK")
		quit(0)
		return
	if role == "buyer2":   # l'acheteur revient, perd sa connexion (bandeau « Reconnexion… ») puis la retrouve
		await _until(func() -> bool: return _st().has_society(), 20.0, "société retrouvée")
		_scene.call("_open_market")
		await _shot("1_marche_retour")
		_scene.call("_close_market")
		_scene.call("_open_ranking", "wealth")   # classement : les vrais joueurs du monde (plus de sociétés simulées)
		await _shot("1b_classement_joueurs")
		print("CLASSEMENT : %d autre(s) joueur(s) : %s" % [_st().world_players.size(), str(_st().world_players.map(func(e: Dictionary) -> String: return str(e["name"])))])
		_scene.call("_close_info")
		authority.get("current").get("net").call("close_ws")
		authority.get("current").call("_on_ws_closed", 1006)
		await _shot("2_reconnexion")
		await _until(func() -> bool: return authority.get("current").get("status") == "online", 30.0, "connexion retrouvée")
		await _shot("3_reconnecte")
		print("ACHETEUR (retour) : argent %d, blé en stock %d" % [_st().cash(), _st().stock("wheat")])
		print("ONLINE_SHOTS OK")
		quit(0)
		return
	if role == "seller2":   # le vendeur revient plus tard : il retrouve son monde, son nouveau solde et son entrepôt
		await _until(func() -> bool: return _st().has_society(), 20.0, "société retrouvée")
		var mine: int = int(_st().owners.keys()[0])
		_scene.call("_open_market")
		await _shot("1_marche_apres_vente")
		_scene.call("_close_market")
		_scene.call("_open_parcel_view", mine)
		await _shot("2_parcelle_apres_vente")
		print("VENDEUR (retour) : argent %d, blé en stock %d, annonces à moi : %d" % [_st().cash(), _st().stock("wheat"), _st().listings.filter(func(l: Dictionary) -> bool: return str(l["seller"]) == "player").size()])
		print("ONLINE_SHOTS OK")
		quit(0)
		return
	await _shot("1_fondation")
	var founding: Object = _scene.get("_founding")
	if founding != null:
		founding.emit_signal("founded", "Agri %s" % role, "agriculture")
	await _until(func() -> bool: return _st().has_society(), 30.0, "société fondée")
	await _frames(6)
	var pid: int = _free_parcel([])
	var offer: Dictionary = _scene._parcel_view_info(_st(), pid)
	_scene.call("_buy_parcel", pid, int(offer.price))
	await _until(func() -> bool: return _st().owners.has(pid), 30.0, "parcelle acquise")
	await _shot("2_parcelle_acquise")

	if role == "seller":
		_scene.call("_on_action_pressed", "build:field_wheat", pid)
		await _until(func() -> bool: return not _st().building_on(pid).is_empty(), 30.0, "champ construit")
		var bid: int = int(_st().building_on(pid)["id"])
		await _act("AssignEmployee", {"employee_id": 1000000, "building_id": bid})
		_scene.call("_open_parcel_view", pid)
		await _shot("3_production")
		await _until(func() -> bool: return _st().stock("wheat") >= 10, 150.0, "10 blés produits")
		await _shot("4_stock_pret")
		_scene.call("_close_parcel_view")
		var cash0: int = _st().cash()
		var res: CommandResult = await _act("ListProduct", {"product": "wheat", "qty": 10, "unit_cents": 120})
		print("ANNONCE : ", res.accepted, " ", res.reason_code, " | argent avant vente : ", cash0)
		_scene.call("_open_market")
		await _shot("5_mon_annonce")
		print("VENDEUR : argent %d, blé en stock %d (10 blés réservés dans l'annonce)" % [_st().cash(), _st().stock("wheat")])
		if _arg("--wait-sale") != "":   # sinon le vendeur part : la vente se fera en son absence
			await _until(func() -> bool: return _st().cash() >= cash0 + 1200, 180.0, "la vente arrive")
			await _shot("6_apres_vente")
			print("VENDEUR : argent avant %d, après %d" % [cash0, _st().cash()])
	elif role == "buyer":
		_scene.call("_open_market")
		await _until(func() -> bool: return _st().foreign_listings.size() >= 1, 200.0, "annonce de l'autre joueur visible")
		await _frames(10)
		await _shot("3_marche_annonce_autre_joueur")
		var offer: Dictionary = _st().foreign_listings[0]
		var cash0: int = _st().cash()
		var panel: Object = _scene.get("_market_panel")
		panel.emit_signal("buy_pressed", int(offer["id"]), int(offer["qty"]))
		await _until(func() -> bool: return _st().stock("wheat") >= int(offer["qty"]), 30.0, "marchandise livrée")
		await _shot("4_apres_achat")
		print("ACHETEUR : argent avant %d, après %d, blé en stock %d" % [cash0, _st().cash(), _st().stock("wheat")])
		panel = _scene.get("_market_panel")
		panel.emit_signal("buy_pressed", int(offer["id"]), int(offer["qty"]))   # annonce déjà vendue : refus expliqué
		await _until(func() -> bool: return _scene.get("_hud").get("_toast_label").text.begins_with("Cette annonce"), 20.0, "refus expliqué")
		await _shot("5_refus_annonce_vendue")
	print("ONLINE_SHOTS %s" % ("OK" if _fails == 0 else "ÉCHEC"))
	quit(0 if _fails == 0 else 1)
