extends "res://empire/tests/gameplay_ui_test.gd"
## Parcours EW-003 avec le vrai HUD et ses contrôles. --capture-dir conserve trois étapes.
var game: Node
var a: LocalAuthority


func _initialize() -> void:
	_run.call_deferred()


## EW-069 : « Mes parcelles » est l'onglet Parcelles de la grande fenêtre ; une rangée par parcelle, groupées par continent et
## activité au-delà de dix. Énergie est une petite fenêtre ancrée au compteur.
func row_of(panel: CompaniesPanel, id: int) -> Button:
	var row := panel._box.find_child("Plot%d" % id, true, false)
	return row.find_child("Terrain", true, false) if row != null else null


## Vignette du bâtiment : le milieu de la rangée porte des pastilles qui ont leur propre destination.
func picture_of(row: Button) -> Control:
	return row.get_parent().find_children("*", "Control", true, false).filter(func(node: Node) -> bool: return node is NightKit.Vignette)[0]


func owned(panel: CompaniesPanel) -> Array:
	return panel._info.plots.map(func(plot: Dictionary) -> int: return int(plot.id))


func group_button(panel: CompaniesPanel, title: String) -> Button:
	for b: Button in panel._box.find_children("*", "Button", true, false):
		if str(b.get_meta("group", "")) == title and not b.is_queued_for_deletion():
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
	check(target != null and target.accessibility_name.ends_with("Voir sur la carte"),   # EW-069 : toute la ligne est le bouton
		 "résultat mondial " + query)
	await press(target)
	check(game._selected_parcel == 570 and game._hud.is_card_open(), "recherche vers la fiche 570")
	game._hud.hide_card()
	game._map.go_home()


func command(kind: String, payload: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " " + result.reason_code)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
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
	var panel: CompaniesPanel = game._panel
	check(panel != null, "pointeur vers la liste")
	if panel == null:
		quit(1)
		return
	check(owned(panel).is_empty() and says(panel, "Tu ne possèdes pas encore de parcelle"), "visiteur sans parcelles")
	await press(panel._box.find_children("*", "Button", true, false)[0])
	check(game._hud.parcel_filter().hidden().state.has("auction"), "premier achat filtré")

	command("ResetGame", {})
	command("FoundSociety", {"name":"Exploitation Fonte Boa", "family":"agriculture"})
	command("AcquireParcel", {"parcel_id":570, "price_cents":157467, "rank":1})
	await settle()
	await press(pill)
	panel = game._panel
	if panel == null:
		check(false, "raccourci Mes parcelles")
		quit(1)
		return
	check(owned(panel).has(570) and row_of(panel, 570) != null, "parcelle nue présente dès l’achat")
	command("CedeParcel", {"parcel_id":570,"price_cents":150000})
	await settle()
	check(owned(panel).is_empty() and row_of(panel, 570) == null, "cession actualisée dans la fenêtre ouverte")
	command("AcquireParcel", {"parcel_id":570, "price_cents":157467, "rank":1})
	await settle()
	check(owned(panel).has(570) and row_of(panel, 570) != null, "nouvel achat actualisé")
	game._close_panel()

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
	var energy: Node = game._popup()
	check(energy != null and says(energy, "Recharge") and says(energy, "%d sur %d" % [EnergyRules.now_milli(a._rs, a.state) / 1000, EnergyRules.total_cap_milli(a._rs, a.state) / 1000]), "énergie, recharge et réserve du HUD")
	check(not is_instance_valid(game._panel), "fenêtre réservée à l’énergie")
	energy.close()
	await settle()
	await press(pill)
	panel = game._panel
	var parcel: Dictionary = game._parcels_by_id[570]
	var continent := str(parcel.continent)
	var group: String = "%s, %s" % [continent, a._rs.family_name(parcel.family).to_lower()]
	var row := row_of(panel, 570)
	if row == null:
		check(false, "rangée 570")
		quit(1)
		return
	if UiTheme.compact_mode() and not UiNight.phone():
		check(row.get_global_rect().position.x >= game._chat._tab.get_global_rect().end.x, "languette hors des rangées")
	check(says(row.get_parent(), "Fonte Boa") and says(row.get_parent(), "n° 570") and row.tooltip_text == "Fonte Boa · Forêt du nord-ouest, n° 570", "nom et numéro")
	panel._scroll.ensure_control_visible(row)
	await settle()
	await snap("02-proprietes")
	await press(picture_of(row))
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570 and game._parcel_view._scene != null, "ouverture isométrique directe")
	await snap("03-exploitation")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._panel
	for plot: Dictionary in a.world().parcels:
		if plot.id != 570 and plot.continent == continent and plot.family == "agriculture":
			a.state.owners[plot.id] = firm.id
	game._refresh_all()
	await settle()
	if row_of(panel, 570) == null:   # longue liste : les groupes sont repliés
		await press(group_button(panel, group))
	row = row_of(panel, 570)
	var occurrences := 0
	var last := ""
	var previous_id := -1
	for item: Node in panel._box.find_children("Terrain", "Button", true, false):
		if not item.is_queued_for_deletion():
			var id := int(item.get_meta("parcel_id"))
			var plot_name: String = game._parcels_by_id[id].name
			occurrences += int(id == 570)
			var cmp := last.naturalnocasecmp_to(plot_name)
			check(cmp < 0 or (cmp == 0 and previous_id < id), "tri des lignes par nom et numéro")
			last = plot_name
			previous_id = id
	check(occurrences == 1 and owned(panel).size() > 40, "une ligne pour la parcelle mixte, plusieurs parcelles")
	panel._scroll.ensure_control_visible(row)
	await settle()
	var saved_y := panel._scroll.scroll_vertical
	check(saved_y > 0, "défilement sur la longue liste")
	await press(picture_of(row))
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	check(game._parcel_view_id == 570 and game._parcel_view._scene != null, "ouverture depuis une longue liste")
	game._go_back()
	await create_timer(0.8).timeout   # fondu entre la liste et le bourg
	await settle()
	panel = game._panel
	check(panel != null and row_of(panel, 570) != null and absi(panel._scroll.scroll_vertical - saved_y) <= 2, "retour au groupe et à la position de lecture")
	print("EW-003 ", root.size, " · ", a.state.owned_count(), " titres · position ", saved_y, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
