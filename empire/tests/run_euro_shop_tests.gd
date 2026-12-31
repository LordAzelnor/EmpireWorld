extends "res://empire/tests/gameplay_ui_test.gd"
## Achats en euros vus du jeu (faux serveur, aucun paiement) et chances affichées comparées au tirage réel.
## Options : --1920x1080 | --844x390, --captures <dossier>.

const DRAWS := 60000
var game: Node
var store: FakeStore
var shop: PremiumShop


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1920, 1080) if "--1920x1080" in args else Vector2i(844, 390)
	if "--captures" in args:
		output = args[args.find("--captures") + 1]
	var bus := root.get_node("Authority")
	bus.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for frame in 1800:
		if game.is_ready:
			break
		await process_frame
	var auth: LocalAuthority = bus.current
	auth.save_path = ""
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name": "Recette", "family": "agriculture"}))
	auth.state.empire_tokens = 120
	game._refresh_all()
	_check_odds()
	_check_values()
	store = FakeStore.new()
	root.add_child(store)
	await settle()
	await press(game._hud._shop_tab)
	shop = game._info_panel
	check(shop._buttons.fondateur.disabled and shop._buttons.fondateur.text == "Bientôt disponible" and shop.find_child("StoreLinks", true, false) == null, "hors ligne : rien en euros")
	shop.use_store(store)
	await _check_buying()
	await _check_list()
	print("EW070 achats en euros ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)


## Le tirage réel suit les chances affichées : écart maximal de quatre écarts types sur 60 000 recrues par gamme.
func _check_odds() -> void:
	var rules: Ruleset = root.get_node("DataRegistry").ruleset
	var tested := 0
	for offer: Dictionary in rules.premium_offers:
		for reward: Dictionary in offer.rewards:
			if reward.type != "recruit" or int(reward.qty) != 1:
				continue
			tested += 1
			var weights := EmployeeRules.premium_weights(rules, reward.allowed)
			var box := NightDialog.new("Chances")
			root.add_child(box)
			PremiumShop.show_odds(box, weights)
			var shown := {}
			for cell: Node in box.body.find_child("Odds", true, false).get_children():
				var words := cell.get_child(0).get_children()
				shown[words[0].text.trim_prefix("Rang ")] = float(words[1].text.trim_suffix(" %").replace(",", ".")) / 100.0
			box.free()
			var drawn := {}
			var rng := RandomNumberGenerator.new()
			rng.seed = 70 + tested
			for i in DRAWS:
				var grade: String = EmployeeRules.premium_recruit(rules, rng, i, weights).rarity
				drawn[grade] = int(drawn.get(grade, 0)) + 1
			var total := 0.0
			for grade: String in shown:
				var chance: float = shown[grade]
				total += chance
				var gap := absf(float(drawn.get(grade, 0)) / DRAWS - chance)
				check(gap <= 4.0 * sqrt(chance * (1.0 - chance) / DRAWS) + 0.00006, "%s, rang %s : affiché %.4f, tiré %.4f" % [offer.name, grade, chance, float(drawn.get(grade, 0)) / DRAWS])
			check(absf(total - 1.0) < 0.0003 and drawn.keys().all(func(grade: String) -> bool: return shown.has(grade)), "%s : les chances font 100 %% et aucun autre rang ne sort" % offer.name)
	check(tested == 4, "trois gammes et le Pack Fondateur tirés au sort")


func _check_values() -> void:
	var rules: Ruleset = root.get_node("DataRegistry").ruleset
	check(StoreFront.euro_value(rules, 80) == "soit 0,99" + Money.NBSP + "€", "80 jetons valent le plus petit lot")
	check(StoreFront.euro_value(rules, 25) == "soit 0,31" + Money.NBSP + "€" and StoreFront.euro_value(rules, 1) == "soit 0,01" + Money.NBSP + "€", "équivalent au centime")


func _check_buying() -> void:
	var tag := "%dx%d" % [root.size.x, root.size.y]
	store.use(FakeStore.closed())
	await settle()
	check(shop._buttons.fondateur.disabled and shop._buttons.fondateur.text == "Bientôt disponible", "paiement non configuré")
	store.use(FakeStore.shop(false))
	await settle()
	var buy: Button = shop._buttons.fondateur
	check(not buy.disabled and buy.text == StoreFront.euros(499), "prix du serveur affiché")
	check(shop._cards.get_child(1).find_child("Euros", true, false).text.begins_with("soit "), "équivalent sous un prix en jetons")
	var bottoms: Array = shop._buttons.values().map(func(b: Button) -> float: return roundf(b.get_global_rect().end.y))
	check(bottoms.min() == bottoms.max(), "boutons alignés entre les cartes")
	await snap("boutique-" + tag)
	await press(buy)
	var box := shop.dialog as EuroCheckout
	check(box != null and box._step == "activate" and box._go.disabled, "achats désactivés par défaut")
	await snap("activer-" + tag)
	await press(box.find_child("Adult", true, false).box)
	check(not box._go.disabled, "majorité confirmée")
	box.find_child("Limit", true, false).text = "abc"
	box._limit = "abc"
	await press(box._go)
	check(box._step == "activate" and "limite" in box.find_child("Notice", true, false).text and store.calls.is_empty(), "limite illisible refusée")
	box._limit = "20"
	await press(box._go)
	await settle()
	check(store.calls.back() == ["settings", {"enabled": true, "adult": true, "cap_cents": 2000}] and box._step == "order", "réglages envoyés puis commande")
	var words := texts(box)
	check("1 employé au hasard, rang C" in words and StoreFront.euros(499) in words and "Un seul achat" in words, "contenu exact et prix")
	check(box._go.disabled and box._go.text == "Commander et payer " + StoreFront.euros(499), "bouton de paiement explicite, fermé sans la case")
	check(box._go.get_theme_font("font").get_string_size(box._go.text, HORIZONTAL_ALIGNMENT_LEFT, -1, box._go.get_theme_font_size("font_size")).x <= box._go.size.x, "texte du bouton entier")
	await press(box.find_child("Consent", true, false).box)
	await snap("commander-" + tag)
	store.answers["checkout"] = {"error": "Cet achat dépasse ta limite de 20,00 € par mois.", "code": "cap_reached"}
	await press(box._go)
	await settle()
	check(box._step == "order" and "limite" in box.find_child("Notice", true, false).text, "refus du serveur expliqué")
	store.answers["checkout"] = {"id": "a1"}
	store.answers["purchases"] = {"purchases": [FakeStore.bought("a1", "created")]}
	await press(box._go)
	await settle()
	check(box._step == "wait" and store.calls.any(func(c: Array) -> bool: return c[0] == "checkout" and c[1].immediate and c[1].price_cents == 499 and c[1].terms_version == "v1"), "commande transmise avec le consentement")
	await snap("attente-" + tag)
	store.answers["purchases"] = {"purchases": [FakeStore.bought("a1", "credited")]}
	await wait_for(func() -> bool: return box._step == "done", 8.0)
	check(box._step == "done", "livraison confirmée par le serveur")
	await snap("livre-" + tag)
	await press(box.foot.get_child(0))
	check(shop.dialog == null, "fenêtre refermée")
	var sold := FakeStore.shop(true)
	sold.offers.fondateur.sold_out = true
	store.use(sold)
	await settle()
	check(shop._buttons.fondateur.disabled and shop._buttons.fondateur.text == "Déjà acheté", "Pack Fondateur une seule fois")


func _check_list() -> void:
	var tag := "%dx%d" % [root.size.x, root.size.y]
	var waiting := FakeStore.bought("a3", "paid")
	waiting.blocked = "employee_cap_reached"
	var asked := FakeStore.bought("a2", "credited")
	asked.merge({"name": "550 jetons", "price_cents": 599, "tokens": 550, "tokens_left": 300, "withdraw": "auto", "withdraw_cents": 327}, true)
	store.answers["purchases"] = {"purchases": [waiting, asked, FakeStore.bought("a1", "refunded")]}
	await press(shop.find_child("StoreLinks", true, false).get_child(0))
	await settle()
	var box := shop.dialog as EuroCheckout
	var words := texts(box)
	check(box._step == "list" and "équipe est complète" in words and "300 jetons non utilisés" in words and "Remboursé" in words, "liste des achats et de leur état")
	await snap("mes-achats-" + tag)
	await press(button(box, "Modifier"))
	box._limit = "5"
	await press(box._go)
	await settle()
	check(store.calls.any(func(c: Array) -> bool: return c == ["settings", {"enabled": true, "cap_cents": 500}]) and box._step == "list", "limite baissée")
	await press(box.find_child("Withdraw", true, false))
	check(StoreFront.euros(327) in texts(box) and "300" in texts(box), "montant remboursé annoncé avant confirmation")
	await snap("retractation-" + tag)
	store.answers["withdraw"] = {"state": "refunding", "refund_cents": 327}
	await press(box._go)
	await settle()
	check(store.calls.any(func(c: Array) -> bool: return c == ["withdraw", {"id": "a2"}]) and box._step == "list", "rétractation envoyée une fois")
	await press(box.find_child("Enabled", true, false))
	await settle()
	check(store.calls.any(func(c: Array) -> bool: return c == ["settings", {"enabled": false}]), "achats désactivés")
	game._handle_back() if game.has_method("_handle_back") else shop.cancel_confirmation()
	await settle()


func texts(where: Control) -> String:
	return " | ".join(where.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.is_visible_in_tree()).map(func(l: Label) -> String: return l.text))


