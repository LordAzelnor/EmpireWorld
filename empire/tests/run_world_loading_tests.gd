extends SceneTree
## Recette du chargement. --out <dossier> enregistre les deux modes de progression.

class FixtureAuthority extends LocalAuthority:
	var fixture_path := ""

	func start(rs: Ruleset, world_seed: int, _path: String = "") -> void:
		super.start(rs, world_seed, fixture_path)


var failures := PackedStringArray()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures.append(description)
		printerr(description)


func capture(name: String) -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i < 0:
		return
	var directory := args[i + 1]
	await RenderingServer.frame_post_draw
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "dossier des captures")
	check(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "capture " + name)


func check_draws(screen: WorldLoadingScreen) -> void:
	var seen := [[], []]
	for group in 20:
		var tips := 0
		for slot in 3:
			var msg := screen._next_message()
			var category := 0 if msg in screen.TIPS else 1
			check(category == 0 or msg in screen.JOKES, "message du catalogue")
			if seen[category].size() == 5:
				seen[category].clear()
			check(msg not in seen[category], "message inédit dans son cycle")
			seen[category].append(msg)
			if category == 0:
				tips += 1
		check(tips == 2, "deux astuces et une blague par trio")


func run() -> void:
	var settings := root.get_node("GameSettings")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	var screen: WorldLoadingScreen = load("res://empire/ui/loading/world_loading.tscn").instantiate()
	var opened_at := Time.get_ticks_msec()
	root.add_child(screen)
	check(screen.title_label.text == "Chargement du monde…", "libellé initial")
	check(not screen.percentage.visible and screen.message.text.is_empty(), "ouverture indéterminée sans message")
	screen.set_progress(2, 3)
	await capture("ouverture")
	screen.set_progress(0, 0)
	check_draws(screen)
	var artwork_rect := screen.artwork.get_rect()
	var bar_rect := screen.bar.get_rect()
	while screen.message.text.is_empty() and Time.get_ticks_msec() - opened_at < 3500:
		await process_frame
	var first_at := Time.get_ticks_msec()
	var first_delay := first_at - opened_at
	check(first_delay >= 1980 and first_delay < 2600, "premier message à deux secondes (%d ms)" % first_delay)
	var first := screen.message.text
	check(not first.is_empty(), "premier message après deux secondes")
	await create_timer(0.24, true, false, true).timeout
	await capture("attente")
	check(not screen.percentage.visible, "aucun pourcentage en attente")
	check(screen.message.text == first, "premier message conservé")
	while screen.message.text == first and Time.get_ticks_msec() - first_at < 5500:
		await process_frame
	check(absi(Time.get_ticks_msec() - first_at - 4000) < 250, "rotation toutes les quatre secondes")
	check(screen.message.text != first, "message suivant au deuxième déclenchement")
	var reduced: bool = settings.get_value("reduced_motion")
	settings.values.reduced_motion = true
	settings.changed.emit("reduced_motion")
	check(screen._fade == null and screen.message.modulate.a == 1.0, "réduction du fondu")
	check(screen.bar.material.get_shader_parameter("reduced_motion"), "barre indéterminée immobile")
	screen.set_progress(2, 3)
	check(screen.percentage.visible and screen.percentage.text == "67 %", "pourcentage calculé")
	screen.message.text = screen.TIPS[1]
	await process_frame
	check(screen.message.get_line_count() * screen.message.get_line_height() <= screen.message.size.y + 1, "message entier")
	check(screen.artwork.get_rect() == artwork_rect and screen.bar.get_rect() == bar_rect, "composition stable")
	check(screen.surface.get_rect().encloses(screen.message.get_rect()), "message dans l’écran")
	check(screen.title_label.get_rect().end.x < screen.percentage.get_rect().end.x - screen.percentage.get_minimum_size().x, "libellé et pourcentage séparés")
	await capture("progression")
	screen.stop()
	check(screen.message_timer.is_stopped() and not screen.visible, "arrêt du chargement")
	screen.free()
	settings.values.reduced_motion = reduced

	var authority := root.get_node("Authority")
	authority.online_default = false
	var fixture := FixtureAuthority.new()
	authority._bind(fixture)
	var main: PackedScene = load("res://main.tscn")
	var entry = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	var first_screen: WorldLoadingScreen = entry.get_node("WorldLoading")
	check(first_screen.scene_file_path == "res://empire/ui/loading/world_loading.tscn", "EW-011 présent dès la première scène")
	var game = null
	var world_drawn := [false]
	var observe_map := func(node: Node) -> void:
		if node is WorldMapView:
			node.draw.connect(func() -> void:
				if is_instance_valid(first_screen) and node._fitted and not node._index.regions.is_empty() and node.get_parent()._loading == first_screen and first_screen.visible:
					world_drawn[0] = true)
	node_added.connect(observe_map)
	opened_at = Time.get_ticks_msec()
	root.add_child(entry)
	var deadline := Time.get_ticks_msec() + 10000
	while not entry.has_node("Main") and Time.get_ticks_msec() < deadline:
		await process_frame
	game = entry.get_node_or_null("Main")
	if game == null:
		printerr("La scène de démarrage n’a pas ouvert le jeu")
		quit(1)
		return
	check(game._loading == first_screen, "même écran et même temporisateur transmis au jeu")
	while not game.is_ready and Time.get_ticks_msec() < deadline:
		await process_frame
	check(game.is_ready and game._loading == null, "jeu ouvert dès que la carte est prête")
	node_added.disconnect(observe_map)
	if DisplayServer.get_name() != "headless":
		check(world_drawn[0], "premier rendu de la carte effectué sous l’écran de chargement")
		check(AvatarAtlas._image != null, "planche des avatars prête")
	check(game._hud._nav_textures.size() == game._hud.NAV_ART.size() and UiIcon._icons.size() == UiIcon.ATLAS_ICONS.size(), "illustrations et pictogrammes prêts")
	check(EmployeePortrait._atlas != null, "planche des portraits prête")
	check(ParcelArtCatalog._textures.size() == ParcelArtCatalog.entries().size(), "produits et décorations prêts")
	check(game._map._ink.chunks_to_load() == 0 and not game._map._ink._cache.is_empty(), "géométrie et tuiles régionales prêtes")
	print("Ouverture de la carte en ", Time.get_ticks_msec() - opened_at, " ms")
	if is_instance_valid(first_screen) and Time.get_ticks_msec() - opened_at < 2000:
		check(first_screen.message.text.is_empty() and first_screen.message_timer.is_stopped(), "chargement rapide sans attendre une astuce")
	entry.free()
	var bad_save := FileAccess.create_temp(FileAccess.READ_WRITE)
	bad_save.store_string('{"version":-1}')
	bad_save.flush()
	fixture.fixture_path = bad_save.get_path_absolute()
	game = main.instantiate()
	root.add_child(game)
	for frame in 6:
		await process_frame
	check(not game.is_ready and game._loading == null, "échec de chargement")
	var found_error := false
	for node in game.get_children():
		if node is Label and node.is_visible_in_tree() and node.text == "Version ou graine de sauvegarde incompatible.":
			found_error = true
	check(found_error, "motif d’erreur de l’autorité affiché")
	game.free()
	game = main.instantiate()
	root.add_child(game)
	first_screen = game._loading
	root.remove_child(game)
	await process_frame
	await process_frame
	check(first_screen.message_timer.is_stopped() and not first_screen.visible, "temporisateur arrêté à l’annulation")
	game.free()
	print("Chargement du monde — ", "OK" if failures.is_empty() else failures)
	quit(0 if failures.is_empty() else 1)
