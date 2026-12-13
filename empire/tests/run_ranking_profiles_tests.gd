extends "res://empire/tests/gameplay_ui_test.gd"

var game: Node
var authority: Node


func _initialize() -> void:
	run.call_deferred()


func _button(area: Node, title: String) -> Button:
	for b: Button in area.find_children("*", "Button", true, false):
		if b.text == title and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		root.push_input(key)
	await settle()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	await settle()
	UiTheme.preview_phone = root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	authority = root.get_node("Authority")
	var connected := args.has("--server")
	authority.online_default = connected
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	if connected:
		var remote: RemoteAuthority = authority.current
		check(remote.holding_id > 0 and game._state().world_players.size() == 7, "huit comptes du serveur de recette")
		await remote.refresh_profiles()
	else:
		var local: LocalAuthority = authority.current
		local.save_path = ""
		local.submit(GameCommand.make("ResetGame", {}))
		local.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Lac","family":"agriculture"}))
	await settle()
	await press(game._hud._nav_buttons.ranking)
	var panel: InfoPanel = game._info_panel
	check(panel != null and panel.ranking != null, "classement depuis le HUD")
	if panel == null or panel.ranking == null:
		quit(1)
		return
	var view := panel.ranking
	for entry: Array in RankingRules.METRICS:
		var id := str(entry[0])
		await press(view.tabs[id])
		_check_cards(view)
		check(view.tabs[id].button_pressed, "critère actif même au second appui")
		var ordered := RankingRules.ranked(game._all_rank_entries(game._state()), id)
		check(view.rows.size() == ordered.size() and view.rows.size() == 8, "huit joueurs, " + id)
		for index in ordered.size():
			var row: Dictionary = view.rows[index]
			check(row.id == ordered[index].id and row.rank == index + 1, "tri et départage " + id)
			var full := "niv. " + str(ordered[index][id]) if id == "level" else Money.format_short(ordered[index][id])
			check(row.value_text == full and view.players[row.id].tooltip_text.contains(full), "valeur publique exacte " + id)
			if connected:
				var profile: Dictionary = (authority.current as RemoteAuthority).profiles[(authority.current as RemoteAuthority).holding_id if row.is_player else row.id]
				check(row.name == profile.username and row.avatar_texture == AvatarAtlas.texture(AvatarAtlas.index_in(profile)), "pseudo et portrait publics")
		var mine: Dictionary = view.rows[view._mine]
		check(view.foot.tooltip_text.contains(mine.value_text), "barre personnelle " + id)
		if id == "level":
			await snap("classement")
		await press(view.locate)
		check(root.gui_get_focus_owner() == view.players[mine.id], "Ma position " + id)
		if id == "enterprise_value":
			await snap("entreprises")
	# Retour des fiches du podium et de la liste à leur bouton et à leur défilement.
	for index in [1, 6]:
		var row: Dictionary = view.rows[index]
		if row.is_player:
			row = view.rows[index + 1]
		var target: Button = view.players[row.id]
		if index >= 3:
			view.scroll.ensure_control_visible(target)
			await settle()
		var before := view.scroll.scroll_vertical
		await press(target)
		check(game._ranking_player == row.id and view._profile != null, "fiche publique " + str(row.name))
		var action := _button(view._profile, "Message" if connected else "Proposer un contrat")
		check(action != null, "action de la fiche publique")
		if index == 1:
			await snap("fiche")
			await _key(KEY_ESCAPE)
		else:
			await press(_button(view._profile, "×"))
		await settle()
		check(view.metric == "sales_total" and view.scroll.scroll_vertical == before and root.gui_get_focus_owner() == target, "retour à la fiche sélectionnée")
	var scroll_before := view.scroll.scroll_vertical
	await press(view.contracts)
	check(game._info_panel.title_text() == "Contrats", "Mes contrats ouvre l’écran existant")
	game._go_back()
	await settle()
	view = game._info_panel.ranking
	check(view.metric == "sales_total" and view.scroll.scroll_vertical == scroll_before, "retour des contrats au même défilement")
	view.tabs.sales_total.grab_focus()
	await _key(KEY_RIGHT)
	check(view.metric == "level" and view.tabs.level.has_focus(), "flèche droite depuis le dernier critère")
	await _key(KEY_END)
	check(view.metric == "sales_total", "Fin au clavier")
	await _key(KEY_HOME)
	check(view.metric == "level", "Début au clavier")
	var peer: Dictionary = view.rows[1 if not view.rows[1].is_player else 0]
	await press(view.players[peer.id])
	if connected:
		await press(_button(view._profile, "Message"))
		check(game._chat._open and game._chat._thread != null and game._chat._thread.channel == str(peer.id), "conversation privée du bon joueur")
		game._go_back()
		game._go_back()
		await settle()
		check(view._profile != null, "fiche retrouvée après le message")
		game._go_back()
	else:
		await press(_button(view._profile, "Proposer un contrat"))
		check(game._info_panel.title_text() == "Contrat avec %s" % peer.name, "proposition au partenaire choisi")
		game._go_back()
		await settle()
		view = game._info_panel.ranking
		check(view.players[peer.id].has_focus(), "retour de la proposition au partenaire")
		await _edge_cases(view)
	await press(view.close)
	check(game._info_panel == null, "fermeture du classement")
	print("EW-035 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)


func _edge_cases(view: Control) -> void:
	var model: Dictionary = view.rows[0].duplicate()
	var all: Array = []
	for n in 125:
		var row := model.duplicate()
		row.id = n
		row.rank = n + 1
		row.is_player = false
		row.name = "Comptoir international des marchandises de longue distance %d" % n
		row.compact = game._ranking_amount(9876543210123)
		row.value_text = Money.format_short(9876543210123)
		row.amount = Money.amount(9876543210123, true)
		all.append(row)
	for count in [0, 1, 2, 125]:
		view.show_ranking(RankingRules.METRICS, "wealth", all.slice(0, count))
		await settle()
		check(view.locate.disabled and view.foot.get_child(0).text.contains("indisponible"), "rang personnel indisponible")
		check(view.players.size() == mini(35, count), "taille de liste %d" % count)
	# La mention « Vous » doit tenir sur chacune des trois marches, même avec un nom long.
	for place in 3:
		var top := all.slice(0, 4).duplicate(true)
		top[place].is_player = true
		view.show_ranking(RankingRules.METRICS, "wealth", top)
		await settle()
		_check_cards(view)
	var solo: Array = all.slice(0, 1).duplicate(true)
	solo[0].is_player = true
	view.show_ranking(RankingRules.METRICS, "wealth", solo)
	await settle()
	await press(view.locate)
	check(view.players[0].has_focus() and view.foot.tooltip_text.contains(solo[0].value_text), "joueur seul et montant intégral")
	check(game._ranking_amount(9876543210123) == "98,76 Md", "montant abrégé à partir des centimes")
	all = all.duplicate(true)
	all[114].is_player = true
	view.show_ranking(RankingRules.METRICS, "wealth", all.duplicate(true))
	await settle()
	await press(view.locate)
	var mine: Button = view.players.get(114)
	check(view.page == 3 and is_instance_valid(mine) and mine.has_focus(), "Ma position charge la page du rang 115")
	if mine:
		check(view.scroll.get_global_rect().encloses(mine.get_global_rect()) and mine.tooltip_text.contains(all[114].value_text) and mine.tooltip_text.contains(all[114].name), "ligne visible avec nom et montant intégraux")
	await press(_button(view, "Joueurs précédents"))
	check(view.page == 2, "page précédente")
	await press(_button(view, "Joueurs suivants"))
	check(view.page == 3 and view.players.has(124), "dernière ligne accessible")


func _check_cards(view: Control) -> void:
	var bounds: Rect2 = view.podium.get_global_rect()
	check(bounds.end.y <= view._heading.get_global_rect().position.y, "tableau sous le podium")
	for row: Dictionary in view.rows.slice(0, 3):
		var button: Button = view.players[row.id]
		var rect := button.get_global_rect().grow(0.5)
		check(bounds.grow(0.5).encloses(button.get_global_rect()), "bouton dans le podium %d" % row.rank)
		var has_personal_label := false
		for child: Control in button.find_children("*", "Control", true, false):
			if child.is_visible_in_tree():
				check(rect.encloses(child.get_global_rect()), "rang %d · %s hors cadre" % [row.rank, child.name])
				if child.get_parent() == button and child is Label and child.text == "Vous":
					has_personal_label = true
					check(child.get_global_rect().position.x > rect.get_center().x, "mention personnelle à droite")
		check(has_personal_label == bool(row.is_player), "mention personnelle sur la bonne carte")
