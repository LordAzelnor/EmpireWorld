extends "res://empire/tests/gameplay_ui_test.gd"
## EW-070 · Bloquer un joueur : menu d'un message, confirmation, fiche du joueur, liste des Paramètres.
##   godot --headless --path . --script res://empire/tests/run_blocks_tests.gd -- [--captures DOSSIER]


class BlockStub extends RemoteAuthority:
	var sent: Array = []
	var refuse := ""
	func chat_request(path: String, _data: Variant = null) -> Dictionary:
		if path == "inbox":
			return {"threads": [], "total": 0}
		if path == "mentions":
			return {"unread": false}
		var rows := []
		if not blocked.has(2):
			rows.append({"id": 1, "author_id": 2, "author_username": "Basile", "recipient_id": null, "body": "Vends du blé", "time_ms": 1767200000000.0, "read_at": null, "is_own": false})
		rows.append({"id": 2, "author_id": 3, "author_username": "Chloe", "recipient_id": null, "body": "Bonjour", "time_ms": 1767200060000.0, "read_at": null, "is_own": false})
		return {"messages": rows, "more": false}
	func block_request(data: Variant = null) -> Dictionary:
		if data != null:
			sent.append(data)
			if refuse != "":
				return {"error": refuse}
			if data.block:
				blocked[int(data.peer)] = {"id": data.peer, "username": "Basile", "name": "Comptoir de Basile"}
			else:
				blocked.erase(int(data.peer))
			blocks_changed.emit()
		return {"blocked": blocked.values()}


func _initialize() -> void:
	_run.call_deferred()


func _find(from: Node, name: String) -> Button:
	for b: Button in from.find_children("*", "Button", true, false):
		if (b.name == name or b.text == name) and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _shot(name: String) -> void:
	if output == "" or DisplayServer.get_name() == "headless":
		return
	await create_timer(0.3).timeout
	root.get_texture().get_image().save_webp(output.path_join(name + ".webp"), true, 0.9)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--captures" in args:
		output = args[args.find("--captures") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1440, 810)
	UiTheme.preview_phone = root.size.y < 520
	await settle()
	var remote := BlockStub.new(root, "")
	remote.holding_id = 1
	remote.status = "online"
	var dock := ChatDock.new()
	root.add_child(dock)
	dock.setup(remote)
	dock._toggle(true)
	await settle()
	await create_timer(0.3).timeout
	check(dock._global._messages.size() == 2, "deux messages au départ")
	var more: Array = dock._global.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "⋯")
	check(more.size() == 2, "un menu par message")
	await press(more[0])
	await _shot("Message")
	check(dock._tab.disabled and dock.close_top() and dock._open, "Retour ferme le menu du message sans quitter le tchat")
	await settle()
	await press(more[0])
	check(_find(root, "Report") != null and _find(root, "Block") != null, "Bloquer à côté de Signaler")
	await press(_find(root, "Block"))
	check(_find(root, "BlockConfirm") != null and remote.sent.is_empty(), "rien n'est envoyé avant la confirmation")
	await _shot("Confirmation")
	remote.refuse = "Connexion interrompue"
	await press(_find(root, "BlockConfirm"))
	check(_find(root, "BlockConfirm") != null and remote.blocked.is_empty(), "un échec laisse la fenêtre ouverte")
	remote.refuse = ""
	await press(_find(root, "BlockConfirm"))
	await settle()
	check(remote.sent.back() == {"peer": 2, "block": true} and _find(root, "BlockConfirm") == null, "blocage confirmé")
	check(dock._global._messages.keys() == [2], "les messages du joueur bloqué disparaissent")
	dock.open_thread(2, "Basile")
	remote.blocks_changed.emit()
	await settle()
	check(dock._thread == null, "la conversation privée se ferme")
	dock.queue_free()

	var view := preload("res://empire/ui/ranking_view.gd").new()
	root.add_child(view)
	view._remote = remote
	remote.blocks_changed.connect(view.refresh_blocks)
	view.show_ranking(RankingRules.METRICS, "level", [{"id": 2, "rank": 1, "is_player": false, "name": "Basile", "company_name": "Comptoir de Basile", "level": 4, "compact": "4", "metric_label": "Niveau", "value_text": "Niv. 4", "avatar_texture": AvatarAtlas.texture(5)}])
	view._loaded = true
	view.show_profile({"land": [], "id": 2, "logo": AvatarAtlas.texture(5), "title": "Basile", "company_name": "Comptoir de Basile", "can_friend": true,
		"rows": [["Compagnie", "Comptoir de Basile"], ["Niveau", "4"], ["Entreprises", "1"], ["Parcelles", "2"], ["Valeur", "1 d."], ["CA", "2 d."], ["Fortune", "3 d."]],
		"buttons": [["message:2", "Message"], ["contract:2", "Proposer un contrat"]]})
	await settle()
	check(_find(view, "Unblock") != null and _find(view, "Message") == null and _find(view, "Proposer un contrat") == null and _find(view, "Bloquer ce joueur") == null, "fiche d'un joueur bloqué")
	await _shot("Fiche")
	await press(_find(view, "Unblock"))
	check(remote.sent.back() == {"peer": 2, "block": false} and _find(view, "Message") != null and _find(view, "Bloquer ce joueur") != null and _find(view, "Signaler ce joueur") != null, "fiche après déblocage")
	view.queue_free()

	var panel := SettingsPanel.new("", "")
	root.add_child(panel)
	var asked := []
	panel.action_pressed.connect(asked.append)
	panel.show_settings(root.get_node("GameSettings").SCHEMA, root.get_node("GameSettings").values, [["reset", "", Color.RED]])
	panel.select_page("account")
	await settle()
	check(_find(panel, "Action_blocked") == null, "pas de liste sans compte en ligne")
	panel.set_blocked([])
	panel.select_page("account")
	await settle()
	await press(_find(panel, "Action_blocked"))
	check(panel.page() == "blocked", "page des joueurs bloqués")
	panel.set_blocked([{"id": 2, "username": "Basile", "name": "Comptoir de Basile", "avatar": 12}])
	await settle()
	await _shot("Parametres")
	await press(_find(panel, "Unblock_2"))
	check(asked == ["unblock:2"], "Débloquer depuis les Paramètres")
	check(panel.step_back() and panel.page() == "account", "Retour ramène au compte")
	print("DONE blocks : %d échec(s)" % errors)
	quit(mini(errors, 1))
