class_name Hud
extends Control
## Interface de jeu façon jeu mobile : la carte occupe tout l'écran, avec par-dessus
## une barre du haut (profil, ressources, actions), une barre du bas (productions, navigation, ventes)
## et la fiche de la parcelle touchée. Aucun état de jeu ici : le HUD
## affiche ce qu'on lui donne et émet des signaux. Les deux barres suivent la maquette EW-069 (UiNight).

signal nav_pressed(id: String)
signal back_pressed()
signal action_pressed(kind: String, parcel_id: int)
signal modal_choice(id: String)
signal card_changed()
signal status_bar_changed()
signal servers_pressed()
signal energy_pressed()
signal properties_pressed()
signal activity_pressed(sales: bool)   # zones « Productions » et « Ventes » de la barre du bas
signal _nav_changed()                   # onglets remplacés ou déplacés
signal parcel_filter_changed(hidden: Dictionary)   # états de parcelles masqués (« owned », « buyable », « auction », « locked »)

const NAV: Array = [
	["map", "Monde", UiIcon.Kind.GLOBE, "#3d9bff"],
	["companies", "Parcelles", UiIcon.Kind.PIN, "#3d9bff"],
	["stocks", "Stocks", UiIcon.Kind.STOCK, "#e5c785"],
	["market", "Marché", UiIcon.Kind.SHOP, "#4cd137"],
	["finance", "Finance", UiIcon.Kind.CHART, "#a55eea"],
	["ranking", "Social", UiIcon.Kind.TROPHY, "#ffd32a"],
]

var _unread_badge: Label
var _level_label: Label
var _avatar_slot: Control
var _name_label: Label
var _avatar_key: String = ""
var _xp_ring: NightMedallion
var _money_label: Label
var _energy_label: Label
var _energy_cap: Label
var _search_slot: Control
var _parcels_label: Label
var _modal_layer := CanvasLayer.new()
var _modal: NightDialog
var _tokens_label: Label
var _cash: Variant = null              # solde affiché, en centimes ; null : pas encore de société
var _tokens := 0
var _back_button: Button
var _card := PlotSheet.new()
var _toast: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _conn: PanelContainer = null     # bandeau de connexion (monde en ligne) : « Reconnexion… », actions en attente
var _conn_label: Label = null
var _shop_tab: Button = null         # onglet « Boutique », coin inférieur droit
var _nav_row: HBoxContainer
var _nav_buttons: Dictionary = {}
var _nav_items: Array = []
var _nav_shape := Vector2.ZERO
var _nav_width := -1.0
var _docks: Array[ActivityDock] = []   # productions à gauche, ventes à droite
var _docks_fit := true                 # faux en portrait : les six onglets prennent toute la largeur
var _base_nav := "map"
var _active_nav := ""                 # onglet d'une fenêtre ouverte ; vide : celui de l'écran
var _nav_unit := 1.0                  # unités du canevas par pixel de la maquette, dans la barre du bas
var _nav_badges: Dictionary = {}
var _company_idle := false
var _server_chip: Button
var _server_name := "Serveur 1"


func _ready() -> void:
	add_to_group("world_navigation")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top_bar()
	_build_nav()
	_build_back()
	_build_server_chip()
	_build_parcel_filter()
	add_child(_card)
	_card.chosen.connect(func(action: String) -> void:
		if action == "stay":
			hide_card()
		else:
			action_pressed.emit(action, _card.plot))
	_card.closed.connect(card_changed.emit)
	_card.visibility_changed.connect(_fit_map_filter)
	_build_toast()
	_build_connection_banner()
	_build_shop_tab()
	_parcel_filter.shop = _shop_tab
	resized.connect(_fit_map_filter, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_fit_parcel_safe_area)
	_fit_parcel_safe_area()


# --- API ---------------------------------------------------------------------

func set_level(level: int, xp_ratio: float = 0.0) -> void:
	_level_label.text = "Niveau %d" % level
	_xp_ring.show_ring(xp_ratio, UiNight.GOLD)


## Pseudo et avatar (numéro 1 à 100 de la fiche du compte, 0 = initiale) ; sans effet si rien n'a changé.
func set_identity(pseudo: String, avatar: int = 0) -> void:
	var key: String = pseudo + "\u0001" + str(avatar)
	if key == _avatar_key:
		return
	_avatar_key = key
	_name_label.text = pseudo if pseudo != "" else "Joueur"
	var tex: Texture2D = AvatarAtlas.texture(avatar)
	for c in _avatar_slot.get_children():
		if c != _xp_ring:
			_avatar_slot.remove_child(c)
			c.queue_free()
	if tex != null:
		var face := TextureRect.new()
		face.texture = tex
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_SCALE
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://empire/ui/rank_banners/avatar_rond.gdshader")
		face.material = mat
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_avatar_slot.add_child(face)
	else:
		var ini := UiNight.label(_name_label.text.strip_edges().left(1).to_upper(), 20.0, UiNight.TEXT, UiNight.SEMI)
		ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_avatar_slot.add_child(ini)
	_fit_status_bar()


## Énergie commune du joueur : « solde/plafond » dans la barre du haut.
func set_energy_text(text: String) -> void:
	var parts := text.trim_prefix("Énergie ").split("/")
	_energy_label.text = parts[0]
	_energy_cap.text = " / " + parts[1] if parts.size() > 1 else ""
	_energy_cap.visible = not _energy_cap.text.is_empty()
	(_top_bar.find_child("EnergyPill", true, false) as Button).tooltip_text = text


## Emplacement du bouton de recherche indépendant.
func search_slot() -> Control:
	return _search_slot


## Solde en centimes : entier sur PC, sans les centimes sur téléphone (le montant exact reste dans l'infobulle et la Finance).
func set_money(cents: int) -> void:
	_cash = cents
	(_top_bar.find_child("DucatBalance", true, false) as Button).tooltip_text = "%s ducats · Finance" % Money.amount(cents)
	_money_label.text = _money_text(false)


func set_no_money() -> void:
	_cash = null
	_money_label.text = "—"


func _money_text(short: bool) -> String:
	if _cash == null:
		return "—"
	if not UiTheme.narrow_layout():
		return Money.amount(_cash)
	return UiNight.short_number(_cash / 100) if short else Money.grouped(_cash / 100)


## Lignes en cours et libres (ActivityFeed.all), productions puis ventes.
func set_activity(made: Array, sold: Array) -> void:
	_docks[0].set_rows(made)
	_docks[1].set_rows(sold)


## Zone de la barre du bas, pour y ancrer sa petite fenêtre.
func activity_dock(sales: bool) -> ActivityDock:
	return _docks[1 if sales else 0]


