extends "res://empire/tests/gameplay_ui_test.gd"
## EW-069 : barres et fenêtres « nuit et or ».
## --resolution LxH, puis -- [--phone] [--density N] [--captures <dossier>] ; sans fenêtre : -- --size LxH.

## Bas de la barre du haut, retrait de la carte, haut de la barre du bas : relevés avant EW-069. Le monde se cale dessus.
const HEIGHTS := {
	"1920x1080": [82.0, 79.0, 990.0], "1366x768": [89.956, 79.0, 988.0], "2560x1440": [79.0, 79.0, 1012.0], "1024x768": [120.0, 102.0, 1317.0],
	"844x390 tel": [141.0, 141.0, 930.0], "740x360 tel": [150.0, 150.0, 918.0], "2400x1080 tel": [134.0, 134.0, 938.0],
}

var game: Node
var hud: Control   # sans type : Hud ne se compile qu'après les autoloads
var a: LocalAuthority
var farm: Dictionary
var shop: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--captures"):
		output = args[args.find("--captures") + 1]
	if args.has("--size"):
		var wanted := args[args.find("--size") + 1].split("x")
		root.size = Vector2i(int(wanted[0]), int(wanted[1]))
	if args.has("--density"):
		UiTheme._pixel_ratio = float(args[args.find("--density") + 1])
	UiTheme.preview_phone = args.has("--phone")
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	hud = game._hud
	a = auth.current
	root.get_node("GameClock").set_process(false)
	_found()
	preload("res://empire/tests/session_chat_fixture.gd").attach(game._chat)
	await settle()
	_words()
	_heights()
	await _docks()
	await _popups()
	await _keyboard()
	await _building_window()
	await _large_windows()
	await _account_windows()
	await _small_windows()
	await _quotes()
	await _long_values()
	print("EW-069 ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)


func _command(type: String, args: Dictionary) -> void:
	var result := a.submit(GameCommand.make(type, args))
	check(result.accepted, type + " · " + result.reason_code)


func _building(pid: int, type: String, slot: int, level: int) -> Dictionary:
	var lines := []
	for i in a._rs.lines_for(a._rs.building(type), level):
		lines.append({"queue": [], "acc": 0, "running": false, "e_paid": 0, "cyc": 0})
	var b := {"id": 9000 + a.state.buildings.size(), "parcel_id": pid, "type": type, "slot": slot, "level": level, "enterprise_id": int(a.state.owners[pid]),
		"progress": 0, "running": false, "lines": lines, "upgrade_to": 0, "upgrade_left": 0, "cycles": 0}
	a.state.buildings.append(b)
	return b


## Un champ et un supermarché de niveau 4, au repos.
func _found() -> void:
	a.save_path = ""
	_command("ResetGame", {})
	_command("FoundSociety", {"name": "Beubeu", "family": "agriculture"})
	a._wall_ms = -1
	a.state.society["level"] = 12
	a.state.society["cash"] = 900000000
	for pid: int in [1091, 66]:
		_command("AcquireParcel", {"parcel_id": pid, "price_cents": a._rs.purchase_price(a._parcels[pid], a.state.owned_count())})
	farm = _building(1091, "field_wheat", 0, 4)
	shop = _building(66, "supermarket", 0, 4)
	StockRules.give(a._rs, a.state, "vegetables", 340)
	StockRules.give(a._rs, a.state, "wheat", 400)
	game._refresh_all()
	if is_instance_valid(game._founding):
		game._founding.queue_free()
	game._close_all_screens()
	hud.hide_card()
	hud.hide_modal()
	if is_instance_valid(game._reward_view):
		game._reward_view.queue_free()
		game._reward_view = null


func _words() -> void:
	for sample: Array in [[200, "Blé", "200 de blé"], [80, "Fruits", "80 fruits"], [1, "Fruits", "1 fruit"], [40, "Acier", "40 d’acier"], [5, "Œufs", "5 œufs"], [12, "Bois", "12 de bois"],
			[30, "Jus de fruits", "30 de jus de fruits"], [1, "Pommes de terre", "1 pomme de terre"], [3, "Planches (bois de construction)", "3 planches"], [7, "Équipements réseau", "7 équipements réseau"]]:
		check(ActivityFeed.amount(sample[0], sample[1]) == sample[2], "quantité · " + ActivityFeed.amount(sample[0], sample[1]))
	for sample: Array in [[25.0, "25 s"], [59.2, "1 min"], [2280.0, "38 min"], [3600.0, "1 h"], [15840.0, "4 h 24"], [-1.0, "En pause"]]:
		var said := ActivityFeed.short(sample[0])
		check(said == sample[1] or sample[0] == 59.2 and said == "60 s", "durée · " + said)
	check(UiNight.short_number(1234567890) == "1,23" + Money.NBSP + "Md" and UiNight.short_number(123456789) == "123" + Money.NBSP + "M" and UiNight.short_number(35187) == Money.grouped(35187), "grands nombres abrégés")


func _heights() -> void:
	var tag := "%dx%d%s" % [root.size.x, root.size.y, " tel" if UiTheme.preview_phone else ""]
	if not HEIGHTS.has(tag):
		return
	var found := [hud.status_bottom(), hud.top_inset(), hud.nav_top()]
	for i in 3:
		check(absf(found[i] - HEIGHTS[tag][i]) < 0.01, "hauteurs inchangées · %s au lieu de %s" % [found, HEIGHTS[tag]])


## Pixels logiques d'une cible.
func _logical(control: Control) -> Vector2:
	return control.get_global_rect().size / UiNight.pixel()


func _docks() -> void:
	var view := hud.get_viewport_rect()
	var tabs: Rect2 = hud._nav_row.get_global_rect()
	for sales: bool in [false, true]:
		var dock: Button = hud.activity_dock(sales)
		var rect := dock.get_global_rect()
		check(dock.visible and view.encloses(rect.grow(-1)) and not rect.grow(-1).intersects(tabs), "zone dans la barre, à côté des onglets · " + dock.name)
		check(_logical(dock).x >= 43.9 and _logical(dock).y >= 43.9, "cible de 44 pixels · %s %s" % [dock.name, _logical(dock)])
		check(dock._medals[0].medal.mode == NightMedallion.Mode.FREE and dock._medals[0].box.visible and not dock._medals[1].box.visible, "au repos : une ligne libre invite à agir")
		check(dock._row.get_combined_minimum_size().x <= dock._row.size.x + 1, "le contenu tient dans sa zone · " + dock.name)
		check(dock._note.text.contains("libre") and dock._note.text.begins_with(str((shop if sales else farm).lines.size())), "nombre de lignes libres · " + dock._note.text)
	for button: Button in hud._top_bar.find_children("*", "Button", true, false) + hud._nav_buttons.values():
		check(_logical(button).x >= 43.9 and _logical(button).y >= 43.9 or not UiTheme.phone_layout() and _logical(button).y >= 36, "cible · %s %s" % [button.name, _logical(button)])
	await snap("repos")
	_command("AssignEmployee", {"employee_id": LocalAuthority.STARTER_ID, "building_id": farm.id, "line": 0})
	_command("StartProduction", {"parcel_id": 1091, "building_id": farm.id, "line": 0, "recipe": 0, "count": 200})
	_command("StartSale", {"parcel_id": 66, "building_id": shop.id, "line": 0, "product": "vegetables", "qty": 90, "unit_cents": MarketRules.price_cents(a._rs, a.state, 2026, "vegetables")})
	game._refresh_all()
	await settle()
	var made: Button = hud.activity_dock(false)
	var medal: NightMedallion = made._medals[0].medal
	check(medal.mode == NightMedallion.Mode.LOT and medal.tint == UiNight.MAKE, "production : anneau vert")
	check(hud.activity_dock(true)._medals[0].medal.tint == UiNight.SELL, "vente : anneau orange")
	# Les zones suivent l'horloge sur place.
	var kept: Array = made._row.get_children()
	var before: float = game._activity_rows(false)[0].left
	for id: String in game._activity_memory:
		game._activity_memory[id].at -= 600.0
	var after: float = game._activity_rows(false)[0].left
	check(absf(before - after - 600.0) < 2.0, "le temps restant suit l’horloge · %.1f" % (before - after))
	game._refresh_activity()
	check(made._row.get_children() == kept and made._medals[0].medal == medal, "mise à jour sans reconstruire la barre")
	await snap("en-cours")


func _inside(popup: Node) -> void:
	var rect: Rect2 = popup.panel.get_global_rect()
	check(hud.get_viewport_rect().encloses(rect) and rect.position.y >= hud.status_bottom() - 1 and rect.end.y <= hud.nav_top() + 1, "petite fenêtre entre les barres · " + str(rect))
	for button: Button in popup.panel.find_children("*", "Button", true, false):
		check(_logical(button).x >= (43.9 if UiTheme.phone_layout() else 36.0) and _logical(button).y >= (43.9 if UiTheme.phone_layout() else 36.0), "cible de la petite fenêtre · %s %s" % [button.name, _logical(button)])
		check(button.get_global_rect().end.x <= rect.end.x, "ligne dans la fenêtre")


func _popups() -> void:
	for sales: bool in [false, true]:
		var b := shop if sales else farm
		await press(hud.activity_dock(sales))
		var popup: Node = game._activity_popup
		check(is_instance_valid(popup) and popup.sales == sales, "petite fenêtre ouverte")
		if not is_instance_valid(popup):
			return
		_inside(popup)
		check(popup._parts.size() == b.lines.size() and popup._sub.visible, "une ligne par ligne du bâtiment")
		await snap("ventes" if sales else "productions")
		var rows: Array = popup.body.get_children()
		game._refresh_activity()
		check(popup.body.get_children() == rows, "lignes mises à jour sur place")
		# Un second appui sur le même bouton ferme.
		await press(hud.activity_dock(sales))
		check(not is_instance_valid(game._activity_popup), "second appui : fermée")
		# Un appui à côté ferme sans rien toucher derrière.
		await press(hud.activity_dock(sales))
		var far := Vector2(hud.size.x * (0.2 if sales else 0.8), (hud.status_bottom() + hud.nav_top()) * 0.5)
		await _click(far)
		check(not is_instance_valid(game._activity_popup) and not hud.is_card_open() and game._globe.visible, "appui à côté : fermée")
		# Une ligne en cours ouvre son bâtiment.
		await press(hud.activity_dock(sales))
		await press(game._activity_popup.body.find_child("Line_%d_%d" % [b.id, 0], true, false))
		check(not is_instance_valid(game._activity_popup) and is_instance_valid(game._parcel_view) and game._parcel_view_id == int(b.parcel_id), "une ligne ouvre son bâtiment")
		game._close_parcel_view()
		await settle()
		await press(hud.activity_dock(sales))
		await press(game._activity_popup.body.find_child("Line_%d_%d" % [b.id, 1], true, false))
		check(is_instance_valid(game._parcel_view) and (game._parcel_view._focus_rack == 1 if sales else game._parcel_view._sel_line == 1), "une ligne libre ouvre la bonne ligne")
		game._close_parcel_view()
		await settle()
	# Une seule à la fois ; la barre garde son effet.
	await press(hud.activity_dock(false))
	await press(hud.activity_dock(true))
	check(root.get_tree().get_nodes_in_group(&"night_popups").size() == 1 and game._activity_popup.sales, "une seule petite fenêtre à la fois")
	check(game._search.visible, "la recherche reste dans la barre")
	await press(hud._nav_buttons.stocks)
	check(not is_instance_valid(game._activity_popup) and is_instance_valid(game._stocks), "un onglet ferme la petite fenêtre et ouvre la sienne")
	game._close_all_screens()
	await settle()


func _click(point: Vector2) -> void:
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.position = root.get_final_transform() * point
		mouse.global_position = mouse.position
		root.push_input(mouse)
	await settle()


func _keyboard() -> void:
	var dock: Button = hud.activity_dock(false)
	dock.grab_focus()
	for key: Key in [KEY_ENTER, KEY_ESCAPE]:
		for down: bool in [true, false]:
			var event := InputEventKey.new()
			event.keycode = key
			event.physical_keycode = key
			event.pressed = down
			root.push_input(event)
			await process_frame
		await settle()
		if key == KEY_ENTER:
			check(is_instance_valid(game._activity_popup) and game._activity_popup.panel.is_ancestor_of(root.gui_get_focus_owner()), "Entrée ouvre et place le clavier dans la fenêtre")
		else:
			check(not is_instance_valid(game._activity_popup) and dock.has_focus(), "Échap ferme et rend le clavier au bouton")
	dock.release_focus()


## Une grande fenêtre : sa place, la taille des cibles et des textes, rien qui dépasse ni ne soit coupé.
func _window(window: NightWindow, label: String) -> void:
	await _frame(window._panel, label, not UiTheme.phone_layout())
	check(window._panel.size.distance_to(window.area().size) < maxf(2.0, window.area().size.x * 0.002), "%s · largeur commune, %s au lieu de %s" % [label, window._panel.size, window.area().size])


## Un cadre quelconque : `between`, il tient entre les deux barres ; sinon dans l'écran.
func _frame(frame: Control, label: String, between := false) -> void:
	await settle()
	var golden := frame.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree() and b.get_meta("night_role", "") == "gold")
	check(golden.size() <= 1 or label.begins_with("boutique"), "%s · un seul bouton doré, %d trouvés" % [label, golden.size()])   # la boutique en a un par offre, comme la maquette
	var rect: Rect2 = frame.get_global_rect()
	var phone := UiTheme.phone_layout()
	check(hud.get_viewport_rect().encloses(rect) and (not between or rect.position.y >= hud.status_bottom() - 1 and rect.end.y <= hud.nav_top() + 1), label + " · place de la fenêtre " + str(rect))
	for control: Control in frame.find_children("*", "Control", true, false):
		if not control.is_visible_in_tree() or not control is Button and not control is Label:
			continue
		var at := control.get_global_rect()
		var text := str(control.get("text"))
		var strip := control.get_parent().get_parent() if control.get_parent() != null else null
		while strip != null and strip.name not in ["Strip", "Catalogue"]:   # Catalogue : les offres de la boutique, qui défilent au-delà de quatre
			strip = strip.get_parent()
		if strip == null:   # une rangée qui défile coupe exprès son dernier élément
			check(at.position.x >= rect.position.x - 1 and at.end.x <= rect.end.x + 1, "%s · « %s » dans la fenêtre" % [label, text])
		if control is Button:
			var least := 43.9 if phone else 23.9
			check(_logical(control).y >= least and _logical(control).x >= least, "%s · cible « %s » %s" % [label, text if text != "" else control.accessibility_name, _logical(control)])
		elif text != "":
			check(not phone or control.get_theme_font_size("font_size") * control.get_global_transform().get_scale().x / UiNight.pixel() >= 11.5, "%s · texte « %s » lisible" % [label, text])
			check(control.autowrap_mode != TextServer.AUTOWRAP_OFF or control.get_minimum_size().x <= control.size.x + 1, "%s · « %s » entier" % [label, text])


