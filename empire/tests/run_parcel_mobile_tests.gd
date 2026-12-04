extends SceneTree
## Lancer en paysage avec --resolution 740x360 ou 844x390. -- --captures enregistre les trois vues.

var failures := PackedStringArray()
var game: Node
var authority: LocalAuthority


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("ÉCHEC · ", message)


func command(kind: String, data: Dictionary) -> void:
	var result := authority.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " · " + result.reason_code)


func settle() -> void:
	for i in 4:
		await process_frame


func click(b: Button) -> void:
	check(b.is_visible_in_tree(), "bouton visible · " + b.text)
	var point := root.get_final_transform() * (b.get_global_transform_with_canvas() * (b.size / 2))
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event)
	await settle()


func touch(scene: ParcelScene, point: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * point)
	event.pressed = down
	root.push_input(event)


func tap(scene: ParcelScene, point: Vector2) -> void:
	touch(scene, point, true)
	touch(scene, point, false)
	await settle()


func site(scene: ParcelScene, slot: int) -> Vector2:
	return scene._origin() + Vector2(scene.ACTIVITY_CENTERS[slot]) * scene._scale_factor()


func capture(stem: String) -> void:
	if "--captures" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var dir := ProjectSettings.globalize_path("res://captures/ew-014")
		DirAccess.make_dir_recursive_absolute(dir)
		var img := root.get_texture().get_image()
		check(img.get_size() == root.size, "dimensions de la capture")
		check(img.save_png("%s/%s-%dx%d.png" % [dir, stem, root.size.x, root.size.y]) == OK, "capture " + stem)


func details(view: ParcelView) -> void:
	var pid := int(view._info.id)
	var slot := int(view._info.activity_slot)
	for b: Button in view._mobile.find_children("*", "Button", true, false):
		if b.text == "Détails":
			await click(b)
			break
	check(view._sheet_open and view._section_title.text == "Détails du terrain", "fiche Détails")
	check(view._right.get_child(0).text == view._info.title, "nom complet dans la fiche")
	var fixed := view._close_sheet.global_position
	view._scroll.scroll_vertical = 250
	await settle()
	check(view._scroll.scroll_vertical > 0 and view._close_sheet.global_position == fixed, "seule la fiche défile")
	await click(view._close_sheet)
	check(not view._sheet_open and view._info.id == pid and view._info.activity_slot == slot, "retour à la parcelle et à la sélection")


func layout(view: ParcelView) -> void:
	var mobile := view._mobile
	var zoom := root.get_final_transform().get_scale()
	for b: Button in mobile.find_children("*", "Button", true, false):
		if b.is_visible_in_tree():
			var real_size := b.size * zoom
			check(real_size.x >= 43.9 and real_size.y >= 43.9, "cible de 44 px · " + b.text)
			check(get_root().get_visible_rect().encloses(b.get_global_rect()), "bouton dans la fenêtre · " + b.text)
	check(mobile.get_global_rect().end.y <= game._hud._nav_row.get_global_rect().position.y, "navigation dégagée")
	check(view._scene.size.y * zoom.y >= 100, "terrain tactile")
	if not view._info.owned:
		check(mobile._coords.get_line_count() == 1 and mobile.get_global_rect().encloses(mobile._coords.get_global_rect()), "coordonnées lisibles en pied de terrain")


