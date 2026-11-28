class_name GameEvent
extends RefCounted
## Événement autorité -> clients (ex. ParcelTransferred, OrderMatched, Pong).
## Les modules ne s'appellent pas entre eux : ils publient et consomment des événements.

var type: String = ""
var payload: Dictionary = {}
var tick: int = 0


static func make(p_type: String, p_payload: Dictionary = {}, p_tick: int = 0) -> GameEvent:
	var e := GameEvent.new()
	e.type = p_type
	e.payload = p_payload
	e.tick = p_tick
	return e


func to_dict() -> Dictionary:
	return {"type": type, "payload": payload, "tick": tick}
