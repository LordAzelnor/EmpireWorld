extends "res://empire/tests/gameplay_ui_test.gd"

var a: LocalAuthority
var game: Node
var rs: Ruleset
var plot_a := 570
var plot_b := 46

func _initialize() -> void:
	run.call_deferred()

func cmd(kind: String, payload: Dictionary) -> CommandResult:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " · " + result.reason_code)
	return result

func buy(pid: int) -> void:
	cmd("AcquireParcel", {"parcel_id":pid, "rank":a.state.owned_count()+1, "price_cents":rs.purchase_price(a._parcels[pid],a.state.owned_count())})

func service_stats(level: int, office: int, capacity: int, recharge: int, economy: int) -> void:
	check(a.state.plot_level(plot_a) == level, "niveau du terrain")
	check(a.state.plot_bonus(rs,plot_a,"management","production_permille_per_level") == office, "gestion locale")
	check(StockRules.plot_capacity(rs,a.state,plot_a) == capacity, "capacité locale")
	check(a.state.plot_bonus(rs,plot_a,"logistics","energy_regen_permille_per_level") == recharge, "recharge locale")
	check(a.state.plot_bonus(rs,plot_a,"logistics","sale_energy_cut_permille_per_level") == economy, "économie locale")

func tap_site(v: ParcelView, slot: int) -> void:
	await tap_model(v._scene, v._scene.site_center(slot))

func tap_model(scene: ParcelScene, model_point: Vector2) -> void:
	var point := scene._origin() + model_point * scene._scale_factor()
	var screen := root.get_final_transform() * (scene.get_global_transform_with_canvas() * point)
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = down
		mouse.position = screen
		mouse.global_position = screen
		root.push_input(mouse)
		await process_frame
	await settle()