func set_parcels_text(text: String) -> void:
	_parcels_label.text = text


func set_empire_tokens(count: int) -> void:
	_tokens = count
	_tokens_label.text = Money.grouped(count)


func set_back_visible(visible_flag: bool) -> void:
	_back_button.visible = visible_flag
	_place_server_chip()


## Nom du monde joué, sur le bouton qui ouvre le choix du serveur.
func set_server(title: String) -> void:
	_server_name = title
	_place_server_chip()


## Monde en ligne : état de la connexion et nombre d'actions envoyées sans réponse définitive. Rien d'affiché si tout va bien.
func set_connection(status: String, pending: int) -> void:
	if _conn == null:
		return
	var text: String = ""
	var warn: bool = false
	if status == "reconnecting" or status == "offline":
		text = "Reconnexion au monde…" if status == "reconnecting" else "Hors ligne"
		warn = true
		if pending > 0:
			text += " · %d action%s en attente" % [pending, "s" if pending > 1 else ""]
	elif pending > 0:
		text = "Envoi en cours…" if pending == 1 else "%d actions en cours…" % pending
	_conn.visible = text != ""
	_conn_label.text = text
	_conn_label.add_theme_color_override("font_color", UiTheme.A_WARN if warn else UiTheme.A_SOFT)


func toast(text: String) -> void:
	_toast_label.text = text
	_toast.reset_size()
	_place_toast()
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)


## Sous le filtre sur la carte ; quand une fenêtre est ouverte, sur la barre du haut (PC) ou en bas (téléphone).
func _place_toast() -> void:
	var covered := get_tree().get_nodes_in_group(&"modal_backdrops").any(func(dim: Node) -> bool: return (dim as Control).is_visible_in_tree())
	var top := UiTheme.safe_rect(get_viewport_rect().size).position.y + UiTheme.sp(6)
	if covered and UiTheme.phone_layout():   # la fenêtre occupe tout l'écran : en bas, ses onglets restent visibles
		top = UiTheme.safe_rect(get_viewport_rect().size).end.y - _toast.size.y - UiTheme.sp(8)
	elif not covered:
		top = (_parcel_filter.button_bottom() if _parcel_filter.visible else status_bottom() + UiTheme.fs(60, 44)) + UiTheme.fs(10, 6)
	_toast.position = Vector2(roundf((get_viewport_rect().size.x - _toast.size.x) * 0.5), top)


func hide_card() -> void:
	if _card.visible:
		_card.close()


func is_card_open() -> bool:
	return _card.visible


## Fiche d'une parcelle ; `right` : à droite de l'écran, sinon à gauche. Blocs : voir PlotSheet.
func show_parcel(id: int, title: String, blocks: Array, right: bool) -> void:
	_card.open(id, title, blocks, right)
	card_changed.emit()


## Sur un écran très court, le bouton du serveur partage la rangée du
## tchat. Ouvrir la fiche du côté libre pour que « À toi » reste lisible.
func card_divider() -> float:
	var middle := get_viewport_rect().size.x * 0.5
	if UiTheme.compact_mode() and _back_button.visible and _parcel_filter.visible:
		var chip := _server_chip.get_global_rect()
		if chip.position.x > _back_button.global_position.x:
			return (chip.end.x + _parcel_filter._button.global_position.x) * 0.5
	return middle


## Fiche déjà ouverte sur cette parcelle : elle reste du même côté pendant une mise à jour.
func card_side(id: int, right: bool) -> bool:
	return _card.on_right if _card.visible and _card.plot == id else right


func _process(_delta: float) -> void:
	if _card.visible:
		# La fiche évite le tchat et les deux boutons de carte. On mesure le
		# sélecteur au centre avant de le décaler pour éviter une oscillation.
		var left := ChatDock.left_limit(self) - global_position.x
		if _back_button.visible:
			left = maxf(left, _server_chip.get_rect().end.x + UiTheme.sp(6))
		var header := (get_viewport_rect().size.x + _parcel_filter._continent_row.size.x) * 0.5
		var space := size
		var bottom := nav_top()
		if _back_button.visible and not _card.on_right:
			var mini := WorldMapView.mini_rect(get_viewport_rect().size, bottom)
			if UiTheme.compact_mode():
				left = maxf(left, mini.end.x - global_position.x + UiTheme.sp(6))
			else:
				bottom = mini.position.y
		if _card.on_right and _parcel_filter.visible:
			space.x = minf(space.x, _parcel_filter._button.global_position.x - global_position.x)
		_card.fit(space, top_inset() - global_position.y, bottom - global_position.y, header - global_position.x, left)
		_fit_map_filter()
	if _toast.visible:
		_place_toast()


## Petite fenêtre d'annonce : choices = [[id, texte], …], le dernier en doré. Une ligne « libellé : valeur » devient un fait.
func show_modal(title: String, text: String, choices: Array) -> void:
	hide_modal()
	_modal = NightDialog.new(title, "", 440.0, func(view: NightDialog) -> void:
		var facts := NightKit.Facts.new(view.k)
		for line: String in text.split("\n", false):
			if " : " in line:
				facts.add(line.get_slice(" : ", 0), line.get_slice(" : ", 1), UiNight.GOLD_LIGHT)
			else:
				view.body.add_child(NightKit.paragraph(line, NightKit.px(16.0, 14.0) * view.k, UiNight.TEXT))
		if facts.get_child_count() > 0:
			view.body.add_child(facts)
		else:
			facts.free()
		for choice: Array in choices:
			var id := str(choice[0])
			var made := view.add_action(str(choice[1]), "gold" if choice == choices.back() else "neutral", func() -> void:
				hide_modal()
				modal_choice.emit(id))
			if id == "close":
				made.set_meta("tut", "modal_close"))
	_modal.dismissed.connect(hide_modal)
	_modal_layer.add_child(_modal)


func hide_modal() -> void:
	if _modal != null:
		_modal.queue_free()
		_modal = null


# --- Construction ------------------------------------------------------------

func _build_profile() -> Button:
	var portrait := HBoxContainer.new()
	_avatar_slot = Control.new()
	_avatar_slot.name = "Avatar"
	_avatar_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.add_child(_avatar_slot)
	_xp_ring = NightMedallion.make(44.0, 3.0, 1.0)
	_xp_ring.show_ring(0.0, UiNight.GOLD)
	_avatar_slot.add_child(_xp_ring)
	var identity := VBoxContainer.new()
	identity.name = "Identity"
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.add_theme_constant_override("separation", 0)
	portrait.add_child(identity)
	_name_label = UiNight.label("Joueur", 16.0, UiNight.TEXT, UiNight.SEMI)
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	identity.add_child(_name_label)
	_level_label = UiNight.label("Niveau 1", 13.0, UiNight.SOFT)
	identity.add_child(_level_label)
	return _bar_button("PlayerPill", "Profil du joueur", "hud_profile", portrait, nav_pressed.emit.bind("profile"))