func button(where: Control, text: String) -> Button:
	for found: Button in where.find_children("*", "Button", true, false):
		if found.is_visible_in_tree() and found.text == text:
			return found
	return null


func wait_for(test: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not test.call() and Time.get_ticks_msec() < end:
		await process_frame


class FakePay extends Node:
	signal changed()
	signal stopped(message: String)
	const CHANNEL := "stripe"
	const NOTE := "Paiement d’essai."
	const WAIT := "Termine le paiement dans la page ouverte."
	var _store: StoreFront
	func setup(store: StoreFront) -> void:
		_store = store
	func ready_for(_offers: Array) -> void:
		pass
	func price(_id: String, cents: int) -> String:
		return StoreFront.euros(cents)
	func order(body: Dictionary) -> Dictionary:
		return await _store.request("checkout", body)


class FakeStore extends StoreFront:
	var calls := []
	var answers := {}

	func _init() -> void:
		super(null, FakePay.new())

	func request(path: String, data: Variant = null) -> Dictionary:
		await Engine.get_main_loop().process_frame
		if data != null:
			calls.append([path, data])
		if path == "settings":
			var fresh := shop(bool(data.enabled))
			fresh.settings.cap_cents = data.get("cap_cents", 2000)
			return fresh
		if path == "":
			return view
		return answers.get(path, {"error": "Réponse absente"})

	static func shop(enabled: bool) -> Dictionary:
		return {"open": true, "adult_age": 18, "channels": {"stripe": true, "google": false}, "test": true, "terms_version": "v1", "links": {"cgv": "https://exemple.test/v1/legal/cgv"},
			"offers": {"fondateur": {"price_cents": 499, "content": "1 employé au hasard, rang C + 2 000 ducats + 50 Jetons d’Empire", "once": true, "sold_out": false},
				"bourse_imperiale": {"price_cents": 299, "content": "250 jetons", "once": false, "sold_out": false}},
			"settings": {"enabled": enabled, "adult": enabled, "cap_cents": 2000 if enabled else null, "next_cap_cents": null, "next_cap_from": null, "spent_cents": 0}}

	static func closed() -> Dictionary:
		var out := shop(false)
		out.channels.stripe = false
		return out

	static func bought(id: String, state: String) -> Dictionary:
		return {"id": id, "name": "Pack Fondateur", "content": "", "price_cents": 499, "at": "2026-12-31T10:00:00.000Z", "channel": "stripe", "test": true, "state": state, "blocked": null,
			"tokens": 50, "tokens_left": 50, "refund_cents": 499 if state == "refunded" else null, "until": null, "withdraw": "closed", "withdraw_cents": null}