func _run() -> void:
	root.get_node("Authority").online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	authority = root.get_node("Authority").current
	authority.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Atelier du Levant", "family":"agriculture"})
	game._refresh_all()
	var free_id := -1
	var locked_id := -1
	for p: Dictionary in authority.world().parcels:
		var action: Dictionary = game._acquire_action(authority._rs, authority.state, p)
		if action.action == "acquire" and (free_id == -1 or p.biome_key == "temperate"):
			free_id = p.id
		elif str(action.blocked_text).begins_with("Niveau") and (locked_id == -1 or p.biome_key == "desert"):
			locked_id = p.id
		if free_id > 0 and locked_id > 0 and authority._parcels[locked_id].biome_key == "desert" and authority._parcels[free_id].biome_key == "temperate":
			break
	check(free_id > 0 and locked_id > 0, "terrains réels éligibles et verrouillés")
	if free_id < 0 or locked_id < 0:
		quit(1)
		return
	game._open_parcel_view(locked_id)
	await settle()
	var v: ParcelView = game._parcel_view
	check(v._info.blocked_text == v._mobile._status.text and v._mobile._action == "quote", "raison de verrouillage et devis")
	await layout(v)
	await capture("terrain-verrouille")
	await click(v._mobile._primary)
	check(is_instance_valid(game._info_panel) and game._info_panel.title_text() == "Devis de travaux", "devis du terrain verrouillé")
	game._go_back()
	await settle()
	game._open_parcel_view(free_id)
	await settle()
	v = game._parcel_view
	check(v._mobile._primary.text == "Acheter · " + str(v._info.price_text), "prix de l’achat")
	check(game._hud._nav_buttons.size() == 3, "navigation du terrain libre")
	await capture("terrain-achetable")
	await details(v)
	await click(v._mobile._secondary)
	check(is_instance_valid(game._info_panel), "devis du terrain achetable")
	game._go_back()
	await settle()
	var balance := authority.state.cash()
	var price := int(v._info.price)
	await click(v._mobile._primary)
	check(authority.state.owners.has(free_id) and balance - authority.state.cash() == price, "achat au prix affiché")
	check(v._mobile._action == "build" and v._info.activity_slot == 0, "premier emplacement constructible")
	await click(v._mobile._primary)
	check(v.section == "build" and v._sheet_open, "accès à la construction")
	await click(v._close_sheet)
	authority.state.society.level = 15
	authority.state.society.cash = 3000000
	command("BuildBuilding", {"parcel_id":free_id, "building_id":"orchard", "slot":0})
	var orchard := authority.state.building_on(free_id, 0)
	orchard.level = 7
	authority.state.record_site_progress(orchard)
	command("BuildBuilding", {"parcel_id":free_id, "building_id":"supermarket", "slot":1})
	command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":orchard.id})
	command("StartProduction", {"parcel_id":free_id, "building_id":orchard.id, "line":0, "recipe":0, "count":80})
	var eid := int(orchard.enterprise_id)
	StockRules.deposit(authority.state, eid, "fruit", StockRules.room(authority._rs, authority.state, eid, "fruit"))
	authority.advance(2)
	v.refresh(game._parcel_view_info(authority.state, free_id, 0))
	await settle()
	var scene := v._scene
	await tap(scene, site(scene, 1))
	check(v._info.activity_slot == 1 and scene._inspected_slot == 1 and not v._sheet_open, "sélection au toucher du supermarché")
	await tap(scene, site(scene, 0))
	check(v._info.activity_slot == 0 and scene._inspected_slot == 0 and scene._open_button.visible, "déplacement de la sélection au verger")
	check(v._mobile._action == "stock" and v._mobile._status.text.contains("entrepôt plein"), "priorité au stock réel")
	check(game._hud._nav_buttons.size() == 6, "six destinations de la parcelle achetée")
	await layout(v)
	await details(v)
	var bubble := scene._open_button.get_rect().get_center()
	touch(scene, bubble, true)
	var end := bubble + Vector2(UiTheme.sp(24), UiTheme.sp(8))
	var drag := InputEventScreenDrag.new()
	drag.position = root.get_final_transform() * (scene.get_global_transform_with_canvas() * end)
	root.push_input(drag)
	touch(scene, end, false)
	await settle()
	check(not v._sheet_open and scene._inspected_slot == 0, "glisser sur Ouvrir conserve la sélection")
	await tap(scene, scene._open_button.get_rect().get_center())
	check(v._sheet_open and v.section == "production" and v._view == "prod", "Ouvrir affiche la gestion du verger")
	for tab_name in ["Stock et vente", "Vue des flux", "Production"]:
		var found := false
		for button: Button in v._right.find_children("*", "Button", true, false):
			if button.text == tab_name:
				await click(button)
				found = true
				break
		check(found and v._section_title.text == tab_name, "onglet de gestion · " + tab_name)
	game._go_back()
	await settle()
	await click(v._mobile._slots_buttons[2])
	check(game._hud._toast_label.text == authority.state.site_requirement(authority._rs, free_id, 2), "cadenas et bâtiment requis au niveau 7")
	await click(v._mobile._primary)
	check(v._sheet_open and v._view == "sale" and v._prod == "fruit", "stock du produit du verger")
	game._go_back()
	await settle()
	check(not v._sheet_open and v._scene == scene and scene._inspected_slot == 0 and scene._open_button.visible, "retour du stock sur le bâtiment sélectionné")
	await create_timer(2.6).timeout
	await capture("parcelle-equipee")
	print("EW-014 ", root.size, " · ", failures.size(), " échec(s)")
	quit(1 if not failures.is_empty() else 0)
