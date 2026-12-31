extends "res://empire/tests/gameplay_ui_test.gd"
## Version minimale du jeu : l'écran « Mise à jour nécessaire », et le refus par une vraie passerelle.
## Sans option : l'écran seul. Lancé aussi par server/test/service.test.js avec --server, --user et --password ; --captures <dossier> garde une image.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if "--server" in args:
		AppVersion.number()
		AppVersion._cache.count = args[args.find("--build") + 1]
		await _refused(args[args.find("--server") + 1], args[args.find("--user") + 1], args[args.find("--password") + 1])
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	var screen := UpdateScreen.new()
	root.add_child(screen)
	await settle()
	var room := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	var labels := screen.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	check(labels.any(func(t: String) -> bool: return t == "Mise à jour nécessaire") and labels.any(func(t: String) -> bool: return "sur le serveur" in t), "motif affiché")
	check(not screen.dialog.close_button.visible, "l’écran ne se ferme pas")
	check(screen.dialog.foot.get_child_count() == 1 and screen.store_url() == "", "sur ordinateur : seulement Réessayer")
	for button: Button in screen.dialog.foot.get_children():
		check(room.encloses(button.get_global_rect()), "bouton dans l’écran")
	if "--captures" in args and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png("%s/mise-a-jour-%dx%d.png" % [args[args.find("--captures") + 1], root.size.x, root.size.y])
	screen.queue_free()
	print("DONE mise à jour ", errors, " échec(s)")
	quit(1 if errors else 0)


func _refused(url: String, user: String, password: String) -> void:
	var told := [0]
	var remote := RemoteAuthority.new(root, url)
	remote.update_required.connect(func() -> void: told[0] += 1)
	var entered := await remote.login(user, password)
	check(entered.ok, "version courante admise")
	remote.start(Ruleset.load_from_dir(), remote.world_seed)
	for i in 60:
		if remote._ws_ready: break
		await create_timer(0.1).timeout
	check(remote._ws_ready and told[0] == 0, "direct ouvert")
	print("LIVE")   # le test fixe alors une version minimale : la connexion ouverte se ferme
	for i in 100:
		if told[0] > 0: break
		await create_timer(0.1).timeout
	check(told[0] == 1 and not remote._live, "joueur connecté prévenu, sans reconnexion en boucle")
	check(not (await remote.login(user, password)).ok and remote.last_error == "protocol_incompatible", "nouvelle connexion refusée")
	check(LoginScreen.reason_text(remote.last_error).begins_with("Mise à jour nécessaire"), "motif lisible à la connexion")
	remote.dispose()
	# Le jeu entier : écran bloquant, « Réessayer » sans effet tant que la version est ancienne, puis entrée après la mise à jour.
	root.get_node("GameSettings").values.show_tutorial = false
	change_scene_to_file("res://main.tscn")
	check(await _until(_told), "le jeu affiche l’écran de mise à jour")
	if _told():
		var before := current_scene
		_retry()
		check(await _until(func() -> bool: return current_scene != null and current_scene != before and _told()), "Réessayer avec la même version : toujours refusé")
	AppVersion._cache.count = str(int(AppVersion.number()) + 1)
	if _told():
		_retry()
	check(await _until(func() -> bool: return current_scene != null and current_scene.get("is_ready") == true), "après la mise à jour, la partie reprend")
	check(not _told(), "écran de mise à jour parti")
	if current_scene != null:
		current_scene.queue_free()
	await settle()


func _told() -> bool:
	return current_scene != null and current_scene.has_node("UpdateScreen")


func _retry() -> void:
	(current_scene.get_node("UpdateScreen").dialog.foot.get_child(0) as Button).pressed.emit()


func _until(done: Callable) -> bool:
	for i in 300:
		if done.call():
			return true
		await create_timer(0.1).timeout
	return false
