extends SceneTree


func _initialize() -> void:
	root.add_child.call_deferred(preload("res://empire/tests/interface_scenario.gd").new())
