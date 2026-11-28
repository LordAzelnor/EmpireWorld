class_name LocalAuthority
extends GameAuthority
## Autorité locale (prototype). Phase 0 : seule la commande "Ping" existe, pour prouver
## la chaîne commande -> autorité -> événement -> bus -> interface.
## Les vraies commandes (FoundHolding, BuyParcel, PlaceBid...) arrivent en phase 1.

var _results_by_command: Dictionary = {} # command_id -> CommandResult (idempotence)
var _tick: int = 0


func current_tick() -> int:
	return _tick


func submit(command: GameCommand) -> CommandResult:
	if _results_by_command.has(command.command_id):
		return _results_by_command[command.command_id]
	var result: CommandResult
	match command.type:
		"Ping":
			var event: GameEvent = GameEvent.make("Pong", {"echo": command.payload.get("echo", "")}, _tick)
			result = CommandResult.ok([event])
			event_emitted.emit(event)
		_:
			result = CommandResult.rejected("unknown_command")
	_results_by_command[command.command_id] = result
	return result
