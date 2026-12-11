extends SceneTree

func _initialize() -> void:
	root.add_child.call_deferred(preload("res://empire/tests/line_team_scenario.gd").new())
