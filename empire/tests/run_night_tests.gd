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
	await settle()
	_words()
	_heights()
	await _docks()
	await _popups()
	await _keyboard()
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
