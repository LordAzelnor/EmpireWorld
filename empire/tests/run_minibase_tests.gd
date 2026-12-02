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
	action(a, "AcquireParcel", {"parcel_id":570, "price_cents":a._rs.purchase_price(a._parcels[570],0)})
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
	check(not neutral.favored and orchard.favored and favored_rate == normal_rate * 1100 / 1000, "cadence agricole +10 %")
	game._open_parcel_view(570, 0)
	await create_timer(0.25).timeout
	for slot in [1, 2, 0]:
		var scene: ParcelScene = game._parcel_view._scene
		var point := scene._origin() + Vector2(scene.ACTIVITY_CENTERS[slot]) * scene._scale_factor()
		check(scene._spot(point) == "activity:%d" % slot, "zone de sélection %d" % slot)
		var screen := root.get_final_transform() * (scene.get_global_transform_with_canvas() * point)
		if OS.has_feature("android"):
			# Le pilote de recette touche ces coordonnées via le système Android.
			print("MINI_TAP ", slot, " ", roundi(screen.x), " ", roundi(screen.y))
			for step in 300:
				if game._activity_slot == slot:
					break
				await create_timer(0.1).timeout
		else:
			for pressed in [true, false]:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.position = screen
				click.global_position = screen
				click.pressed = pressed
				root.push_input(click)
		await process_frame
		await process_frame
		check(game._activity_slot == slot, "sélection par la scène %d" % slot)
		check(game._parcel_view.section == ("build" if slot == 2 else "production"), "panneau du site %d" % slot)
	var scene: ParcelScene = game._parcel_view._scene
	check(scene._sites[0].active and scene._sites[1].active, "animations simultanées")
	var args := OS.get_cmdline_user_args()
	var i := args.find("--capture")
	if i >= 0:
		await create_timer(3.0).timeout
		RenderingServer.force_draw()
		check(root.get_texture().get_image().save_png(args[i+1]) == OK, "capture")
	_economy(economy)
	print("MINIBASE ", root.size, " · rendements ‰ ", normal_rate, " / ", favored_rate, " · ", failures.size(), " échec(s)")
	quit(0 if failures.is_empty() else 1)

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
			action(a, "BuildBuilding", {"parcel_id": 570, "slot": slot, "building_id": kind})
			check(a.state.building_on(570, slot).type == kind, "trois sites de type " + kind)
		var occupied := a.submit(GameCommand.make("BuildBuilding", {"parcel_id": 570, "slot": 2, "building_id": kind}))
		check(occupied.reason_code == "parcel_built" and a.state.buildings.size() == 3, "emplacement déjà occupé")
