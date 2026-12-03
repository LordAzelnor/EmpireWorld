extends SceneTree

var errors := 0
var output := ""

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		printerr("ÉCHEC : ", label)


func settle() -> void:
	await process_frame
	await process_frame
	await process_frame


func press(control: Control) -> void:
	if not is_instance_valid(control):
		check(false, "cible de toucher manquante")
		return
	var parent := control.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent is ScrollContainer:
		parent.ensure_control_visible(control)
		await settle()
	var rect := control.get_global_rect()
	if parent is ScrollContainer:
		rect = rect.intersection(parent.get_global_rect())
	check(rect.has_area(), "cible réellement visible")
	var screen := root.get_final_transform() * rect.get_center()
	for down in [true, false]:
		if root.size.x < 1100 and DisplayServer.get_name() != "headless":
			var finger := InputEventScreenTouch.new()
			finger.position = screen
			finger.pressed = down
			Input.parse_input_event(finger)
			await process_frame
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = down
			mouse.position = screen
			mouse.global_position = screen
			root.push_input(mouse)
	await settle()


func snap(label: String) -> void:
	if output != "":
		await create_timer(0.25).timeout
		RenderingServer.force_draw()
		check(root.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK, "capture " + label)
