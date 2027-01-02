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
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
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
	# EW-072 : l’arrondi au point entier se fait après la remise des seules unités de A.
	var divisor := 10000 * rs.energy_sale_units_per_energy()
	check(EnergyRules.sale_cost(rs,a.state,src,69) == (69*10000-45*672+divisor-1)/divisor*1000, "remise sur les seules 45 unités de A")
	check(EnergyRules.sale_cost(rs,a.state,src,62) == 3000, "20 de B puis 42 de A tiennent dans trois points grâce au pôle")
	check(EnergyRules.sale_cost(rs,a.state,src,63) == 4000, "la remise ne s’applique pas aux 20 de B")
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
	view.set_section("")   # la fiche recouvre une partie du bourg
	await tap_site(view,1)
	check(view.section == "building_card" and view._info.building.building_id == orchard.id, "verger au premier geste")
	var sheet: PlotSheet = view._plot_sheet
	check(sheet.is_visible_in_tree() and view.get_global_rect().encloses(sheet.get_global_rect()), "fiche entière dans la fenêtre")
	check(sheet_button(sheet, "manage").text == "Gérer la production" and sheet_button(sheet, "building_upgrade").text == "Améliorer le bâtiment", "les deux actions de la maquette")
	await snap("01-fiche")
	await press(sheet_button(sheet, "building_upgrade"))
	check(view.section == "building_upgrade" and view._info.building.building_id == orchard.id, "améliorer le verger")
	check(sheet.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.text not in ["Parcelle", "Bâtiment"]), "amélioration du bâtiment sans onglets")
	await snap("02-ameliorer-batiment")
	var balance := a.state.cash()
	var upgrade_button := sheet.find_children("*","Button",true,false).filter(func(button: Button) -> bool: return button.get_meta("tut", "") == "upgrade")
	check(upgrade_button.size() == 1, "une action pour le bâtiment sélectionné")
	if upgrade_button.size() == 1:
		await press(upgrade_button[0])
		check(is_instance_valid(game._info_panel), "confirmation du bâtiment")
		game._close_info()
		check(a.state.cash() == balance and int(orchard.upgrade_to) == 0, "annulation sans dépense")
	await press(game._hud._nav_buttons["p:upgrade"])
	check(view.section == "upgrade" and view._info.id == plot_a, "menu Améliorer réservé à la parcelle active")
	var plot_buttons := sheet.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.has_meta("atlas_action"))
	check(plot_buttons.size() == 1, "une seule action dans la fiche de la parcelle, sans onglets")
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
	await press(sheet_button(sheet, "manage"))
	check(view.section == "production" and view._info.building.building_id == orchard.id and view.screen_visible(), "production native")
	await snap("03-production")
	await press(view._screen.close_button)
	check(view.section == "building_card" and view._info.activity_slot == 1, "retour à la fiche du verger")
	await press(game._hud._nav_buttons["p:production"])
	check(view.screen_visible() and view._info.building.building_id == orchard.id, "production directe")
	await press(view._screen.close_button)
	for kind in ["management","warehouse","logistics"]:
		view.set_section("")
		await settle()
		var pad := int(a.state.service(plot_a,kind).slot)
		await tap_model(view._scene, view._scene.pad_center(pad))
		check(view.section == "hq" and view.hq_slot == pad, "fiche du service %s · emplacement %d, obtenu %d (%s)" % [kind, pad, view.hq_slot, view.section])
		check(view._info.activity_slot == 1, "le service conserve le verger")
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
	view.set_section("")
	var plot := a.state.plot_state(plot_a)
	var field := a.state.building_on(plot_a, 0)
	var hq := a.state.service(plot_a, "warehouse")
	var pad_key := "hq:%d" % int(hq.slot)
	# Instantané de test en milieu de chantier, indépendant de la sélection du verger.
	plot.upgrade_to = 8
	GameTime.begin_work(plot, rs.work_minutes("plot", 8))
	GameTime.spend_work(plot, int(plot.work_total_ms) / 2)
	field.upgrade_to = 2
	field.upgrade_left = rs.upgrade_hours(2)
	hq.upgrade_to = 4
	hq.upgrade_left = rs.hq_hours(4) / 2
	game._refresh_all()
	await settle()
	var field_tag := view._town.banner("activity:0")
	var store_tag := view._town.banner(pad_key)
	check(field_tag != null and store_tag != null, "étiquettes du champ et de l’entrepôt")
	if field_tag == null or store_tag == null:
		return
	check(field_tag._bar.visible and field_tag._bar.value == 0.0, "début de travaux sur un bâtiment non sélectionné")
	check(store_tag._bar.visible and store_tag._bar.value > 0.0, "service en cours")
	check(field_tag._bar.mouse_filter == Control.MOUSE_FILTER_IGNORE, "aucune interception des gestes")
	var sc := view._scene
	var roof: Rect2 = sc.spot_data("activity:0").rect
	var tag := Rect2(field_tag.position, field_tag._box.size)
	check(tag.has_area() and absf(tag.get_center().x - sc.on_screen(roof.get_center()).x) <= 1.5 and tag.position.y < sc.on_screen(roof.get_center()).y, "étiquette centrée au-dessus du champ")
	check(Rect2(Vector2.ZERO, tag.size).encloses(field_tag._bar.get_rect()), "jauge dans son étiquette")
	check(not tag.intersects(Rect2(store_tag.position, store_tag._box.size)), "étiquettes distinctes")
	field.upgrade_left = rs.upgrade_hours(2) / 2
	game._refresh_panels(a.state)
	await settle()
	check(field_tag == view._town.banner("activity:0") and field_tag._bar.value > 0.0, "jauge actualisée sans refaire l’étiquette")
	check(not view._town.banner("activity:1")._bar.visible, "aucune jauge sur le verger sans travaux")
	await snap("05-ameliorations")
	view.set_section("upgrade")
	await settle()
	var land := view._plot_sheet.find_children("*", "ProgressBar", true, false)
	check(land.size() == 1 and is_equal_approx(land[0].value, 0.5) and sheet_button(view._plot_sheet, "parcel_boost") != null, "terrain à mi-parcours dans sa fiche")
	for entry in [plot, field, hq]:
		entry.upgrade_to = 0
		entry.upgrade_left = 0
	game._refresh_all()
	await settle()
	check(view._plot_sheet.find_children("*", "ProgressBar", true, false).is_empty() and not field_tag._bar.visible and not store_tag._bar.visible, "fin des trois chantiers")
