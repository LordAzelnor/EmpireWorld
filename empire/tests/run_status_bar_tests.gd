extends "res://empire/tests/gameplay_ui_test.gd"
## --resolution 740x360 (ou bureau), puis -- --captures <dossier> pour enregistrer le rendu réel.

var game: Node
var hud: Control


func _initialize() -> void:
	_run.call_deferred()


func top_blocks() -> Array[Rect2]:
	var profile: Control = hud.find_child("PlayerPill", true, false)
	var strip: Control = hud.find_child("ResourceStrip", true, false)
	return [profile.get_global_rect(), hud.search_slot().get_global_rect(), strip.get_global_rect()]


func check_top_layout() -> void:
	var blocks := top_blocks()
	var profile := blocks[0]
	var search := blocks[1]
	var strip := blocks[2]
	var safe := hud.get_global_rect()
	for rect: Rect2 in blocks:
		check(safe.encloses(rect), "bloc entièrement dans la zone sûre · " + str(rect))
		# EW-069 : une seule bande, chaque bloc est centré dans sa hauteur.
		check(absf(rect.get_center().y - profile.get_center().y) <= 1, "trois blocs alignés dans la barre")
	check(profile.end.x < search.position.x and search.end.x < strip.position.x, "carte visible entre les trois blocs")
	check(search.size.x >= UiTheme.tap() - 1 and search.size.y >= UiTheme.tap() - 1, "cible tactile de la loupe")
	var search_control: Control = game._search._glass if UiTheme.compact_mode() else game._search._bar
	check(search_control.get_global_rect().get_center().distance_to(search.get_center()) < 2, "recherche centrée à son emplacement réservé")
	var portrait: Rect2 = hud._avatar_slot.get_global_rect()
	var name_rect: Rect2 = hud._name_label.get_global_rect()
	var level: Rect2 = hud._level_label.get_global_rect()
	var ring: Rect2 = hud._xp_ring.get_global_rect()
	# EW-069 : portrait et anneau d'expérience de la maquette, à la place du cartouche et de la jauge.
	check(portrait.size.x >= 39 * UiNight.pixel() and absf(portrait.size.x - portrait.size.y) < 1 and name_rect.size.x >= 50 * UiNight.pixel(), "portrait rond et pseudo lisible")
	check(portrait.end.x <= name_rect.position.x and name_rect.get_center().y < level.get_center().y, "avatar à gauche, pseudo en première ligne")
	check(ring.is_equal_approx(portrait) and absf(level.position.x - name_rect.position.x) < 1, "niveau sous le pseudo, XP en anneau autour du portrait")
	var last_x := strip.position.x
	for item: Control in [hud._energy_label, hud._parcels_label, hud._money_label, hud._tokens_label, hud.find_child("NotificationsButton", true, false), hud.find_child("Settings", true, false)]:
		var rect := item.get_global_rect()
		check(strip.encloses(rect) and rect.position.x >= last_x, "ordre du bandeau · " + str(item.name))
		last_x = rect.end.x


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--captures" in args:
		output = args[args.find("--captures") + 1]
	if "--android-480dpi" in args:
		root.size = Vector2i(2400, 1080)
		UiTheme._pixel_ratio = UiTheme._android_density_ratio(480, 1.8)
	elif DisplayServer.get_name() == "headless":
		root.size = Vector2i(740, 360)
	root.get_node("Authority").online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	for frame in 1800:
		if game.is_ready:
			break
		await process_frame
	if not game.is_ready:
		check(false, "chargement du jeu")
		quit(1)
		return
	var auth: LocalAuthority = root.get_node("Authority").current
	auth.save_path = ""
	auth.submit(GameCommand.make("ResetGame", {}))
	auth.submit(GameCommand.make("FoundSociety", {"name":"Beubeu", "family":"agriculture"}))
	hud = game._hud
	var st := auth.state
	check(st.empire_tokens == 0 and hud._tokens_label.text == "0", "nouveau compte sans jetons")
	for parcel: Dictionary in auth.world().parcels:
		if parcel.family == "agriculture" and game._acquire_action(auth._rs, st, parcel).action == "acquire":
			var buy := auth.submit(GameCommand.make("AcquireParcel", {"parcel_id":parcel.id, "price_cents":auth._rs.purchase_price(parcel, 0)}))
			var build := auth.submit(GameCommand.make("BuildBuilding", {"parcel_id":parcel.id, "building_id":"field_wheat"}))
			check(buy.accepted and build.accepted, "terrain et champ pour vérifier la réserve d’énergie")
			break
	check(st.owned_count() == 1 and not st.buildings.is_empty(), "parcelle équipée")
	st.society.merge({"level":4, "avatar":1, "xp":roundi(auth._rs.xp_to_next(4)*0.65), "cash":164403}, true)
	st.energy_ready = true
	st.energy_pool = EnergyRules.total_cap_milli(auth._rs, st)
	game._refresh_all()
	var before: String = hud._energy_label.text
	st.energy_pool -= 1000
	game._refresh_tick_energy(game._energy_tick + 1)
	check(hud._energy_label.text != before, "énergie rafraîchie au tick")
	# EW-069 : sans les centimes sur téléphone ; le montant exact reste dans l'infobulle.
	check(hud._money_label.text == "1" + Money.NBSP + ("644" if UiTheme.narrow_layout() else "644,03"), "solde du bandeau")
	check(hud.find_child("DucatBalance", true, false).tooltip_text.contains("1" + Money.NBSP + "644,03"), "centimes existants conservés dans l’infobulle")
	check(hud._parcels_label.text == "1", "nombre de parcelles détenues")
	check(hud.find_child("ClockLabel", true, false) == null, "horloge absente du bandeau")
	game._notifications.push("event", "Production terminée", "Champ de blé")
	await settle()
	await snap("bandeau-%dx%d" % [root.size.x, root.size.y])
	check_top_layout()
	var initial := top_blocks()
	var bar: Rect2 = hud._top_bar.get_global_rect()
	var filter: ParcelFilter = hud.parcel_filter()
	check(filter._button.global_position.x > bar.get_center().x and absf(filter._button.get_global_rect().get_center().y - UiTheme.safe_rect(root.get_visible_rect().size).get_center().y) < 2, "filtre à droite à mi-hauteur")
	check(filter._button.global_position.y >= bar.end.y, "filtre sous la barre")
	await press(filter._button)
	check(filter.is_open(), "filtre au toucher")
	filter.close()
	await press(game._search._glass)   # EW-069 : le champ est dans la petite fenêtre, sur PC aussi
	check(game._search.field().is_visible_in_tree() and game._search.field().has_focus(), "loupe ouvre la recherche")
	check(initial == top_blocks(), "trois blocs immobiles à l’ouverture de la recherche")
	game._search.set_text("agri")
	await create_timer(0.35).timeout
	await settle()
	check(game._search.state() == "results" and game._search._drop.is_visible_in_tree(), "résultats de recherche affichés")
	check(initial == top_blocks(), "trois blocs immobiles après les résultats")
	await snap("recherche-%dx%d" % [root.size.x, root.size.y])
	await press(game._search.find_child("Group_parcels", true, false))
	check(game._search.is_modal_open() and initial == top_blocks(), "liste complète ouverte sans déplacement")
	game._go_back()
	await settle()
	if game._search.field().is_visible_in_tree():
		game._go_back()
		await settle()
	check(not game._search.is_modal_open() and not game._search.field().is_visible_in_tree() and initial == top_blocks(), "retour à la carte avec la loupe en place")
	for entry in [["PlayerPill", "Mon profil"], ["DucatBalance", "Finance"], ["EmpireTokens", "Boutique"], ["Settings", "Paramètres"]]:
		await press(hud.find_child(entry[0], true, false))
		if entry[0] == "DucatBalance":
			check(is_instance_valid(game._panel) and game._panel.finance, "ducats vers Finance")
		else:
			check(is_instance_valid(game._info_panel) and game._info_panel.title_text() == entry[1], "action du bandeau · " + str(entry[1]))
		game._go_back()
		await settle()
	await press(hud._shop_tab)
	check(is_instance_valid(game._info_panel) and game._info_panel.title_text() == "Boutique", "boutique en bas de l’écran")
	var remote := RemoteAuthority.new(root, "http://127.0.0.1")
	remote.empire_tokens_changed.connect(game._refresh_wallet)
	remote._apply_update({"cursor":3, "tick":1, "state":{"empire_tokens":125}}, true)
	remote._apply_update({"cursor":2, "tick":1, "state":{"empire_tokens":2}}, true)
	remote.dispose()
	check(hud._tokens_label.text == "125" and game._info_panel is PremiumShop and game._info_panel._tokens == 125, "solde confirmé actualisé dans le HUD et la Boutique")
	game._go_back()
	await settle()
	check(hud._unread_badge.visible, "badge sur la cloche")
	await press(hud.find_child("NotificationsButton", true, false))
	check(is_instance_valid(game._notif_panel), "centre de notifications")
	if is_instance_valid(game._notif_panel):
		game._notif_panel.close()
	await settle()
	st.society.name = "Compagnie des Hauts Plateaux"
	st.society.cash = 123456789012
	st.empire_tokens = 123456789
	game._refresh_all()
	await settle()
	check_top_layout()
	check(hud._money_label.text == (Money.grouped(st.cash() / 100) if UiTheme.narrow_layout() else Money.amount(st.cash())) and hud._tokens_label.text == Money.grouped(st.empire_tokens), "soldes longs exacts")
	var strip := top_blocks()[2]
	var safe := hud.get_global_rect()
	for ctrl: Control in hud._top_bar.find_children("*", "Button", true, false):
		var rect := ctrl.get_global_rect()
		check(safe.encloses(rect) and rect.size.x >= UiTheme.tap() - 1 and rect.size.y >= UiTheme.tap() - 1, "zone tactile · " + str(ctrl.name))
	for label: Label in [hud._tokens_label, hud._money_label, hud._energy_label, hud._parcels_label]:
		check(safe.encloses(label.get_global_rect()) and label.size.x >= label.get_minimum_size().x, "chiffres entiers visibles · " + label.text)
		check(absf(label.get_global_rect().get_center().y - strip.get_center().y) < 2, "compteur aligné · " + label.text)
	check(hud._name_label.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS and hud._name_label.size.x > 0, "le pseudo conserve un espace et une ellipse")
	await snap("grands-soldes-%dx%d" % [root.size.x, root.size.y])
	await press(hud.find_child("Settings", true, false))
	check(is_instance_valid(game._info_panel) and game._info_panel.title_text() == "Paramètres", "paramètres accessibles avec les grands soldes")
	print("EW026 ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)
