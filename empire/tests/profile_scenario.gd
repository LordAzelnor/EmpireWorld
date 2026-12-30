extends "res://empire/tests/interface_scenario.gd"
## Recette du profil sur le vrai HUD, avec sauvegarde solo et réponse de compte différée.
class AccountReply extends RemoteAuthority:
	signal response(ok: bool)
	var requests := 0

	func set_avatar(index: int) -> Dictionary:
		requests += 1
		var ok: bool = await response
		if ok:
			account.avatar = index if index > 0 else null
		return {"ok": ok}


var assertions := 0


func check(ok: bool, label: String) -> void:
	assertions += 1
	if not ok:
		failures += 1
		printerr("EW038 FAIL ", label)


## EW-069 : entre les deux barres sur PC, tout l'écran utile sur téléphone ; un dialogue reste dans l'écran.
func geometry(f: Control) -> void:
	var actual: Rect2 = f._panel.get_global_rect()
	if OS.has_feature("android"):
		var px := get_viewport().get_final_transform() * actual
		var safe := Rect2(DisplayServer.get_display_safe_area())
		if safe.has_area():
			check(safe.grow(1.0).encloses(px), "Aucune commande sous l’encoche")
	if f is NightDialog:
		check(Rect2(Vector2.ZERO, f.size).encloses(actual) and absf(actual.get_center().x - f.size.x * 0.5) < 3, "Dialogue centré dans l’écran " + str(actual))
		return
	var want: Rect2 = f.area()
	var bars: Vector2 = f.bar_limits()
	check(actual.position.y >= bars.x and actual.end.y <= bars.y, "Fenêtre entre les barres " + str(actual) + " / " + str(bars))
	check(actual.position.distance_to(want.position) < 3 and actual.size.distance_to(want.size) < 3, "Dimensions et centrage " + str(actual) + " / " + str(want))


