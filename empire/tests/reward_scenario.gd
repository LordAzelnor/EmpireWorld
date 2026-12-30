extends "res://empire/tests/interface_scenario.gd"

const Reveal := preload("res://empire/ui/recruit_reveal.gd")
var frames_dir := ""
var films := {}
var count := 0


func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
		printerr("EW040 FAIL ", label)


func film(view: Reveal) -> void:
	if frames_dir.is_empty():
		return
	var family := "haut" if view.best_rank in ["C", "B"] else ("moyen" if view.best_rank in ["D", "E"] else "bas")
	if films.has(family):
		return
	var dir := frames_dir.path_join(family)
	DirAccess.make_dir_recursive_absolute(dir)
	var index := 0
	var final_frames := 0
	while final_frames < 22 and index < 130:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("%04d.png" % index))
		if view.phase == "result":
			final_frames += 1
		index += 1
	films[family] = view.best_rank
	check(final_frames == 22, "Fin naturelle et résultat du film " + family)


func verify_geometry(view: Reveal, compact: bool) -> void:
	var real := get_viewport().get_final_transform() * view._panel.get_global_rect()
	var safe := get_viewport().get_final_transform() * UiTheme.safe_rect(view.size)
	check(safe.grow(2).encloses(real), "Fenêtre dans la zone sûre")
	if compact:
		var gift := get_viewport().get_final_transform() * (game._missions_dock._gift as Control).get_global_rect()   # EW-069 : à côté de son raccourci
		check(real.size.x < safe.size.x * 0.6 and real.end.x <= gift.position.x + 2, "Petite fenêtre à côté du cadeau")
	else:
		check(real.get_center().distance_to(safe.get_center()) < 3, "Présentation centrée")   # EW-069 : à la taille de son contenu


