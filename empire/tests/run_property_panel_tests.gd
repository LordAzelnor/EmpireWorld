extends "res://empire/tests/gameplay_ui_test.gd"
## Parcours EW-003 avec le vrai HUD et ses contrôles. --capture-dir conserve trois étapes.
var game: Node
var a: LocalAuthority


func _initialize() -> void:
	_run.call_deferred()


func meta_button(panel: PropertyPanel, key: String, value: Variant) -> Button:
	for b in panel._box.get_children():
		if b is Button and b.has_meta(key) and b.get_meta(key) == value:
			return b
	return null


func search_plot(query: String) -> void:
	var search: SearchBar = game._search
	search.set_text(query)
	search.run_now()
	search.open_modal("parcels")
	await settle()
	var target: Button
	for row in search._modal.find_children("Row*", "PanelContainer", true, false):
		var labels := row.find_children("*", "Label", true, false)
		if labels.size() and labels[0].text.ends_with("n° 570"):
			target = row.find_children("*", "Button", true, false)[0]
			break
	check(target != null and target.text == "Voir sur la carte", "résultat mondial " + query)
	await press(target)
	check(game._selected_parcel == 570 and game._hud.is_card_open(), "recherche vers la fiche 570")
	game._hud.hide_card()
	game._map.go_home()


func command(kind: String, payload: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " " + result.reason_code)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pos := args.find("--capture-dir")
	if pos >= 0:
		output = args[pos + 1]
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = authority.current
	a.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"Visiteur", "family":"agriculture"})
	await settle()
	await search_plot("570")
	await search_plot("Fonte Boa")
	var pill: Control = game._hud.find_child("ParcelPill", true, false)
	await press(pill)
	var panel: PropertyPanel = game._info_panel
	check(panel != null, "pointeur vers la liste")
	if panel == null:
		quit(1)
		return
	check(panel.owners.is_empty() and panel._box.get_child(0).text == "Tu ne possèdes pas encore de parcelle", "visiteur sans parcelles")
	await press(panel._box.get_child(1))
	check(game._hud.parcel_filter().hidden().state.has("auction"), "premier achat filtré")

	command("ResetGame", {})
	command("FoundSociety", {"name":"Exploitation Fonte Boa", "family":"agriculture"})
	command("AcquireParcel", {"parcel_id":570, "price_cents":157467, "rank":1})
	await settle()
	await press(pill)
	panel = game._info_panel
	if panel == null:
		check(false, "raccourci Mes parcelles")
		quit(1)
		return
	check(panel.owners.has(570), "parcelle nue présente dès l’achat")
	command("CedeParcel", {"parcel_id":570,"price_cents":150000})
	await settle()
	check(panel.owners.is_empty(), "cession actualisée dans la fenêtre ouverte")
	command("AcquireParcel", {"parcel_id":570, "price_cents":157467, "rank":1})
	await settle()
	check(panel.owners.has(570), "nouvel achat actualisé")
	game._close_info()

	# Ancien site mixte et exploitation équipée. Les titres supplémentaires exercent la longue liste.
	a.state.society.level = 15
	a.state.society.cash = 100000000
	a.state.parcel_development["570"].level = 4
	command("BuildBuilding", {"parcel_id":570,"slot":0,"building_id":"orchard"})
	command("BuildBuilding", {"parcel_id":570,"slot":1,"building_id":"supermarket"})
	var firm := a.state.enterprise(a.state.company_id())
	a.state.owners[46] = firm.id
	game._hud.parcel_filter().show_all()
	game._refresh_all()
	game._map.go_home()
	game._hud.hide_card()
	await settle()
	await snap("01-eclair")
	await press(game._hud.find_child("EnergyPill", true, false))
	panel = game._info_panel
	check(panel._energy_label != null and panel._energy_label.text.contains("Régénération"), "onglet énergie et solde du HUD")
	check(panel._box.get_child_count() == 1, "fenêtre réservée à l’énergie")
	game._close_info()
	await settle()
	await press(pill)
	panel = game._info_panel
	var parcel: Dictionary = game._parcels_by_id[570]
	var continent := str(parcel.continent)
	var family := continent + "/" + a._rs.family_name(parcel.family)
	var cont_button := meta_button(panel, "group", continent)
	if UiTheme.compact_mode():
		check(cont_button.get_global_rect().position.x >= game._chat._tab.get_global_rect().end.x, "languette hors des rangées")
	if not panel._expanded.get(continent, false):
		await press(cont_button)
	if not panel._expanded.get(family, false):
		await press(meta_button(panel, "group", family))
	var row := meta_button(panel, "parcel_id", 570)
	if row == null:
		check(false, "ligne 570 · groupes %s · travaux %s" % [panel._groups.keys(), panel.works.keys()])
		quit(1)
		return
	check(row.text.strip_edges() == "Fonte Boa · Forêt du nord-ouest, n° 570", "nom et numéro")
	panel._scroll.ensure_control_visible(row)
	await settle()
	await snap("02-proprietes")
	await press(row)
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570 and game._parcel_view._scene != null, "ouverture isométrique directe")
	await snap("03-exploitation")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._info_panel
	for plot: Dictionary in a.world().parcels:
		if plot.id != 570 and plot.continent == continent and plot.family == "agriculture":
			a.state.owners[plot.id] = firm.id
	game._refresh_all()
	await settle()
	row = meta_button(panel, "parcel_id", 570)
	var occurrences := 0
	var last := ""
	var previous_id := -1
	for item in panel._box.get_children():
		if item.has_meta("parcel_id"):
			var id := int(item.get_meta("parcel_id"))
			var plot_name: String = game._parcels_by_id[id].name
			occurrences += int(id == 570)
			var cmp := last.naturalnocasecmp_to(plot_name)
			check(cmp < 0 or (cmp == 0 and previous_id < id), "tri des lignes par nom et numéro")
			last = plot_name
			previous_id = id
	check(occurrences == 1 and panel.owners.size() > 40, "une ligne pour la parcelle mixte, plusieurs parcelles")
	panel._scroll.ensure_control_visible(row)
	await settle()
	var saved_y := panel._scroll.scroll_vertical
	check(saved_y > 0, "défilement sur la longue liste")
	await press(row)
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570 and game._parcel_view._scene != null, "ouverture depuis une longue liste")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._info_panel
	check(panel != null and panel._expanded.get(family,false) and absi(panel._scroll.scroll_vertical - saved_y) <= 2, "retour au groupe et à la position de lecture")
	print("EW-003 ", root.size, " · ", a.state.owned_count(), " titres · position ", saved_y, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
