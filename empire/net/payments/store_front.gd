class_name StoreFront
extends Node
## Boutique en euros vue du jeu : ce que le serveur vend, les réglages du joueur et le moyen de paiement de cet appareil.
## Le serveur fixe les prix, vérifie les paiements et crédite. Sans réponse de lui, rien n'est en vente.

signal changed()
signal stopped(message: String)      # le moyen de paiement a rendu la main sans achat

const WEB := "res://empire/net/payments/web_checkout.gd"
const PLAY := "res://empire/net/payments/play_billing.gd"

var view := {}                    # réponse de GET /v1/shop
var channel: Node
var _remote: RemoteAuthority


func _init(remote: RemoteAuthority = null, pay: Node = null) -> void:
	_remote = remote
	channel = pay
	if channel == null:
		var path := PLAY if OS.has_feature("android") else WEB
		if ResourceLoader.exists(path):
			channel = load(path).new()
	if channel != null:
		add_child(channel)
		channel.setup(self)
		channel.changed.connect(changed.emit)
		channel.stopped.connect(stopped.emit)


func refresh() -> void:
	var fresh := await request("")
	if not fresh.has("error"):
		use(fresh)


func use(fresh: Dictionary) -> void:
	view = fresh
	if channel != null and is_open():
		channel.ready_for((view.offers as Dictionary).keys())
	changed.emit()


## Vrai si le moyen de paiement de cet appareil est configuré et que la vente est ouverte.
func is_open() -> bool:
	return channel != null and bool((view.get("channels", {}) as Dictionary).get(channel.CHANNEL, false))


func known(id: String) -> Dictionary:
	return (view.get("offers", {}) as Dictionary).get(id, {})


func sold_out(id: String) -> bool:
	return is_open() and bool(known(id).get("sold_out", false))


## Prix à afficher, "" tant que l'offre ne peut pas être payée ici.
func price(id: String) -> String:
	return channel.price(id, int(known(id).price_cents)) if is_open() and not known(id).is_empty() else ""


func settings() -> Dictionary:
	return view.get("settings", {})


func order(id: String) -> Dictionary:
	return await channel.order({"offer_id": id, "price_cents": int(known(id).price_cents), "immediate": true, "terms_version": view.terms_version})


func configure(change: Dictionary) -> Dictionary:
	var answer := await request("settings", change)
	if not answer.has("error"):
		use(answer)
	return answer


## Requête de la boutique. Un refus revient sous la forme { error, code }.
func request(path: String, data: Variant = null) -> Dictionary:
	if _remote == null:
		return {"error": "Boutique indisponible."}
	var session := _remote.token
	var r := await _remote.net.request(HTTPClient.METHOD_GET if data == null else HTTPClient.METHOD_POST, "/v1/shop" + ("" if path.is_empty() else "/" + path), data, session)
	if session != _remote.token or bool(r.net_error):
		return {"error": "Connexion interrompue. Réessaie."}
	if int(r.status) == 401:
		_remote.session_lost.emit()
	if int(r.status) not in [200, 201]:
		return {"error": str(r.json.get("message", "Boutique indisponible.")), "code": str(r.json.get("error", ""))}
	return r.json


# --- Textes et montants --------------------------------------------------------------------------------

static func euros(cents: int) -> String:
	return Money.amount(cents) + Money.NBSP + "€"


## Équivalent en euros d'un prix en jetons, au tarif du plus petit lot vendu : « soit 0,31 € ».
static func euro_value(rules: Ruleset, tokens: int) -> String:
	var lot := {}
	for offer: Dictionary in rules.premium_offers:
		if offer.currency != "eur_cents" or offer.rewards.size() != 1 or offer.rewards[0].type != "tokens":
			continue
		if lot.is_empty() or int(offer.rewards[0].qty) < int(lot.rewards[0].qty):
			lot = offer
	return "" if lot.is_empty() else "soit " + euros(Money.div_round(tokens * int(lot.price), int(lot.rewards[0].qty)))


## Ouvre un texte légal public : cgu, cgv, mentions ou confidentialite.
static func open_legal(server: String, doc: String) -> void:
	OS.shell_open(server.rstrip("/") + "/v1/legal/" + doc)


func open_terms() -> void:
	OS.shell_open(str(view.links.cgv))