func _build_top_bar() -> void:
	_top_bar = HBoxContainer.new()
	_top_bar.name = "StatusBar"
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_bar)
	_top_bar.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_top_bar.add_child(_build_profile())
	_search_slot = Control.new()
	_search_slot.name = "SearchSlot"
	_search_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_search_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_top_bar.add_child(_search_slot)
	var strip := PanelContainer.new()
	strip.name = "ResourceStrip"
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_top_bar.add_child(strip)
	_top_resources = HBoxContainer.new()
	_top_resources.alignment = BoxContainer.ALIGNMENT_END
	_top_resources.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(_top_resources)
	_energy_label = UiNight.label("—", 17.0, UiNight.TEXT, UiNight.SEMI)
	_energy_label.name = "EnergyLabel"
	_energy_cap = UiNight.label("", 14.0, UiNight.SOFT)
	_energy_cap.name = "EnergyCap"
	_parcels_label = UiNight.label("0", 17.0, UiNight.TEXT, UiNight.SEMI)
	_money_label = UiNight.label("—", 17.0, UiNight.TEXT, UiNight.SEMI)
	_tokens_label = UiNight.label("0", 17.0, UiNight.TEXT, UiNight.SEMI)
	var charge := HBoxContainer.new()
	charge.add_theme_constant_override("separation", 0)
	charge.add_child(_energy_label)
	charge.add_child(_energy_cap)
	_top_resources.add_child(_bar_button("EnergyPill", "Énergie", "hud_energy", _counter(UiNight.icon("bolt", 22.0, UiNight.GOLD_LIGHT), charge), energy_pressed.emit))
	_top_resources.add_child(_bar_button("ParcelPill", "Mes parcelles", "hud_parcels", _counter(UiNight.icon("pin", 22.0, UiNight.GOLD_LIGHT), _parcels_label), properties_pressed.emit))
	_top_resources.add_child(_bar_button("DucatBalance", "Ducats · Finance", "hud_cash", _counter(_coin(ScreenModal.DUCAT), _money_label), nav_pressed.emit.bind("finance")))
	var premium := _counter(_coin(ScreenModal.TOKEN), _tokens_label)
	var more := PanelContainer.new()
	more.name = "More"
	more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	more.add_child(UiNight.icon("plus", 13.0, UiNight.GOLD))
	premium.add_child(more)
	_top_resources.add_child(_bar_button("EmpireTokens", "Jetons d’Empire · Boutique", "hud_tokens", premium, nav_pressed.emit.bind("shop")))
	var line := ColorRect.new()
	line.name = "Divider"
	line.color = Color(1, 1, 1, 0.1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_top_resources.add_child(line)
	for entry: Array in [["NotificationsButton", "bell", "Notifications", "notifications"], ["Settings", "gear", "Paramètres", "settings"]]:
		var button := UiNight.round_button(entry[1], entry[2], 44.0, 22.0)
		button.name = entry[0]
		button.pressed.connect(nav_pressed.emit.bind(entry[3]))
		_top_resources.add_child(button)
	_unread_badge = UiNight.label("", 12.0, Color.WHITE, UiNight.SEMI)
	_unread_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_unread_badge.hide()
	_bell().add_child(_unread_badge)
	_bell().resized.connect(_fit_unread_badge)
	_top_bar.item_rect_changed.connect(status_bar_changed.emit)
	resized.connect(_fit_status_bar)
	_fit_status_bar()


func _bell() -> Button:
	return _top_bar.find_child("NotificationsButton", true, false) as Button


## Unités du canevas par pixel de la maquette, dans la barre du haut.
func _top_unit() -> float:
	return (status_bottom() - global_position.y) / (50.5 if UiTheme.narrow_layout() else 61.5)


## Place la barre et règle ses tailles ; si tout ne tient pas (longs soldes, petit écran), elle se resserre par étapes.
func _fit_status_bar() -> void:
	if not is_inside_tree() or _top_bar == null:
		return
	var small := UiTheme.narrow_layout()
	var u := _top_unit()
	var full := get_viewport_rect().size
	var safe := UiTheme.safe_rect(full)
	var tall := status_bottom() - global_position.y
	var row := UiTheme.row_area(full, safe, safe.position.y, safe.position.y + tall)
	var margin := roundf((10.0 if small else 24.0) * u)   # entière : les blocs tombent juste
	_top_bar.offset_left = margin + row.position.x - safe.position.x
	_top_bar.offset_right = -margin + row.end.x - safe.end.x
	_top_bar.offset_top = 0
	_top_bar.offset_bottom = tall
	var room := row.size.x - margin * 2.0
	for step in 6 if small else 5:
		_dress_top_bar(u, small, step)
		if _top_bar.get_combined_minimum_size().x <= room:
			break
	_top_bar.size = Vector2(room, tall)   # une étape trop large a pu l'étirer
	_fit_unread_badge()
	status_bar_changed.emit()   # la hauteur suit la fenêtre, même quand le canevas ne change pas
	queue_redraw()


## `step` : 0, tailles de la maquette ; ensuite chaque étape resserre la barre. Les cibles gardent 44 pixels sur téléphone.
func _dress_top_bar(u: float, small: bool, step: int) -> void:
	var ink: float = ([15.0, 14.0, 13.0, 12.0, 12.0, 12.0] if small else [17.0, 17.0, 16.0, 15.0, 14.0])[step] * u
	var pad: float = ([7.0, 4.0, 3.0, 2.0, 1.0, 0.0] if small else [12.0, 10.0, 8.0, 6.0, 4.0])[step] * u
	var least := ceilf(maxf(44.0 * u, UiTheme.tap() if small else 0))
	_top_bar.add_theme_constant_override("separation", roundi((2.0 if small else 8.0) * u))
	_top_resources.add_theme_constant_override("separation", 0 if small else roundi(4.0 * u))
	# Portrait et anneau d'expérience, pseudo, niveau.
	var side := (40.0 if small else 44.0) * u
	_avatar_slot.custom_minimum_size = Vector2.ONE * side
	_xp_ring.resize(side, (2.5 if small else 3.0) * u, u)
	_xp_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for face: Control in _avatar_slot.get_children():
		if face == _xp_ring:
			continue
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, roundi((4.5 if small else 5.0) * u))
		if face is Label:
			face.add_theme_font_size_override("font_size", roundi(side * 0.45))
	UiNight.dress_label(_name_label, (13.0 if small else 16.0) * u, UiNight.TEXT, UiNight.SEMI)
	UiNight.dress_label(_level_label, (12.0 if small else 13.0) * u, UiNight.SOFT, UiNight.POPPINS)
	var most: float = ([96.0, 84.0, 70.0, 56.0, 0.0, 0.0] if small else [170.0, 150.0, 130.0, 110.0, 90.0])[step] * u
	_name_label.custom_minimum_size.x = minf(ceilf(_text_width(_name_label)) + 2.0, most)
	var identity := _name_label.get_parent() as Control
	identity.visible = most > 0.0
	identity.add_theme_constant_override("separation", roundi(-2.0 * u))
	(identity.get_parent() as HBoxContainer).add_theme_constant_override("separation", roundi((8.0 if small else 12.0) * u))
	_fit_bar_button(_top_bar.get_node("PlayerPill"), 0.0, (4.0 if small else 12.0) * u, least if small else 52.0 * u, 26.0 * u, u)
	_search_slot.custom_minimum_size = Vector2.ONE * least if UiTheme.compact_mode() else Vector2(([300.0, 240.0, 190.0, 150.0, 130.0][step]) * u, (42.0 if not small else 40.0) * u)
	# Compteurs. En dernier recours, les grands nombres sont abrégés sur téléphone.
	_money_label.text = _money_text(step == 5)
	_tokens_label.text = UiNight.short_number(_tokens) if step == 5 else Money.grouped(_tokens)
	for label: Label in [_energy_label, _parcels_label, _money_label, _tokens_label]:
		UiNight.dress_label(label, ink, UiNight.TEXT, UiNight.SEMI)
	UiNight.dress_label(_energy_cap, (12.0 if small else 14.0) * u, UiNight.SOFT, UiNight.POPPINS)
	_energy_cap.visible = not _energy_cap.text.is_empty() and step < (3 if small else 5)
	for id: String in ["EnergyPill", "ParcelPill", "DucatBalance", "EmpireTokens"]:
		var pill := _top_resources.get_node(id) as Button
		var inside := pill.get_child(0) as HBoxContainer
		inside.add_theme_constant_override("separation", roundi((9.0 if not small else 5.0 if step < 4 else 3.0) * u))
		var picture := inside.get_child(0) as TextureRect
		picture.custom_minimum_size = Vector2.ONE * (((18.0 if small else 22.0) if id in ["EnergyPill", "ParcelPill"] else (20.0 if small else 26.0)) * u)
		if id == "EmpireTokens":
			var more := inside.get_node("More") as PanelContainer
			more.visible = not small and step < 3
			more.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE_UP, 10.0 * u, 3.5 * u, 3.5 * u))
			(more.get_child(0) as Control).custom_minimum_size = Vector2.ONE * 13.0 * u
		_fit_bar_button(pill, pad, pad, least, 10.0 * u, u)
	var line := _top_resources.get_node("Divider") as ColorRect
	line.visible = not small
	line.custom_minimum_size = Vector2(maxf(1.0, u), 26.0 * u)
	for id: String in ["NotificationsButton", "Settings"]:
		var button := _top_resources.get_node(id) as Button
		button.custom_minimum_size = Vector2.ONE * least
		UiNight.round_face(button, least, 22.0 * u)