func key(code: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.pressed = down
		get_viewport().push_input(ev)
	await settle()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(844, 390)
	UiTheme.preview_phone = get_tree().root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	if OS.has_feature("android"):
		output = "user://captures"
	if output != "":
		DirAccess.make_dir_recursive_absolute(output)
	var auth := get_node("/root/Authority")
	auth.online_default = false
	get_node("/root/GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.is_ready:
		await get_tree().process_frame
	a = auth.current
	a.save_path = ""
	command("ResetGame", {})
	game._open_profile()
	check(is_instance_valid(game._founding), "Fondation depuis le profil")
	command("FoundSociety", {"name":"Comptoir des Rives", "family":"agriculture"})
	game._refresh_all()
	var first: Dictionary = game._profile_info(a.state)
	check(first.identity.level == 1 and first.identity.avatar == 0 and first.steps[0].state == "current", "Progression initiale et initiale d’avatar")
	check(first.economy.stock == 0 and first.economy.wages == EmployeeRules.wage_cents_per_day(a._rs,a.state.employees[0]) and first.economy.cycles == 0, "Valeurs nulles disponibles")
	var empty_team := GameState.from_dict(a.snapshot())
	empty_team.employees.clear()
	check(game._profile_info(empty_team).economy.wages == 0, "Salaires d’une équipe vide")
	a.state.society.level = 5
	a.state.society.xp = 283
	a.state.society.cash = 30000000
	for candidate: Dictionary in a.world().parcels:
		if candidate.family == "agriculture" and candidate.rarity == "H":
			var q := AcquisitionRules.check(a._rs, a.state, candidate)
			if q.ok:
				plot = candidate.id
				command("AcquireParcel", {"parcel_id":plot, "rank":1, "price_cents":q.price})
				break
	command("BuildBuilding", {"parcel_id":plot,"building_id":"field_wheat"})
	StockRules.deposit(a.state, int(a.state.owners[plot]), "wheat", 80)
	command("SetAvatar", {"avatar":22})
	game._refresh_all()
	game._open_profile()
	await settle()
	var p = game._info_panel
	await get_tree().create_timer(0.3).timeout   # l'ouverture glisse pendant 0,2 s
	geometry(p.window)
	check(p._model.empire.capacity == a._rs.max_employees(5) and p._model.empire.buildings == a.state.buildings.size(), "Capacité et bâtiments")
	check(p._model.economy.stock == MarketRules.sale_cents(a._rs,a.state,game.SEED,"wheat",80) and p._model.economy.fortune == a.state.cash() + p._model.economy.stock, "Valorisation réelle")
	for b: Button in [p.window.close_button, p._avatar_button, p.window.tab_button("empire")]:
		var physical := get_viewport().get_final_transform() * b.get_global_rect()
		if DisplayServer.get_name() != "headless":
			check(physical.size.x >= 43.9 and physical.size.y >= (43.9 if UiTheme.phone_layout() else 39.9 * UiTheme.window_size().y / 800.0), "Cible 44 au doigt, 40 à la souris, " + b.text + str(physical))
	await snap("empire")
	# EW-069 : les onglets sont dans l'en-tête, comme ceux des autres fenêtres ; le filtre se choisit d'un appui.
	p.window.tab_button("empire").grab_focus()
	await key(KEY_RIGHT)
	check(get_viewport().gui_get_focus_owner() == p.window.tab_button("economy"), "Flèche entre onglets")
	await key(KEY_ENTER)
	check(p.tab == "economy", "Onglet Économie au clavier")
	await snap("economie")
	await hit(p.window.tab_button("steps"))
	check(p.tab == "steps" and p.filter == "todo", "Onglet Déblocages au toucher")
	await snap("deblocages")
	for f in ["all","done","todo"]:
		await hit(p._content.find_child(f, true, false))
		check(p.filter == f, "Filtre au toucher " + f)
		for step: Dictionary in p._model.steps:
			check(p._row_buttons.has(step.level) == (f == "all" or (f == "done" and step.state != "todo") or (f == "todo" and step.state == "todo")), "Filtre niveau %d" % step.level)
	var tier: int = p._row_buttons.keys()[0]
	var opener: Button = p._row_buttons[tier]
	await hit(opener)
	check(is_instance_valid(p.detail), "Ouverture du détail")
	if is_instance_valid(p.detail):
		await get_tree().create_timer(0.3).timeout
		geometry(p.detail)
		if OS.get_cmdline_user_args().has("--inspect-controls"):
			await snap("palier")
		for step: Dictionary in p._model.steps:
			if step.level == tier:
				var texts: Array = p.detail.find_children("*","Label",true,false).map(func(l: Label): return l.text)
				for item in step.items:
					check(texts.has(item), "Détail " + str(item))
		await key(KEY_TAB)
		check(p.detail.is_ancestor_of(get_viewport().gui_get_focus_owner()), "Focus dans le détail")
		await key(KEY_ESCAPE)
		check(p.detail == null and get_viewport().gui_get_focus_owner() == opener, "Retour au palier")
	await hit(p._avatar_button)
	var picker: AvatarPicker = p.picker
	await get_tree().create_timer(0.3).timeout
	geometry(picker.window)
	if OS.get_cmdline_user_args().has("--inspect-controls"):
		await snap("avatars")
	check(picker._grid.get_child_count() == AvatarAtlas.COUNT, "Catalogue solo")
	await hit(picker._filters.get_child(2))
	check(picker._grid.get_child_count() == 25 and picker._grid.get_child(0).get_meta("avatar") == 26, "Série Reliques")
	await hit(picker._cancel)
	check(p.picker == null and game._avatar_index() == 22, "Annuler et conserver l’avatar")
	a.save_path = "user://ew038-recette.json"
	await hit(p._avatar_button)
	await hit(p.picker._grid.get_node("Avatar42"))
	check(p.picker == null and game._avatar_index() == 42 and game._hud._avatar_key.ends_with("\u000142"), "Avatar profil et HUD")
	var restored := LocalAuthority.new()
	restored.setup(a._rs, game.SEED, a.save_path, a.world())
	check(AvatarAtlas.index_in(restored.state.society) == 42, "Avatar après relecture de sauvegarde")
	a.save_path = ""
	var remote := AccountReply.new(self, "")
	remote._snapshot = a.snapshot()
	remote.account = {"avatar":17}
	remote.username = "Présidente des comptoirs internationaux"
	auth.current = remote
	auth.is_remote = true
	p.update_view(game._profile_info(a.state))
	await hit(p._avatar_button)
	picker = p.picker
	check(picker._grid.get_child_count() == AvatarAtlas.COUNT + 1, "Retrait en ligne disponible")
	picker._pick(0)
	picker._pick(6)
	picker.close_dialog()
	check(remote.requests == 1 and picker._pending and game._avatar_index() == 17, "Compte en attente, double envoi bloqué")
	remote.response.emit(false)
	await settle()
	check(p.picker == picker and not picker._pending and picker._status.text.contains("Réessaie") and game._avatar_index() == 17, "Erreur de compte, choix conservé")
	picker._pick(0)
	remote.response.emit(true)
	await settle()
	check(game._avatar_index() == 0 and p.picker == null and p._model.identity.avatar == 0 and game._hud._avatar_key.ends_with("\u00010"), "Retrait confirmé et retour à l’initiale")
	auth.current = a
	auth.is_remote = false
	a.state.society.level = a._rs.max_level()
	a.state.society.name = "Compagnie internationale d’extraction et de transformation"
	a.state.society.cash = 9000000000000
	p.update_view(game._profile_info(a.state))
	await settle()
	check(p._row_buttons.is_empty() and p._model.identity.level == p._model.identity.max_level, "Niveau maximum et liste à venir vide")
	await get_tree().create_timer(0.3).timeout   # la fenêtre rouverte glisse pendant 0,2 s
	geometry(p.window)
	if not UiTheme.phone_layout() and DisplayServer.get_name() != "headless":
		var old := get_tree().root.size
		get_tree().root.size = Vector2i(1000,620)
		await get_tree().create_timer(0.3).timeout
		geometry(p.window)
		get_tree().root.size = old
		await settle()
	if OS.has_feature("android"):
		var center: Vector2 = p.window.tab_button("economy").get_global_rect().get_center()
		print("EW038 TAP ", get_viewport().get_final_transform() * center)
		var end := Time.get_ticks_msec() + 20000
		while p.tab != "economy" and Time.get_ticks_msec() < end:
			await get_tree().process_frame
		check(p.tab == "economy", "Toucher Android natif")
	await key(KEY_ESCAPE)
	check(not is_instance_valid(game._info_panel), "Retour à la carte")
	print("EW038 DONE ",failures, " · ", assertions, " vérifications")
	get_tree().quit(1 if failures else 0)
