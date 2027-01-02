extends "res://empire/tests/run_management_layout_tests.gd"
## EW-071. Le vrai client, ses commandes et son autorité solo. Aucune connexion au monde public.

const Demolition := preload("res://empire/core/game/demolition.gd")

## Même état de référence, transport suspendu pour exercer la période entre validation et reçu.
class Delayed extends RemoteAuthority:
	var local: LocalAuthority
	var pending: Array = []

	func snapshot() -> Dictionary:
		return local.snapshot()

	func submit_async(command: GameCommand, on_done: Callable) -> void:
		pending.append([command, on_done])


class Neighbour extends LocalAuthority:
	var display := {"sites": [["orchard", 1, 2]]}

	func snapshot() -> Dictionary:
		var data := super()
		data.world_owners = {1629: {"holding": 7, "name": "Voisin", "display": display}}
		return data


func _dialog() -> NightDialog:
	return game._info_panel.dialog if is_instance_valid(game._info_panel) else null


func _confirm() -> Button:
	return _dialog().find_child("ConfirmDemolition", true, false) as Button if _dialog() != null else null


func _ask(view: ParcelView) -> void:
	await press(sheet_button(view._plot_sheet, "demolish"))
	await create_timer(0.25).timeout
	check(_dialog() != null, "premier appui ouvre le devis")
	if _dialog() == null:
		return
	var frame := _dialog()._panel.get_global_rect()
	check(UiTheme.available_rect(root.get_visible_rect().size).grow(1).encloses(frame), "devis dans l’écran")
	if game._chat._tab.is_visible_in_tree():
		check(game._chat._tab.disabled and not frame.intersects(game._chat._tab.get_global_rect()), "tchat visible et bloqué")
		for hole: Rect2 in UiTheme.window_cutouts():
			var tab: Rect2 = root.get_final_transform() * game._chat._tab.get_global_rect()
			check(not tab.intersects(hole.grow(4 * UiTheme.pixel_ratio())), "tchat bloqué hors découpe")
	for control: Control in _dialog().foot.get_children() + [_dialog().close_button]:
		check(frame.grow(1).encloses(control.get_global_rect()), "commande dans le devis")
		if UiNight.phone():
			check(control.size.y >= UiTheme.tap() - 1, "cible tactile " + control.name)
		for hole: Rect2 in UiTheme.window_cutouts():
			check(not (root.get_final_transform() * control.get_global_rect()).intersects(hole.grow(4 * UiTheme.pixel_ratio())), "commande hors découpe")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport") + 1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]), int(dims[1]))
	elif DisplayServer.get_name() == "headless":
		root.size = Vector2i(740, 360)
	UiTheme.preview_phone = not OS.has_feature("mobile") and root.size.y <= 500
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	if not args.has("--without-chat"):
		preload("res://empire/tests/session_chat_fixture.gd").attach(game._chat)
	a = auth.current
	a.save_path = ""
	_command("ResetGame", {})
	_command("FoundSociety", {"name":"Les Jardins du Levant", "family":"agriculture"})
	a.state.society.level = 25
	a.state.society.cash = 30000000
	field_plot = _acquire("agriculture")
	var plot := a.state.plot_state(field_plot)
	plot.level = 7
	for slot in 2:
		_command("BuildBuilding", {"parcel_id":field_plot, "slot":slot, "building_id":"orchard"})
	var original := int(a.state.building_on(field_plot, 0).id)
	var bid := int(a.state.building_on(field_plot, 1).id)
	_command("UpgradeBuilding", {"parcel_id":field_plot, "building_id":bid})
	_command("UpgradeHq", {"epoch":plot.epoch, "parcel_id":field_plot, "kind":"warehouse", "slot":1, "target":1})
	a.advance(24)
	_command("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID, "building_id":bid})
	a.state.energy_pool = EnergyRules.total_cap_milli(a._rs, a.state)
	game._refresh_all()
	game._open_parcel_view(field_plot)
	var view: ParcelView = game._parcel_view
	var sheet := view._plot_sheet
	await settle()
	await press(view._town.banner("activity:1"))
	check(view.section == "building_card" and game._activity_slot == 1, "étiquette du deuxième verger")
	check(sheet_button(sheet, "manage") != null and sheet_button(sheet, "building_upgrade") != null, "actions conservées")
	a.state.society.parcel_sales = {str(field_plot): "test"}
	game._refresh_all()
	await settle()
	check(_button(sheet, "Démolir") == null and says(sheet, "pendant la vente"), "aucun bouton destructif pendant la vente")
	a.state.society.parcel_sales = {}
	game._refresh_all()
	await settle()
	var before := a.state.cash()
	await _ask(view)
	if _dialog() == null:
		quit(1)
		return
	var energy_before := int(a.state.energy_pool)
	var loss := energy_before - EnergyRules.cap_milli(a._rs, a.state.building_on(field_plot, 0))
	check(_confirm() != null and says(_dialog(), EnergyRules.exact_amount(loss) + " d’énergie en surplus"), "surplus chiffré, confirmation possible")
	await press(_dialog().close_button)
	check(a.state.energy_pool == energy_before and a.state.cash() == before, "fermeture sans perte")
	await _ask(view)
	a.state.society.parcel_sales = {str(field_plot): "concurrent"}
	game._refresh_all()
	await settle()
	check(_dialog() == null and _button(sheet, "Démolir") == null, "une vente concurrente ferme le devis et interdit l’action")
	a.state.society.parcel_sales = {}
	game._refresh_all()
	await settle()
	if output != "":
		await create_timer(2.3).timeout
	# Essai d'affichage de deux niveaux historiques, l'un estimé, l'autre inconnu.
	var investment: Dictionary = a.state.building_by_id(bid).investment
	var recorded: Dictionary = investment.levels
	investment.levels = {"1": {"source":"estimate", "cents":198101}, "2": {"source":"unknown"}}
	await _ask(view)
	if _confirm() != null:
		check(says(_dialog(), Money.format(198101)) and says(_dialog(), "niveau non chiffrable"), "bases historiques identifiées avant validation")
		check(_confirm().text.contains(Money.amount(99050)), "montant estimé exact au centime")
	else:
		check(false, "ancien bâtiment démolissable")
	game._go_back()
	await settle()
	investment.levels = recorded
	game._refresh_all()
	await settle()
	var q := Demolition.quote(a._rs, a.state, field_plot, 1, false)
	check(q.reason == "" and q.level == 2 and q.employees.size() == 1, "devis du verger amélioré")
	if q.reason != "":
		printerr(q)
		quit(1)
		return
	if UiTheme.preview_phone:
		var pixels := Vector2(root.size)
		UiTheme._preview_holes = [Rect2(4, pixels.y * 0.5 - 16, 32, 32)]
		var usable := UiTheme.cutout_safe_area(pixels, Rect2(Vector2.ZERO, pixels), UiTheme._preview_holes, 4 * UiTheme.pixel_ratio())
		UiTheme._preview_safe = Rect2(usable.position / pixels, usable.size / pixels)
		game._safe_poll = 0.0
		game._chat._layout_in = 0.0
		await settle()
	await _ask(view)
	await press(_dialog().find_child("ChooseReplacement", true, false))
	check(_confirm() == null and a.state.cash() == before, "EW-072 catalogue avant démolition")
	await snap("06-choix-avant-demolition")
	await press(_dialog().find_child("ReplaceWith_field_wheat", true, false))
	check(_confirm() != null and says(_dialog(), "Variation nette") and says(_dialog(), "Coût neuf"), "EW-072 un seul devis chiffré")
	await snap("07-bilan-net")
	if _dialog()._scroll.get_v_scroll_bar().visible:
		_dialog()._scroll.scroll_vertical = 9999
		await settle()
		await snap("07b-apres-travaux")
	await press(_dialog().find_child("CancelDemolition", true, false))
	check(a.state.cash() == before and not a.state.building_by_id(bid).is_empty(), "EW-072 annuler conserve le bâtiment")
	for method: String in ["Annuler", "Échap", "Android"]:
		await _ask(view)
		if _confirm() == null:
			check(false, "devis confirmable")
			quit(1)
			return
		check(_confirm().text.contains(Money.amount(q.refund, true)) and says(_dialog(), Money.amount(q.balance)), "centimes du devis et de la confirmation")
		check(says(_dialog(), str(q.employees[0])) and says(_dialog(), "Plafond d’énergie"), "employé et effets annoncés")
		match method:
			"Annuler":
				if root.size.y >= 360:
					check(not _dialog()._scroll.get_v_scroll_bar().visible, "les effets du verger tiennent sans défilement")
				else:
					var scroll := _dialog()._scroll
					var anchor := _confirm().global_position
					scroll.scroll_vertical = 9999
					await settle()
					check(scroll.scroll_vertical > 0 and _confirm().global_position == anchor, "petit écran · tous les effets accessibles et actions fixes")
					scroll.scroll_vertical = 0
					await settle()
				await snap("01-devis")
				await press(_dialog().find_child("CancelDemolition", true, false))
			"Échap":
				for down: bool in [true, false]:
					var key := InputEventKey.new()
					key.keycode = KEY_ESCAPE
					key.pressed = down
					root.push_input(key)
			"Android": game._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await settle()
		check(_dialog() == null and a.state.cash() == before and view.section == "building_card", method + " sans mutation ni appui traversant")
	UiTheme._preview_holes = []
	UiTheme._preview_safe = Rect2()
	game._safe_poll = 0.0
	game._chat._layout_in = 0.0
	await settle()
	await _ask(view)
	if UiTheme.preview_phone:
		await snap("01-devis-sans-decoupe")
	if game._chat._tab.is_visible_in_tree():
		await press(game._chat._tab)
		check(not game._chat._open and _confirm() != null, "tchat bloqué sans fermer ni valider le devis")
	a._rs.world.demolition_percent = 40
	await press(_confirm())
	check(a.state.cash() == before and _dialog() != null and says(_dialog(), "40 %"), "changement du taux, nouvelle confirmation obligatoire")
	# Le nouveau texte agrandit la fenêtre. Attendre la mise en page de la
	# nouvelle confirmation et distinguer ce geste d'un double appui.
	await create_timer(0.35).timeout
	a._rs.world.demolition_percent = 50
	await press(_confirm())
	await create_timer(0.35).timeout
	check(a.state.cash() == before and _confirm() != null and says(_dialog(), "50 %"), "nouveau devis à 50 % sans validation automatique")
	var delayed := Delayed.new(game, "")
	delayed.local = a
	auth.current = delayed
	var confirm := _confirm()
	confirm.pressed.emit()
	confirm.pressed.emit()
	await settle()
	check(delayed.pending.size() == 1 and _confirm() == null and a.state.cash() == before and not a.state.building_by_id(bid).is_empty(), "double appui, un envoi et aucune mutation optimiste")
	game._go_back()
	await settle()
	await press(sheet_button(sheet, "demolish"))
	check(delayed.pending.size() == 1 and _dialog() == null, "fermeture pendant l’envoi sans deuxième requête")
	auth.current = a
	if delayed.pending.size() == 1:
		delayed.pending[0][1].call(CommandResult.rejected("quote_changed"))
	delayed.dispose()
	await settle()
	check(game._demolitions_pending.is_empty() and _dialog() == null, "rejet tardif sans réouverture")
	await _ask(view)
	await press(_confirm())
	check(view.section == "vacancy" and _dialog() == null and says(sheet, "Emplacement libre"), "reçu et construction immédiate proposée")
	if view.section != "vacancy":
		if _dialog() != null:
			for label: Label in _dialog().find_children("*", "Label", true, false):
				print(label.text)
		quit(1)
		return
	check(a.state.cash() == int(q.balance) and a.state.building_on(field_plot, 1).is_empty(), "crédit exact et bon emplacement")
	check(not view._scene.spot_data("activity:1").occupied and view._town.banner("activity:1").accessibility_name.contains("Construire"), "ancien dessin et étiquette retirés")
	check(a.state.employee(LocalAuthority.STARTER_ID).assigned == 0 and int(a.state.building_on(field_plot, 0).id) == original, "employé libéré, autre verger inchangé")
	check(game._notifications.items.all(func(n: Dictionary) -> bool: return not (n.target.get("type") == "building" and int(n.target.id) == bid)), "aucun lien périmé")
	check(a.state.energy_pool == energy_before - loss and says(sheet, "Énergie perdue"), "surplus retiré et signalé")
	await snap("02-emplacement-libre")
	await press(sheet_button(sheet, "replace"))
	check(view.section == "build" and game._activity_slot == 1 and a.state.cash() == int(q.balance), "catalogue sur Activité 2 sans débit")
	await snap("03-catalogue")
	await press(sheet_button(sheet, "build:field_wheat"))
	check(_dialog() != null and a.state.cash() == int(q.balance), "devis de remplacement séparé")
	await create_timer(0.25).timeout
	await press(_button(_dialog(), "Annuler"))
	check(a.state.cash() == int(q.balance) and a.state.building_on(field_plot, 1).is_empty(), "annulation du remplacement")
	view.set_section("")
	await settle()
	await press(view._town.banner("activity:1"))
	await press(sheet_button(sheet, "build:field_wheat"))
	await create_timer(0.25).timeout
	await press(_button(_dialog(), "Construire"))
	var built := a.state.building_on(field_plot, 1)
	check(built.get("type") == "field_wheat" and int(built.level) == 1 and int(built.id) != bid, "autre bâtiment neuf au même endroit")
	check(a.state.energy_pool == energy_before - loss, "pas de remplissage d’énergie")
	await settle()
	if output != "":
		await create_timer(2.3).timeout
	await snap("04-batiment-remplace")
	view.set_section("building_card")
	await settle()
	await _ask(view)
	await press(_dialog().find_child("ChooseReplacement", true, false))
	await press(_dialog().find_child("ReplaceWith_orchard", true, false))
	var cash := a.state.cash()
	var expected := Demolition.quote(a._rs, a.state, field_plot, 1, false, null, "orchard")
	check(expected.reason == "" and _confirm() != null and a.state.cash() == cash, "EW-072 devis prêt, aucun débit")
	await create_timer(0.35).timeout
	await press(_confirm())
	check(_dialog() == null and a.state.cash() == expected.balance and a.state.building_on(field_plot, 1).type == "orchard", "EW-072 remplacement validé sur le bon site")
	check(view.section == "building_card" and view._info.building.type == "orchard", "EW-072 fiche du nouveau bâtiment")
	await snap("08-remplacement-direct")
	var suspended := EmployeeRules.starter(a._rs, "agriculture", 1000002, "Camille")
	suspended.suspended = true
	a.state.employees.append(suspended)
	game._refresh_all()
	view.open_activity()
	await settle()
	await press(view._screen.left.find_child("AssignLineStaff", true, false))
	check(view.section == "team" and view._info.building.free_count == 1, "U04 accès direct et nombre de personnes disponibles")
	var row := view._screen.left.find_child("Person1000002", true, false) as NightKit.Row
	if row != null:
		await press(row.button)
		var denied := view._screen.foot.find_child("Assign", true, false) as Button
		check(denied != null and denied.disabled and says(view._screen.side, "salaire impayé"), "U04 raison d’indisponibilité")
		var refusal := a.submit(GameCommand.make("AssignEmployee", {"employee_id":suspended.id, "building_id":view._info.building.building_id}))
		check(not refusal.accepted and refusal.reason_code == "employee_unavailable", "U04 refus autorité")
		if not output.is_empty():
			await create_timer(2.3).timeout
		await snap("09-personnel")
		var free := view._screen.left.find_child("Person1000000", true, false) as NightKit.Row
		await press(free.button)
		await press(view._screen.foot.find_child("Assign", true, false))
		check(view.section == "production" and a.state.employee(LocalAuthority.STARTER_ID).assigned == view._info.building.building_id, "U04 retour à la ligne après affectation")
	else:
		check(false, "U04 personne indisponible visible")
	view.set_section("")
	await settle()
	await press(view._town.banner("hq:1"))
	check(view.section == "hq", "fiche du service")
	await _ask(view)
	check(_confirm() != null and says(_dialog(), "Stockage"), "devis du service")
	await snap("05-devis-service")
	await press(_confirm())
	check(view.section == "vacancy" and a.state.service(field_plot, "warehouse").is_empty(), "démolition du service")
	await press(sheet_button(sheet, "replace"))
	check(view.section == "hqbuild" and view.hq_slot == 1 and sheet_button(sheet, "hq_build:warehouse") != null, "catalogue des services sur la même dalle")
	await press(sheet_button(sheet, "hq_build:warehouse"))
	await create_timer(0.25).timeout
	await press(_button(_dialog(), "Construire"))
	check(a.state.hq_at(field_plot, 1) == "warehouse", "service au même endroit")
	if output != "":
		await create_timer(2.3).timeout
	game._close_parcel_view()
	game._open_panel("transactions")
	await settle()
	var journal: FinanceJournal = game._panel.journal
	var replacements := journal.entries.filter(func(tx: Dictionary) -> bool: return tx.reason == Demolition.REASON and tx.details.has("replacement"))
	check(replacements.size() == 1 and replacements[0].net == int(expected.net), "EW-072 un reçu net par remplacement")
	if not replacements.is_empty():
		journal._choose(int(replacements[0].seq))
		await settle()
		check(says(journal._w.side, "Remboursement") and says(journal._w.side, "Verger"), "EW-072 détail du reçu net")
	var refunds := journal.entries.filter(func(tx: Dictionary) -> bool: return tx.reason == Demolition.REASON and not tx.details.has("replacement"))
	check(refunds.size() == 2 and refunds[1].net == int(q.refund), "un reçu Finance par démolition")
	if refunds.size() == 2:
		journal._choose(int(refunds[1].seq))
		await settle()
		check(says(journal._w.side, "Améliorations") and says(journal._w.side, Money.amount(q.refund)), "montant et ventilation dans le reçu")
		check(says(journal._w.side, "Énergie perdue"), "perte d’énergie dans le reçu")
		await snap("06-finance")
	game._close_panel()
	_command("BuildBuilding", {"parcel_id":field_plot, "slot":2, "building_id":"field_wheat"})
	game._refresh_all()
	var solar := Demolition.quote(a._rs, a.state, field_plot, 0, false, null, EnergyRules.PLANT)
	cash = a.state.cash()
	var reserve := a.state.energy_pool
	game._energy_link("solar")
	await settle()
	var choose := _button(_dialog(), "Activité 1 ·")
	check(choose != null and _button(_dialog(), "Activité 3 ·") != null, "EW-072 parcelle pleine · trois activités à remplacer")
	await snap("10-solaire-choix")
	await press(choose)
	await create_timer(0.35).timeout
	check(_confirm() != null and a.state.cash() == cash and game._activity_slot == 0, "EW-072 devis de centrale sur une case pleine sans débit")
	await snap("11-solaire-devis")
	await press(_confirm())
	check(a.state.building_on(field_plot, 0).type == EnergyRules.PLANT and a.state.cash() == solar.balance, "EW-072 centrale au bon endroit et au prix net")
	check(a.state.energy_pool == reserve and says(game._parcel_view._plot_sheet, "Solaire revendable"), "EW-072 fiche de centrale sans remplissage offert")
	if not output.is_empty():
		await create_timer(2.3).timeout
	await snap("12-solaire-construite")
	game._energy_link("solar")
	await settle()
	var find: Button
	check(_button(_dialog(), "Activité 1 ·") == null, "EW-072 doublon solaire non proposé")
	for child: Button in _dialog().body.find_children("*","Button",true,false):
		if child.text.contains("Voir la centrale"):
			find = child
			break
	check(find != null and find.text.contains("Voir la centrale"), "EW-072 retrouver la centrale depuis Énergie")
	await press(find)
	check(game._parcel_view_id == field_plot and game._activity_slot == 0 and _dialog() == null, "EW-072 retour à la centrale")
	game._close_parcel_view()
	var shared := Neighbour.new()
	for property: Dictionary in a.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			shared.set(property.name, a.get(property.name))
	auth.current = shared
	game._open_parcel_view(1629)
	await settle()
	view = game._parcel_view
	check(view._scene.spot_data("activity:1").occupied and not view._can_demolish(), "visite en lecture seule")
	shared.display = {"sites":[]}
	game._on_game_event(GameEvent.make("RemoteSynced", {}, 0))
	await settle()
	check(not view._scene.spot_data("activity:1").occupied and not view._plot_sheet.visible, "visite rafraîchie après retrait")
	print("EW-071 DÉMOLITION UI ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