## Bouton de la barre du haut : contenu sur toute sa surface, fond au survol seulement.
func _bar_button(id: String, caption: String, target: String, content: Control, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.accessibility_name = caption
	button.tooltip_text = caption
	button.set_meta("tut", target)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for child: Control in content.find_children("*", "Control", true, false) + [content]:
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.minimum_size_changed.connect(_fit_status_bar, CONNECT_DEFERRED)
	button.pressed.connect(action)
	return button


func _fit_bar_button(button: Button, left: float, right: float, tall: float, radius: float, u: float) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, radius))
	button.add_theme_stylebox_override("focus", UiNight.focus(u, radius))
	var content := button.get_child(0) as Control
	content.offset_left = left
	content.offset_right = -right
	button.custom_minimum_size = Vector2(ceilf(maxf(content.get_combined_minimum_size().x + left + right, 44.0 * u)), tall)


func _text_width(label: Label) -> float:
	return label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x


## Total de notifications non lues, sur la cloche.
func set_unread(count: int) -> void:
	_unread_badge.text = str(count) if count < 100 else "99+"
	_unread_badge.visible = count > 0
	_fit_unread_badge()
	var bell: Control = _unread_badge.get_parent() as Control
	if bell != null:
		bell.accessibility_name = "Notifications" + (", %d non lues" % count if count > 0 else "")


## Le compteur reste dans la cible de la cloche, même avec trois caractères.
func _fit_unread_badge() -> void:
	var small := UiTheme.narrow_layout()
	var u := _top_unit()
	var tall := (16.0 if small else 18.0) * u
	UiNight.dress_label(_unread_badge, 12.0 * u, Color.WHITE, UiNight.SEMI)
	_unread_badge.add_theme_stylebox_override("normal", _badge_face(tall, u))
	var wide := maxf(tall, _text_width(_unread_badge) + 8.0 * u)
	_unread_badge.size = Vector2(wide, tall)
	_unread_badge.position = Vector2(minf(_bell().size.x * 0.5 + 15.0 * u, _bell().size.x - 2.0 * u) - wide, (4.0 if small else 6.0) * u)


## Pastille rouge cernée de la couleur de la barre.
func _badge_face(tall: float, u: float) -> StyleBoxFlat:
	var face := UiNight.box(UiNight.BADGE, tall)
	face.border_color = Color("#1a2a3c")
	face.set_border_width_all(maxi(1, roundi(2.0 * u)))
	face.set_expand_margin_all(maxi(1, roundi(2.0 * u)))
	return face


## Pastille de notifications non lues sur un bouton du menu du bas (0 = masquée). Conservée quand le menu est reconstruit.
func set_nav_badge(id: String, count: int) -> void:
	_nav_badges[id] = count
	_apply_nav_badge(id)
	if id == "companies":
		_apply_nav_badge("p:parcels")


func set_company_idle(active: bool) -> void:
	if active == _company_idle:
		return
	_company_idle = active
	_apply_nav_badge("companies")
	_apply_nav_badge("p:parcels")


func _apply_nav_badge(id: String) -> void:
	var b: Button = _nav_buttons.get(id) as Button
	if b == null or not is_instance_valid(b):
		return
	var company := id in ["companies", "p:parcels"]
	if company:
		b.accessibility_name = "Parcelles"
		b.tooltip_text = ""
		UiTheme.idle_dot(b, "Activité à l’arrêt" if _company_idle else "")
	var badge: Label = b.get_node_or_null("NavBadge") as Label
	var count: int = int(_nav_badges.get("companies" if company else id, 0))
	if badge == null and count > 0:
		badge = UiNight.label("", 12.0, Color.WHITE, UiNight.SEMI)
		badge.name = "NavBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_child(badge)
	if badge != null:
		badge.text = str(count) if count < 100 else "99+"
		badge.visible = count > 0
	_place_nav_marks(b)


