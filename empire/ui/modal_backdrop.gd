class_name ModalBackdrop
extends ColorRect
## Un appui sur le fond appartient à la fenêtre du dessus, même au niveau des icônes du HUD.
signal dismissed

const SCRIM_COLOR := Color("#07101bd9")
const BlueprintPaper := preload("res://empire/ui/blueprint_paper.gd")

var blueprint_border := false
## Les grandes fenêtres économiques du Monde laissent la navigation bureau accessible.
var restrict_to_backdrop := false
var panel: Control:
	set(value):
		panel = value
		if value != null and blueprint_border:
			BlueprintPaper.frame(value)
var _tracking := false
var _dragged := false
var _start := Vector2.ZERO
var _outside_fingers: Dictionary = {}


func _init() -> void:
	color = SCRIM_COLOR


func _ready() -> void:
	add_to_group(&"modal_backdrops")
	visibility_changed.connect(func() -> void:
		_tracking = false
		_outside_fingers.clear())


func _layer() -> int:
	var canvas := get_canvas_layer_node()
	return canvas.layer if canvas else 0


func _is_top() -> bool:
	for other: ModalBackdrop in get_tree().get_nodes_in_group(&"modal_backdrops"):
		if other == self or not other.is_visible_in_tree() or other.is_queued_for_deletion() or not is_instance_valid(other.panel):
			continue
		if other._layer() > _layer() or (other._layer() == _layer() and other.is_greater_than(self)):
			return false
	return true


func _outside(point: Vector2) -> bool:
	if restrict_to_backdrop and not Rect2(Vector2.ZERO, size).has_point(get_global_transform_with_canvas().affine_inverse() * point):
		return false
	return not Rect2(Vector2.ZERO, panel.size).has_point(panel.get_global_transform_with_canvas().affine_inverse() * point)


func _input(event: InputEvent) -> void:
	if ChatDock.owns_input(self, event):
		return
	if not is_visible_in_tree() or not is_instance_valid(panel):
		return
	if event is InputEventMouseMotion:
		if _tracking:
			_dragged = _dragged or event.position.distance_to(_start) > 10.0
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		# Le clic émulé ferme la fenêtre. Le HUD derrière ne doit pas recevoir le toucher natif associé.
		if event.pressed and _outside(event.position) and _is_top():
			_outside_fingers[event.index] = true
		if _outside_fingers.has(event.index):
			get_viewport().set_input_as_handled()
			if not event.pressed:
				_outside_fingers.erase(event.index)
		return
	if event is InputEventScreenDrag:
		if _outside_fingers.has(event.index):
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not _is_top():
		return
	var mouse := event as InputEventMouseButton
	var outside := _outside(mouse.position)
	if mouse.button_index == MOUSE_BUTTON_LEFT:
		if mouse.pressed:
			_tracking = outside and not mouse.canceled
			_dragged = false
			_start = mouse.position
		elif _tracking:
			_tracking = false
			get_viewport().set_input_as_handled()
			if outside and not mouse.canceled and not _dragged and mouse.position.distance_to(_start) <= 10.0:
				dismissed.emit()
			return
	if outside:
		# Une pression commencée dans la fenêtre doit toujours y recevoir son relâchement.
		if mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
