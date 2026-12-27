extends SceneTree
## Tests d'interface (fiche de parcelle « Atlas » et production) : nécessite les autoloads, donc lancé via --script comme
## les autres. Vérifie le recouvrement du bouton « Acquérir » par l'aide, le clic réel, un seul débit et les états.
##   godot --headless --path . --script res://empire/tests/run_ui_tests.gd

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func check(c: bool, m: String) -> void:
	_checks += 1
	if not c:
		_failures.append(m)


func _click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)


func _pinch(map: WorldMapView, center: Vector2, start: float, finish: float) -> void:
	for stage in 3:
		for finger in 2:
			var direction: Vector2 = Vector2.LEFT if finger == 0 else Vector2.RIGHT
			if stage == 1:
				var drag := InputEventScreenDrag.new()
				drag.index = finger
				drag.position = center + direction * finish
				map._gui_input(drag)
			else:
				var touch := InputEventScreenTouch.new()
				touch.index = finger
				touch.pressed = stage == 0
				touch.position = center + direction * (start if touch.pressed else finish)
				map._gui_input(touch)


func _map_zoom(scene: Node, tag: String) -> void:
	var map: WorldMapView = scene.get("_map")
	var region: Dictionary
	for r: Dictionary in map._index.regions:
		if r["id"] == "russie_ouest":
			region = r
			break
	map.show_continent("Europe", false, false)   # le monde est un globe (EW-068) : la molette s'exerce sur le continent
	var bubble: Dictionary = map.continents.regions["Europe"][int(region["index"])]
	var world := Vector2(bubble["cx"], bubble["cy"])
	map._camera = map._bounded_camera(world, map._zoom)   # au milieu, hors de la fiche de région
	var anchor: Vector2 = map._world_to_screen(world)
	var window_pos: Vector2 = root.get_final_transform() * (map.get_global_transform_with_canvas() * anchor)
	for step in 32:
		_click(window_pos, MOUSE_BUTTON_WHEEL_UP)
		if map._open_region >= 0:
			break
	check(scene.get("_open_region_index") == region["index"], tag + "molette : les parcelles de Russie occidentale apparaissent")
	var pf: ParcelFilter = scene.get("_hud").call("parcel_filter")
	check(pf.visible and pf._continent_row.visible, tag + "filtre de parcelles : en vue région, sous le sélecteur")
	var pidx: int = (map._index.by_region[region["index"]] as PackedInt32Array)[0]
	var ppid: int = int(map._index.parcels[pidx]["id"])
	map._selected = -1
	map.set_status({ppid: "buyable"})
	check(not map._is_hidden(pidx), tag + "filtre : tout est affiché par défaut")
	pf._toggle("state", "buyable")
	check(map._is_hidden(pidx) and pf.hidden()["state"].has("buyable") and not pf.hidden()["state"].has("owned"), tag + "filtre : masquer « Achetable » cache ces parcelles")
	map._selected = pidx
	check(not map._is_hidden(pidx), tag + "filtre : la parcelle sélectionnée reste visible")
	map._selected = -1
	pf.show_all()
	check(not map._is_hidden(pidx) and pf.hidden_count() == 0, tag + "filtre : « Tout afficher » rétablit les parcelles")
	var prar: String = str(map._index.parcels[pidx]["rarity"])
	var pfam: String = str(map._index.parcels[pidx]["family"])
	var pfam2: String = str(map._index.parcels[pidx].get("family2", ""))
	var ridx: int = int(region["index"])
	var count0: int = int((scene.get("_world")["regions"][ridx] as Dictionary)["available_count"])
	pf._toggle("rarity", prar)
	check(map._is_hidden(pidx) and pf.hidden()["rarity"].has(prar), tag + "filtre : masquer une rareté cache ses parcelles")
	check(int((scene.get("_world")["regions"][ridx] as Dictionary)["available_count"]) < count0, tag + "filtre : le nombre de parcelles disponibles de la région diminue")
	pf.show_all()
	pf._toggle("family", pfam)
	check(map._is_hidden(pidx) == (pfam2 == ""), tag + "filtre : masquer un type cache ses parcelles (sauf si leur second type reste affiché)")
	pf.show_all()
	check(pf.hidden_count() == 0 and not map._is_hidden(pidx), tag + "filtre : rareté et type rétablis")
	check(int((scene.get("_world")["regions"][ridx] as Dictionary)["available_count"]) == count0, tag + "filtre : le nombre de parcelles disponibles revient à sa valeur")
	pf.toggle()
	check(pf.is_open(), tag + "filtre : la liste se déroule")
	check(scene.call("_go_back") and not pf.is_open(), tag + "filtre : Retour referme la liste d'abord")
	map.set_status({})
	_click(window_pos, MOUSE_BUTTON_WHEEL_DOWN)
	check(map._open_region == region["index"], tag + "un cran inverse garde les parcelles")
	for step in 32:
		_click(window_pos, MOUSE_BUTTON_WHEEL_DOWN)
		if map._open_region < 0:
			break
	check(scene.get("_open_region_index") == -1 and not map._anim, tag + "dézoom : retour aux bulles sans recentrage")
	var anchored := world - (anchor - map.size / 2.0) / map._zoom
	check(map._camera.distance_to(map._bounded_camera(anchored, map._zoom)) < 0.01, tag + "la molette conserve le point visé dans les limites de la carte")
	map.fit_to_world()
	check(pf.visible and not pf._continent_row.visible, tag + "filtre de parcelles : aussi présent sur la carte du monde (sous la barre du haut)")
	world = Vector2(39.375, -58.375)
	anchor = map._world_to_screen(world)
	check(map._bubble_at(anchor) < 0, tag + "le pincement vise du terrain hors des bulles")
	_pinch(map, anchor, 8.0, 96.0)
	check(map._open_region == region["index"], tag + "le pincement ouvre la région du terrain visé")
	_pinch(map, anchor, 96.0, 8.0)
	check(map._open_region == -1 and not map._anim, tag + "le pincement inverse revient au monde")
	check(map._screen_to_world(anchor).distance_to(world) < 0.01, tag + "le milieu des doigts reste ancré")
	map.fit_to_world()
	anchor = map._world_to_screen(Vector2(-35, -34))
	map.zoom_by(15.0, anchor)
	check(map._open_region == -1, tag + "zoomer en plein Atlantique garde la vue monde")
	map.fit_to_world()


func _find_action(n: Node, tag: String) -> Button:
	if n is Button and (n as Button).has_meta("atlas_action") and str((n as Button).get_meta("atlas_action")) == tag:
		return n as Button
	for c in n.get_children():
		var r: Button = _find_action(c, tag)
		if r != null:
			return r
	return null