## Point d'arrêt et compteur en haut à droite de l'icône ; ensemble, le point passe à gauche.
func _place_nav_marks(b: Button) -> void:
	var small := UiTheme.narrow_layout()
	var u := _nav_unit
	var badge := b.get_node_or_null("NavBadge") as Label
	var counted := badge != null and badge.visible
	if counted:
		var tall := (16.0 if small else 18.0) * u
		UiNight.dress_label(badge, 12.0 * u, Color.WHITE, UiNight.SEMI)
		badge.add_theme_stylebox_override("normal", _badge_face(tall, u))
		badge.set_anchors_preset(Control.PRESET_CENTER_TOP)
		badge.offset_left = (6.0 if small else 8.0) * u
		badge.offset_right = badge.offset_left + maxf(tall, _text_width(badge) + 8.0 * u)
		badge.offset_top = (3.0 if small else 5.0) * u
		badge.offset_bottom = badge.offset_top + tall
	var dot := b.get_node_or_null("IdleDot") as Panel
	if dot != null and dot.visible:
		var wide := ceilf((8.0 if small else 10.0) * maxf(u, UiNight.pixel()))
		dot.add_theme_stylebox_override("panel", UiNight.box(UiNight.BADGE, wide))
		dot.set_anchors_preset(Control.PRESET_CENTER_TOP)
		dot.offset_right = (18.0 if small else 23.0) * u
		if counted:
			dot.offset_right = wide - dot.offset_right
		dot.offset_left = dot.offset_right - wide
		dot.offset_top = (7.0 if small else 9.0) * u
		dot.offset_bottom = dot.offset_top + wide


func _coin(texture: Texture2D) -> TextureRect:
	var image := UiNight.icon("coin", 26.0, Color.WHITE)
	image.texture = texture
	return image


func _counter(icon: Control, value: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(icon)
	row.add_child(value)
	return row


func _anchor_bottom_center(c: Control, margin: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = -margin
	c.offset_bottom = -margin


func _build_nav() -> void:
	for sales: bool in [false, true]:
		var dock := ActivityDock.new(sales)
		dock.pressed.connect(activity_pressed.emit.bind(sales))
		add_child(dock)
		_docks.append(dock)
	_nav_row = HBoxContainer.new()
	UiTheme.ignore_mouse(_nav_row)
	_nav_row.add_theme_constant_override("separation", 0)
	add_child(_nav_row)
	_nav_row.item_rect_changed.connect(_nav_changed.emit)
	_nav_changed.connect(func() -> void:
		_fit_docks()
		queue_redraw())
	_anchor_bottom_center(_nav_row, 0)
	set_nav(NAV)


## Hauteur de la barre du bas. La carte, le bourg et leurs fiches se calent dessus : elle ne change pas avec le dessin de la barre.
func _nav_height() -> float:
	var window := UiTheme.window_size()
	var small := UiTheme.narrow_layout()
	var px := get_viewport_rect().size.x / maxf(window.x, 1.0)
	if _parcel_mode and UiTheme.compact_mode():
		return maxf(UiTheme.TOUCH_MIN_H, (53.0 if small else clampf(window.y * 0.082, 64.0, 84.0)) * px)
	return maxf(UiTheme.TOUCH_MIN_H, (54.0 if small else clampf(window.y * 0.085, 56.0, 90.0)) * px)


## Remplace les boutons du menu du bas : items = [[id, texte, UiIcon.Kind, "#couleur"], …].
func set_nav(items: Array, active: String = "") -> void:
	_nav_items = items
	_nav_shape = UiTheme.window_size()
	var full := get_viewport_rect().size
	var safe := UiTheme.safe_rect(full)
	var band := _nav_area(full, safe)
	_nav_width = band.size.x
	_anchor_bottom_center(_nav_row, 0)
	_center_nav(band, safe)
	_base_nav = active if active != "" else "map"
	for c in _nav_row.get_children():
		_nav_row.remove_child(c)
		c.queue_free()
	_nav_buttons.clear()
	var small := UiTheme.narrow_layout()
	var tall := _nav_height()
	_nav_unit = tall / (54.0 if small else 66.7)
	var u := _nav_unit
	# Six onglets au centre ; ils se resserrent pour laisser une place à Productions et Ventes, sauf en portrait.
	var count := maxi(items.size(), 1)
	var wide := (86.0 if small else 112.0) * u
	_docks_fit = false
	# Place voulue de chaque côté : texte et médaillon, sinon le médaillon seul.
	for beside: float in [150.0, 58.0] if small else [170.0]:
		var room := (band.size.x - beside * u * 2.0) / count
		if room >= (72.0 if beside > 100.0 else 62.0) * u:
			_docks_fit = true
			wide = minf(wide, room)
			break
	if not _docks_fit:
		wide = minf(86.0 * u, band.size.x / count)
	wide = floorf(wide)
	for spec: Array in items:
		var id := str(spec[0])
		var b := Button.new()
		b.custom_minimum_size = Vector2(wide, tall)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var col := VBoxContainer.new()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.offset_top = 3.0 * u
		col.add_theme_constant_override("separation", roundi(u))
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := UiIcon.make(spec[2], (22.0 if small else 23.0) * u)
		icon.name = "NavigationIcon"
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var caption := UiNight.label(str(spec[1]), 14.0, UiNight.SOFT, UiNight.MEDIUM)
		caption.name = "Caption"
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UiNight.dress_label(caption, minf((12.0 if small else 14.0) * u, wide / 5.4), UiNight.SOFT, UiNight.MEDIUM)
		col.add_child(caption)
		b.accessibility_name = caption.text
		b.add_child(col)
		b.pressed.connect(func() -> void: nav_pressed.emit(id))
		b.mouse_entered.connect(_nav_face.bind(b, id, true))
		b.mouse_exited.connect(_nav_face.bind(b, id, false))
		b.set_meta("tut", "nav_" + id)   # cible du tutoriel
		_nav_row.add_child(b)
		_nav_buttons[id] = b
		_nav_face(b, id, false)
		_apply_nav_badge(id)
	_center_nav(band, safe)   # la rangée peut avoir gardé la largeur de l'ancien menu
	_nav_changed.emit()


## Productions et Ventes remplissent la place entre les onglets et les bords.
func _fit_docks() -> void:
	if _nav_buttons.is_empty():
		return
	var full := get_viewport_rect().size
	var band := _nav_area(full, UiTheme.safe_rect(full))
	var small := UiTheme.narrow_layout()
	var left := band.position.x - global_position.x
	var right := band.end.x - global_position.x
	var tabs := _nav_row.get_rect()
	for dock in _docks:
		dock.visible = _docks_fit
		dock.position = Vector2(tabs.end.x if dock.sales else left, tabs.position.y)
		dock.size = Vector2(maxf(0.0, (right - tabs.end.x) if dock.sales else (tabs.position.x - left)), tabs.size.y)
		dock.fit(_nav_unit, small, (12.0 if small else 24.0) * _nav_unit, dock.size.x)


func highlight_nav(id: String = "") -> void:
	_active_nav = id if _nav_buttons.has(id) else ""
	for key: String in _nav_buttons:
		_nav_face(_nav_buttons[key], key, false)


## Mode « vue parcelle » : la carte n'est plus visible, donc ni zoom, ni retour, ni fiche flottante.
func set_parcel_mode(on: bool) -> void:
	_parcel_mode = on
	queue_redraw()
	_fit_parcel_safe_area()
	_update_filter()
	_update_shop_tab()
	if on and _legend != null and is_instance_valid(_legend):
		toggle_legend()
	if on:
		_back_button.visible = false
		hide_card()
	_place_server_chip()


func _nav_area(full: Vector2, safe: Rect2) -> Rect2:
	return UiTheme.row_area(full, safe, safe.end.y - UiTheme.sp(64), safe.end.y)


func _center_nav(band: Rect2, safe: Rect2) -> void:
	var center := (band.get_center().x - safe.position.x) / maxf(safe.size.x, 1)
	_nav_row.set_anchor(SIDE_LEFT, center, true)
	_nav_row.set_anchor(SIDE_RIGHT, center, true)


func _fit_parcel_safe_area() -> void:
	var full := get_viewport_rect().size
	var safe := UiTheme.safe_rect(full)
	offset_left = safe.position.x
	offset_top = safe.position.y
	offset_right = safe.end.x - full.x
	offset_bottom = safe.end.y - full.y
	var band := _nav_area(full, safe)
	if not _nav_items.is_empty() and (_nav_shape != UiTheme.window_size() or not is_equal_approx(band.size.x, _nav_width)):
		set_nav(_nav_items, _base_nav)
	_center_nav(band, safe)
	_fit_status_bar()
	_place_server_chip()
	_fit_map_filter()


func _nav_face(button: Button, id: String, over: bool) -> void:
	var active := id == (_active_nav if _nav_buttons.has(_active_nav) else _base_nav)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := UiNight.TabFace.new()
		face.k = _nav_unit
		face.active = active
		button.add_theme_stylebox_override(state, face)
	var ring := UiNight.focus(_nav_unit, 8.0 * _nav_unit)
	ring.set_expand_margin_all(-3.0 * _nav_unit)
	button.add_theme_stylebox_override("focus", ring)
	var tint := UiNight.GOLD_LIGHT if active else UiNight.TEXT if over else UiNight.SOFT
	(button.find_child("NavigationIcon", true, false) as Control).modulate = tint
	(button.find_child("Caption", true, false) as Label).add_theme_color_override("font_color", tint)


func _draw() -> void:
	if not is_instance_valid(_top_bar) or not is_instance_valid(_nav_row):
		return
	# Les cibles restent dans le HUD sûr. Seul le fond va jusqu'aux bords physiques.
	var full := get_viewport_rect().size
	var origin := -global_position
	var top := status_bottom() - global_position.y
	var bottom := _nav_row.position.y
	var line := maxf(1.0, UiNight.pixel())
	for bar: Array in [[Rect2(origin, Vector2(full.x, top - origin.y)), UiNight.BAR_TOP, top - line], [Rect2(origin.x, bottom - line, full.x, origin.y + full.y - bottom + line), UiNight.BAR_BOTTOM, bottom - line]]:
		var area: Rect2 = bar[0]
		draw_polygon(PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]), PackedColorArray([bar[1][0], bar[1][0], bar[1][1], bar[1][1]]))
		draw_rect(Rect2(area.position.x, bar[2], area.size.x, line), UiNight.RULE)   # filet or, à la place exacte de l'ancien


