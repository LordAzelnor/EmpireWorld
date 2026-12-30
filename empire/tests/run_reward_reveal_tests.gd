extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


## Chargée après les autoloads : le scénario nomme le dock des missions, qui connaît désormais la barre du jeu (EW-069).
func _run() -> void:
	root.add_child(load("res://empire/tests/reward_scenario.gd").new())
