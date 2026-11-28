extends Node
## Autoload : cache local de l'état, alimenté par les événements/deltas de l'autorité.
## Lecture seule pour l'interface : les écrans n'écrivent jamais ici, ils envoient
## des commandes à l'autorité.

signal changed(key: String)

var _state: Dictionary = {}


func get_value(key: String, default_value: Variant = null) -> Variant:
	return _state.get(key, default_value)


func apply_delta(delta: Dictionary) -> void:
	for key in delta:
		_state[key] = delta[key]
		changed.emit(str(key))