var _legend: PanelContainer = null


## Légende de la carte (couleurs des parcelles et des repères), pour les raccourcis existants.
func toggle_legend() -> void:
	if _legend != null and is_instance_valid(_legend):
		_legend.queue_free()
		_legend = null
		return
	var rs: Ruleset = DataRegistry.ruleset
	_legend = PanelContainer.new()
	_legend.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 22))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_legend.add_child(v)
	v.add_child(UiTheme.label("Légende", 26, UiTheme.GOLD, 6))
	v.add_child(UiTheme.label("Couleur = activité de la parcelle", 17, UiTheme.TEXT_SOFT, 2))
	for f in EmployeeRules.FAMILIES:
		v.add_child(_legend_row("dot", WorldMapView.FAMILY_COLORS.get(f, UiTheme.GREY), rs.family_name(f)))
	v.add_child(UiTheme.label("Badge = rareté (S la plus rare → H)", 17, UiTheme.TEXT_SOFT, 2))
	v.add_child(_rarity_legend())
	v.add_child(UiTheme.label("Halo = état", 17, UiTheme.TEXT_SOFT, 2))
	v.add_child(_legend_row("halo", UiTheme.GOLD, "Ta parcelle"))
	v.add_child(_legend_row("halo", UiTheme.GREEN, "Libre : tu peux l'acheter"))
	v.add_child(_legend_row("ring", UiTheme.ORANGE, "Enchère système"))
	v.add_child(_legend_row("dim", UiTheme.GREY, "Pas encore accessible (niveau)"))
	var world := Authority.current.world()
	v.add_child(UiTheme.label("%d parcelles · %d régions" % [world.parcels.size(), world.regions.size()], 17, UiTheme.TEXT))
	v.add_child(UiTheme.label("Noms adaptés de GeoNames (CC BY 4.0) · Natural Earth", 15, UiTheme.TEXT_SOFT))
	v.add_child(_legend_row("ring", Color.WHITE, "Parcelle sélectionnée"))
	v.add_child(_legend_row("dim", UiTheme.BLUE, "Parcelles d'autres joueurs : bientôt"))
	_legend.anchor_left = 0.0
	_legend.anchor_top = 1.0
	_legend.anchor_bottom = 1.0
	_legend.offset_left = 110.0
	_legend.offset_bottom = -150.0
	_legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_legend)


