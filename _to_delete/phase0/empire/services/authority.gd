extends Node
## Autoload : point d'accès à l'autorité de jeu courante (locale aujourd'hui, distante
## plus tard). Relaie ses événements vers le bus.

var current: GameAuthority


func _ready() -> void:
	use_local()


func use_local() -> void:
	_bind(LocalAuthority.new())


func _bind(authority: GameAuthority) -> void:
	if current != null and current.event_emitted.is_connected(_on_event):
		current.event_emitted.disconnect(_on_event)
	current = authority
	current.event_emitted.connect(_on_event)


func submit(command: GameCommand) -> CommandResult:
	return current.submit(command)


func _on_event(event: GameEvent) -> void:
	EventBus.publish(event)
