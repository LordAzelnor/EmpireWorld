extends "res://empire/tests/gameplay_ui_test.gd"
## EW-072 · parcours natif depuis le bourg et la liste des parcelles.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" in args:
		output = args[args.find("--capture-dir")+1]
	if "--viewport" in args:
		var dims := args[args.find("--viewport")+1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]),int(dims[1]))
	UiTheme.preview_phone = root.size.x < 1100
	var bus := root.get_node("Authority")
	bus.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	root.get_node("GameSettings").values.reduced_motion = true
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var auth: LocalAuthority = bus.current
	auth.save_path = ""
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	auth.state.society.level = 30
	auth.state.society.cash = 300000000
	auth.state.owned_skins = ["cerisiers", "hiver"]
	var pid := 570
	check(auth.submit(GameCommand.make("AcquireParcel", {"parcel_id":pid,"rank":1,"price_cents":auth._rs.purchase_price(auth._parcels[pid],0)})).accepted,"acquisition")
	auth.state.plot_state(pid).level = 9
	for land: Dictionary in auth._parcels.values():
		if str(land.get("biome_key","")) == "desert":
			auth._grant_plot(int(land.id), {"enterprise_id":auth.state.company_id()}, 0)
			break
	check(auth.submit(GameCommand.make("BuildBuilding", {"parcel_id":pid,"slot":0,"building_id":"field_wheat"})).accepted,"construction")
	game._refresh_all()
	game._open_parcel_view(pid)
	await settle()
	var view: ParcelView = game._parcel_view
	view._town.title_pressed.emit()
	await settle()
	await press(sheet_button(view._plot_sheet, "appearance"))
	var shop := game._info_panel as PremiumShop
	if shop == null:
		check(false, "apparence depuis la fiche")
		quit(1)
		return
	await press(shop.find_child("Look_station_orbitale",true,false))
	check(shop.find_child("BuyLook",true,false) != null and auth.state.parcel_skin(pid) == "", "essai gratuit avant achat")
	await snap("avant-achat")
	shop.close_top()
	await settle()
	check(view.section == "details" and auth.state.parcel_skin(pid) == "", "retour à la fiche intacte")
	await press(sheet_button(view._plot_sheet, "appearance"))
	shop = game._info_panel as PremiumShop
	await press(shop.find_child("Look_cerisiers",true,false))
	var preview := shop.find_child("SkinPreview",true,false) as ParcelScene
	check(preview._plot_level == 9 and preview._sites[0].kind == "field_wheat", "niveau et bâtiment réels")
	await snap("apercu-cerisiers")
	await press(shop.find_child("ApplyHere",true,false))
	check(auth.state.parcel_skin(pid) == "cerisiers" and view._scene._worn == "cerisiers", "mise à jour immédiate")
	view.set_section("")
	await settle()
	if output != "":
		await create_timer(2.4).timeout
	await snap("bourg-cerisiers")
	view.set_section("upgrade")
	await settle()
	var after := view._plot_sheet.find_child("NextPlotLevel",true,false) as ParcelScene
	check(after != null and after._plot_level == 10 and view._scene._plot_level == 9, "palier suivant sans amélioration")
	if is_instance_valid(after):
		view._plot_sheet._scroll.ensure_control_visible(after)
		await settle()
	await snap("palier-suivant")
	view.set_section("")
	game._open_properties()
	await settle()
	var button := game._panel.find_child("PlotSkins",true,false) as Button
	await snap("mes-parcelles")
	await press(button)
	shop = game._info_panel as PremiumShop
	check(shop != null and shop.wardrobe.active, "entrée Parcelles vers Skins")
	if shop != null:
		shop.close_top()
	await settle()
	check(is_instance_valid(game._panel) and game._panel.tab == "companies", "retour à la liste")
	print("EW-072 Apparences · ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)
