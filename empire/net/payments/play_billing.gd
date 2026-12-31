extends Node
## Google Play Billing, par le plugin officiel GodotGooglePlayBilling. Google encaisse, la passerelle vérifie, crédite puis consomme :
## ici, on ne fait que lancer l'achat et transmettre son jeton. Un achat interrompu est repris à la connexion suivante.

signal changed()
signal stopped(message: String)

const CHANNEL := "google"
const NOTE := "Tu paies avec Google Play."
const WAIT := "Termine le paiement dans Google Play."
const PLUGIN := "GodotGooglePlayBilling"
const OK := 0
const CANCELLED := 1
const PURCHASED := 1
const PENDING := 2

var _store: StoreFront
var _play: Object                 # absent hors d'une version installée avec le plugin
var _wanted := PackedStringArray()
var _prices := {}                 # offre → prix affiché par Google Play
var _sending := {}                # jetons d'achat en cours de vérification


func setup(store: StoreFront) -> void:
	_store = store
	if _play == null and Engine.has_singleton(PLUGIN):
		_play = Engine.get_singleton(PLUGIN)
		_play.initPlugin()
	if _play == null:
		return
	_play.connect("connected", _on_connected)
	_play.connect("query_product_details_response", _on_products)
	_play.connect("query_purchases_response", _on_purchases)
	_play.connect("on_purchase_updated", _on_updated)


func ready_for(offers: Array) -> void:
	_wanted = PackedStringArray(offers)
	if _play == null or _wanted.is_empty():
		return
	if _play.isReady():
		_on_connected()
	else:
		_play.startConnection()


func price(id: String, _cents: int) -> String:
	return str(_prices.get(id, ""))


func order(body: Dictionary) -> Dictionary:
	if _play == null or not _prices.has(body.offer_id):
		return {"error": "Google Play est indisponible."}
	var made := await _store.request("google/start", body)
	if made.has("error"):
		return made
	_play.setObfuscatedProfileId(str(made.id))   # la passerelle retrouve la commande grâce à lui
	var answer: Dictionary = _play.purchase(str(body.offer_id), "", "", false)
	if int(answer.get("response_code", -1)) != OK:
		return {"error": "Google Play n’a pas pu ouvrir le paiement."}
	return made


func _on_connected() -> void:
	_play.queryProductDetails(_wanted, "inapp")
	_play.queryPurchases("inapp", false)


func _on_products(response: Dictionary) -> void:
	if int(response.get("response_code", -1)) != OK:
		return
	_prices.clear()
	for product: Dictionary in response.get("product_details", []):
		var offers: Variant = product.get("one_time_purchase_offer_details_list")
		if (offers is Array) and not offers.is_empty():
			_prices[str(product.product_id)] = str(offers[0].get("formatted_price", ""))
	changed.emit()


func _on_updated(response: Dictionary) -> void:
	match int(response.get("response_code", -1)):
		OK: _on_purchases(response)
		CANCELLED: stopped.emit("Paiement annulé. Rien n’a été débité.")
		_: stopped.emit("Google Play n’a pas terminé le paiement.")


func _on_purchases(response: Dictionary) -> void:
	for bought: Dictionary in response.get("purchases", []):
		match int(bought.get("purchase_state", 0)):
			PURCHASED: _confirm(str(bought.purchase_token))
			PENDING: stopped.emit("Paiement en attente chez Google Play. L’achat sera livré dès qu’il est validé.")


func _confirm(token: String) -> void:
	if _sending.has(token):
		return
	_sending[token] = true
	var answer := await _store.request("google/confirm", {"token": token})
	_sending.erase(token)
	if answer.has("error"):   # gardé par Google Play : repris à la prochaine ouverture de la boutique ou du jeu
		stopped.emit("Paiement reçu, vérification en cours. L’achat sera livré automatiquement.")
	else:
		_store.refresh()