## Lancer une production sans quitter la fenêtre, puis l'arrêter en deux appuis.
func _building_window() -> void:
	game._open_parcel_view(1091, 0)
	await settle()
	var view: ParcelView = game._parcel_view
	view.set_section("production")
	await _window(view._screen, "production")
	check(view._desk is LinesView and view._desk.line == 1, "la première ligne libre est déjà choisie")
	var form: OrderDialog = view._desk.form
	check(form._go.disabled and form._go.text == "Choisis un employé", "le bouton dit ce qui manque")
	var hired := EmployeeRules.starter(a._rs, "agriculture", 900001, "Ana Prats")
	a.state.employees.append(hired)
	game._refresh_all()
	await settle()
	await press(form._faces.find_child("Face900001", true, false))
	form._set_qty(40)
	await settle()
	check(not form._go.disabled and form._go.text == "Lancer 40 de blé", "le bouton dit ce qu’il va faire · " + form._go.text)
	check(int(a.state.employee(900001).assigned) == 0 and farm.lines[1].queue.is_empty(), "rien ne part tant que le bouton doré n’est pas touché")
	check(form._totals.text(0) != "–" and form._totals.text(1) != "–" and form._totals.text(2) != "–", "prêt à, énergie et valeur en direct")
	await _window(view._screen, "lancer")
	await snap("lancer")
	await press(form._go)
	check(farm.lines[1].queue.size() == 1 and int(farm.lines[1].queue[0].left) + int(farm.lines[1].queue[0].get("made", 0)) <= 40 and int(a.state.employee(900001).assigned) == int(farm.id), "production lancée avec son équipe")
	check(not is_instance_valid(form) or form.is_queued_for_deletion(), "la fiche de la ligne remplace le formulaire")
	await _window(view._screen, "ligne en marche")
	await snap("en-marche")
	var stop: Button = view._screen.foot.find_child("Stop", true, false)
	await press(stop)
	check(stop.text == "Confirmer" and farm.lines[1].queue.size() == 1, "premier appui : rien n’est arrêté")
	stop._process(4.1)
	check(stop.text == "Arrêter", "sans second appui, le bouton revient à « Arrêter »")
	await press(stop)
	await press(stop)
	check(farm.lines[1].queue.is_empty(), "second appui : la ligne est arrêtée")
	await settle()
	check(is_instance_valid(view._desk.form), "la ligne libérée propose de relancer")
	for tab: Array in [["sale", "stock et ventes"], ["flow", "vue des flux"]]:
		await press(view._screen.tab_button(tab[0]))
		check(view._view == tab[0], "onglet · " + tab[1])
		await _window(view._screen, tab[1])
		await snap(tab[0])
	view.set_section("team")
	await _window(view._screen, "équipe")
	await snap("equipe")
	if not UiTheme.phone_layout():   # les barres restent utilisables, et une seule grande fenêtre est ouverte à la fois
		await press(hud.find_child("NotificationsButton", true, false))
		check(is_instance_valid(game._notif_panel) and view.screen_visible(), "les notifications s’ouvrent au-dessus de la fenêtre")
		game._go_back()
		await settle()
		game._on_nav_pressed("finance")
		await settle()
		check(not view.screen_visible(), "une autre fenêtre remplace celle du bâtiment")
		game._close_all_screens()
	game._close_parcel_view()
	# Au supermarché : vendre depuis la même fenêtre.
	game._open_parcel_view(66, 0)
	await settle()
	view = game._parcel_view
	view.set_section("production")
	await _window(view._screen, "rayons")
	form = view._desk.form
	form._set_qty(30)
	await settle()
	check(form._go.text == "Vendre 30 légumes", "vente : le bouton dit ce qu’il va faire · " + form._go.text)
	var stock := a.state.stock("vegetables")
	await press(form._go)
	check(a.state.stock("vegetables") == stock - 30, "mise en rayon")
	await _window(view._screen, "rayon occupé")
	await snap("rayon")
	stop = view._screen.foot.find_child("Stop", true, false)
	await press(stop)
	await press(stop)
	check(a.state.stock("vegetables") > stock - 30, "vente arrêtée, invendus rendus")
	game._close_parcel_view()
	await settle()


