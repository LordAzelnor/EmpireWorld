extends SceneTree
## Recette sur une copie de Fonte Boa. -- --capture /chemin/vue.png pour conserver le rendu.
var failures: PackedStringArray = []


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("ÉCHEC : ", message)


func action(a: LocalAuthority, type: String, payload: Dictionary) -> void:
	var result := a.submit(GameCommand.make(type, payload))
	check(result.accepted, type + " : " + result.reason_code)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)   # le serveur sans écran ouvre une fenêtre de 64x64 : téléphone en paysage par défaut
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var a: LocalAuthority = authority.current
	a.save_path = ""  # jeu de test en mémoire
	action(a, "ResetGame", {})
	action(a, "FoundSociety", {"name":"Fonte Boa", "family":"agriculture"})
	# Deux achats par les boutons de la fiche du monde, avec les mêmes témoins que le test PostgreSQL.
	for pid: int in [46, 570]:
		var expected := 71493 if pid == 46 else 193633
		var balance := a.state.cash()
		game._on_parcel_selected(a._parcels[pid])
		await process_frame
		var clicked := false
		for button: Node in game._hud.find_children("*", "Button", true, false):
			if button.get_meta("atlas_action", "") == "acquire" and button.is_visible_in_tree() and not button.is_queued_for_deletion():
				check(button.tooltip_text.ends_with(Money.format_short(expected)), "montant du bouton de la fiche")
				button.pressed.emit()
				clicked = true
				break
		await process_frame
		check(clicked and balance - a.state.cash() == expected and a.state.owners.has(pid), "devis affiché et débit exact pour %d" % pid)
	action(a, "CedeParcel", {"parcel_id": 46, "price_cents": 70000})
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id":570, "building_id":"field_wheat", "slot":1})).reason_code == "slot_locked", "deuxième site verrouillé")
	a.state.society.level = 15
	a.state.society.cash = 100000000
	a.state.employees.append(EmployeeRules.starter(a._rs, "commerce", 1000001, "Camille"))
	var fonte_boa: Dictionary = a._parcels[570]
	var land_price := a._rs.purchase_price(fonte_boa,39)
	check(a._rs.works_quote("orchard",0,10).total == 11638000,"devis verger du niveau 1 à 10")
	check(is_equal_approx(a._rs.project_gain(fonte_boa,a._rs.building("orchard")),160.0) and a._rs.project_gain(fonte_boa,a._rs.building("supermarket")) == 0.0,"projet spécialisé ou hors spécialité")
	check(a._rs.purchase_price(fonte_boa,39) == land_price,"foncier indépendant du projet")
	_check_three_sites(a)
	# Reprise de la base historique à trois emplacements pour comparer le même modèle économique.
	a.state.parcel_development["570"].level = 7
	action(a, "BuildBuilding", {"parcel_id":570, "slot":0, "building_id":"orchard"})
	action(a, "BuildBuilding", {"parcel_id":570, "slot":1, "building_id":"supermarket"})
	var orchard := a.state.building_on(570, 0)
	var shop := a.state.building_on(570, 1)
	action(a, "AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":orchard.id})
	action(a, "AssignEmployee", {"employee_id":1000001, "building_id":shop.id})
	var economy := LocalAuthority.new()
	economy.setup(a._rs, 2026, "", a.world())
	economy.state = GameState.from_dict(a.snapshot().duplicate(true))
	action(a, "StartProduction", {"parcel_id":570, "building_id":orchard.id, "line":0, "recipe":0, "count":80})
	a.advance(1)
	action(a, "StartSale", {"parcel_id":570, "building_id":shop.id, "line":0, "product":"fruit", "qty":5, "unit_cents":80})
	# Même personnel et même niveau, sur une vraie parcelle sans spécialité agricole.
	var other := -1
	for plot: Dictionary in a.world().parcels:
		if not a._rs.terrain_favors(plot, "agriculture") and a._rs.acquisition_mode(plot.rarity) == "purchase" and a._rs.family_unlocked(a.state.level(), plot.family) and a._rs.can_acquire_rarity(a.state.level(), plot.rarity):
			other = int(plot.id)
			break
	check(other > 0, "parcelle de comparaison")
	action(a, "AcquireParcel", {"parcel_id":other, "price_cents":a._rs.purchase_price(a._parcels[other], 1)})
	action(a, "BuildBuilding", {"parcel_id":other, "building_id":"orchard", "slot":0})
	var neutral := a.state.building_on(other,0)
	var favored_rate := a.production_mult(orchard,0)
	var move := a.submit(GameCommand.make("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":neutral.id}))
	check(not move.accepted and move.detail.contains("Fonte Boa"), "réaffectation refusée avec parcelle")
	var normal_rate := EmployeeRules.team_yield_permille(a._rs, [a.state.employee(LocalAuthority.STARTER_ID)], "agriculture")
	check(not neutral.favored and orchard.favored and favored_rate == (normal_rate * GameState.Land.factor(a.state.plot_level(570)) / 10000) * 1100 / 1000, "cadence agricole +10 %")
	# Ouvrir depuis la fiche de la carte, puis manipuler la scène via les entrées du viewport.
	game._on_parcel_selected(a._parcels[570])
	await process_frame
	for button: Node in game._hud.find_children("*", "Button", true, false):
		if button.get_meta("atlas_action", "") == "open" and button.is_visible_in_tree():
			button.pressed.emit()
			break
	await create_timer(0.25).timeout
	check(game._parcel_view != null and game._parcel_view.section == "building_card", "fiche carte vers parcelle")
	if game._parcel_view == null:
		quit(1)
		return
	var scene: ParcelScene = game._parcel_view._scene
	var point := _site_point(scene, 0)
	_tap(scene, point)
	check(scene._inspected_slot == 0 and scene._outline.visible and game._parcel_view.section == "building_card", "premier toucher ouvre la fiche")
	if game._parcel_view.mobile_landscape():
		game._parcel_view._close_mobile_sheet()
	_tap(scene, _site_point(scene, 1))
	check(scene._inspected_slot == 1, "déplacement de la sélection")
	if game._parcel_view.mobile_landscape():
		game._parcel_view._close_mobile_sheet()
	_tap(scene, Vector2(3, 3))
	check(not scene._outline.visible, "zone neutre efface la sélection")
	var pan_before := scene._pan
	_finger(scene, point, 0, true)
	_drag(scene, point + Vector2(45, 28), 0)
	_finger(scene, point + Vector2(45, 28), 0, false)
	check(scene._pan != pan_before and not scene._outline.visible, "glisser déplace sans ouvrir")
	var middle := scene.size * 0.5
	_finger(scene, middle - Vector2(40,0), 0, true)
	_finger(scene, middle + Vector2(40,0), 1, true)
	_drag(scene, middle + Vector2(76,0), 1)
	_finger(scene, middle + Vector2(76,0), 1, false)
	_finger(scene, middle - Vector2(40,0), 0, false)
	check(scene._zoom > 1 and not scene._outline.visible, "pincement sans ouvrir la fiche")
	for slot in [1, 2, 0]:
		scene = game._parcel_view._scene
		_tap(scene, _site_point(scene, slot))
		if slot != 2:
			check(scene._inspected_slot == slot and scene._outline.visible, "sélection par la scène %d" % slot)
			check(game._parcel_view._footer.visible, "actions de la fiche visibles")
		await process_frame
		await process_frame
		check(game._activity_slot == slot, "ouverture du bon site %d" % slot)
		check(game._parcel_view.section == ("build" if slot == 2 else "building_card"), "panneau du site %d" % slot)
		if game._parcel_view.mobile_landscape():
			game._go_back()
			await process_frame
			check(not game._parcel_view._sheet_open, "volet fermé avant de toucher le terrain")
	scene = game._parcel_view._scene
	check(scene._sites[0].active and scene._sites[1].active, "animations simultanées")
	_tap(scene, _site_point(scene, 0))
	var args := OS.get_cmdline_user_args()
	var i := args.find("--capture")
	if i >= 0:
		await create_timer(3.0).timeout
		RenderingServer.force_draw()
		check(root.get_texture().get_image().save_png(args[i+1]) == OK, "capture")
	game._on_nav_pressed("p:back")
	await create_timer(0.2).timeout
	check(game._parcel_view == null and game._selected_parcel == 570, "retour carte")
	game._hud.hide_card()
	await process_frame   # la languette du tchat n'est visible que sur la carte seule : elle suit la fiche à la image suivante
	await process_frame
	var chat: ChatDock = game._chat
	var tab := chat._tab
	var zoom: GridContainer = game._hud._zoom_col
	for button in zoom.get_children():
		if button is Button:
			check(not tab.get_global_rect().intersects(button.get_global_rect()), "cibles zoom et tchat distinctes")
	_tap(tab, tab.size * 0.5)
	await create_timer(0.25).timeout
	check(chat._open, "languette ouvre le tchat")
	chat.close_top()
	await create_timer(0.25).timeout
	check(not chat._open, "fermeture du tchat")
	var scale := root.get_final_transform().get_scale()
	print("CIBLES ", root.size, " · tchat ", (tab.size * scale).round(), " · zoom ", (zoom.get_child(0).size * scale).round())
	_economy(economy)
	print("MINIBASE ", root.size, " · rendements ‰ ", normal_rate, " / ", favored_rate, " · ", failures.size(), " échec(s)")
	quit(0 if failures.is_empty() else 1)

