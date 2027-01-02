extends "res://empire/tests/gameplay_ui_test.gd"
## EW-072 · parcours du marché et captures comparables avec le build 209.
## --viewport 740x360 [--capture-dir DOSSIER] [--compare]

var game: Node
var dock: ChatDock
var authority: LocalAuthority


func _initialize() -> void:
	run.call_deferred()


func _command(kind: String, data: Dictionary) -> void:
	var result := authority.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " · " + result.reason_code)


func _capture(name: String) -> void:
	if DisplayServer.get_name() != "headless":
		await snap(name)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var dims := args[args.find("--viewport") + 1].split("x") if args.has("--viewport") else PackedStringArray(["844","390"])
	root.borderless = true
	root.size = Vector2i(int(dims[0]), int(dims[1]))
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--density"):
		UiTheme._pixel_ratio = float(args[args.find("--density")+1])
	UiTheme.preview_phone = root.size.x / UiTheme.pixel_ratio() < 1100
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	authority = auth.current
	authority.save_path = ""
	_command("ResetGame", {})
	_command("FoundSociety", {"name":"Camille","family":"agriculture"})
	authority.state.society.level = 30
	authority.state.society.cash = 300000000
	var pid := 570
	_command("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":authority._rs.purchase_price(authority._parcels[pid],0)})
	authority.state.plot_state(pid).level = 7
	_command("BuildBuilding", {"parcel_id":pid,"building_id":"field_wheat","slot":0})
	game._refresh_all()
	dock = game._chat
	check(not dock._tab.is_visible_in_tree(), "aucun accès en solo")
	preload("res://empire/tests/session_chat_fixture.gd").attach(dock)
	dock._layout_in = 0.0
	await settle()

	await _capture("globe")
	game._map.show_continent(str(game._parcels_by_id[pid].continent))
	await settle()
	await _capture("region")
	var land: Dictionary = game._parcels_by_id[pid]
	game._hud.show_parcel(pid, land.name, game._plot_sheet(authority.state, land), false)
	await settle()
	await _capture("fiche")
	game._hud.hide_card()
	game._map.go_home()
	await settle()
	for id: String in ["stocks", "market", "contracts", "ranking"]:
		if id == "contracts":
			game._open_market(id)
		else:
			game._on_nav_pressed(id)
		await settle()
		await _capture(id)
		game._close_all_screens()
		await settle()
	game._open_parcel_view(pid)
	await settle()
	await _capture("bourg")
	var view: ParcelView = game._parcel_view
	await press(view._town.banner("activity:0"))
	view.set_section("production")
	await settle()
	await _capture("production")
	if args.has("--compare"):
		print("EW072 captures ", root.size, " erreurs ", errors)
		quit(1 if errors else 0)
		return
	view.set_section("")
	await settle()
	await press(view._town.banner("activity:1"))
	await _capture("catalogue")
	check(view.section == "build" and says(view,"Centrale solaire"), "présence catalogue")
	game._close_parcel_view()
	await settle()
	game._open_energy()
	await settle()
	await _capture("energie")
	await _popup_action("Centrale solaire")
	await _capture("sites")
	game._close_info()
	_command("BuildBuilding", {"parcel_id":pid,"building_id":"solar_plant","slot":1})
	authority.advance(2)
	game._refresh_all()
	game._open_parcel_view(pid,1)
	await settle()
	check(game._parcel_view.section == "building_card", "fiche centrale")
	await _capture("centrale")
	game._parcel_view.set_section("")
	await settle()
	await _capture("centrale-bourg")
	var targets: Array[Rect2] = []
	for id: String in ["activity:0","activity:1","activity:2","hq:0","hq:1","hq:2"]:
		var tag: Button = game._parcel_view._town.banner(id)
		for other: Rect2 in targets:
			check(not other.intersects(tag.get_rect()), "cible distincte " + id + " " + str(other) + " / " + str(tag.get_rect()))
		targets.append(tag.get_rect())
	await press(game._parcel_view._town.banner("activity:1"))
	await settle()
	check(game._parcel_view.section == "building_card", "toucher la centrale")

	game._parcel_view.set_section("production")
	check(game._parcel_view.section == "building_card", "aucune fabrication")
	game._close_parcel_view()
	await settle()
	game._open_energy()
	await settle()
	await _popup_action("Vendre")
	var panel: MarketPanel = game._market_panel
	check(panel.desk.product == "energy","vente directe")
	var sale = panel.desk.energy_form
	sale._edit("5")
	await settle()
	await _capture("vente")
	panel.window._side_scroll.ensure_control_visible(sale.facts.cash)
	await settle()
	await _capture("vente-detail")
	var previous := authority.state.solar_pool
	await press(sale.confirm)
	await settle()
	check(authority.state.solar_pool == previous-5000, "vente au toucher")
	game._close_all_screens()
	await settle()
	game._open_energy()
	await settle()
	await _popup_action("Acheter")
	panel = game._market_panel
	check(panel.picked == -1, "achat direct")
	var purchase = panel.energy_form
	purchase._edit("5")
	await settle()
	await _capture("achat")
	panel.window._side_scroll.ensure_control_visible(purchase.facts.cash)
	await settle()
	await _capture("achat-detail")
	var old := authority.state.energy_pool
	await press(purchase.confirm)
	await settle()
	check(authority.state.energy_pool == old+5000 and authority.state.solar_pool == previous-5000,"achat sans solaire")
	# Même solde de recette dans le HUD et dans le calcul réel du devis.
	authority.state.society.cash = 700000
	authority.state.listings = [{"kind":"product","seller":"npc","seller_name":"Société Delmas",
		"product":"wheat","id":444,"unit_cents":6709,"qty":104}]
	game._refresh_all()
	var data: Dictionary = game._market_info(authority.state)
	var offer: Dictionary = data.offers_products[0]
	check(offer.listing_id == 444 and offer.total_cents == 704713 and data.cash == 700000,"E14 · annonce et trésorerie")
	panel.refresh(data)
	panel._choose(444)
	panel._set_qty("104")
	await settle()
	check(panel._go.disabled and panel._most(offer)==103,"E14 · maximum frais inclus")
	check(panel._facts.total.text == Money.amount(704713) and panel._facts.gross.text == Money.amount(697736) and panel._facts.fees.text == Money.amount(6977),"E14 · facture affichée")
	if output != "":
		await create_timer(2.2).timeout
	await _capture("frais")
	panel.window._side_scroll.ensure_control_visible(panel._facts.fees)
	await settle()
	await _capture("frais-detail")
	print("EW072 marché et centrale ", root.size, " erreurs ", errors)
	quit(1 if errors else 0)


func _popup_action(text: String) -> void:
	var popup = game._popup()
	for button: Button in popup.body.find_children("*","Button",true,false):
		if button.text == text:
			await press(button)
			await settle()
			return
	check(false,"action de réserve " + text)
