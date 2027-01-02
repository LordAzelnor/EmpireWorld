class_name CommandResult
extends RefCounted
## Réponse de l'autorité à une commande : acceptée (avec ses événements) ou rejetée
## avec un code explicite, traduit ensuite en message d'interface
## (ex. "insufficient_funds", "land_price_changed", "level_too_low").

var accepted: bool = false
var reason_code: String = ""
var detail := ""
var deal_quota := {}  # Compteurs du joueur seul, jamais ceux du partenaire.
var events: Array = []
var pending: bool = false     # en ligne : la commande est partie, la réponse du serveur n'est pas encore là (jamais vrai en solo)
var replayed: bool = false    # en ligne : le serveur a restitué le résultat déjà enregistré pour ce command_id


static func ok(p_events: Array = []) -> CommandResult:
	var r := CommandResult.new()
	r.accepted = true
	r.events = p_events
	return r


static func waiting() -> CommandResult:
	var r := CommandResult.new()
	r.pending = true
	return r


static func rejected(p_reason_code: String, message: String = "") -> CommandResult:
	var r := CommandResult.new()
	r.accepted = false
	r.reason_code = p_reason_code
	r.detail = message
	return r