## Les neuf raretés, de S à H, en badges de leur couleur (les mêmes que sur la carte).
func _rarity_legend() -> Control:
	var grid := GridContainer.new()
	grid.columns = 9
	grid.add_theme_constant_override("h_separation", 4)
	for r in ["S", "A", "B", "C", "D", "E", "F", "G", "H"]:
		var cell := Control.new()
		cell.custom_minimum_size = Vector2(30, 30)
		var letter: String = r
		cell.draw.connect(func() -> void:
			cell.draw_style_box(WorldMapView.rarity_box(letter, 1.0), Rect2(Vector2(2, 2), Vector2(26, 26)))
			var font: Font = UiTheme.bold_font()
			cell.draw_string_outline(font, Vector2(2, 22), letter, HORIZONTAL_ALIGNMENT_CENTER, 26, 18, 4, Color("#0a1226"))
			cell.draw_string(font, Vector2(2, 22), letter, HORIZONTAL_ALIGNMENT_CENTER, 26, 18, Color.WHITE))
		grid.add_child(cell)
	return grid


func _legend_row(kind: String, color: Color, text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var sw := Control.new()
	sw.custom_minimum_size = Vector2(30, 26)
	sw.draw.connect(func() -> void: _draw_swatch(sw, kind, color))
	row.add_child(sw)
	row.add_child(UiTheme.label(text, 19, UiTheme.TEXT, 3))
	return row


func _draw_swatch(sw: Control, kind: String, color: Color) -> void:
	var c := Vector2(15, 13)
	if kind == "dot":
		sw.draw_circle(c, 11.0, color)
	elif kind == "ring":
		sw.draw_circle(c, 9.0, Color("#223052"))
		sw.draw_arc(c, 10.0, 0.0, TAU, 24, color, 3.5, true)
	elif kind == "halo":
		sw.draw_circle(c, 12.0, Color(color, 0.4))
		sw.draw_arc(c, 10.0, 0.0, TAU, 24, color, 3.5, true)
	else:
		sw.draw_circle(c, 10.0, Color(color, 0.4))


var _parcel_filter: ParcelFilter
var _top_bar: HBoxContainer
var _top_resources: HBoxContainer
var _parcel_mode: bool = false


func _build_parcel_filter() -> void:
	_parcel_filter = ParcelFilter.new()
	_parcel_filter.top_provider = top_inset
	_parcel_filter.bottom_provider = nav_top
	_parcel_filter.set_available(true)
	_parcel_filter.changed.connect(func(hidden: Dictionary) -> void: parcel_filter_changed.emit(hidden))
	_parcel_filter.opened.connect(hide_card)
	add_child(_parcel_filter)


func _fit_map_filter() -> void:
	if not is_instance_valid(_parcel_filter):
		return
	var center_shift := get_viewport_rect().size.x * 0.5 - global_position.x - size.x * 0.5
	if _card.visible and UiTheme.compact_mode():
		var extent := _parcel_filter._continent_row.size.x * 0.5 + UiTheme.sp(6)
		var room := size.x * 0.5 - extent
		if _card.on_right:
			center_shift = minf(center_shift, _card.position.x - size.x + room)
		else:
			center_shift = maxf(center_shift, _card.get_rect().end.x - room)
		center_shift = clampf(center_shift, -maxf(0, room), maxf(0, room))
	_parcel_filter.offset_left = maxf(0, 2 * center_shift)
	_parcel_filter.offset_right = minf(0, 2 * center_shift)


func _update_filter() -> void:
	if _parcel_filter != null:
		_parcel_filter.set_available(not _parcel_mode)


## Bord peint du bandeau, dans le même repère que les raccourcis du monde.
func status_bottom() -> float:
	var px := get_viewport_rect().size.x / maxf(UiTheme.window_size().x, 1)
	var height := 50.0 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().y * 0.08, 64, 82)
	return maxf(top_inset(), global_position.y + height * px)


## Bas du bandeau en coordonnées du viewport, utilisé pour placer le filtre de la carte. C'est la hauteur du cartouche de profil
## d'avant EW-069 : la carte et le bourg se calent dessus, elle ne change pas avec le dessin de la barre.
func top_inset() -> float:
	var bold := UiTheme.bold_font()
	var words := _line_height(bold, UiTheme.fs(22, 12)) + 4.0 + maxf(_line_height(bold, UiTheme.fs(16, 10)), UiTheme.fs(14, 4))
	var tall := maxf(maxf(words, UiTheme.fs(56, 36)) + 20.0, UiTheme.tap() if UiTheme.compact_mode() else 76.0)
	return global_position.y + (UiTheme.sp(2) if UiTheme.compact_mode() else 0) + tall


func _line_height(font: Font, px: int) -> float:
	return font.get_height(px)


## Haut de la barre du bas, en coordonnées du viewport.
func nav_top() -> float:
	return _nav_row.get_global_rect().position.y


func parcel_filter() -> ParcelFilter:
	return _parcel_filter


func filter_open() -> bool:
	return _parcel_filter != null and _parcel_filter.is_open()


## Referme la liste de filtres si elle est ouverte (Retour / Échap) ; vrai si elle l'était.
func close_filter() -> bool:
	return _parcel_filter != null and _parcel_filter.close()


func _build_back() -> void:
	_back_button = Button.new()
	var comp: bool = UiTheme.compact_mode()
	_back_button.custom_minimum_size = Vector2(UiTheme.sp(92), UiTheme.sp(40)) if comp else Vector2(190, 66)
	UiTheme.style_button(_back_button, UiTheme.ORANGE, 22)
	_back_button.text = "      Monde" if not comp else "         Monde"
	_back_button.add_theme_font_size_override("font_size", UiTheme.fs(26, 13))
	var icon: UiIcon = UiIcon.make(UiIcon.Kind.BACK, UiTheme.fs(38, 18))
	icon.position = Vector2(UiTheme.sp(7), UiTheme.sp(10)) if comp else Vector2(16, 12)
	_back_button.add_child(icon)
	_back_button.position = Vector2(18, UiTheme.sp(62)) if comp else Vector2(18, 130)   # téléphone : sous la barre du haut
	_back_button.visible = false
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	add_child(_back_button)


## « Serveur 1 · changer » sur le globe, « Serveur 1 » sous « Monde » sur un continent (maquette EW-068).
func _build_server_chip() -> void:
	_server_chip = Button.new()
	_server_chip.name = "ServerChip"
	var compact := UiTheme.compact_mode()
	PlotSheet.dress(_server_chip, Color("#27354a"), Color("#172030"), Color("#e9f1ff"), UiTheme.fs(20, 12), Color("#3b4a5c"), UiTheme.fs(6, 5), UiTheme.fs(4, 3), UiTheme.fs(12, 8))
	_server_chip.clip_text = true
	_server_chip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_server_chip.pressed.connect(func() -> void: servers_pressed.emit())
	add_child(_server_chip)
	_server_chip.custom_minimum_size.y = UiTheme.sp(44) if compact else 0
	_place_server_chip()


