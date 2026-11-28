class_name GameCommand
extends RefCounted
## Commande client -> autorité. Le client n'invente jamais l'état : il demande,
## l'autorité valide et répond. `command_id` rend la commande idempotente (réessai sûr).

const PROTOCOL_VERSION: int = 1

var command_id: String = ""
var type: String = ""
var payload: Dictionary = {}
var client_version: int = PROTOCOL_VERSION
var issued_at: float = 0.0


static func make(p_type: String, p_payload: Dictionary = {}) -> GameCommand:
	var c := GameCommand.new()
	c.command_id = new_id()
	c.type = p_type
	c.payload = p_payload
	c.issued_at = Time.get_unix_time_from_system()
	return c


static func new_id() -> String:
	return Crypto.new().generate_random_bytes(8).hex_encode()


func to_dict() -> Dictionary:
	return {
		"command_id": command_id,
		"type": type,
		"payload": payload,
		"client_version": client_version,
		"issued_at": issued_at,
	}
