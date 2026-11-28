class_name CommandResult
extends RefCounted
## Réponse de l'autorité à une commande : acceptée (avec ses événements) ou rejetée
## avec un code explicite, traduit ensuite en message d'interface
## (ex. "insufficient_funds", "parcel_cap_reached", "level_too_low").

var accepted: bool = false
var reason_code: String = ""
var events: Array = []


static func ok(p_events: Array = []) -> CommandResult:
	var r := CommandResult.new()
	r.accepted = true
	r.events = p_events
	return r


static func rejected(p_reason_code: String) -> CommandResult:
	var r := CommandResult.new()
	r.accepted = false
	r.reason_code = p_reason_code
	return r