## Toutes les fenêtres du lot 3, avec des listes assez longues pour défiler.
func _large_windows() -> void:
	for i in 14:
		var spec: String = ["agriculture", "commerce", "extraction", "transformation"][i % 4]
		var person := EmployeeRules.starter(a._rs, spec, 910000 + i, ["Ana Prats", "Maximilien de la Tour", "Ilse Vogt"][i % 3])
		a.state.employees.append(person)
	for product: String in ["fruit", "wood", "eggs", "milk"]:
		StockRules.give(a._rs, a.state, product, 120)
	game._refresh_all()
	await press(hud.find_child("EnergyPill", true, false))
	check(game._popup() != null and says(game._popup(), "Recharge"), "énergie dans sa petite fenêtre")
	_inside(game._popup())
	await snap("energie")
	game._go_back()
	await settle()
	game._open_properties()
	await _window(game._panel.window, "parcelles")
	await snap("parcelles")
	await press(game._panel.window.left.find_child("AttentionFilter", true, false))
	await _window(game._panel.window, "parcelles à traiter")
	await press(game._panel.window.tab_button("employees"))
	await _window(game._panel.window, "employés")
	await snap("employes")
	game._emp_panel.focus_employee(910002)
	await settle()
	for action: String in ["Affecter", "Former", "Vendre"]:
		var button: Button = null
		for b: Button in game._panel.window.foot.find_children("*", "Button", true, false):
			if b.text.begins_with(action) and not b.is_queued_for_deletion():
				button = b
		check(button != null and not button.disabled, "employés · action " + action)
		if button != null and not button.disabled:
			await press(button)
			await _window(game._panel.window, "employés, " + action)
			await snap("employes-" + action.to_lower())
			game._go_back()
			await settle()
	game._open_inventory()
	await _window(game._stocks.window, "stocks")
	await snap("stocks")
	await press(game._stocks.window.tab_button("warehouses"))
	await _window(game._stocks.window, "entrepôts")
	await snap("entrepots")
	game._open_market()
	await _window(game._market_panel.window, "marché, acheter")
	await snap("marche-acheter")
	for tab: String in ["employees", "sell", "auctions", "contracts"]:
		var target: Button = game._market_panel.window.tab_button(tab) if tab != "employees" else game._market_panel.window.left.find_child("Tabs", true, false).get_node(tab)
		await press(target)
		await _window(game._market_panel.window, "marché, " + tab)
		await snap("marche-" + tab)
	game._market_panel.contracts.open_form()
	await _window(game._market_panel.window, "nouveau contrat")
	await snap("contrat-nouveau")
	game._close_all_screens()
	await settle()


