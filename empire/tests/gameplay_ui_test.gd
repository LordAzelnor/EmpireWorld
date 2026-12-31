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
		var target := "%s « %s »" % [control.name, str(control.get("text"))]
		parent.ensure_control_visible(control)
		await settle()
		if not is_instance_valid(control):
			check(false, "cible refaite pendant le geste : " + target)
			return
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


## Choisit une entrée d'un menu déroulant par son texte, comme le ferait le joueur.
func choose(menu: OptionButton, text: String) -> void:
	for i in menu.item_count:
		if menu.get_item_text(i) == text:
			menu.select(i)
			menu.item_selected.emit(i)
			await settle()
			return
	check(false, "entrée « %s » du menu" % text)


## Vrai si un texte visible sous `node` contient `part`.
func says(node: Node, part: String) -> bool:
	return node.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.is_visible_in_tree() and not l.is_queued_for_deletion() and l.text.contains(part))


## Bouton d'une fiche (carte ou parcelle), retrouvé par son action.
func sheet_button(sheet: Control, action: String) -> Button:
	for button: Button in sheet.find_children("*", "Button", true, false):
		if str(button.get_meta("atlas_action", "")) == action and not button.is_queued_for_deletion():
			return button
	check(false, "bouton « %s » de la fiche" % action)
	return null


func snap(label: String) -> void:
	if output != "":
		await create_timer(0.25).timeout
		RenderingServer.force_draw()
		check(root.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK, "capture " + label)
