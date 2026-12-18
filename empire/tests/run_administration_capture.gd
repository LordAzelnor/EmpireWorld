extends SceneTree

func _initialize() -> void:
	root.add_child.call_deferred(preload("res://empire/tests/administration_scenario.gd").new())
