extends "res://empire/tests/gameplay_ui_test.gd"

func _initialize() -> void:
	run.call_deferred()


func _button(area: Node, title: String) -> Button:
	for b: Button in area.find_children("*", "Button", true, false):
		if b.text == title and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	var authority := root.get_node("Authority")
	authority.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var local: LocalAuthority = authority.current
	local.save_path = ""
	local.submit(GameCommand.make("ResetGame", {}))
	local.submit(GameCommand.make("FoundSociety", {"name":"Comptoir du Lac","family":"agriculture"}))
	var remote: RemoteAuthority = authority.use_remote("")
	remote._snapshot = local.snapshot().duplicate(true)
	remote.holding_id = 17
	remote.username = "Camille"
	remote.account = {"avatar": null}
	var peers: Array = []
	for n in [21, 22, 23]:
		var entry := RankingRules.world_entry(local._rs, local.state, n, 0)
		entry.level = 25 - n
		entry.wealth = n * 10000
		entry.name = "Société %d" % n
		peers.append(entry)
	remote._snapshot["world_players"] = peers
	remote.profiles = {17:{"username":"Camille","company_name":"Comptoir du Lac","avatar":null},
		21:{"username":"Yann","company_name":"Atelier du Sud","avatar":null},
		22:{"username":"Lou","company_name":"Les Ateliers","avatar":37.0}}
	await settle()
	var social: Button
	for btn: Button in game._hud.find_children("*", "Button", true, false):
		if btn.get_meta("tut", "") == "nav_ranking":
			social = btn
	await press(social)
	var panel: Control = game._info_panel
	check(panel != null and panel.title_text() == "Classement", "ouvrir Social")
	if panel != null:
		for metric in RankingRules.METRICS:
			await press(_button(panel._box, str(metric[1])))
			var banners: Array = []
			for b: Button in panel._box.find_children("*", "Button", true, false):
				if b.tooltip_text.begins_with("Voir le profil de "):
					banners.append(b)
			check(banners.size() == 4, "titulaire et trois correspondants pour " + str(metric[1]))
			if banners.size() != 4:
				continue
			if metric[0] == "level":
				await snap("classement")
				check("Yann" in banners[0].tooltip_text, "ordre des niveaux")
			if metric[0] == "wealth":
				check(banners.find_custom(func(b): return "Société 23" in b.tooltip_text) < banners.find_custom(func(b): return "Yann" in b.tooltip_text), "ordre des fortunes publiques")
			for b: Button in banners:
				check(is_instance_valid(b._face) == ("Lou" in b.tooltip_text), "avatar ou initiales de " + b.accessibility_name)
			if metric[0] == "sales_total":
				for b: Button in banners:
					if "Yann" in b.accessibility_name:
						await press(b)
						check(game._ranking_player == 21 and _button(panel._box, "Message") != null, "fiche du joueur sans avatar")
						break
	check(game._avatar_index() == 0, "avatar du compte explicitement nul")
	authority.use_local()
	print("Classement · profils en ligne · ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