func _place_server_chip() -> void:
	if _server_chip == null:
		return
	var on_globe := not _back_button.visible
	_server_chip.visible = not _parcel_mode
	_server_chip.text = _server_name + " · changer" if on_globe else _server_name
	_server_chip.accessibility_name = "%s, changer de serveur" % _server_name
	if UiTheme.compact_mode():
		# Conserver la pile « Monde / Serveur » au-dessus de la cible centrale,
		# y compris si une barre système réduit la hauteur disponible.
		var stack := UiTheme.sp(48 + 44 + 4 + ChatDock.TARGET.y * 0.5)
		_back_button.position.y = clampf(size.y * 0.5 - stack, UiTheme.sp(52), UiTheme.sp(62))
		# Une caméra en bas à gauche ne doit pas pousser les deux raccourcis
		# de la rangée haute sur le filtre et le sélecteur de continent.
		var full := get_viewport_rect().size
		var safe := UiTheme.safe_rect(full)
		var top := safe.position.y + _back_button.position.y
		var area := UiTheme.row_area(full, safe, top, top + UiTheme.sp(44 if on_globe else 92))
		_back_button.position.x = 18.0 + area.position.x - safe.position.x
		_server_chip.position = _back_button.position + Vector2(0, 0 if on_globe else UiTheme.sp(48))
		var width := UiTheme.sp(172 if on_globe else 92)
		_server_chip.size = Vector2(width, UiTheme.sp(44))
		if not on_globe and _server_chip.get_global_rect().end.y > safe.get_center().y - UiTheme.sp(ChatDock.TARGET.y * 0.5 + 2):
			# À faible hauteur, dégager la languette en conservant la cible du serveur.
			var y := maxf(_server_chip.global_position.y, top + UiTheme.sp(55))
			var chat := UiTheme.row_area(full, safe, y, y + UiTheme.tap())
			_server_chip.global_position = Vector2(chat.position.x + UiTheme.sp(ChatDock.TARGET.x + 5), y)
	else:
		_server_chip.position = Vector2(18, 100) if on_globe else Vector2(18, 210)
		_server_chip.size = Vector2(300, 56) if on_globe else Vector2(190, 52)


func _build_toast() -> void:
	var layer := CanvasLayer.new()   # au-dessus des fenêtres : la réponse à une action se lit toujours
	add_child(_modal_layer)
	_modal_layer.layer = 40
	layer.name = "ToastLayer"
	layer.layer = 60
	add_child(layer)
	_toast = PanelContainer.new()
	_toast.name = "Toast"
	var face := UiTheme.map_panel(UiTheme.fs(10, 6) / 10.0)
	face.border_color = Color("#8b7a51")
	face.content_margin_left = UiTheme.fs(24, 14)
	face.content_margin_right = UiTheme.fs(24, 14)
	face.content_margin_top = UiTheme.fs(12, 7)
	face.content_margin_bottom = UiTheme.fs(12, 7)
	_toast.add_theme_stylebox_override("panel", face)
	_toast_label = UiTheme.label("", UiTheme.fs(20, 13))
	_toast_label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_child(_toast_label)
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	layer.add_child(_toast)


func _build_connection_banner() -> void:
	_conn = PanelContainer.new()
	_conn.add_theme_stylebox_override("panel", UiTheme.a_panel(UiTheme.A_BG))
	_conn_label = UiTheme.a_label("", 20, UiTheme.A_SOFT, true)
	_conn.add_child(_conn_label)
	_conn.anchor_left = 1.0
	_conn.anchor_right = 1.0
	_conn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_conn.offset_right = -16.0
	_conn.offset_top = 92.0
	_conn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_conn.visible = false
	add_child(_conn)


## Même Boutique que le compteur premium du bandeau.
func _build_shop_tab() -> void:
	var square := UiTheme.compact_mode()
	var w: float = UiTheme.sp(56 if UiTheme.window_size().y <= 320 else 68) if square else UiTheme.fs(164, 60)
	var h: float = w if square else UiTheme.fs(68, 58)
	_shop_tab = Button.new()
	_shop_tab.custom_minimum_size = Vector2(w, h)
	UiTheme.style_button(_shop_tab, UiTheme.NAVY_LIGHT, 24, UiTheme.GOLD)
	_shop_tab.anchor_left = 1.0
	_shop_tab.anchor_right = 1.0
	_shop_tab.anchor_top = 1.0
	_shop_tab.anchor_bottom = 1.0
	_shop_tab.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_shop_tab.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_shop_tab.offset_right = -24.0
	_shop_tab.offset_left = -24.0 - w
	_shop_tab.offset_bottom = -(_nav_row.size.y + UiTheme.sp(10))
	_shop_tab.offset_top = _shop_tab.offset_bottom - h
	var col := BoxContainer.new()
	col.vertical = square
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	if not square:
		col.offset_bottom -= 6.0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon: UiIcon = UiIcon.make(UiIcon.Kind.SHOP, UiTheme.sp(30) if square else UiTheme.fs(40, 28))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(icon)
	var name_label: Label = UiTheme.label("Boutique", UiTheme.fs(22, 10), UiTheme.TEXT, 4)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_label)
	_shop_tab.add_child(col)
	_shop_tab.accessibility_name = "Boutique"
	_shop_tab.tooltip_text = "Boutique"
	_shop_tab.set_meta("tut", "shop_tab")
	_shop_tab.pressed.connect(func() -> void: nav_pressed.emit("shop"))
	add_child(_shop_tab)
	_nav_changed.connect(func() -> void:
		var px := size.x / maxf(UiTheme.window_size().x, 1)
		_shop_tab.offset_bottom = -_nav_row.size.y - 12 * px
		_shop_tab.offset_top = _shop_tab.offset_bottom - (h if square else 44 * px)
		_shop_tab.offset_left = _shop_tab.offset_right - (w if square else 104 * px))
	card_changed.connect(_update_shop_tab)


## Masqué dans la vue parcelle et, sur téléphone, quand la fiche occupe le coin inférieur droit.
func _update_shop_tab() -> void:
	if _shop_tab != null:
		_shop_tab.visible = not _parcel_mode and not (_card.visible and _card.on_right and UiTheme.compact_mode())


## Bord gauche de ce qui occupe le coin inférieur droit (boutique ou fiche), en coordonnées du viewport.
func map_right() -> float:
	return (_shop_tab if _shop_tab.visible else _card).get_global_rect().position.x
