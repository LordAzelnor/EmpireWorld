extends Node
## Paiement hors d'Android : la page sécurisée du prestataire s'ouvre dans le navigateur. Ce fichier n'entre pas dans l'application
## Android (`exclude_filter` de export_presets.cfg) : elle ne contient ni lien ni renvoi vers ce prestataire.

signal changed()
signal stopped(message: String)

const CHANNEL := "stripe"
const NOTE := "Tu paies par carte sur la page sécurisée de Stripe."
const WAIT := "Termine le paiement dans la page ouverte."

var opener: Callable = OS.shell_open
var _store: StoreFront


func setup(store: StoreFront) -> void:
	_store = store


func ready_for(_offers: Array) -> void:
	changed.emit()


func price(_id: String, cents: int) -> String:
	return StoreFront.euros(cents)


func order(body: Dictionary) -> Dictionary:
	var made := await _store.request("checkout", body)
	if made.has("error"):
		return made
	if not str(made.get("url", "")).begins_with("https://"):
		return {"error": "Page de paiement indisponible."}
	opener.call(str(made.url))
	return made