## Finance, Social, Profil, Paramètres et Boutique.
func _account_windows() -> void:
	await press(hud._nav_buttons.finance)
	await _window(game._panel.window, "finance")
	await snap("finance")
	await press(game._panel.window.tab_button("transactions"))
	await _window(game._panel.window, "transactions")
	await snap("transactions")
	game._close_all_screens()
	await settle()
	await press(hud._nav_buttons.ranking)
	await _window(game._info_panel.ranking.window, "social")
	await snap("social")
	game._info_panel.ranking._select_social("friends")
	await _window(game._info_panel.ranking.window, "amis")
	game._open_profile()
	for tab: String in ["empire", "economy", "steps"]:
		game._info_panel.select_tab(tab)
		await _window(game._info_panel.window, "profil, " + tab)
	await snap("profil")
	game._open_settings()
	await _window(game._info_panel.window, "paramètres")
	await snap("parametres")
	game._open_shop()
	await settle()
	for tab: String in ["Packs", "Employés", "Ducats", "Skins", "Jetons"]:
		var target: Button = game._info_panel.window.tab_button(tab)
		if target != null:
			await press(target)
		await _window(game._info_panel.window, "boutique, " + tab)
	await snap("boutique")
	game._close_info()
	await settle()


## Petites fenêtres ancrées : ouvertes par leur bouton, une à la fois, fermées par Retour.
func _small_windows() -> void:
	for spec: Array in [["NotificationsButton", "notifications"], ["EnergyPill", "energie"]]:
		await press(hud.find_child(spec[0], true, false))
		check(game._popup() != null, spec[1] + " : petite fenêtre ouverte")
		_inside(game._popup())
		await _frame(game._popup().panel, spec[1], true)
		await snap(spec[1])
		game._go_back()
		await settle()
		check(game._popup() == null, spec[1] + " : Retour ferme")
	game._on_mission_action("daily")
	await settle()
	check(game._popup() != null and game._popup().body.find_child("Days", true, false) != null, "récompense du jour : une case par jour")
	await _frame(game._popup().panel, "récompense du jour", true)
	await snap("recompense-du-jour")
	game._go_back()
	await settle()
	game._search.open()
	await _frame(game._search._drop, "recherche")
	check(game._search._drop.find_children("Plot_*", "", true, false).size() > 0, "recherche : tes parcelles avant la saisie")
	game._search._edit.text = "blé"
	game._search._edit.text_changed.emit("blé")
	await create_timer(0.4).timeout
	await _frame(game._search._drop, "recherche, blé")
	await snap("recherche")
	game._search.close_all()
	await settle()
	game._chat._toggle(true)
	await create_timer(0.3).timeout
	await _frame(game._chat._drawer, "tchat")
	await snap("tchat")
	game._chat._toggle(false)
	await create_timer(0.3).timeout


