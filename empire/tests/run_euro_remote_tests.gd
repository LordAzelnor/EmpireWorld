extends SceneTree
## Achats en euros du vrai client contre une vraie passerelle. Lancé par server/test/euro_client.test.js, qui joue Stripe et Google Play.
## Options : --server <adresse> --user <pseudo> --password <mot de passe>.

var errors := 0
var host := Node.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--server" in args:
		print("run_euro_remote_tests attend --server : il est lancé par server/test/euro_client.test.js")
		quit(2)
		return
	root.add_child(host)
	var remote := RemoteAuthority.new(host, args[args.find("--server") + 1])
	var entered := await remote.login(args[args.find("--user") + 1], args[args.find("--password") + 1])
	check(entered.ok, "connexion")
	await _web(remote)
	await _play(remote)
	print("DONE euro ", errors, " échec(s)")
	quit(1 if errors else 0)


func _web(remote: RemoteAuthority) -> void:
	var opened := []
	var pay: Node = load(StoreFront.WEB).new()
	pay.opener = func(url: String) -> void: opened.append(url)
	var store := StoreFront.new(remote, pay)
	host.add_child(store)
	await store.refresh()
	check(store.is_open() and store.price("jetons_80") == StoreFront.euros(99) and store.price("inconnue") == "", "prix du serveur")
	var refused := await store.order("jetons_80")
	check(refused.get("code") == "purchases_disabled", "achats désactivés par défaut")
	check((await store.configure({"enabled": true, "adult": false, "cap_cents": null})).get("code") == "adult_required", "majorité exigée")
	await store.configure({"enabled": true, "adult": true, "cap_cents": 500})
	check(store.settings().enabled and int(store.settings().cap_cents) == 500, "réglages relus")
	check((await store.order("jetons_550")).get("code") == "cap_reached", "limite mensuelle appliquée")
	var made := await store.order("jetons_80")
	check(made.has("id") and opened == [made.url], "page de paiement ouverte une fois")
	print("PAY ", made.id)
	var bought := await _until(store, str(made.id), "credited")
	check(bought.withdraw == "auto" and int(bought.withdraw_cents) == 99 and int(bought.tokens_left) == 80, "achat livré et rétractable")
	await remote._sync(-1, false)
	check(int(remote.snapshot().empire_tokens) == 80, "jetons reçus")
	var back := await store.request("withdraw", {"id": made.id})
	check(not back.has("error"), "rétractation acceptée")
	await _until(store, str(made.id), "refunded")
	await remote._sync(-1, false)
	check(int(remote.snapshot().empire_tokens) == 0, "jetons repris")
	store.free()


func _play(remote: RemoteAuthority) -> void:
	var play := FakePlay.new()
	var pay: Node = load(StoreFront.PLAY).new()
	pay._play = play
	var store := StoreFront.new(remote, pay)
	host.add_child(store)
	var told := []
	store.stopped.connect(func(text: String) -> void: told.append(text))
	await store.refresh()
	check(store.is_open() and store.price("jetons_80") == "", "aucun prix avant la réponse de Google Play")
	await _wait(func() -> bool: return store.price("jetons_80") != "")
	check(store.price("jetons_80") == "0,99 € (Play)" and store.price("jetons_550") == "", "prix affichés : ceux de Google Play, et eux seuls")
	var made := await store.order("jetons_80")
	check(made.has("id") and play.profile == made.id, "commande liée à l’achat Google")
	await _wait(func() -> bool: return not told.is_empty())
	check(told.size() == 1 and "automatiquement" in told[0], "vérification impossible : achat gardé pour plus tard")
	print("PLAY ", made.id)
	await _wait(func() -> bool:
		store.channel._play.queryPurchases("inapp", false)
		return false, 0.6)
	await _until(store, str(made.id), "credited", func() -> void: play.queryPurchases("inapp", false))
	play.cancel()
	check(told.back() == "Paiement annulé. Rien n’a été débité.", "annulation dite au joueur")
	store.free()


func _until(store: StoreFront, id: String, state: String, nudge := Callable()) -> Dictionary:
	for i in 60:
		var rows: Array = (await store.request("purchases")).get("purchases", []).filter(func(p: Dictionary) -> bool: return p.id == id)
		if not rows.is_empty() and rows[0].state == state:
			return rows[0]
		if nudge.is_valid():
			nudge.call()
		await create_timer(0.25).timeout
	check(false, "%s jamais %s" % [id, state])
	return {"withdraw": "", "withdraw_cents": 0, "tokens_left": 0}


func _wait(test: Callable, seconds := 5.0) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not test.call() and Time.get_ticks_msec() < end:
		await create_timer(0.1).timeout


func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		printerr("ÉCHEC : ", label)


class FakePlay extends Object:
	signal connected()
	signal query_product_details_response(response: Dictionary)
	signal query_purchases_response(response: Dictionary)
	signal on_purchase_updated(response: Dictionary)
	var profile := ""

	func isReady() -> bool:
		return false
	func startConnection() -> void:
		connected.emit.call_deferred()
	func queryProductDetails(_ids: PackedStringArray, _kind: String) -> void:
		query_product_details_response.emit({"response_code": 0, "product_details": [{"product_id": "jetons_80", "one_time_purchase_offer_details_list": [{"formatted_price": "0,99 € (Play)"}]}]})
	func setObfuscatedProfileId(id: String) -> void:
		profile = id
	func purchase(_id: String, _option: String, _offer: String, _personal: bool) -> Dictionary:
		(func() -> void: on_purchase_updated.emit(_mine())).call_deferred()
		return {"response_code": 0}
	func queryPurchases(_kind: String, _suspended: bool) -> void:
		if profile != "":
			query_purchases_response.emit(_mine())
	func cancel() -> void:
		on_purchase_updated.emit({"response_code": 1})
	func _mine() -> Dictionary:
		return {"response_code": 0, "purchases": [{"purchase_token": "jeton-" + profile, "purchase_state": 1, "product_ids": ["jetons_80"]}]}
