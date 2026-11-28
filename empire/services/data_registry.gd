extends Node
## Autoload : charge et expose les définitions de jeu (Ruleset). La logique vit dans
## core/ ; cet autoload ne fait que l'orchestrer.

var ruleset: Ruleset


func _ready() -> void:
	reload()


func reload() -> void:
	ruleset = Ruleset.load_from_dir()
	for message in ruleset.errors:
		push_error("Données : " + message)