## Devis et confirmations : à côté de la fiche, avec un bouton doré qui dit ce qu'il fait.
func _quotes() -> void:
	game._open_parcel_view(1091, 0)
	await settle()
	var upgrade := a.state.building_by_id(int(farm.id))
	game._parcel_view.set_section("building_upgrade")
	await settle()
	var cash := a.state.cash()
	game._confirm_parcel_work(1091, "UpgradeBuilding")
	await settle()
	var quote: NightDialog = game._info_panel.dialog
	await _frame(quote._panel, "devis", true)
	check(quote.near.has_area() and (UiTheme.phone_layout() or not quote._panel.get_global_rect().intersects(quote.near.grow(-1))), "devis à côté de sa fiche")
	check(says(quote, "Du niveau %d au niveau %d" % [upgrade.level, int(upgrade.level) + 1]) and says(quote, "Solde après les travaux"), "niveau visé et solde annoncés")
	check(quote.foot.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "Améliorer" and b.get_meta("tut", "") == "work_ok"), "action dite et désignée par le tutoriel")
	await snap("devis")
	game._go_back()
	await settle()
	check(game._info_panel == null and a.state.cash() == cash, "Retour ferme le devis sans rien payer")
	game._open_land_project(1091)
	await settle()
	await _frame(game._info_panel.dialog._panel, "projet", true)
	game._close_info()
	game._close_parcel_view()
	await settle()
	var free := 0
	while a.state.owners.has(free) or not game._parcels_by_id.has(free):
		free += 1
	game._open_land_bid(free)
	await settle()
	var bid: NightDialog = game._info_panel.dialog
	await _frame(bid._panel, "enchère foncière")
	var step := bid.find_child("LandBid", true, false) as NightKit.Stepper
	var go: Button = bid.foot.get_child(bid.foot.get_child_count() - 1)
	step.edited.emit("0,01")
	check(go.disabled and go.text == "Change ta mise" and says(bid, "Il faut au moins"), "mise trop basse : refusée et expliquée")
	step.edited.emit("abc")
	check(go.disabled and says(bid, "Écris un montant"), "mise illisible : expliquée")
	game._close_info()
	hud.show_modal("Pendant ton absence", "Durée : 3 h 12\nDucats : +1 200", [["daily", "Continuer"]])
	await settle()
	await _frame(hud._modal._panel, "annonce")
	check(says(hud._modal, "3 h 12") and says(hud._modal, "Ducats"), "faits de l’absence")
	hud.hide_modal()
	await settle()


func _long_values() -> void:
	a.state.society.name = "Compagnie des Hauts Plateaux"
	a.state.society.cash = 123456789012
	a.state.empire_tokens = 123456789
	game._refresh_all()
	await settle()
	var view := hud.get_viewport_rect()
	var last := 0.0
	for item: Control in [hud._avatar_slot, game._search._glass if UiTheme.compact_mode() else game._search._bar, hud.find_child("EnergyPill", true, false), hud.find_child("ParcelPill", true, false),
			hud.find_child("DucatBalance", true, false), hud.find_child("EmpireTokens", true, false), hud.find_child("NotificationsButton", true, false), hud.find_child("Settings", true, false)]:
		var rect := item.get_global_rect()
		check(view.encloses(rect.grow(-1)) and rect.position.x >= last - 1, "longs soldes : rien ne dépasse ni ne se chevauche · " + item.name)
		last = rect.end.x
	await snap("longs-soldes")