func _site_point(scene: ParcelScene, slot: int) -> Vector2:
	return scene._origin() + scene.site_center(slot) * scene._scale_factor()


func _screen(control: Control, point: Vector2) -> Vector2:
	return root.get_final_transform() * (control.get_global_transform_with_canvas() * point)


func _tap(control: Control, point: Vector2) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = _screen(control, point)
		click.global_position = click.position
		click.pressed = down
		root.push_input(click)


func _finger(control: Control, point: Vector2, index: int, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = _screen(control, point)
	event.pressed = down
	root.push_input(event)


func _drag(control: Control, point: Vector2, index: int) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = _screen(control, point)
	root.push_input(event)


## Sept jours de jeu après installation. Un ordre quotidien et quatre réassorts possibles par jour.
func _economy(a: LocalAuthority) -> void:
	var orchard := a.state.building_on(570, 0)
	var shop := a.state.building_on(570, 1)
	var start_cash := a.state.cash()
	var start_sales := int(a.state.society.get("sales_total", 0))
	var orders := 0
	var daily_wages := 0
	for worker: Dictionary in a.state.employees:
		daily_wages += EmployeeRules.wage_cents_per_day(a._rs, worker)
	for hour in 7 * 24:
		if hour % 24 == 0 and orchard.lines[0].queue.is_empty():
			action(a, "StartProduction", {"parcel_id": 570, "building_id": orchard.id, "line": 0, "recipe": 0, "count": 80})
			orders += 1
		if hour % 6 == 0 and (shop.lines[0].get("sale", {}) as Dictionary).is_empty():
			var qty := mini(40, a.state.stock("fruit"))
			if qty > 0:
				action(a, "StartSale", {"parcel_id": 570, "building_id": shop.id, "line": 0, "product": "fruit", "qty": qty, "unit_cents": 80})
		a.advance(1)
	var sales := int(a.state.society.get("sales_total", 0)) - start_sales
	var net := a.state.cash() - start_cash
	check(sales > 0 and net == sales - daily_wages * 7, "ventes, salaires et revenu net concordent")
	print("ÉCONOMIE · 7 jours · ordres ", orders, " · ventes ", Money.format(sales), " · salaires/j ", Money.format(daily_wages), " · net ", Money.format(net))

func _check_three_sites(base: LocalAuthority) -> void:
	for kind: String in ["orchard", "supermarket"]:
		var a := LocalAuthority.new()
		a.setup(base._rs, 2026, "", base.world())
		a.state = GameState.from_dict(base.snapshot().duplicate(true))
		for slot in GameState.ACTIVITY_SLOTS:
			if slot > 0:
				var target := int(GameState.Land.rules.activity_levels[slot])
				a.state.plot_state(570).level = target - 1
				action(a, "UpgradeParcel", {"epoch":a.state.plot_state(570).get("epoch",0), "parcel_id":570, "target":target})
				check(a.state.available_sites(570) == slot, "travaux payés encore en cours")
				a.advance(GameState.Land.hours(target))
			action(a, "BuildBuilding", {"parcel_id": 570, "slot": slot, "building_id": kind})
			check(a.state.building_on(570, slot).type == kind, "trois sites de type " + kind)
		var occupied := a.submit(GameCommand.make("BuildBuilding", {"parcel_id": 570, "slot": 2, "building_id": kind}))
		check(occupied.reason_code == "parcel_built" and a.state.buildings.size() == 3, "emplacement déjà occupé")