func run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(844,390)
	UiTheme.preview_phone = get_tree().root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	if args.has("--frames"):
		frames_dir = args[args.find("--frames") + 1]
	if OS.has_feature("android"):
		output = "user://captures"
	if output != "":
		DirAccess.make_dir_recursive_absolute(output)
	var auth := get_node("/root/Authority")
	auth.online_default = false
	var settings := get_node("/root/GameSettings")
	settings.values.show_tutorial = false
	settings.values.reduced_motion = false
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.is_ready:
		await get_tree().process_frame
	a = auth.current
	a.save_path = ""
	command("ResetGame", {})
	var company := "Comptoir du Levant"
	# Le scénario de capture recherche un véritable cadeau H/G/F dans la table courante.
	for i in 40:
		var candidate := "Maison des Rives %d" % (i + 1)
		var m := a._rs.mission("first_employee")
		if EmployeeRules.reward(a._rs, a._seed, "first_employee|" + candidate, 2000000, m.reward.employee.rarities).rarity in ["H","G","F"]:
			company = candidate
			break
	command("FoundSociety", {"name":company,"family":"agriculture"})
	a.state.society.level = 8
	a.state.society.cash = 30000000
	a.state.society.last_claim = ""
	game._refresh_all()
	await settle()
	var dock: MissionsDock = game._missions_dock
	check(dock._tab.is_visible_in_tree() and dock._badge.visible and not dock._gift.visible, "Avant éligibilité")
	await hit(dock._tab)
	var daily: Node = game._popup()   # EW-069 : petite fenêtre à côté du calendrier
	check(daily.title_text() == "Récompense du jour" and not dock.is_open(), "Calendrier direct")
	await get_tree().create_timer(0.3).timeout
	check(UiTheme.available_rect(get_viewport().get_visible_rect().size).encloses(daily.panel.get_global_rect()) and not daily.panel.get_global_rect().intersects(dock._tab.get_global_rect()), "Petite fenêtre à côté du calendrier")
	check(daily._model.days.size() == a._rs.daily_days(), "Cycle configuré complet")
	await snap("calendrier")
	await hit(daily.claim)
	check(not dock._badge.visible, "Badge quotidien retiré")
	daily.close()
	for candidate: Dictionary in a.world().parcels:
		if candidate.family == "agriculture" and candidate.rarity == "H":
			var q := AcquisitionRules.check(a._rs, a.state, candidate)
			if q.ok:
				plot = candidate.id
				command("AcquireParcel", {"parcel_id":plot, "rank":1, "price_cents":q.price})
				break
	command("BuildBuilding", {"parcel_id":plot,"building_id":"field_wheat"})
	game._refresh_all()
	await settle()
	check(dock._gift.is_visible_in_tree() and not dock._badge.visible, "Cadeau indépendant du quotidien")
	await snap("carte")
	if OS.has_feature("android"):
		print("EW040 TAP ", get_viewport().get_final_transform() * dock._gift.get_global_rect().get_center())
		var limit := Time.get_ticks_msec() + 20000
		while not is_instance_valid(game._reward_view) and Time.get_ticks_msec() < limit:
			await get_tree().process_frame
		check(is_instance_valid(game._reward_view), "Appui Android natif")
	else:
		await hit(dock._gift)
	await settle()
	var view: Reveal = game._reward_view
	verify_geometry(view,true)
	await snap("cadeau")
	var original := a.state.employees.duplicate(true)
	while a.state.employees.size() < a._rs.max_employees(a.state.level()):
		a.state.employees.append(original[0].duplicate(true))
	await hit(view.primary)
	check(not view.primary.disabled and view.phase == "offer" and not view.notice.text.is_empty() and not a.state.society.get("missions_done",[]).has("first_employee"), "Équipe complète, pas de gain")
	a.state.employees = original
	var remote := DelayedAuthority.new(self,"")
	remote._snapshot = a.snapshot()
	auth.current = remote
	auth.is_remote = true
	view.primary.pressed.emit()
	view.primary.pressed.emit()
	check(remote.count == 1 and view.primary.disabled, "Un envoi pendant la réponse réseau")
	remote.reply.call(CommandResult.rejected("unreachable"))
	check(not view.primary.disabled and view.phase == "offer" and not view.notice.text.is_empty(), "Erreur distante récupérable")
	auth.is_remote = false
	auth.current = a
	a.save_path = "user://ew040-gift.json"
	await hit(view.primary)
	view = game._reward_view
	check(view.phase == "opening" and view.employees.size() == 1, "Cadeau confirmé")
	var won := view.employees.duplicate(true)
	var team := a.state.employees.size()
	check(team == 2 and a.state.employees.back().id == won[0].id, "Recrue attribuée exactement")
	# Interruption avant consultation : recharger l’autorité depuis le disque.
	view.free()
	var restored := LocalAuthority.new()
	restored.setup(a._rs,a._seed,a.save_path,a.world())
	a.state = restored.state
	a.save_path = ""
	game._refresh_all()
	await settle()
	check(dock._gift.is_visible_in_tree() and a.state.society.unseen_recruits.has("mission:first_employee"), "Reprise du reçu exact après redémarrage")
	await hit(dock._gift)
	view = game._reward_view
	check(int(view.employees[0].id) == int(won[0].id) and view.employees[0].skills == won[0].skills, "Identité et compétences conservées")
	verify_geometry(view,false)
	if frames_dir != "":
		await film(view)
	else:
		await snap("ouverture")
	if view.phase == "opening":
		game._go_back()
	check(view.phase == "result", "Fermeture de l’animation vers le résultat")
	await snap("employe")
	await hit(view.primary)
	check(not dock._gift.visible and a.state.employees.size() == team, "Accusé de consultation et suppression du raccourci")
	game._open_gift()
	check(not is_instance_valid(game._reward_view), "Ancien cadeau sans reçu")
	var order := [{"rarity":"F"},{"rarity":"D"},{"rarity":"B"}]
	check(Reveal.strongest(a._rs, order) == "B", "Meilleur rang en fin de pack")
	order.reverse()
	check(Reveal.strongest(a._rs, order) == "B", "Meilleur rang en tête du pack")
	a.state.empire_tokens = 100000
	a.state.society.level = a._rs.max_level()
	game._open_shop()
	await settle()
	for i in 24:
		var qty := mini(i + 1,3)
		var offer_id := ("elite_" if i > 2 and not films.has("haut") else "releve_") + str(qty)
		var shop: PremiumShop = game._info_panel
		var offer: Dictionary
		for entry: Dictionary in a._rs.premium_offers:
			if entry.id == offer_id:
				offer = entry
				break
		shop._review(offer)
		var before := a.state.employees.size()
		var balance := a.state.empire_tokens
		settings.values.reduced_motion = i == 1 and frames_dir.is_empty()
		shop._confirm_purchase()
		await settle()
		view = game._reward_view
		if not is_instance_valid(view):
			check(false, "Offre attendue " + offer_id)
			break
		check(view.employees.size() == qty and a.state.employees.size() == before + qty and a.state.empire_tokens == balance - int(offer.price), "Débit et effectif du pack " + str(qty))
		check(view.receipt_id.begins_with("pack:") and a.state.society.unseen_recruits.has(view.receipt_id), "Reçu propre à l’achat")
		if settings.values.reduced_motion:
			check(view.phase == "result", "Mouvement réduit")
		if frames_dir != "":
			await film(view)
		if view.phase == "opening":
			await hit(view.primary)
		check(view.phase == "result" and a.state.employees.size() == before + qty, "Passer sans nouveau gain")
		if i == 2:
			await snap("pack-trois")
			if not UiTheme.phone_layout():
				var initial := get_tree().root.size
				get_tree().root.size = Vector2i(1080,640)
				await settle()
				verify_geometry(view,false)
				get_tree().root.size = initial
				await settle()
		await hit(view.primary)
		check(a.state.society.unseen_recruits.is_empty(), "Fin de consultation du pack")
		if i >= 2 and (frames_dir.is_empty() or films.size() == 3):
			break
	check(frames_dir.is_empty() or films.size() == 3, "Trois familles filmées")
	print("EW040 DONE ",failures," · ",count," vérifications · ",films)
	get_tree().quit(1 if failures else 0)
