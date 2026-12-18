extends "res://empire/tests/gameplay_ui_test.gd"

var game: Node
var a: LocalAuthority

func _initialize() -> void:
	run.call_deferred()

func cmd(kind: String, payload: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " · " + result.reason_code)

func protected(box: Rect2, safe: Rect2, holes: Array) -> bool:
	var scale := root.get_visible_rect().size / Vector2(root.size)
	if holes.is_empty():
		return safe.grow(2).encloses(box)
	for hole: Rect2 in holes:
		if Rect2(hole.position * scale, hole.size * scale).intersects(box):
			return false
	return root.get_visible_rect().grow(2).encloses(box)

func fit(label: String, system: Rect2, holes: Array, plot: bool) -> Rect2:
	var pixels := Vector2(root.size)
	var physical := UiTheme.cutout_safe_area(pixels, system, holes, 4 * UiTheme.pixel_ratio())
	UiTheme._preview_holes = holes
	UiTheme._preview_safe = Rect2(physical.position / pixels, physical.size / pixels)
	game._safe_poll = 0.0
	game._chat._layout_in = 0.0
	await settle()
	await settle()
	var full := root.get_visible_rect()
	var safe := UiTheme.safe_rect(full.size)
	var hud: Control = game._hud
	var top: Rect2 = game._hud._top_bar.get_global_rect()
	var nav: Rect2 = game._hud._nav_row.get_global_rect()
	check(top.end.y <= nav.position.y, label + " · barres séparées")
	var chat: ChatDock = game._chat
	var tab := chat._tab.get_global_rect()
	check(chat._tab.is_visible_in_tree(), label + " · tchat accessible")
	check(protected(tab, safe, holes), label + " · tchat en sécurité")
	check(tab.size.x >= UiTheme.sp(72) and tab.size.y >= UiTheme.sp(50), label + " · tchat agrandi")
	if not plot:
		var shop: Rect2 = game._hud._shop_tab.get_global_rect()
		check(is_equal_approx(shop.size.x, shop.size.y), label + " · boutique carrée")
		check(protected(shop, safe, holes) and not nav.intersects(shop), label + " · boutique dégagée")
		for item in game._hud._shop_tab.get_child(0).get_children():
			check(shop.grow(1).encloses(item.get_global_rect()), label + " · contenu de la boutique")
	var face := chat._tab.get_theme_stylebox("normal") as StyleBoxFlat
	check(absf(tab.position.x - face.expand_margin_left) < 1, label + " · fond tchat au bord")
	check(protected(top, safe, holes), label + " · bandeau")
	check(protected(nav, safe, holes), label + " · navigation")
	if label.begins_with("Poincon-"):
		check(absf(game._hud._top_bar.get_global_rect().get_center().x - full.get_center().x) < 2, label + " · profil sans retrait latéral")
		check(absf(game._hud._nav_row.get_global_rect().get_center().x - full.get_center().x) < 2, label + " · navigation centrée")
	if plot:
		var mobile = game._parcel_view._mobile
		check(not mobile._number.get_global_rect().intersects(mobile._services.get_global_rect()), label + " · numéro dégagé")
		check(not mobile._activities.get_global_rect().intersects(mobile._services.get_global_rect()), label + " · services dégagés")
		check(absf(mobile.global_position.x) < 1 and absf(mobile.size.x - full.size.x) < 1, label + " · papier bord à bord")
		check(not mobile._details.get_global_rect().intersects(mobile._land_level.get_global_rect()), label + " · accès au niveau")
		for b: Button in mobile.find_children("*","Button",true,false):
			if b.is_visible_in_tree():
				check(not tab.intersects(b.get_global_rect()), label + " · tchat dégagé de " + b.text)
				check(protected(b.get_global_rect(), safe, holes), label + " · bouton " + b.text)
	if label == "Sans-decoupe":
		check(hud.get_global_rect().is_equal_approx(full), "aucune marge fictive")
	if label in ["Poincon-gauche", "Ile-droite", "Sans-decoupe", "Ile-gauche"]:
		await snap(("Parcelle-" if plot else "Monde-") + label)
	return tab

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport")+1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]),int(dims[1]))
	if args.has("--density"):
		UiTheme._pixel_ratio = float(args[args.find("--density")+1])
	UiTheme.preview_phone = true
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	cmd("ResetGame", {})
	cmd("FoundSociety", {"name":"Beubeu","family":"agriculture"})
	a.state.society.level = 30
	a.state.society.cash = 300000000
	var pid := 570
	cmd("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":a._rs.purchase_price(a._parcels[pid],0)})
	a.state.plot_state(pid).level = 6
	cmd("BuildBuilding", {"parcel_id":pid,"building_id":"field_wheat","slot":0})
	cmd("BuildBuilding", {"parcel_id":pid,"building_id":"orchard","slot":1})
	game._refresh_all()
	await settle()
	var px := Vector2(root.size)
	var k := UiTheme.pixel_ratio()
	var full := Rect2(Vector2.ZERO, px)
	var cases := {
		"Sans-decoupe":[full, []],
		"Camera-haute":[full, [Rect2(6*k,12*k,24*k,24*k)]],
		"Deux-cameras":[full, [Rect2(6*k,12*k,24*k,24*k),Rect2(px.x-34*k,px.y/2-12*k,24*k,24*k)]],
		"Camera-basse":[full, [Rect2(6*k,px.y-38*k,24*k,24*k)]],
		"Camera-tchat":[full, [Rect2(6*k,px.y-142*k,24*k,24*k)]],
		"Poincon-droite":[full, [Rect2(px.x-34*k,px.y/2-12*k,24*k,24*k)]],
		"Ile-droite":[Rect2(0,0,px.x-59*k,px.y-16*k), []],
		"Ile-gauche":[Rect2(59*k,0,px.x-59*k,px.y-16*k), []],
		"Deux-cotes":[Rect2(59*k,0,px.x-118*k,px.y-16*k), []],
		"Encoche":[full, [Rect2(0,px.y/2-62*k,34*k,124*k)]],
		"Poincon-gauche":[Rect2(34*k,0,px.x-34*k,px.y), [Rect2(10*k,px.y/2-12*k,24*k,24*k)]],
	}
	var positions := {}
	for label: String in cases:
		positions[label] = await fit(label, cases[label][0], cases[label][1], false)
	await press(game._chat._tab)
	check(game._chat._open, "languette accessible côté poinçon")
	for menu in ["companies","stocks","market","finance","ranking","shop","settings"]:
		if menu == "shop":
			await press(game._hud._shop_tab)
			check(game._info_panel is PremiumShop, "ouverture de la boutique au toucher")
		else:
			game._on_nav_pressed(menu)
		await settle()
		check(not game._chat._open and not game._chat._tab.is_visible_in_tree(), "tchat masqué · " + menu)
		game._close_all_screens(true)
		await settle()
		check(game._chat._tab.is_visible_in_tree(), "retour du tchat · " + menu)
	game._open_parcel_view(pid)
	await settle()
	for label: String in cases:
		var tab := await fit(label, cases[label][0], cases[label][1], true)
		check(tab.is_equal_approx(positions[label]), label + " · position stable")
	await press(game._chat._tab)
	await create_timer(0.28).timeout
	check(game._chat._open, "ouverture du tchat")
	var drawer: Control = game._chat._drawer
	var box := Rect2(drawer.global_position, drawer.size * drawer.scale)
	check(UiTheme.safe_rect(root.get_visible_rect().size).grow(2).encloses(box), "tiroir dans la zone sûre")
	await snap("Tchat")
	game._chat.close_top()
	await create_timer(0.28).timeout
	await press(game._parcel_view._mobile._details)
	check(not game._chat._tab.is_visible_in_tree(), "tchat masqué dans Détails")
	UiTheme._preview_safe = Rect2()
	UiTheme._preview_holes = []
	print("EW-055 ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)
