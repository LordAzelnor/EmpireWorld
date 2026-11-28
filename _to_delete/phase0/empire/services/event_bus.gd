extends Node
## Autoload : bus d'événements typés. Les modules publient et s'abonnent par type
## d'événement, sans se référencer directement.

signal any_event(event: GameEvent)

var _handlers: Dictionary = {} # type (String) -> Array[Callable]


func subscribe(event_type: String, handler: Callable) -> void:
	if not _handlers.has(event_type):
		_handlers[event_type] = []
	_handlers[event_type].append(handler)


func unsubscribe(event_type: String, handler: Callable) -> void:
	if _handlers.has(event_type):
		_handlers[event_type].erase(handler)


func publish(event: GameEvent) -> void:
	any_event.emit(event)
	var list: Array = _handlers.get(event.type, [])
	for handler in list.duplicate():
		var h: Callable = handler
		if h.is_valid():
			h.call(event)
