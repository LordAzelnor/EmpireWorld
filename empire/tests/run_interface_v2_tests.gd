extends "res://empire/tests/run_management_layout_tests.gd"
## Recette EW-047. Autorité locale isolée, commandes et écrans du client.
class ChatSession extends RemoteAuthority:
	var retry_id := ""
	var attempts := 0

	func chat_request(path: String, data: Variant = null) -> Dictionary:
		if path == "inbox":
			return {"threads":[], "total":0}
		if path.ends_with("/read"):
			return {}
		if data == null:
			return {"messages":[], "more":false}
		attempts += 1
		if attempts == 1:
			retry_id = data.send_id
			return {"error":"Connexion interrompue"}
		return {"message":{"id":21, "author_id":1, "author_username":"Recette", "body":data.body,
			"recipient_id":null if path == "global" else int(path), "is_own":true, "time_ms":123000, "read_at":null}}


var geometry := {}


func capture(id: String, control: Control = null) -> void:
	await settle()
	if control != null:
		var transform := root.get_final_transform()
		var rect := transform * control.get_global_rect()
		geometry[id] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	if not output.is_empty():
		await snap(id)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var dims := args[args.find("--viewport") + 1].split("x") if args.has("--viewport") else PackedStringArray(["1280","720"])
	root.borderless = true
	root.size = Vector2i(int(dims[0]), int(dims[1]))
	UiTheme.preview_phone = root.size.x <= 960
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	await settle()
	var narrow := root.size.x <= 1020 or root.size.y <= 600
	check(UiTheme.narrow_layout() == narrow, "seuil de disposition dans la fenêtre utile")
	var area := UiTheme.modal_rect(Vector2(root.size))
	var expected := Vector2(root.size) - Vector2(16, 16) if narrow else Vector2(root.size) * 0.7
	check(area.size.distance_to(expected) < 1 and area.get_center().distance_to(Vector2(root.size) / 2) < 1, "géométrie de la fenêtre centrée")
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	await _setup_state()
	a.state.plot_state(field_plot).level = 7
	_command("BuildBuilding", {"parcel_id":field_plot, "slot":1, "building_id":"orchard"})
	_command("BuildBuilding", {"parcel_id":field_plot, "slot":2, "building_id":"supermarket"})
	game._refresh_all()
	await capture("monde", game._hud._top_bar)
	game._open_parcel_view(field_plot)
	var view: ParcelView = game._parcel_view
	await capture("terrain", view._scene)
	if args.has("--geometry"):
		game._open_panel()
		await settle()
		var frame: Control = game._panel.get_child(1)
		var rendered: Rect2 = root.get_final_transform() * frame.get_global_rect()
		check(rendered.size.distance_to(expected) < 3, "dimensions du panneau Entreprise rendu")
		print("EW-047 géométrie ", root.size, " ", rendered, " · ", errors, " échec(s)")
		quit(0 if errors == 0 else 1)
		return
	if view.mobile_landscape():
		check(view._mobile._activities.is_visible_in_tree() and view._mobile._site_buttons.size() == 3, "trois activités accessibles")
		view._mobile._site_buttons[1].pressed.emit()
	else:
		view._scene.select_site(1)
	check(game._activity_slot == 1 and view.section == "building_card", "fiche du verger et sélection")
	if view.mobile_landscape():
		view._layout()
		view._layout()
		check(view._shade.visible and view._shade.get_index() > view._mobile.get_index(), "le voile garde les interactions du terrain bloquées derrière le volet")
	await capture("fiche", view._actions)
	view.set_section("upgrade")
	await capture("parcelle", view._actions)
	view.set_section("building_upgrade")
	await capture("batiment", view._actions)
	for kind: String in ["management", "warehouse", "logistics"]:
		view._service_shortcut(kind)
		check(view.section == ("hq" if kind == "warehouse" else "hqbuild"), "service local " + kind)
		await capture({"management":"gestion", "warehouse":"entrepot", "logistics":"logistique"}[kind], view._actions)
	view.open_activity()
	await capture("production", view._screen._panel if view.screen_visible() else view._actions)
	view.set_section("team")
	await capture("equipe", view._screen._panel)
	game._close_parcel_view()
	game._open_sale_overlay("wheat", a.state.company_id())
	await capture("vente")
	game._close_all_screens()
	game._open_panel()
	var company: CompaniesPanel = game._panel
	await capture("entreprise", company._company_scroll)
	var row := company.find_child("Plot%d" % field_plot, true, false)
	check(row != null and row.find_child("Activity1", true, false) != null, "rangée de parcelle et identifiant de la deuxième activité")
	var warehouse := row.find_child("Warehouse", true, false) as Button
	warehouse.pressed.emit()
	check(game._parcel_view_id == field_plot and game._parcel_view.hq_slot == 2, "entrepôt local depuis Entreprise")
	game._close_all_screens()
	game._open_panel("employees")
	await capture("employes")
	game._close_all_screens()
	game._open_market()
	check(game._market_panel.mode == "buy" and game._market_panel.tab == "products","Marché ouvre Acheter → Produits")
	await capture("marche",game._market_panel._frame)
	game._close_all_screens()
	game._open_inventory()
	check(game._stocks.tab == "inventory","Stocks ouvre Inventaire")
	await capture("stocks",game._stocks.frame)
	game._close_all_screens()
	game._open_panel("evolution")
	await capture("finance")
	game._close_all_screens()
	game._open_shop()
	for i in PremiumShop.TABS.size():
		var tab: String = PremiumShop.TABS[i]
		var shop: PremiumShop = game._info_panel
		shop._show_tab(tab)
		check(shop._tab == tab, "onglet " + tab)
		await capture(["packs", "recrues", "ducats", "skins", "jetons"][i], shop._frame)
	await verify_shop_resize()
	game._close_info()
	game._open_profile()
	await capture("profil")
	game._open_ranking("level")
	await capture("social")
	game._open_contracts()
	await capture("contrats")
	game._close_info()
	game._open_notifications()
	await capture("notifications")
	game._notif_panel.close_dialog()
	game._open_settings()
	await capture("parametres")
	game._close_info()
	game._open_parcel_view(field_plot, 1)
	if game._parcel_view.mobile_landscape():
		game._parcel_view._close_mobile_sheet()
	await verify_chat()
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("mesures.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify(geometry, "  "))
	print("EW-047 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func verify_shop_resize() -> void:
	var shop: PremiumShop = game._info_panel
	shop._show_tab("Employés")
	(shop._selector.get_child(1) as Button).pressed.emit()
	var offer: Dictionary
	for item: Dictionary in shop._catalog:
		if item.tab == "Employés" and int(item.get("quantity", 0)) == 2:
			offer = item
			break
	check(not offer.is_empty(), "offre réelle de deux recrues")
	if offer.is_empty():
		return
	shop._review(offer)
	var original := root.size
	var was_phone := shop._phone
	var balance := int(a.state.society.cash)
	root.size = Vector2i(1280, 720) if was_phone else Vector2i(740, 360)
	await settle()
	check(shop._phone != was_phone and shop._tab == "Employés" and shop._quantity == 2, "redimensionnement de la boutique avec quantité conservée")
	check(is_instance_valid(shop._overlay) and shop._selected.id == offer.id, "devis et confirmation conservés")
	check(shop.cancel_confirmation() and a.state.society.cash == balance, "annulation sans débit après redimensionnement")
	root.size = original
	await settle()


func verify_chat() -> void:
	var chat: ChatDock = game._chat
	var fixture := ChatSession.new(game, "")
	fixture.username = "Recette"
	chat.remote = fixture
	chat._display_status("online")
	chat._toggle(true)
	await create_timer(0.23).timeout
	var general := chat._global
	general.remote = fixture
	general._edit.text = "Livraison @Atelier"
	general._edit.text_changed.emit(general._edit.text)
	await capture("general", chat._drawer)
	if UiTheme.narrow_layout():
		var full := UiTheme.available_rect(chat.size)
		var reduced := full
		reduced.size.y = minf(full.size.y, 210 * chat._canvas_units_per_pixel())
		chat._layout(reduced)
		await settle()
		check(reduced.grow(1).encloses(general._edit.get_global_rect()) and reduced.grow(1).encloses(general._send.get_global_rect()), "saisie et envoi visibles dans la zone réduite du clavier")
		check(general._edit.text == "Livraison @Atelier", "brouillon conservé avec le clavier")
		chat._layout(full)
	chat.open_thread(7, "Atelier")
	var dm := chat._thread
	dm._edit.text = "Stock réservé"
	dm._edit.text_changed.emit(dm._edit.text)
	await capture("prive", chat._drawer)
	chat._show_page("general")
	check(general._edit.text == "Livraison @Atelier" and chat._drafts["7"].body == "Stock réservé", "brouillons indépendants")
	await general._submit()
	check(general._send.text == "Réessayer" and general._edit.text == "Livraison @Atelier", "brouillon conservé après erreur")
	check(fixture.retry_id == chat._drafts.global.send_id, "identifiant de renvoi conservé")
	await general._submit()
	check(fixture.attempts == 2 and general._edit.text.is_empty() and general._messages.size() == 1, "un message après réessai")
	chat._toggle(false)
	await create_timer(0.23).timeout
	check(game._parcel_view_id == field_plot and game._activity_slot == 1, "fermeture du tchat sans perdre le verger")
	chat.remote = null
	general.remote = null
	dm.remote = null
	fixture.dispose()