func _texts(n: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if n is Label:
		out.append((n as Label).text)
	elif n is RichTextLabel:
		out.append((n as RichTextLabel).get_parsed_text())
	elif n is Button:
		out.append((n as Button).text)
	for c in n.get_children():
		out.append_array(_texts(c))
	return out


func _btn(n: Node, prefix: String) -> Button:
	if n is Button and (n as Button).is_visible_in_tree() and not (n as Button).disabled and (n as Button).text.begins_with(prefix) and not n.is_queued_for_deletion():
		return n as Button
	for c in n.get_children():
		var r: Button = _btn(c, prefix)
		if r != null:
			return r
	return null


func _find_dialog(n: Node) -> Node:
	if n is OrderDialog and not n.is_queued_for_deletion():
		return n
	for c in n.get_children():
		var r: Node = _find_dialog(c)
		if r != null:
			return r
	return null


func _line_edit(n: Node, index: int) -> LineEdit:
	var all: Array = []
	_collect_edits(n, all)
	return all[index] if index < all.size() else null


func _collect_edits(n: Node, out: Array) -> void:
	if n is LineEdit and not n.is_queued_for_deletion():
		out.append(n)
	for c in n.get_children():
		_collect_edits(c, out)


## Clic réel au centre du bouton (après l'avoir fait défiler dans la zone visible), comme un joueur.
func _press(b: Control) -> void:
	if b == null:
		check(false, "bouton introuvable")
		return
	var p: Node = b.get_parent()
	while p != null and not (p is ScrollContainer):
		p = p.get_parent()
	await process_frame
	await process_frame
	if p != null:
		(p as ScrollContainer).ensure_control_visible(b)
		await process_frame
		await process_frame
		(p as ScrollContainer).ensure_control_visible(b)
		await process_frame
	var r: Rect2 = b.get_global_rect()
	if p != null:
		var sr: Rect2 = (p as ScrollContainer).get_global_rect()
		check(sr.encloses(r) or sr.intersects(r), "bouton « %s » dans la zone visible (%s / %s)" % [b.name, str(r), str(sr)])
	if OS.get_environment("UI_DEBUG") != "":
		var hov: Control = root.gui_get_hovered_control()
		print("PRESS ", b.name, " ", r, " visible=", b.is_visible_in_tree(), " scroll=", (p as ScrollContainer).scroll_vertical if p != null else -1)
	_click(root.get_final_transform() * (r.position + r.size / 2.0))
	await process_frame
	await process_frame


func _initialize() -> void:
	var tut_before: Variant = _gs().get_value("show_tutorial")
	root.size = Vector2i(1280, 720)   # X11 applique la taille de la fenêtre après _initialize : les fenêtres ci-dessous doivent être mesurées en grand écran
	await process_frame
	root.size = Vector2i(1280, 720)
	await process_frame
	await _ranking_banners()
	await _avatar_picker()
	for size in [Vector2i(1920, 1080), Vector2i(844, 390)]:
		UiTheme.preview_phone = size.y <= 500
		_gs().set_value("show_tutorial", false)   # les autres scénarios ne doivent pas être verrouillés par le tutoriel
		await _run(size)
		await _run_recruitment(size)
		_gs().set_value("show_tutorial", true)
		await _run_tutorial(size)
	_gs().set_value("show_tutorial", tut_before)
	if _failures.is_empty():
		print("OK : %d vérifications d'interface" % _checks)
		quit(0)
	else:
		for f in _failures:
			print("ÉCHEC : ", f)
		quit(1)


func _avatar_buttons(n: Node, out: Array) -> void:
	if n is Button and (n as Button).has_meta("avatar"):
		out.append(n)
	for c in n.get_children():
		_avatar_buttons(c, out)


## Modale « Changer d'avatar » : 100 avatars, un appui émet l'index choisi et ferme la modale.
func _avatar_picker() -> void:
	var picker := AvatarPicker.new()
	root.add_child(picker)
	picker.open(37)
	var picked := []
	picker.chosen.connect(func(i: int) -> void: picked.append(i))
	await process_frame
	var buttons := []
	_avatar_buttons(picker, buttons)
	check(buttons.size() == 100, "la grille propose les 100 avatars")
	check((buttons[0] as Button).icon != null and (buttons[99] as Button).icon != null, "chaque avatar a son image")
	check(AvatarAtlas.texture(0) == null and AvatarAtlas.texture(101) == null, "hors plage : pas d'image (initiale)")
	(buttons[41] as Button).pressed.emit()
	await process_frame
	await process_frame
	check(picked == [42], "un appui choisit l'avatar n° 42")
	check(not is_instance_valid(picker) or picker.is_queued_for_deletion(), "la modale se ferme après le choix")


func _ranking_banners() -> void:
	var panel := InfoPanel.new("Classement")
	root.add_child(panel)
	var rows := []
	for place in range(1, 22):
		rows.append({"rank": place, "id": 100 - place, "name": "Société %d" % place, "level": 8,
			"points_text": "—", "metric_label": "Fortune", "value_text": "440 $", "sub_text": "2 parcelles", "is_player": false})
	rows[9]["points_text"] = "1 280"
	rows[9]["avatar_texture"] = preload("res://icon.svg")
	panel.show_ranking(RankingRules.METRICS, "wealth", rows)
	await _frames(4)
	var opened := []
	panel.action_pressed.connect(func(id: String) -> void: opened.append(id))
	for place in [1, 2, 3, 4, 9, 10, 20]:
		var banner: Button = panel.ranking.players[100 - place]
		var tier: String = {1:"TITAN", 2:"ÉMERAUDE", 3:"DIAMANT", 4:"ARGENT", 9:"ARGENT", 10:"BRONZE", 20:"BRONZE"}[place]
		var labels := _texts(banner)
		check(banner.tooltip_text.contains(tier.capitalize()) and labels.has(str(place)), "rang visible et titre accessible %d" % place)
		var photos := banner.find_children("*", "TextureRect", true, false)
		check(photos.any(func(p): return p.texture == rows[9]["avatar_texture"]) == (place == 10), "portrait ou initiales au rang %d" % place)
		check(banner.accessibility_description.contains("Fortune · 440 $"), "critère de tri accessible")
		await _press(banner)
		check(opened.pop_back() == "player:%d" % (100 - place), "fiche du joueur au rang %d" % place)
	var next: Button = panel.ranking.players[79]
	check(next != null, "fiche accessible au-delà des vingt insignes")
	await _press(next)
	check(opened.pop_back() == "player:79", "fiche du joueur au rang 21")
	panel.queue_free()
	await process_frame


## Cloche + panneau de notifications + pastilles des menus (NotificationCenter).
func _notifications(scene: Node, hud: Control, bell: Button, tag: String) -> void:
	var center: NotificationCenter = scene.get("_notifications")
	var badge: Label = hud.get("_unread_badge")
	check(center != null and not badge.visible, tag + "notifications : aucune pastille au départ")
	bell.pressed.emit()
	await process_frame
	var panel: NotificationsPanel = scene.get("_notif_panel")
	check(panel != null and is_instance_valid(panel) and " ".join(_texts(panel)).contains("Aucune notification"), tag + "cloche : le panneau s'ouvre (vide)")
	center.push("production", "Production terminée", "Ferme · 3 × Blé", {})
	center.push("sale", "Vente terminée", "12 encaissés", {"type": "menu", "id": "market"})
	await process_frame
	var shown: String = " ".join(_texts(panel))
	check(shown.contains("Production terminée") and shown.contains("Vente terminée") and not shown.contains("Aucune notification"), tag + "le panneau se met à jour en direct")
	check(badge.visible and badge.text == "2", tag + "cloche : 2 non lues")
	var nav: Dictionary = hud.get("_nav_buttons")
	var companies: Button = nav["companies"]
	var cbadge: Label = companies.get_node_or_null("NavBadge")
	check(cbadge != null and cbadge.visible and cbadge.text == "1" and (nav["market"] as Button).get_node("NavBadge").visible, tag + "pastilles sur les menus Entreprises et Marché")
	var before: int = center.unread_total()
	panel.close_dialog()
	await process_frame
	check(center.unread_total() == before, tag + "fermer le panneau ne marque rien comme lu")
	scene.call("_on_nav_pressed", "companies")
	await process_frame
	check(center.unread_for_menu("companies") == 0 and not companies.get_node("NavBadge").visible and badge.text == "1", tag + "ouvrir un menu efface sa pastille")
	scene.call("_go_back")
	center.mark_all_read()
	check(not badge.visible, tag + "tout lu : plus de pastille")
	center.clear_all()
	_chat_bbcode(tag)


## Téléphone en paysage : texte ≥ 12 px réels, boutons ≥ 44 px, fenêtres larges et sous la barre du haut. Bureau : tailles d'origine.
func _mobile_panels(tag: String) -> void:
	if not UiTheme.compact_mode():
		check(UiTheme.modal_w(1100) == 1100.0 and UiTheme.modal_top() == 0 and UiTheme.modal_h(560, 300) == 560.0, tag + "fenêtres modales : bureau inchangé")
		check(UiTheme.fs(20, 10) == 20, tag + "textes : bureau inchangé")
		return
	check(UiTheme.fs(20, 10) == int(round(10.0 * UiTheme.MOBILE_BOOST * UiTheme.design_k())) and UiTheme.MOBILE_BOOST > 1.0, tag + "téléphone : textes et boutons agrandis")
	check(UiTheme.pixel_ratio() == 1.0 and UiTheme.window_size() == UiTheme.physical_window_size(), tag + "hors navigateur : ratio de pixels 1, fenêtre = pixels physiques")
	var companies := CompaniesPanel.new()
	root.add_child(companies)
	companies.refresh({"cash_text": "1 $", "enterprises": [], "stock": [{"id": "wheat", "name": "Blé", "qty": 3, "price_text": "1 $", "value_text": "3 $"}]})
	var info := InfoPanel.new("Essai")
	root.add_child(info)
	info.show_sections([{"title": "A", "rows": [["a", "b"]], "buttons": [["x", "Bouton", UiTheme.GREEN]]}])
	await process_frame
	await process_frame
	for panel: Control in [companies, info]:
		var small: Array = []
		_mobile_scan(panel, small)
		check(small.is_empty(), tag + "mobile : texte lisible et boutons au format du doigt " + str(small))
		var card: Control = _modal_card(panel)
		if panel == companies:
			var start := (root.get_final_transform() * card.get_global_rect().position)
			check(start.distance_to(Vector2(8, 8)) <= 2 and root.get_visible_rect().grow(1).encloses(card.get_global_rect()), tag + "cadre Entreprises dans la zone sûre avec sa marge")
		else:
			check(card != null and card.get_global_rect().position.y >= UiTheme.modal_top() - 1 and card.get_global_rect().end.y <= UiTheme.view_size().y + 1.0, tag + "mobile : fenêtre sous la barre du haut et dans l'écran")
		panel.queue_free()


## Accès à la boutique depuis le coin inférieur droit de la carte.
func _shop_tab(scene: Node, hud: Control, chat: Node, tag: String) -> void:
	var shop: Button = hud.get("_shop_tab")
	check(shop != null and shop.is_visible_in_tree() and shop.text == "" and "Boutique" in _texts(shop), tag + "onglet Boutique présent")
	var view: Rect2 = scene.get_viewport().get_visible_rect()
	var r: Rect2 = shop.get_global_rect()
	var nav: Button = (hud.get("_nav_buttons") as Dictionary).values()[0]
	var logical := UiTheme.window_size() / view.size
	check((view.end.x - r.end.x) * logical.x < 60 and r.end.y <= nav.global_position.y and view.encloses(r), tag + "boutique au-dessus de la navigation")
	check((r.size * logical).y >= 43, tag + "cible boutique au format tactile")
	check(shop.get_meta("tut", "") == "shop_tab", tag + "cible Boutique du tutoriel")
	if UiTheme.phone_layout() and UiTheme.window_size().aspect() > 1:
		check((r.size * logical).distance_to(Vector2(68, 68)) < 1, tag + "boutique mobile de 68 × 68")
	shop.pressed.emit()
	check(is_instance_valid(scene._info_panel) and scene._info_panel.title_text() == "Boutique", tag + "accès à la Boutique")
	scene.call("_go_back")
	hud.call("set_parcel_mode", true)
	check(not shop.visible, tag + "onglet Boutique masqué dans la vue parcelle")
	hud.call("set_parcel_mode", false)
	check(shop.visible, tag + "onglet Boutique de retour sur la carte")
	check(ChatDock.shrink_for(Vector2(1280, 720), false) == 1.0 and ChatDock.shrink_for(Vector2(1920, 1080), false) == 1.0 and ChatDock.shrink_for(Vector2(1100, 700), true) == 1.0, tag + "tchat : taille inchangée dès 1100 px de large")
	check(is_equal_approx(ChatDock.shrink_for(Vector2(800, 600), true), 800.0 / 1100.0) and ChatDock.shrink_for(Vector2(620, 700), true) == 0.6 and ChatDock.shrink_for(Vector2(500, 700), true) == 1.0 and ChatDock.shrink_for(Vector2(844, 390), true) == 1.0, tag + "tchat : rétrécit avec la fenêtre étroite, pas sur téléphone ni en portrait")
	if UiTheme.compact_mode():
		chat.call("_layout", UiTheme.available_rect(chat.size))
		check(chat._drawer.size.x * chat._drawer.scale.x <= UiTheme.view_size().x / 3.0 + 2.0, tag + "tchat : un tiers de l'écran au plus sur téléphone")
		check(chat._drawer.position.y <= 8.0 * chat._drawer.scale.y and chat._drawer.size.y * chat._drawer.scale.y >= UiTheme.view_size().y * 0.9, tag + "tchat : toute la hauteur sur téléphone")


func _modal_card(n: Node) -> Control:
	if n is ModalBackdrop:
		return (n as ModalBackdrop).panel
	for c in n.get_children():
		var r: Control = _modal_card(c)
		if r != null:
			return r
	return null


func _mobile_scan(n: Node, out: Array) -> void:
	if n is Control and (n as Control).is_visible_in_tree():
		if (n is Label or n is Button) and (n as Control).get_theme_font_size("font_size") < UiTheme.sp(12) and not str(n.get("text")).is_empty():
			out.append("police " + str(n.get("text")))
		if n is Button and (n as Button).size.y < UiTheme.tap() - 1.0:
			out.append("bouton " + (n as Button).text)
	for c in n.get_children():
		_mobile_scan(c, out)


func _chat_bbcode(tag: String) -> void:
	check(ChatThread.mention_bbcode("Salut @Anna et [b]toi[/b]") == "Salut [b]@Anna[/b] et [lb]b]toi[lb]/b]", tag + "mentions en gras, crochets neutralisés")
	check(not ChatThread.mention_bbcode("à @anna, vite").contains("[color=") and ChatThread.mention_bbcode("à @anna, vite", "Anna").contains("[b][color="), tag + "ma mention est mise en couleur")
	check(ChatThread.mention_bbcode("mail a@b.fr") == "mail a@b.fr" and ChatThread.mention_bbcode("fin @Bob.") == "fin [b]@Bob[/b].", tag + "adresse courriel ignorée, point final exclu")


func _mention_completion(scene: Node, tag: String) -> void:
	var edit := LineEdit.new()
	edit.max_length = 500
	scene.add_child(edit)
	var picker := ChatMentionPicker.new()
	scene.add_child(picker)
	picker.setup(null, edit)
	picker.set_process(false)
	edit.text = "adresse@exemple.com"
	edit.caret_column = edit.text.length()
	check(picker._active_token() == null, tag + "adresse courriel exclue des suggestions")
	edit.text = "Salut @Él, bienvenue."
	edit.caret_column = "Salut @É".length()
	picker._insert("Éloïse")
	check(edit.text == "Salut @Éloïse, bienvenue." and edit.caret_column == "Salut @Éloïse".length(), tag + "mention insérée au curseur avant la ponctuation")
	picker.queue_free()
	edit.queue_free()


func _outside_modal(scene: Node, chat: ChatDock, tag: String) -> void:
	scene._open_employees()
	var employees: EmployeesPanel = scene._emp_panel
	employees.show_picker("Affecter un employé", [])
	await process_frame
	await process_frame
	await create_timer(0.22).timeout  # La languette est de retour au bord après fermeture du tiroir.
	var chat_point := chat._tab.get_global_rect().get_center()
	chat_point.x = minf(chat_point.x, _modal_card(scene._panel).get_global_rect().position.x * 0.5)
	var outside := root.get_final_transform() * chat_point
	_click(outside, MOUSE_BUTTON_WHEEL_DOWN)
	check(is_instance_valid(employees._picker), tag + "la molette ne ferme pas le sélecteur")
	_click(outside)
	check(employees._picker == null and scene._emp_panel == employees, tag + "seule la fenêtre supérieure se ferme")
	await process_frame
	_click(outside)
	check(scene._emp_panel == null and not chat._open, tag + "le clic extérieur ne traverse pas vers le tchat")
	await process_frame


func _run(size: Vector2i) -> void:
	root.size = size
	await process_frame
	if root.size != size:
		root.size = size
		await process_frame
	root.get_node("Authority").set("online_default", false)   # ces outils jouent en solo (le jeu, lui, démarre en ligne)
	var scene: Node = load("res://main.tscn").instantiate()
	root.add_child(scene)
	var waited: int = 0
	await process_frame
	while not bool(scene.get("is_ready")) and waited < 900:
		await process_frame
		waited += 1
	var auth: Node = root.get_node("Authority")
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name": "Test", "family": "agriculture"}))
	await process_frame
	var hud: Control = scene.get("_hud")
	var parcels: Dictionary = scene.get("_parcels_by_id")
	var tag: String = "[%dx%d] " % [size.x, size.y]
	var shortcuts: Dictionary = hud.get("_nav_buttons")
	check(shortcuts.keys() == ["map","companies","stocks","market","finance","ranking"], tag+"les six commandes principales")
	await _press(hud.find_child("ParcelPill",true,false))
	var empty_list: PropertyPanel = scene._info_panel
	check(empty_list != null and "Tu ne possèdes pas encore de parcelle" in _texts(empty_list), tag+"message sans titre de propriété")
	await _press(_btn(empty_list, "Trouver ma première parcelle"))
	var filter: ParcelFilter = hud.call("parcel_filter")
	check(filter.hidden().state.has("auction") and not filter.hidden().state.has("buyable"), tag+"filtre Achetables")
	var player: GameState = scene.call("_state")
	var starting_balance := player.cash()
	player.society.cash = 0
	scene.call("_update_region_counts",player)
	check(filter._button.accessibility_name.contains("Effacer"), tag+"aucune parcelle finançable")
	await _press(filter._button)
	check(filter.hidden_count() == 0, tag+"la recherche vide peut être effacée")
	player.society.cash = starting_balance
	filter.only_buyable()
	var map_view: WorldMapView = scene.get("_map")
	map_view.open_region(0,false)
	check(filter.hidden().state.has("locked"),tag+"filtre conservé en région")
	map_view.go_home()
	check(filter.hidden().state.has("owned"),tag+"filtre conservé au retour")
	filter.show_all()
	await _press(shortcuts.finance)
	check(scene._panel.tab == "evolution", tag+"finance ouvre Évolution")
	check(not scene._panel._tabs.has("stocks") and scene._panel._tabs.has("transactions"), tag+"destinations Finance")
	scene.call("_close_panel")
	await _frames(3)
	await _press(shortcuts.stocks)
	check(is_instance_valid(scene._stocks) and scene._stocks.tab == "inventory" and int(scene._stocks._data.used) == StockRules.used(player), tag+"stock attribué à sa société")
	scene.call("_close_stocks")
	var mail: Button = hud.find_child("NotificationsButton", true, false)
	var chat: ChatDock = scene.get("_chat")
	if UiTheme.phone_layout() and size.x > size.y:
		var logical := UiTheme.window_size() / root.get_visible_rect().size
		check((chat._tab.size * logical).distance_to(Vector2(72, 50)) < 1, tag + "languette mobile de 72 × 50")
	else:
		check(chat._tab.size.x >= ChatDock.TAB_WIDTH * maxf(70, UiTheme.sp(50)) - 0.01 and chat._tab.size.y >= ChatDock.TAB_HEIGHT * UiTheme.tap() - 0.01, tag + "languette sur toute sa cible tactile")
		check(chat._tab.size.x < 1.25 * maxf(70, UiTheme.sp(50)) and chat._tab.size.y > 1.25 * UiTheme.tap(), tag + "languette moins large et plus haute")
	# La languette de la carte et du terrain disparaît derrière les panneaux et modales.
	await process_frame
	await process_frame
	check(chat._tab.is_visible_in_tree(), tag + "languette visible sur la carte")
	for opener: String in ["_open_inventory", "_open_employees", "_open_market", "_open_settings", "_open_panel"]:
		scene.call(opener)
		await process_frame
		await process_frame
		check(not chat._tab.is_visible_in_tree(), tag + "languette masquée : " + opener)
		scene.call("_go_back")
		await process_frame
		await process_frame
		check(chat._tab.is_visible_in_tree(), tag + "languette de retour après " + opener)
	check(mail != null and mail.tooltip_text == "Notifications" and mail.accessibility_name == "Notifications", tag + "cloche du HUD")
	check(hud.find_child("MailButton", true, false) == null, tag + "l'enveloppe est remplacée par la cloche")
	check(mail.size.y >= UiTheme.tap() and mail.size.x >= UiTheme.tap(), tag + "cible tactile des notifications")
	check(not (hud.get("_nav_buttons") as Dictionary).has("messages"), tag + "messagerie déplacée en haut")
	check(ThemeDB.fallback_font.has_char(0x26A1) and ThemeDB.fallback_font.has_char(0x2192) and ThemeDB.fallback_font.has_char(0x2605), tag + "police de symboles intégrée (⚡ → ★ sans dépendre de l'appareil)")
	await _notifications(scene, hud, mail, tag)
	await _mobile_panels(tag)
	_shop_tab(scene, hud, chat, tag)
	chat.open_inbox()
	check(" ".join(_texts(chat)).contains("La messagerie nécessite le mode en ligne."), tag + "messagerie solo")
	scene.call("_go_back")
	chat._tab.pressed.emit()
	check(chat._open and not chat._global._edit.editable, tag + "tchat solo explicite")
	await create_timer(0.22).timeout
	var world_map: WorldMapView = scene.get("_map")
	var zoom_before := world_map._zoom
	var panel_point := chat._drawer.get_global_rect().get_center()
	_click(root.get_final_transform() * panel_point, MOUSE_BUTTON_WHEEL_UP)
	check(world_map._zoom == zoom_before, tag + "la molette sur le tchat laisse la carte immobile")
	scene.call("_go_back")
	check(not chat._open, tag + "retour referme le tiroir")
	# Tiroir à deux onglets (Général / Privé) ; un appui hors du tiroir le ferme sans traverser vers la carte.
	chat._tab.pressed.emit()
	await create_timer(0.22).timeout
	check(chat._page == "general" and chat._general_holder.visible and not chat._private_holder.visible, tag + "tchat : onglet Général par défaut")
	chat._tab_private.pressed.emit()
	check(chat._page == "private" and chat._private_holder.visible and not chat._general_holder.visible, tag + "tchat : onglet Privé")
	check(" ".join(_texts(chat._private_holder)).contains("La messagerie nécessite le mode en ligne."), tag + "tchat : liste privée en solo")
	chat._tab_general.pressed.emit()
	check(chat._page == "general", tag + "tchat : retour à l'onglet Général")
	var zoom_outside := world_map._zoom
	_click(root.get_final_transform() * Vector2(chat.size.x * 0.96, chat.size.y * 0.5))
	check(not chat._open, tag + "clic hors du tchat : le tiroir se ferme")
	check(world_map._zoom == zoom_outside, tag + "le clic de fermeture ne traverse pas vers la carte")
	chat.open_inbox()
	check(chat._open and chat._page == "private", tag + "la messagerie s'ouvre sur l'onglet Privé")
	scene.call("_go_back")
	check(not chat._open, tag + "retour referme le tiroir (privé)")
	_mention_completion(scene, tag)
	await _outside_modal(scene, chat, tag)
	_map_zoom(scene, tag)
	if OS.get_environment("UI_DEBUG") != "":
		print("SIZE root=", root.size, " ds=", DisplayServer.window_get_size(), " pv_margin_h=", (scene.get_viewport().get_visible_rect()))
	# --- parcelle achetable
	var pid: int = 5
	scene.call("_on_parcel_selected", parcels[pid])
	await process_frame
	await process_frame
	await process_frame
	var acquire: Button = _find_action(hud, "acquire")
	check(acquire != null, tag + "bouton Acquérir présent")
	if acquire == null:
		scene.queue_free()
		return
	for _i in 8:
		await process_frame   # laisse finir l'animation d'ouverture avant de mesurer
	var rect: Rect2 = acquire.get_global_rect()
	check(rect.size.y * (1.0 if size.x > 1100 else float(size.y) / 1080.0) >= 43.0, tag + "cible >= 44 unités à l'écran (%s)" % str(rect.size))
	var help: Control = hud.call("help_slot")
	if help != null and help.get_child_count() > 0:
		check(not help.get_global_rect().intersects(rect), tag + "l'aide ne recouvre pas Acquérir")
	var card: Control = hud.get("_card")
	check(card.get_global_rect().encloses(rect), tag + "Acquérir dans la fiche")
	# le centre du bouton reçoit bien le clic (aucun contrôle décoratif ne l'intercepte)
	var vp_scale: Transform2D = root.get_final_transform()
	var center: Vector2 = vp_scale * (rect.position + rect.size / 2.0)
	var top: Control = root.gui_get_hovered_control() if false else null
	var cash0: int = int(scene.call("_state").cash())
	_click(center)
	await process_frame
	await process_frame
	var st: GameState = scene.call("_state")
	check(st.owners.has(pid), tag + "parcelle acquise par un vrai clic")
	check(int(st.cash()) == cash0 - int(auth.current._rs.purchase_price(parcels[pid],0)), tag + "un seul débit au prix affiché")
	var n_owned: int = st.owners.size()
	_click(center)   # le bouton a disparu : un second clic ne doit rien acheter
	await process_frame
	check(scene.call("_state").owners.size() == n_owned, tag + "pas de double acquisition")
	# --- possédée : « Ouvrir la parcelle »
	await process_frame
	check(_find_action(hud, "open") != null, tag + "état possédé : Ouvrir la parcelle")
	check(_find_action(hud, "acquire") == null, tag + "état possédé : plus d'achat")
	# --- verrouillée : parcelle de rareté supérieure
	var locked_pid: int = -1
	var rs: Ruleset = root.get_node("DataRegistry").ruleset
	for k in parcels:
		var p: Dictionary = parcels[k]
		if rs.min_level_for_rarity(str(p["rarity"])) > 1 and not scene.call("_state").owners.has(int(k)):
			locked_pid = int(k)
			break
	if locked_pid >= 0:
		scene.call("_on_parcel_selected", parcels[locked_pid])
		await process_frame
		await process_frame
		var lock: Button = _find_action(hud, "locked")
		check(lock != null and lock.disabled, tag + "état verrouillé : achat désactivé")
		check(lock != null and (lock.tooltip_text.contains("iveau") or lock.tooltip_text.contains("onds") or lock.tooltip_text.contains("lafond")), tag + "cause lisible : " + (lock.tooltip_text if lock != null else ""))
	# --- production, stock et ventes, flux : vrais clics, sans jamais court-circuiter l'autorité
	auth.submit(GameCommand.make("BuildBuilding", {"parcel_id": pid, "building_id": "field_wheat"}))
	var bld: Dictionary = scene.call("_state").building_on(pid)
	auth.submit(GameCommand.make("AssignEmployee", {"employee_id": 1000000, "building_id": int(bld["id"]), "line": 0}))
	await process_frame
	scene.call("_close_parcel_view")
	await process_frame
	await _press(hud.find_child("ParcelPill",true,false))
	var properties: PropertyPanel = scene._info_panel
	check(properties != null,tag+"Mes parcelles en un geste")
	for group_key: String in [str(parcels[pid].continent), str(parcels[pid].continent) + "/" + rs.family_name(parcels[pid].family)]:
		for b: Node in properties._box.get_children():
			if b.get_meta("group", "") == group_key:
				await _press(b)
				break
	for b: Node in properties._box.get_children():
		if b.get_meta("parcel_id", -1) == pid:
			properties._scroll.ensure_control_visible(b)
			await _press(b)
			break
	scene.call("_on_nav_pressed","p:parcels")
	await process_frame
	await process_frame
	var plot_row := (scene.get("_panel") as CompaniesPanel).find_child("Plot%d" % pid, true, false)
	await _press(plot_row.find_child("Terrain", true, false) as Button)
	check(scene.get("_parcel_view_id") == pid,tag+"Parcelles ouvre la bonne exploitation")
	await process_frame
	await process_frame
	var pv: Control = scene.get("_parcel_view")
	check(pv != null, tag + "vue parcelle ouverte")
	if pv != null:
		scene.call("_open_land_project", pid, "orchard")
		var details: InfoPanel = scene.get("_info_panel")
		var selector := details.find_child("ProjectBuilding", true, false) as OptionButton
		var target := details.find_children("*","SpinBox",true,false)[0] as SpinBox
		target.value = 10
		var summary := " ".join(_texts(details))
		check(selector.get_item_metadata(selector.selected) == "orchard" and summary.contains(Money.format(11638000)),tag+"devis du verger du niveau 1 à 10")
		check(summary.contains("Foncier · " + Money.format_short(0)),tag+"devis sans refacturation du terrain")
		scene.call("_close_info")
		await process_frame
		await _press(hud._nav_buttons["p:production"])
		var tx: String = " ".join(_texts(pv))
		var stock_tab := "Stock et vente" if UiTheme.compact_mode() else "Stock et ventes"
		var phone_sheet: bool = bool(pv.call("_use_screen"))   # téléphone en paysage : fenêtre de production, « Ligne 1 » et l'état « Libre » sont deux éléments
		var wants: Array = ["Production", stock_tab, "Vue des flux", "Lancer la production"]
		wants.append_array(["Ligne 1", "Libre"] if phone_sheet else ["Ligne 1 · Libre"])
		for want: String in wants:
			check(tx.contains(want), tag + "production : « %s » affiché" % want)
		check(not tx.contains("En production"), tag + "l'affectation d'un employé ne démarre aucune production")
		check((((scene.call("_state").building_on(pid)["lines"] as Array)[0] as Dictionary)["queue"] as Array).is_empty(), tag + "file vide après l'affectation")
		# démarrer une production : modale (produit, quantité, durée en direct), clics réels
		await _press(_btn(pv, "Lancer la production"))
		var dlg: Node = _find_dialog(root)
		check(dlg != null, tag + "la modale de production s'ouvre")
		if dlg != null:
			await _press(_btn(dlg, "Légumes"))
			var oq: LineEdit = _line_edit(dlg, 0)
			check(oq != null, tag + "champ quantité de la modale")
			if oq != null:
				oq.text = "40"
				oq.text_changed.emit("40")
				tx = " ".join(_texts(dlg))
				var live: bool = tx.contains("Durée") and tx.contains("Légumes") if bool(dlg.get("_cfg_screen")) else tx.contains("Durée :") and tx.contains("+ 40 Légumes")
				check(live, tag + "durée et produit affichés en direct")
				oq.text = "abc"
				oq.text_changed.emit("abc")
				check(_btn(dlg, "Lancer la production") == null, tag + "quantité invalide : lancement bloqué")
				oq = _line_edit(dlg, 0)
				var over: String = str(int(dlg.call("_cap_time")) + 1)
				oq.text = over
				oq.text_changed.emit(over)
				check(_btn(dlg, "Lancer la production") == null, tag + "plus de 24 h : lancement bloqué")
				check(" ".join(_texts(dlg)).contains("Trop long"), tag + "plus de 24 h : explication")
				await _press(_btn(dlg, "Blé"))
				oq = _line_edit(dlg, 0)
				var e_over: String = str(int(dlg.call("_cap")) + 1)   # une unité de plus que l'énergie disponible ne le permet
				oq.text = e_over
				oq.text_changed.emit(e_over)
				check(_btn(dlg, "Lancer la production") == null, tag + "énergie insuffisante : lancement bloqué")
				check(" ".join(_texts(dlg)).contains("Énergie insuffisante"), tag + "énergie insuffisante : explication")
				oq.text = "40"
				oq.text_changed.emit("40")
			var cash_q: int = int(scene.call("_state").cash())
			await _press(_btn(dlg, "Lancer la production"))
			var q: Array = ((scene.call("_state").building_on(pid)["lines"] as Array)[0] as Dictionary)["queue"]
			check(q.size() == 1, tag + "un seul ordre lancé (%d)" % q.size())
			check(q.size() == 1 and int((q[0] as Dictionary)["left"]) <= 40 and int((q[0] as Dictionary)["recipe"]) == 0, tag + "40 blés en production")
			check(int(scene.call("_state").cash()) == cash_q, tag + "lancer une production ne coûte rien")
			await process_frame
			await process_frame
			check(_find_dialog(root) == null, tag + "la modale se ferme au lancement")
		tx = " ".join(_texts(pv))
		check(tx.contains("En production") and tx.contains("Arrêter") and tx.contains("Ligne 1" if phone_sheet else "Ligne 1 · En production"), tag + "ligne en production avec « Arrêter »")
		check(_btn(pv, "Lancer la production") == null, tag + "ligne occupée : pas de second démarrage")
		var employee_result: CommandResult = auth.submit(GameCommand.make("AssignEmployee", {"employee_id":1000000,"building_id":0}))
		check(employee_result.reason_code == "employee_producing" and not employee_result.detail.is_empty(),tag + "ordre en cours protégé")
		check(" ".join(_texts(pv)).contains("En production"),tag + "production intacte après refus")
		# intrant manquant (donnée synthétisée) : message concret, « Voir le stock » ouvre le produit puis le retour revient à la ligne
		var info: Dictionary = scene.call("_parcel_view_info", scene.call("_state"), pid)
		var inf: Dictionary = info.duplicate(true)
		var ln: Dictionary = (inf["building"]["lines"] as Array)[0]
		ln["state"] = "missing_input"
		ln["running"] = false
		ln["missing_name"] = "Blé"
		ln["missing_id"] = "wheat"
		ln["missing_qty"] = 12
		pv.call("refresh", inf)
		await process_frame
		await process_frame
		tx = " ".join(_texts(pv))
		check(tx.contains("En pause · Blé manquant") and tx.contains("Ligne 1" if phone_sheet else "Ligne 1 · En pause · Blé manquant"), tag + "intrant manquant : état")
		check(tx.contains("Blé manquant : 12"), tag + "intrant manquant : quantité")
		await _press(_btn(pv, "Voir le stock"))
		check(str(pv.get("_view")) == "sale" and str(pv.get("_prod")) == "wheat", tag + "« Voir le stock » ouvre le produit manquant")
		await _press(_btn(pv, "← Retour"))
		check(str(pv.get("_view")) == "prod", tag + "le retour retrouve la ligne")
		# --- Stock et ventes : fiche du blé
		StockRules.give(rs, auth.current.state, "wheat", 200)
		scene.call("_refresh_panels", scene.call("_state"))
		await process_frame
		await _press(_btn(pv, stock_tab))
		await _press(_btn(pv, "Blé"))
		tx = " ".join(_texts(pv))
		check(tx.contains("Marché") and tx.contains("Commerce · indisponible"), tag + "canaux : Marché autorisé, Commerce indisponible pour le blé")
		await _press(_btn(pv, "Commerce"))
		check(" ".join(_texts(pv)).contains("seul le Marché l'accepte"), tag + "raison de l'indisponibilité")
		await _press(_btn(pv, "Marché"))
		tx = " ".join(_texts(pv))
		check(tx.contains("Net estimé"), tag + "total encaissé affiché")
		var qty_edit: LineEdit = _line_edit(pv, 0)
		var unit_edit: LineEdit = _line_edit(pv, 1)
		check(qty_edit != null and unit_edit != null, tag + "champs quantité et prix")
		if qty_edit != null and unit_edit != null:
			qty_edit.text = "99999"
			qty_edit.text_changed.emit("99999")
			check(" ".join(_texts(pv)).contains("Quantité maximale"), tag + "quantité au-delà du stock refusée avec explication")
			qty_edit.text = "50"
			qty_edit.text_changed.emit("50")
			unit_edit.text = "0,655"
			unit_edit.text_changed.emit("0,655")
			check(" ".join(_texts(pv)).contains("2 décimales"), tag + "prix à 3 décimales refusé avec explication")
			unit_edit.text = "0,65"
			unit_edit.text_changed.emit("0,65")
			check(" ".join(_texts(pv)).contains("32,50" + Money.NBSP + "ducats"), tag + "50 blés à 0,65 ducat : total potentiel 32,50 ducats")
			# stabilité de la saisie pendant un tick
			qty_edit.grab_focus()
			qty_edit.caret_column = 1
			scene.call("_refresh_panels", scene.call("_state"))
			await process_frame
			await process_frame
			var fo: Control = root.gui_get_focus_owner()
			check(fo is LineEdit and (fo as LineEdit).text == "50", tag + "le champ en cours de saisie garde focus et texte après un tick")
			var stock_w: int = int(scene.call("_state").stock("wheat"))
			var cash_w: int = int(scene.call("_state").cash())
			await _press(_btn(pv, "Publier l'annonce"))
			var st2: GameState = scene.call("_state")
			check(int(st2.stock("wheat")) == stock_w - 50, tag + "le stock disponible baisse de 50")
			check(int(st2.cash()) == cash_w, tag + "la publication seule rapporte 0 $")
			check(st2.player_listing_count() == 1, tag + "une seule annonce publiée")
			tx = " ".join(_texts(pv))
			check(tx.contains("Suivi des ventes · 1 en cours") and tx.contains("Retirer l'annonce"), tag + "annonce active visible avec son action")
			check(tx.contains("Vendu 0 sur 50"), tag + "suivi : vendu / publié")
			await _press(_btn(pv, "Retirer l'annonce"))
			check(int(scene.call("_state").stock("wheat")) == stock_w, tag + "retrait : le stock est rendu")
		# --- Vue des flux : parcours et retour
		await _press(_btn(pv, "Vue des flux"))
		tx = " ".join(_texts(pv))
		check(tx.contains("Ligne de production") and tx.contains("Stock de la société") and tx.contains("Marché") and tx.contains("Commerce"), tag + "flux : les quatre étapes")
		check(tx.contains("non accepté en commerce"), tag + "flux : canal incompatible nommé par un texte")
		await _press(_btn(pv, "Légumes"))
		await _press(_btn(pv, "Stock de la société"))
		check(str(pv.get("_view")) == "sale" and str(pv.get("_prod")) == "vegetables", tag + "l'étape ouvre le stock du produit présélectionné")
		await _press(_btn(pv, "← Retour"))
		check(str(pv.get("_view")) == "flow" and str((pv.get("_flow_sel") as Dictionary)["prod"]) == "vegetables", tag + "le retour retrouve le flux et le produit")
		await _press(_btn(pv, "Ligne de production"))
		check(str(pv.get("_view")) == "prod", tag + "l'étape Ligne ouvre la production")
		scene.call("_go_back")
		await process_frame
		if UiTheme.compact_mode():
			check(not pv.get("_sheet_open"), tag + "retour Android ferme le volet de gestion")
		else:
			check(str(pv.get("_view")) == "flow", tag + "Échap : retour au flux avant de quitter la parcelle")
		check(scene.get("_parcel_view") != null, tag + "la parcelle reste ouverte")
		# --- disponibilité des canaux d'après le catalogue et les bâtiments possédés
		var rs2: Ruleset = root.get_node("DataRegistry").ruleset
		var sv: Dictionary = scene.call("_product_sale_info", rs2, scene.call("_state"), "vegetables")
		var chv: Dictionary = (sv["channels"] as Array)[1]
		check(not bool(chv["ok"]) and bool(chv["compatible"]) and str(chv["reason"]).contains("Aucun bâtiment compatible possédé"), tag + "légumes : commerce compatible mais aucun supermarché possédé")
		var sw: Dictionary = scene.call("_product_sale_info", rs2, scene.call("_state"), "wheat")
		check(not bool(((sw["channels"] as Array)[1] as Dictionary)["compatible"]), tag + "blé : aucun commerce ne l'accepte")
		check(bool(((sw["channels"] as Array)[0] as Dictionary)["ok"]), tag + "blé : Marché disponible")
		var cash_end: int = int(scene.call("_state").cash())
		check(cash_end > 0, tag + "sanity")
	scene.call("_close_parcel_view")
	await process_frame
	# --- retour : Échap / retour ferme la fiche sans commande
	var cash1: int = int(scene.call("_state").cash())
	scene.call("_go_back")
	await process_frame
	check(int(scene.call("_state").cash()) == cash1, tag + "retour sans commande économique")
	auth.submit(GameCommand.make("RemoveOrder", {"parcel_id":pid,"line":0,"index":0}))
	await _run_training_and_search(scene, tag, auth)
	scene.queue_free()
	await process_frame


## Formation (fiche « Former », prix débité une fois) et recherche du HUD (groupes, modale, Échap, dernière requête seule).
func _run_training_and_search(scene: Node, tag: String, auth: Node) -> void:
	var rs: Ruleset = root.get_node("DataRegistry").ruleset
	# --- formation
	scene.call("_open_employees")
	await process_frame
	await process_frame
	var ep: Control = scene.get("_emp_panel")
	check(ep != null, tag + "panneau employés ouvert")
	if ep != null:
		var st: GameState = scene.call("_state")
		var e: Dictionary = st.employee(1000000)
		var skill_before: Dictionary = (e["skills"] as Dictionary).duplicate()
		var bt: Button = _btn(ep, "Former")
		check(bt != null, tag + "bouton « Former » sur la fiche de l'employé")
		if bt != null:
			await _press(bt)
			var ts: Node = scene._panel.find_child("TrainingSheet", true, false)
			check(ts != null, tag + "la fiche de formation s'ouvre")
			if ts != null:
				var tx: String = " ".join(_texts(ts))
				check(tx.contains("→") and tx.contains("Coût") and tx.contains("Durée") and tx.contains("fin prévue"), tag + "progression, coût, durée et fin prévue annoncés avant validation")
				var cash0: int = int(st.cash())
				var cost: int = EmployeeRules.training_cost_cents(rs, e)
				await _press(_btn(ts, "Lancer la formation"))
				var emp_id: int = 1000000
				var again: CommandResult = auth.submit(GameCommand.make("TrainEmployee", {"employee_id": emp_id, "skill": "agriculture"}))   # double clic : refusé
				check(not again.accepted and again.reason_code == "already_training", tag + "second lancement refusé (already_training)")
				var st2: GameState = scene.call("_state")
				var e2: Dictionary = st2.employee(1000000)
				check(not (e2["training"] as Dictionary).is_empty(), tag + "formation lancée")
				check(int(st2.cash()) == cash0 - cost, tag + "prix débité une seule fois (%d → %d, prix %d)" % [cash0, int(st2.cash()), cost])
				var changed: int = 0
				for f in skill_before:
					if int((e2["skills"] as Dictionary)[f]) != int(skill_before[f]):
						changed += 1
				check(changed == 0, tag + "aucune compétence ne bouge avant la fin")
				tx = " ".join(_texts(ep))
				check(tx.contains("En formation"), tag + "la carte affiche « En formation · fin prévue »")
				var vend: Button = ep.find_child("Train_1000000", true, false) as Button
				check(vend != null and vend.disabled, tag + "« Former » désactivé pendant la formation")
	# --- recherche
	var sb: Node = scene.get("_search")
	check(sb != null, tag + "barre de recherche présente")
	if sb != null:
		scene.call("_close_all_screens")
		await process_frame
		await _press(sb.get("_glass"))
		sb.call("set_text", "a")
		await process_frame
		check(str(sb.call("state")) == "short", tag + "moins de 2 caractères : invite à continuer")
		sb.call("set_text", "agri")
		sb.call("run_now")
		await process_frame
		await process_frame
		check(str(sb.call("state")) == "results", tag + "« agri » donne des résultats")
		var par: Array = sb.call("group_items", "parcels")
		check(par.size() > 0, tag + "groupe Types de parcelles non vide")
		sb.call("open_modal", "parcels")
		await process_frame
		check(bool(sb.call("is_modal_open")), tag + "la modale s'ouvre")
		check(int((sb.call("modal") as Object).get("_total")) == par.size() if (sb.call("modal") as Object).get("_total") != null else true, tag + "la modale contient tous les résultats")
		scene.call("_go_back")
		await process_frame
		check(not bool(sb.call("is_modal_open")), tag + "Échap/retour ferme d'abord la modale")
		# casse et accents ignorés
		sb.call("set_text", "AGRÍ")
		sb.call("run_now")
		await process_frame
		check((sb.call("group_items", "parcels") as Array).size() == par.size(), tag + "casse et accents ignorés")
		# frappe rapide puis Échap : aucun résultat tardif
		sb.call("set_text", "xyzzy")
		sb.call("set_text", "")
		await process_frame
		check(str(sb.call("state")) != "results", tag + "frappe rapide puis effacement : pas de résultat périmé")
		sb.call("close_all")
		await process_frame


func _boot(size: Vector2i) -> Node:
	root.size = size
	await process_frame
	if root.size != size:
		root.size = size
		await process_frame
	root.get_node("Authority").set("online_default", false)   # ces outils jouent en solo (le jeu, lui, démarre en ligne)
	var scene: Node = load("res://main.tscn").instantiate()
	root.add_child(scene)
	var waited: int = 0
	await process_frame
	while not bool(scene.get("is_ready")) and waited < 900:
		await process_frame
		waited += 1
	return scene


func _select_market_category(panel: MarketPanel, category: String) -> void:
	for i in panel._category.item_count:
		if panel._category.get_item_metadata(i) == category:
			panel._category.select(i)
			panel._category.item_selected.emit(i)
			await _frames(2)
			return
	check(false,"Catégorie introuvable · " + category)


func _run_recruitment(size: Vector2i) -> void:
	var scene := await _boot(size)
	var auth := root.get_node("Authority")
	auth.submit(GameCommand.make("ResetGame"))
	auth.submit(GameCommand.make("FoundSociety", {"name": "Bureau Test", "family": "agriculture"}))
	await _frames(2)
	var tag := "[%dx%d recrutement] " % [size.x, size.y]
	await _press(scene._hud._nav_buttons.market)
	var panel: MarketPanel = scene._market_panel
	check(is_instance_valid(panel), tag + "ouverture du marché")
	if is_instance_valid(panel):
		await _press(panel._tab_employees)
		await _select_market_category(panel,"manager")
		check(panel.filter == "manager", tag + "filtre Managers")
		var managers := 0
		for item: Dictionary in panel._sorted(panel._source()):
			if item.seller == "Bureau de recrutement":
				check(int(item.manager_level) > 0 and item.train_level == 1, tag + "manager identifié et débutant")
				managers += 1
		check(managers == 2, tag + "deux managers du Bureau")
		await _press(_btn(panel._left,"Détails ›"))
		check(is_instance_valid(panel._dialog) and panel._dialog._go.disabled and panel._dialog._go.text.contains("niv. %d" % root.get_node("DataRegistry").ruleset.manager_min_level()), tag + "niveau de société requis sur la fiche")
		scene._go_back()
		await _frames(2)
		await _select_market_category(panel,"extraction")
		check(panel.filter == "extraction", tag + "filtre par métier")
		var st: GameState = scene._state()
		var worker: Dictionary = {}
		for offer: Dictionary in st.listings:
			if offer.id <= -2 and offer.employee.role == "worker" and offer.employee.spec == "extraction":
				worker = offer
				break
		var buy: Button
		for card in panel._left.get_children():
			var content := _texts(card)
			if not worker.is_empty() and worker.employee.name in content:
				check("Extraction" in content and ("Rang %s · Niv. 1" % worker.employee.rarity) in content, tag + "métier, rang et formation de la recrue")
				buy = _btn(card, "Recruter")
				break
		var balance := st.cash()
		var count := st.employees.size()
		await _press(buy)
		if is_instance_valid(panel._dialog):
			await _press(panel._dialog._go)
		st = scene._state()
		check(not worker.is_empty() and st.listing(worker.id).is_empty() and st.employees.size() == count + 1 and st.cash() == balance - int(worker.unit_cents), tag + "embauche depuis la fiche")
	scene.queue_free()
	await process_frame


func _gs() -> Node:
	return root.get_node("GameSettings")


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


## Tutoriel pas à pas : bienvenue, carte d'instruction, halo + verrou sur la cible, avance sur l'action réelle, quitter.
func _tutorial_target(guide: TutorialGuide, key: String, tag: String) -> void:
	for i in 45:
		if guide.target_name() == key:
			break
		await process_frame
	check(guide.target_name() == key, tag+"cible attendue "+key+", obtenue "+guide.target_name())
	if guide.target_name() == key:
		_click(root.get_final_transform() * (guide._target.rect as Rect2).get_center())
	await _frames(15)


func _run_tutorial(size: Vector2i) -> void:
	var tag: String = "[%dx%d tuto] " % [size.x, size.y]
	var scene: Node = await _boot(size)
	var auth: Node = root.get_node("Authority")
	auth.submit(GameCommand.make("ResetGame"))
	await _frames(2)
	auth.submit(GameCommand.make("FoundSociety", {"name": "Test", "family": "agriculture"}))
	await _frames(4)
	var guide: TutorialGuide = scene.get("_guide")
	check(guide != null, tag + "guide présent")
	check(guide.is_welcome_open(), tag + "écran de bienvenue à la fondation")
	check(int(_gs().get_value("tutorial_step")) == 0, tag + "tutoriel à l'étape 1")
	await _press(_btn(guide, "Commencer le tutoriel"))
	await _frames(4)
	check(not guide.is_welcome_open() and guide.card() != null, tag + "la carte d'étape remplace la bienvenue")
	var tx: String = " ".join(_texts(guide.card()))
	check(tx.contains("étape 1 / 15") and tx.contains("Découvre la carte"), tag + "étape 1 / 15 affichée : " + tx.left(60))
	check(not guide.is_locked_now(), tag + "étape manuelle : rien n'est verrouillé")
	await _press(_btn(guide, "OK"))
	await _frames(12)
	check(int(_gs().get_value("tutorial_step")) == 1, tag + "OK passe à l'étape 2")
	check(guide.has_target() and guide.target_name() == "hud_profile", tag + "étape profil : cible = niveau du joueur (%s)" % guide.target_name())
	check(guide.is_locked_now(), tag + "étape profil : écran verrouillé")
	# une zone verrouillée ne réagit pas : « Marché » du menu du bas
	var nav_market: Control = null
	var hud: Control = scene.get("_hud")
	nav_market = (hud.get("_nav_buttons") as Dictionary)["market"]
	var mr: Rect2 = nav_market.get_global_rect()
	_click(root.get_final_transform() * mr.get_center())
	await _frames(4)
	check(scene.get("_market_panel") == null or not is_instance_valid(scene.get("_market_panel")), tag + "clic hors cible : bloqué")
	# la carte d'instruction ne recouvre pas la cible
	var cr: Rect2 = guide.card().get_global_rect()
	check(not cr.intersects(guide._target["rect"]), tag + "la carte ne cache pas la cible")
	# clic sur la cible : l'action se fait et l'étape avance
	var tr: Rect2 = guide._target["rect"]
	_click(root.get_final_transform() * tr.get_center())
	await _frames(12)
	check(int(_gs().get_value("tutorial_step")) >= 2, tag + "toucher la cible fait avancer le tutoriel")
	scene.call("_go_back")
	await _frames(4)
	# étape « Choisis une parcelle » : aucune cible, aucun verrou
	check(not guide.is_locked_now(), tag + "choix de parcelle : pas de verrou")
	var parcels: Dictionary = scene.get("_parcels_by_id")
	scene.call("_on_parcel_selected", parcels[5])
	await _frames(14)
	check(int(_gs().get_value("tutorial_step")) == 3, tag + "sélectionner une parcelle avance à « Ton entreprise »")
	check(guide.target_name() == "action_acquire" and guide.is_locked_now(), tag + "cible = bouton Acquérir, verrouillé (%s)" % guide.target_name())
	var cash0: int = int(scene.call("_state").cash())
	var ar: Rect2 = guide._target["rect"]
	_click(root.get_final_transform() * ar.get_center())
	await _frames(14)
	check(int(scene.call("_state").owned_count()) == 1 and int(scene.call("_state").cash()) < cash0, tag + "vrai clic sur Acquérir : parcelle achetée")
	check(int(_gs().get_value("tutorial_step")) >= 4, tag + "avance à « Construis »")
	# Reprendre aux étapes économiques avec le stock déjà livré par une activité.
	scene._close_all_screens()
	var st: GameState = auth.current.state
	var first_plot: int = st.owners.keys()[0]
	check(auth.submit(GameCommand.make("BuildBuilding", {"parcel_id":first_plot,"building_id":"field_wheat"})).accepted,tag+"construction éligible au cadeau")
	StockRules.deposit(st, st.company_id(), "wheat", 7)
	_gs().set_value("tutorial_step", 5)
	scene._refresh_tutorial(st)
	await _frames(16)
	await _tutorial_target(guide,"nav_market",tag)
	check(is_instance_valid(scene._market_panel) and scene._market_panel.mode == "buy" and int(_gs().get_value("tutorial_step")) == 6,tag+"le Marché ouvre l’étape de l’employé offert")
	await _tutorial_target(guide,"panel_close",tag)
	for fallback: String in ["parcel_preview_close","nav_map"]:
		# En mode headless, 15 images peuvent précéder le prochain calcul de la cible.
		await create_timer(TutorialGuide.RESOLVE_EVERY).timeout
		if guide.target_name() == fallback:
			await _tutorial_target(guide,fallback,tag)
	await _tutorial_target(guide,"gift_shortcut",tag)
	await _tutorial_target(guide,"claim_mission",tag)
	check(st.employees.size() == 2 and int(_gs().get_value("tutorial_step")) == 7,tag+"employé offert recruté depuis le tutoriel")
	if is_instance_valid(scene._reward_view):
		scene._reward_view.queue_free()
		scene._reward_view = null
	scene._close_all_screens()
	_gs().set_value("tutorial_step", 10)
	scene._refresh_tutorial(st)
	await _frames(16)
	await _tutorial_target(guide,"nav_stocks",tag)
	check(is_instance_valid(scene._stocks) and int(_gs().get_value("tutorial_step")) == 11,tag+"Stocks ouvre l’étape de vente")
	scene._close_all_screens()
	await _frames(16)
	await _tutorial_target(guide,"nav_market",tag)
	await _tutorial_target(guide,"market_sell",tag)
	await _tutorial_target(guide,"sell_product",tag)
	await _tutorial_target(guide,"price_ok",tag)
	check(st.player_listing_count() == 1 and int(_gs().get_value("tutorial_step")) >= 12,tag+"annonce publiée à travers les cibles guidées")
	scene._close_all_screens()
	await _frames(4)
	# « Quitter le tutoriel »
	await _press(_btn(guide, "Quitter le tutoriel"))
	await _frames(4)
	check(not bool(_gs().get_value("show_tutorial")) and guide.card() == null and not guide.is_locked_now(), tag + "quitter : carte et verrou retirés")
	scene.queue_free()
	await process_frame
	# « Passer le tutoriel » depuis la bienvenue
	_gs().set_value("show_tutorial", true)
	_gs().set_value("tutorial_step", 0)
	var scene2: Node = await _boot(size)
	var auth2: Node = root.get_node("Authority")
	auth2.submit(GameCommand.make("ResetGame"))
	await _frames(2)
	auth2.submit(GameCommand.make("FoundSociety", {"name": "Test", "family": "agriculture"}))
	await _frames(4)
	var g2: TutorialGuide = scene2.get("_guide")
	check(g2.is_welcome_open(), tag + "bienvenue (2e partie)")
	await _press(_btn(g2, "Passer le tutoriel"))
	await _frames(4)
	check(not bool(_gs().get_value("show_tutorial")) and g2.card() == null, tag + "passer le tutoriel : aucune carte")
	scene2.queue_free()
	await process_frame