func migration_fixture() -> void:
	var old := a.state.to_dict()
	for key in ["parcel_schema", "parcel_development", "plot_stocks"]:
		old.erase(key)
	var id := a.state.company_id()
	var other := id + 8
	old.enterprises.append({"id":other,"name":"Ancien atelier","family":"extraction","hq":{"warehouse":2,"place":{"warehouse":{"parcel":plot_b,"slot":1}},"upgrade_kind":"warehouse","upgrade_to":3,"upgrade_left":12}})
	old.owners[str(plot_b)] = other
	old.parcel_tiers = {str(plot_a):3}
	old.stocks = {str(id):{"wheat":5100},str(other):{"wheat":600}}
	old.enterprises[0].hq = {"logistics":2,"place":{"logistics":{"parcel":plot_a,"slot":2}}}
	var converted := GameState.from_dict(old)
	check(converted.migration_error == "" and converted.company_id() == id, "conversion des entreprises")
	check(converted.stock("wheat") == 5700 and converted.plot_stocks.is_empty(), "surplus historique unique sans origine")
	check(converted.service(plot_b,"warehouse").upgrade_left == 12 and converted.service_level(plot_a,"logistics") == 2, "chantier payé et services d’origine")
	check(converted.available_sites(plot_a) == 3 and converted.cash() == a.state.cash() and converted.buildings.size() == a.state.buildings.size(), "droits, bâtiments et solde")
	var rows := HoldingCodec.to_rows(37, converted)
	var reopened := HoldingCodec.from_rows(rows)
	check(reopened.plot_state(plot_b) == converted.plot_state(plot_b) and reopened.stock("wheat") == 5700, "reprise SQL sans double conversion")
	old.enterprises[0].hq.logistics = 3
	old.enterprises[0].hq.place.logistics.parcel = -1
	check(not GameState.from_dict(old).migration_error.is_empty(), "placement invalide isolé")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport")+1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]),int(dims[1]))
	UiTheme.preview_phone = root.size.y <= 500
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	rs = a._rs
	cmd("ResetGame", {})
	cmd("FoundSociety", {"name":"Recette des parcelles","family":"agriculture"})
	a.state.society.level = 30
	a.state.society.cash = 300000000
	var id := a.state.company_id()
	var purchased: Array[int] = []
	for p: Dictionary in a.world().parcels:
		if p.family == "agriculture" and p.rarity == "H" and purchased.size() < 4:
			buy(int(p.id))
			purchased.append(int(p.id))
	buy(1629)
	purchased.append(1629)
	for pid in purchased:
		check(a.state.owners[pid] == id, "entreprise inchangée à l’achat")
		cmd("CedeParcel", {"parcel_id":pid,"price_cents":rs.parcel_price_cents(a._parcels[pid].rarity)})
	check(a.state.owned_count() == 0 and a.state.company_id() == id, "cession du dernier terrain")
	buy(plot_b)
	buy(plot_a)
	check(a.state.owners[plot_b] == id and a.state.owners[plot_a] == id, "rachat dans la même entreprise")
	for lvl in range(1,11):
		check(GameState.Land.sites(lvl) == 1 + int(lvl >= 4) + int(lvl >= 7), "seuils des sites")
	a.state.plot_state(plot_a).level = 6
	var slot := 0
	for kind in ["management","warehouse","logistics"]:
		a.state.plot_state(plot_a).services[kind] = {"slot":slot,"level":4-slot,"upgrade_to":0,"upgrade_left":0}
		slot += 1
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"field_wheat","slot":0})
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"orchard","slot":1})
	var orchard := a.state.building_on(plot_a,1)
	cmd("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":orchard.id})
	cmd("StartProduction", {"parcel_id":plot_a,"building_id":orchard.id,"line":0,"recipe":0,"count":20})
	service_stats(6,1320,3475,550,660)
	var terms := {"parcel_id":plot_b, "target":2, "epoch":a.state.plot_state(plot_b).epoch}
	cmd("CedeParcel", {"parcel_id":plot_b, "price_cents":rs.parcel_price_cents(a._parcels[plot_b].rarity)})
	buy(plot_b)
	var intact := a.state.cash()
	check(not a.submit(GameCommand.make("UpgradeParcel",terms)).accepted and intact == a.state.cash(), "devis antérieur à la cession")
	check(not a.submit(GameCommand.make("UpgradeParcel",{"parcel_id":1629,"target":2,"epoch":0})).accepted, "parcelle non détenue")
	var fresh := a.state.plot_state(plot_b)
	cmd("UpgradeParcel", {"parcel_id":plot_b,"epoch":fresh.epoch,"target":2})
	var before := a.state.cash()
	var upgrade := GameCommand.make("UpgradeParcel",{"epoch":a.state.plot_state(plot_a).get("epoch",0), "parcel_id":plot_a,"target":7,"cost":2100000})
	check(a.submit(upgrade).accepted and a.submit(upgrade).replayed, "un chantier malgré une répétition")
	check(a.state.cash() == before-2100000 and a.state.plot_state(plot_a).upgrade_left == 24, "prix et durée du niveau 7")
	check(not a.submit(GameCommand.make("UpgradeParcel",{"epoch":a.state.plot_state(plot_a).get("epoch",0), "parcel_id":plot_a,"target":7})).accepted, "double clic rejeté")
	a.advance(23)
	check(a.state.available_sites(plot_a) == 2, "troisième site verrouillé avant achèvement")
	a.advance(1)
	service_stats(7,1344,3520,560,672)
	check(a.state.available_sites(plot_a) == 3 and a.state.building_on(plot_a,2).is_empty(), "troisième site vide")
	check(a.state.plot_level(plot_b) == 2 and StockRules.plot_capacity(rs,a.state,plot_b) == 1000, "terrain voisin intact")
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"supermarket","slot":2})
	check(not a.submit(GameCommand.make("BuildBuilding",{"parcel_id":plot_a,"slot":3,"building_id":"supermarket"})).accepted, "aucun quatrième site")
	check(not a.submit(GameCommand.make("UpgradeHq",{"epoch":a.state.plot_state(plot_a).get("epoch",0), "parcel_id":plot_a,"kind":"warehouse","slot":0,"target":1})).accepted, "un entrepôt par parcelle")
	StockRules.deposit(a.state,id,"wheat",45,plot_a)
	StockRules.deposit(a.state,id,"wheat",20,plot_b)
	StockRules.deposit(a.state,id,"wheat",5)
	var src := StockRules.take(a.state,"wheat",69,id,plot_b)
	check(src == [{"eid":id,"parcel":plot_b,"qty":20},{"eid":id,"parcel":plot_a,"qty":45},{"eid":id,"parcel":0,"qty":4}], "prélèvement B, A et reliquat")
	var divisor := 10 * rs.energy_sale_units_per_energy()
	check(EnergyRules.sale_cost(rs,a.state,src,69) == (69*10000-45*672+divisor-1)/divisor, "remise sur les seules 45 unités de A")
	StockRules.give_back(rs,a.state,"wheat",StockRules.consume(src,10))
	check(StockRules.in_plot(a.state,plot_a,"wheat") == 45 and StockRules.in_plot(a.state,plot_b,"wheat") == 10 and a.state.stock("wheat") == 60, "annulation partielle par origine")
	migration_fixture()
	cmd("StartProduction", {"parcel_id":plot_a,"building_id":orchard.id,"line":0,"recipe":0,"count":20})
	if args.has("--save-fixture"):
		a.save_path = args[args.find("--save-fixture")+1]
		check(a._save(), "sauvegarde du compte de recette")
		a.save_path = ""
	game._refresh_all()
	game._open_parcel_view(plot_a)
	var view: ParcelView = game._parcel_view
	await settle()
	await tap_site(view,0)
	check(view.section == "building_card" and view._info.activity_slot == 0, "champ au premier geste")
	if view.mobile_landscape():
		await press(view._close_sheet)
	await tap_site(view,1)
	check(view.section == "building_card" and view._info.building.building_id == orchard.id, "verger au premier geste")
	check(view._footer.get_child_count() == 2, "deux actions fixes")
	if view._footer.get_child_count() != 2:
		quit(1)
		return
	check(view.get_global_rect().encloses(view._footer.get_global_rect()), "actions visibles dans la fenêtre")
	await snap("01-fiche")
	await press(view._footer.get_child(1))
	check(view.section == "building_upgrade" and view._info.building.building_id == orchard.id, "améliorer le verger")
	check(view._right.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.text not in ["Parcelle", "Bâtiment"]), "amélioration du bâtiment sans onglets")
	await snap("02-ameliorer-batiment")
	var balance := a.state.cash()
	var upgrade_button := view._footer.find_children("*","Button",true,false).filter(func(button: Button) -> bool: return button.get_meta("tut", "") == "upgrade")
	check(upgrade_button.size() == 1, "une action pour le bâtiment sélectionné")
	if upgrade_button.size() == 1:
		await press(upgrade_button[0])
		check(is_instance_valid(game._info_panel), "confirmation du bâtiment")
		game._close_info()
		check(a.state.cash() == balance and int(orchard.upgrade_to) == 0, "annulation sans dépense")
	await press(game._hud._nav_buttons["p:upgrade"])
	check(view.section == "upgrade" and view._info.id == plot_a, "menu Améliorer réservé à la parcelle active")
	var plot_buttons := view._footer.find_children("*", "Button", true, false)
	check(plot_buttons.size() == 1, "une seule action dans le volet de la parcelle, sans onglets")
	await snap("02-ameliorer-parcelle")
	if plot_buttons.size() == 1:
		var events: Array[String] = []
		view.parcel_upgrade_pressed.connect(func() -> void: events.append("parcel"), CONNECT_ONE_SHOT)
		view.upgrade_pressed.connect(func() -> void: events.append("building"), CONNECT_ONE_SHOT)
		await press(plot_buttons[0])
		check(events == ["parcel"] and is_instance_valid(game._info_panel), "confirmation de la parcelle uniquement")
		game._close_info()
		check(a.state.cash() == balance and int(orchard.upgrade_to) == 0, "annulation du terrain sans dépense ni travaux sur le verger")
	view.set_section("building_card")
	await settle()
	await press(view._footer.get_child(0))
	check(view.section == "production" and view._info.building.building_id == orchard.id and view.screen_visible(), "production native")
	await snap("03-production")
	await press(view._screen.close_button)
	check(view.section == "building_card" and view._info.activity_slot == 1, "retour à la fiche du verger")
	await press(game._hud._nav_buttons["p:production"])
	check(view.screen_visible() and view._info.building.building_id == orchard.id, "production directe")
	await press(view._screen.close_button)
	for kind in ["management","warehouse","logistics"]:
		if view.mobile_landscape() and view._sheet_open:
			await press(view._close_sheet)
		var pad := int(a.state.service(plot_a,kind).slot)
		await tap_model(view._scene, ParcelScene.PAD_CENTERS[pad])
		check(view.section == "hq" and view.hq_slot == pad, "fiche du service %s · emplacement %d, obtenu %d (%s)" % [kind, pad, view.hq_slot, view.section])
		check(view._info.activity_slot == 1 and view._scene._inspected_slot == 1, "le service conserve le verger")
		await snap("04-" + kind)
	await check_upgrades(view)
	print("EW-045 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func check_upgrades(view: ParcelView) -> void:
	var px := Vector2(2400, 1080)
	var full := Rect2(Vector2.ZERO, px)
	var left := Rect2(24, 500, 60, 60)
	var right := Rect2(2316, 500, 60, 60)
	check(UiTheme.cutout_safe_area(px, full, [], 12) == full, "sans découpe · pas de marge artificielle")
	check(UiTheme.cutout_safe_area(px, full, [left], 12).position.x == 96, "poinçon détaché à gauche")
	check(UiTheme.cutout_safe_area(px, full, [right], 12).end.x == 2304, "poinçon détaché à droite")
	var safe := Rect2(128, 16, 2272, 1024)
	check(UiTheme.cutout_safe_area(px, safe, [left], 12) == safe, "aucun cumul avec les marges système")
	check(UiTheme.cutout_safe_area(px, safe, [right], 12) == Rect2(128, 16, 2176, 1024), "encoche et caméra opposées")
	check(UiTheme.cutout_safe_area(px, full, [Rect2(1100, 20, 90, 60)], 12).position.y == 92, "poinçon haut")
	check(UiTheme.work_fraction(10, 0) == 0.0 and UiTheme.work_fraction(12, 10) == 0.0, "durée invalide bornée")
	if view.mobile_landscape() and view._sheet_open:
		await press(view._close_sheet)
	var plot := a.state.plot_state(plot_a)
	var field := a.state.building_on(plot_a, 0)
	var hq := a.state.service(plot_a, "warehouse")
	var pad_key := "hq:%d" % int(hq.slot)
	# Instantané de test en milieu de chantier, indépendant de la sélection du verger.
	plot.upgrade_to = 8
	plot.upgrade_left = GameState.Land.hours(8) / 2
	field.upgrade_to = 2
	field.upgrade_left = rs.upgrade_hours(2)
	hq.upgrade_to = 4
	hq.upgrade_left = rs.hq_hours(4) / 2
	game._refresh_all()
	await settle()
	var bars := view._scene._work_bars
	check(bars.has("site:0") and bars.has(pad_key), "jauges du champ et de l’entrepôt")
	if not bars.has("site:0") or not bars.has(pad_key):
		return
	check(bars["site:0"].visible and bars["site:0"].value == 0.0, "début de travaux sur un bâtiment non sélectionné")
	check(view._mobile._land_work.visible and is_equal_approx(view._mobile._land_work.value, 0.5), "terrain à mi-parcours")
	check(bars[pad_key].visible and bars[pad_key].value > 0.0, "service en cours")
	check(bars["site:0"].mouse_filter == Control.MOUSE_FILTER_IGNORE and view._mobile._land_work.mouse_filter == Control.MOUSE_FILTER_IGNORE, "aucune interception des gestes")
	var site_bar: ProgressBar = bars["site:0"]
	var rect := site_bar.get_rect()
	var sc := view._scene
	var anchor := sc._origin() + sc.site_center(0) * sc._scale_factor()
	check(rect.has_area() and rect.end.y < anchor.y and absf(rect.get_center().x - anchor.x) < 1, "jauge au-dessus du champ")
	check(not rect.intersects(bars[pad_key].get_rect()), "jauges distinctes")
	check(view._mobile._land_work.is_visible_in_tree() and view._mobile._land_level.get_global_rect().encloses(view._mobile._land_work.get_global_rect()), "barre du terrain dans son cartouche")
	sc._zoom_at(sc.size * 0.5, sc.size * 0.5, 1.15)
	anchor = sc._origin() + sc.site_center(0) * sc._scale_factor()
	check(site_bar.visible and absf(site_bar.get_rect().get_center().x - anchor.x) < 1, "suivi du zoom")
	sc._zoom_at(sc.size * 0.5, sc.size * 0.5, 1.0 / 1.15)
	field.upgrade_left = rs.upgrade_hours(2) / 2
	game._refresh_panels(a.state)
	await settle()
	check(bars["site:0"].value > 0.0, "jauge actualisée")
	check(not bars.has("site:1"), "aucune jauge sur le verger sans travaux")
	await snap("05-ameliorations")
	for entry in [plot, field, hq]:
		entry.upgrade_to = 0
		entry.upgrade_left = 0
	game._refresh_all()
	await settle()
	check(not view._mobile._land_work.visible and not bars["site:0"].visible and not bars[pad_key].visible, "fin des trois chantiers")
