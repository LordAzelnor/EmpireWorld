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
	for part: Control in [chat._tab_icon, chat._chevron, chat._mention_badge, chat._global_dot]:
		check(tab.grow(0.1).encloses(part.get_global_rect()), label + " · icône et badges dans la cible")
	if not chat._open and label in ["Camera-tchat", "Camera-bord", "Poincon-gauche"]:
		check(absf(target.position.x - holes[0].end.x - ceilf(4 * k)) < 1, label + " · marge unique")
	if not chat._open and label in ["Camera-ecartee", "Sans-decoupe", "Poincon-droite"]:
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
	var seam := chat._drawer.get_global_rect().end.x if chat._open else 0.0
	check(absf(tab.position.x - maxf(seam, edge.position.x)) < 1, label + " · position de la cible")
	check(absf(tab.position.x - face.expand_margin_left - seam) < 1, label + " · fond décoratif jointif")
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


func maps(label: String, holes: Array, region: bool) -> void:
	var dock: ChatDock = game._chat
	var pf: ParcelFilter = game._hud.parcel_filter()
	var map: WorldMapView = game._map
	var view := root.get_visible_rect().size
	var safe := UiTheme.safe_rect(view)
	var k := UiNight.pixel()
	var name := ("region-" if region else "globe-") + label
	check(map.is_visible_in_tree() == region and pf.hidden_count() == 0, name + " · vue et filtres initiaux")
	var overlay := Control.new()
	if output != "" and not holes.is_empty():
		dock.add_child(overlay)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		overlay.draw.connect(func() -> void:
			for hole: Rect2 in holes:
				var scale := view / Vector2(root.size)
				overlay.draw_circle(hole.get_center() * scale, hole.size.x * 0.5 * scale.x, Color.BLACK))
	game._missions_dock._gift.show()
	game._missions_dock._other.show()
	game._missions_dock._layout_shortcuts()
	await settle()
	var button := pf._button.get_global_rect()
	var mini := map._mini.get_global_rect()
	var center := map._view
	var obstacles: Array[Control] = [game._hud._shop_tab, game._missions_dock._tab, game._missions_dock._gift, game._missions_dock._other]
	var band := UiTheme.row_area(view, safe, button.position.y, button.end.y)
	var expected := minf(view.x - 6 * k, band.end.x)
	print("CARTE ", name, " · filtre ", root.get_final_transform() * button, " · mini ", root.get_final_transform() * mini)
	check(absf(button.size.x - button.size.y) < 1 and absf(button.size.x / k - 44) < 1, name + " · filtre carré")
	check(absf(button.get_center().y - dock._tab.get_global_rect().get_center().y) <= k, name + " · sur l’axe du tchat")
	check(absf(button.end.x - expected) <= k, name + " · bord droit utile")
	check(pf.button_bottom() < button.position.y and pf._button.text == "" and pf._button.tooltip_text == "Filtrer les parcelles", "carte sans bande réservée au filtre")
	if region:
		var usable := UiTheme.row_area(view, safe, mini.position.y, mini.end.y)
		check(absf(mini.position.x - usable.position.x) <= k and absf(mini.end.y - game._hud.nav_top()) <= k, name + " · mini-carte au bord")
		check(not mini.intersects(dock._tab.get_global_rect()), name + " · mini-carte et tchat distincts")
	for control: Control in obstacles:
		if control.is_visible_in_tree():
			check(not button.intersects(control.get_global_rect()), name + " · bouton dégagé de " + control.accessibility_name)
	if region:
		# Écarter la vue du centre pour rendre un éventuel clic traversant observable.
		map._pan(Vector2(150, 100))
		center = map._view
		var goal := map._frame.clamp_view(map._frame.middle, map._limits)
		check(not center.is_equal_approx(goal), name + " · point de départ décentré")
		await press(dock._tab)
		await press(map._mini)
		check(dock._open and center.is_equal_approx(map._view), name + " · le tchat intercepte le geste")
		await press(dock._tab)
		await press(map._mini)
		check(map._view.distance_to(goal) < 0.1, name + " · recentrage tactile")
		center = map._view
	for active in [false, true]:
		var suffix := "-actif" if active else "-inactif"
		if active:
			await press(pf._button)
			check(pf.is_open(), name + " · ouverture du panneau")
			if not pf.is_open():
				overlay.queue_free()
				return
			for tab: String in ["state", "family", "rarity"]:
				await press(pf._tab_buttons[tab])
				var row := pf._pages[tab].get_child(0) as Button
				await press(row)
				check(pf._tab == tab and pf.hidden()[tab].size() == 1, name + " · masquer un critère " + tab)
				if tab == "family":
					var last := pf._pages[tab].get_child(-1) as Button
					await press(last)
					check(pf.hidden()[tab].size() == 2, name + " · dernière famille atteignable")
					await press(last)
				var rect := pf._panel.get_global_rect()
				check(rect.end.x < button.position.x and safe.grow(1).encloses(rect), name + " · panneau protégé")
				check(rect.end.y <= game._hud.nav_top() and (not region or rect.position.y >= pf._continent_row.get_global_rect().end.y), name + " · sélecteur et navigation dégagés")
				check(rect.grow(1).encloses(pf._all.get_global_rect()), name + " · remise à zéro accessible")
				for control: Control in obstacles:
					if control.is_visible_in_tree():
						check(not rect.intersects(control.get_global_rect()), name + " · panneau hors de " + control.accessibility_name)
			if output != "":
				await snap(name + "-panneau")
			await press(pf._button)
			check(not pf.is_open() and pf.hidden_count() == 3 and pf._badge.visible, name + " · badge actif")
			check(button.grow(1).encloses(pf._badge.get_global_rect()), name + " · badge protégé")
		check(button.is_equal_approx(pf._button.get_global_rect()), name + " · forme fixe")
		if output != "":
			await snap(name + suffix + "-ferme")
		await press(dock._tab)
		check(dock._open and absf(dock._drawer.global_position.x) < 1, name + " · tiroir au bord physique")
		check(absf(dock._tab.global_position.x - dock._drawer.get_global_rect().end.x) <= k, name + " · fermeture jointive")
		check(safe.grow(1).encloses(dock._content.get_global_rect()), name + " · marge intérieure")
		if dock._open and not active and not holes.is_empty():
			for step in [0.02, 0.06, 0.10, 0.50, 1.0]:
				dock._set_slide(step)
				await settle()
				var seam := dock._drawer.get_global_rect().end.x
				var face := dock._tab.get_theme_stylebox("normal") as StyleBoxFlat
				check(absf(dock._tab.global_position.x - face.expand_margin_left - seam) <= k, name + " · raccord pendant le passage sous la caméra")
				var visible_text := dock._clip.get_global_rect().intersection(dock._rail.get_global_rect())
				check(visible_text.size.x <= 0.001 or safe.grow(0.1).encloses(visible_text), name + " · texte protégé pendant le mouvement " + str(visible_text))
				for hole: Rect2 in holes:
					var expanded := hole.grow(ceilf(4 * UiTheme.pixel_ratio()))
					check(not expanded.intersects((root.get_final_transform() * dock._tab.get_global_rect()).grow(-0.01)), name + " · cible hors caméra pendant le mouvement")
		check(mini.is_equal_approx(map._mini.get_global_rect()) and center.is_equal_approx(map._view), name + " · carte immobile")
		if output != "":
			await snap(name + suffix + "-ouvert")
		await press(dock._tab)
		check(not dock._open and center.is_equal_approx(map._view), name + " · retour sans déplacement")
	var criteria := pf.hidden()
	await press(pf._button)
	await press(dock._tab)
	check(dock._open and not dock._crosses_filter(), name + " · filtre puis tchat sans superposition")
	await press(dock._tab)
	check(pf.is_open() and pf.hidden() == criteria, name + " · retour aux critères du filtre")
	await press(pf._button)
	await press(dock._tab)
	await press(pf._button)
	check(pf.is_open() and not (dock._open and dock._crosses_filter()), name + " · tchat puis filtre sans superposition")
	await press(pf._button)
	check(dock._open and not pf.is_open(), name + " · retour au tchat")
	await press(dock._tab)
	check(not pf.is_open() and not dock._open and map._view.is_equal_approx(center), name + " · rien à rouvrir ni décaler")
	await press(pf._button)
	check(pf.is_open() and pf._all.is_visible_in_tree(), name + " · réouverture avant remise à zéro")
	if pf.is_open():
		await press(pf._all)
	check(not pf._badge.visible and pf.hidden_count() == 0, name + " · réinitialisation")
	pf.close()
	check(map.is_visible_in_tree() == region, name + " · vue inchangée")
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
	# Distribuer chaque appui synthétique immédiatement, même si le rendu est lent.
	Input.use_accumulated_input = false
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
		if label in ["Sans-decoupe", "Camera-tchat", "Poincon-droite"]:
			await maps(label, cases[label][1], false)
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
			for control: Control in [dock._content, dock._global._edit, dock._global._send]:
				check(safe.encloses(control.get_global_rect()), label + " · tiroir et saisie hors découpe")
			check(not dock._tab.get_global_rect().intersects(dock._drawer.get_global_rect().grow(-0.1)), label + " · fermeture dégagée")
			await press(dock._tab)
			check(not game._chat._open, label + " · fermeture au même emplacement")
	game._map.show_continent("Europe")
	await settle()
	for label: String in ["Sans-decoupe", "Camera-tchat", "Poincon-droite"]:
		await fit(label, cases[label][0], cases[label][1], false)
		await maps(label, cases[label][1], true)
	game._map.go_home()
	await fit("Poincon-gauche", cases["Poincon-gauche"][0], cases["Poincon-gauche"][1], false)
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
	check(absf(drawer.global_position.x) <= 1, "fond du tiroir au bord")
	check(UiTheme.safe_rect(root.get_visible_rect().size).grow(2).encloses(game._chat._content.get_global_rect()), "contenu dans la zone sûre")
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
