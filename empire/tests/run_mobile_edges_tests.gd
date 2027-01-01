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
	var physical := UiTheme.cutout_safe_area(pixels, system, holes, ceilf(4 * UiTheme.pixel_ratio()))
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
	var k := UiTheme.pixel_ratio()
	var scale := pixels / full.size
	var target := Rect2(tab.position * scale, tab.size * scale)
	check((target.size / k).distance_to(Vector2(72, 50)) <= 1, label + " · tchat agrandi")
	check(absf(target.get_center().y - physical.get_center().y) <= 1, label + " · centre vertical")
	for raw: Rect2 in holes:
		check(not raw.grow(ceilf(4 * k)).intersects(target.grow(-0.001)), label + " · hors du poinçon élargi")
	for part: Control in [chat._tab_icon, chat._mention_badge, chat._global_dot]:
		check(tab.grow(0.1).encloses(part.get_global_rect()), label + " · icône et badges dans la cible")
	if label in ["Camera-tchat", "Camera-bord", "Poincon-gauche"]:
		check(absf(target.position.x - holes[0].end.x - ceilf(4 * k)) < 1, label + " · marge unique")
	if label in ["Camera-ecartee", "Sans-decoupe", "Poincon-droite"]:
		check(target.position.x < 1, label + " · aucun retrait inutile")
	if label.begins_with("Camera-") or label == "Poincon-droite":
		print("DÉCOUPE ", label, " ", "parcelle " if plot else "monde ", target)
	if label == "Camera-tchat" and not plot and output != "":
		await illustrate(tab, holes[0], k, scale)
	if not plot:
		var server := game._hud._server_chip.get_global_rect() as Rect2
		check(protected(server, safe, holes) and not server.intersects(tab), label + " · accès serveur dégagé")
		check(not server.intersects(game._hud.parcel_filter()._button.get_global_rect()), label + " · serveur hors filtre")
		var shop: Rect2 = game._hud._shop_tab.get_global_rect()
		check(is_equal_approx(shop.size.x, shop.size.y), label + " · boutique carrée")
		check(protected(shop, safe, holes) and not nav.intersects(shop), label + " · boutique dégagée")
		for item in game._hud._shop_tab.get_child(0).get_children():
			check(shop.grow(1).encloses(item.get_global_rect()), label + " · contenu de la boutique")
	var face := chat._tab.get_theme_stylebox("normal") as StyleBoxFlat
	var edge := UiTheme.row_area(full.size, safe, tab.position.y, tab.end.y)
	check(absf(tab.position.x - edge.position.x) < 1 and face.expand_margin_left == 0, label + " · fond au bord utilisable")
	check(protected(top, safe, holes), label + " · bandeau")
	check(protected(nav, safe, holes), label + " · navigation")
	if label.begins_with("Poincon-"):
		check(absf(game._hud._top_bar.get_global_rect().get_center().x - full.get_center().x) < 2, label + " · profil sans retrait latéral")
		check(absf(game._hud._nav_row.get_global_rect().get_center().x - full.get_center().x) < 2, label + " · navigation centrée")
	if plot:
		var view: ParcelView = game._parcel_view
		check(absf(view._decor.get_global_rect().position.x) < 1 and absf(view._decor.size.x - full.size.x) < 1, label + " · décor bord à bord")
		for b: Button in view._town.find_children("*","Button",true,false):
			if b.is_visible_in_tree():
				var name_text := b.accessibility_name + b.text
				check(not tab.intersects(b.get_global_rect()), label + " · tchat dégagé de " + name_text)
				check(protected(b.get_global_rect(), safe, holes), label + " · bouton " + name_text)
	if label == "Sans-decoupe":
		check(hud.get_global_rect().is_equal_approx(full), "aucune marge fictive")
	if label in ["Poincon-gauche", "Ile-droite", "Sans-decoupe", "Ile-gauche"]:
		await snap(("Parcelle-" if plot else "Monde-") + label)
	return tab

## Visualisation de recette uniquement. Le contour cyan est la cible réelle du Button,
## le cercle noir représente la caméra et le tracé rouge sa zone protégée.
func illustrate(tab: Rect2, hole: Rect2, k: float, scale: Vector2) -> void:
	var overlay := Control.new()
	var chat: ChatDock = game._chat
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chat._set_mentioned(true)
	overlay.draw.connect(func() -> void:
		var margin := hole.grow(ceilf(4 * k))
		overlay.draw_circle(hole.get_center() / scale, hole.size.x * 0.5 / scale.x, Color.BLACK)
		overlay.draw_rect(Rect2(margin.position / scale, margin.size / scale), UiNight.ALERT, false, 1.5 / scale.x)
		overlay.draw_rect(tab, Color.CYAN, false, 1.5 / scale.x))
	await snap("Camera-tchat")
	chat._set_mentioned(false)
	overlay.queue_free()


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
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	UiTheme.preview_phone = true
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	preload("res://empire/tests/session_chat_fixture.gd").attach(game._chat)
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
		"Camera-angle":[full, [Rect2(0,px.y-119*k,119*k,119*k)]],
		"Camera-basse":[full, [Rect2(6*k,px.y-38*k,24*k,24*k)]],
		"Camera-ecartee":[full, [Rect2(6*k,px.y/2-70*k,24*k,24*k)]],
		"Camera-bord":[full, [Rect2(6*k,px.y/2-50*k,24*k,24*k)]],
		"Camera-tchat":[full, [Rect2(6*k,px.y/2-12*k,24*k,24*k)]],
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
		if label in ["Camera-tchat", "Poincon-droite", "Camera-bord", "Sans-decoupe"]:
			var dock: ChatDock = game._chat
			await press(dock._tab)
			check(dock._open, label + " · appui sur la cible")
			if label == "Camera-tchat":
				# Changer la découpe pendant la saisie sans redimensionner la fenêtre.
				dock._global._edit.text = "À bientôt"
				var rotated := await fit("Poincon-droite", full, cases["Poincon-droite"][1], false)
				check(absf(rotated.position.y - positions[label].position.y) <= 1, "rotation · hauteur constante")
				check(dock._open and dock._global._edit.text == "À bientôt", "rotation · brouillon conservé")
				dock._global._edit.clear()
			var safe := UiTheme.safe_rect(dock.size).grow(1)
			for control: Control in [dock._drawer, dock._global._edit, dock._global._send]:
				check(safe.encloses(control.get_global_rect()), label + " · tiroir et saisie hors découpe")
			check(not dock._tab.get_global_rect().intersects(dock._drawer.get_global_rect()), label + " · fermeture dégagée")
			await press(dock._tab)
			check(not game._chat._open, label + " · fermeture au même emplacement")
	await press(game._chat._tab)
	check(game._chat._open, "languette accessible côté poinçon")
	await press(game._chat._tab)
	for menu in ["companies","stocks","market","finance","ranking","shop","settings"]:
		if menu == "shop":
			await press(game._hud._shop_tab)
			check(game._info_panel is PremiumShop, "ouverture de la boutique au toucher")
		else:
			game._on_nav_pressed(menu)
		await settle()
		check(game._chat._tab.is_visible_in_tree() and game._chat._tab.get_global_rect().is_equal_approx(positions["Poincon-gauche"]), "tchat fixe · " + menu)
		await press(game._chat._tab)
		check(game._chat._open, "tchat ouvert · " + menu)
		game._go_back()
		check(not game._chat._open, "Retour referme uniquement le tchat · " + menu)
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
	await press(game._parcel_view._town._title)
	check(game._parcel_view.section == "details" and game._chat._tab.is_visible_in_tree(), "tchat disponible avec la fiche du terrain")
	await press(game._chat._tab)
	check(game._chat._open and game._parcel_view.section == "details", "ouverture sans quitter la fiche")
	await press(game._chat._tab)
	if args.has("--fold") or DisplayServer.get_name() == "headless":
		# Deux configurations physiques simulées, avec densités différentes.
		for screen: Array in [["Fold6-externe", Vector2i(2376, 968), 2.75], ["Fold6-interne", Vector2i(2160, 1856), 2.5]]:
			UiTheme._pixel_ratio = screen[2]
			root.size = screen[1]
			await settle()
			var frame := Rect2(Vector2.ZERO, Vector2(root.size))
			var hole := Rect2(18, frame.size.y * 0.5 - 32, 64, 64)
			var left := await fit(screen[0], frame, [hole], true)
			check(left.position.x > 0, screen[0] + " · poinçon à gauche")
			hole.position.x = frame.end.x - hole.end.x
			var right := await fit(screen[0], frame, [hole], true)
			check(right.position.x == 0 and absf(left.position.y - right.position.y) <= 1, screen[0] + " · rotation à droite")
			await press(game._chat._tab)
			check(game._chat._open, screen[0] + " · ouverture")
			await press(game._chat._tab)
			print("DÉCOUPE ", screen[0], " ", root.size, " ", left, " → ", right)
	UiTheme._preview_safe = Rect2()
	UiTheme._preview_holes = []
	print("EW-071 bords ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)
