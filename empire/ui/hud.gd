class_name Hud
extends Control
## Interface de jeu façon jeu mobile : la carte occupe tout l'écran, avec par-dessus
## une barre du haut (profil, ressources, actions), une barre de navigation en bas
## et la fiche de la parcelle touchée. Aucun état de jeu ici : le HUD
## affiche ce qu'on lui donne et émet des signaux.

signal nav_pressed(id: String)
signal back_pressed()
signal action_pressed(kind: String, parcel_id: int)
signal modal_choice(id: String)
signal card_changed()
signal status_bar_changed()
signal servers_pressed()
signal energy_pressed()
signal properties_pressed()
signal parcel_filter_changed(hidden: Dictionary)   # états de parcelles masqués (« owned », « buyable », « auction », « locked »)

const NAV: Array = [
	["map", "Monde", UiIcon.Kind.GLOBE, "#3d9bff"],
	["companies", "Parcelles", UiIcon.Kind.PIN, "#3d9bff"],
	["stocks", "Stocks", UiIcon.Kind.STOCK, "#e5c785"],
	["market", "Marché", UiIcon.Kind.SHOP, "#4cd137"],
	["finance", "Finance", UiIcon.Kind.CHART, "#a55eea"],
	["ranking", "Social", UiIcon.Kind.TROPHY, "#ffd32a"],
]

const NAV_ART := {"map":"world", "market":"market", "employees":"staff", "finance":"finance", "ranking":"social"}
static var _nav_textures := {}

static func nav_texture(id: String) -> Texture2D:
	if not _nav_textures.has(id):
		_nav_textures[id] = load("res://empire/atlas/navigation/%s.webp" % NAV_ART[id])
	return _nav_textures[id]

var _unread_badge: Label
var _level_label: Label
var _avatar_slot: Control
var _name_label: Label
var _avatar_key: String = ""
var _xp_bar: ProgressBar
var _money_label: Label
var _energy_label: Label
var _search_slot: Control
var _parcels_label: Label
var _modal_layer := CanvasLayer.new()
var _modal: Control
var _tokens_label: Label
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
var _base_nav := "map"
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
	_build_toast()
	_build_connection_banner()
	_build_shop_tab()
	resized.connect(_fit_map_filter, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_fit_parcel_safe_area)
	_fit_parcel_safe_area()


# --- API ---------------------------------------------------------------------

func set_level(level: int, xp_ratio: float = 0.0) -> void:
	_level_label.text = "Niv. %d" % level
	_xp_bar.value = clampf(xp_ratio, 0.0, 1.0) * 100.0


## Pseudo et avatar (numéro 1 à 100 de la fiche du compte, 0 = initiale) ; sans effet si rien n'a changé.
func set_identity(pseudo: String, avatar: int = 0) -> void:
	var key: String = pseudo + "\u0001" + str(avatar)
	if key == _avatar_key:
		return
	_avatar_key = key
	_name_label.text = pseudo if pseudo != "" else "Joueur"
	var tex: Texture2D = AvatarAtlas.texture(avatar)
	for c in _avatar_slot.get_children():
		_avatar_slot.remove_child(c)
		c.queue_free()
	var side: float = float(_avatar_slot.custom_minimum_size.x)
	var ring := Panel.new()
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = UiTheme.NAVY_DARK
	st.set_corner_radius_all(int(side / 2.0))
	st.set_border_width_all(2)
	st.border_color = UiTheme.GREEN
	ring.add_theme_stylebox_override("panel", st)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_avatar_slot.add_child(ring)
	if tex != null:
		var face := TextureRect.new()
		face.texture = tex
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_SCALE
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://empire/ui/rank_banners/avatar_rond.gdshader")
		face.material = mat
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_avatar_slot.add_child(face)
	else:
		var ini := UiTheme.label(_name_label.text.strip_edges().left(1).to_upper(), int(side * 0.5), UiTheme.TEXT)
		ini.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ini.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_avatar_slot.add_child(ini)


## Énergie commune du joueur : « solde/plafond » dans la barre du haut.
func set_energy_text(text: String) -> void:
	_energy_label.tooltip_text = text
	_energy_label.text = text.trim_prefix("Énergie ")


## Emplacement du bouton de recherche indépendant.
func search_slot() -> Control:
	return _search_slot


func set_money_text(text: String) -> void:
	_money_label.text = text


func set_parcels_text(text: String) -> void:
	_parcels_label.text = text


func set_empire_tokens(count: int) -> void:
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


## Fiche déjà ouverte sur cette parcelle : elle reste du même côté pendant une mise à jour.
func card_side(id: int, right: bool) -> bool:
	return _card.on_right if _card.visible and _card.plot == id else right


func _process(_delta: float) -> void:
	_card.fit(size, top_inset() - global_position.y, nav_top() - global_position.y, _parcel_filter.header_end() - global_position.x)
	if _toast.visible:
		_place_toast()


## Fenêtre modale : choices = Array de [id, texte, Color].
func show_modal(title: String, text: String, choices: Array) -> void:
	hide_modal()
	_modal = Control.new()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(hide_modal)
	dim.color = Color(0.03, 0.06, 0.12, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	var frame := UiTheme.window_frame(UiTheme.fs(10, 9) / 10.0)
	frame.set_content_margin_all(UiTheme.fs(30, 16))
	card.add_theme_stylebox_override("panel", frame)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(UiTheme.fs(620, 300), 0)
	box.add_theme_constant_override("separation", UiTheme.fs(18, 9))
	card.add_child(box)
	var t: Label = UiTheme.window_title(title, UiTheme.fs(36, 20))
	t.add_theme_color_override("font_color", UiTheme.GOLD)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var m: Label = UiTheme.label(text, UiTheme.fs(20, 13), UiTheme.TEXT, 0)
	m.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	m.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(m)
	for c in choices:
		var id: String = str((c as Array)[0])
		var b := Button.new()
		b.text = str((c as Array)[1])
		b.custom_minimum_size = Vector2(0, UiTheme.fs(60, 40))
		UiTheme.style_button(b, (c as Array)[2], 22)
		b.add_theme_font_size_override("font_size", UiTheme.fs(22, 14))
		if id == "close":
			b.set_meta("tut", "modal_close")
		b.pressed.connect(func() -> void:
			hide_modal()
			modal_choice.emit(id))
		box.add_child(b)
	_modal_layer.add_child(_modal)


func hide_modal() -> void:
	if _modal != null:
		_modal.queue_free()
		_modal = null


# --- Construction ------------------------------------------------------------

func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	return s


func _narrow_status_bar() -> bool:
	var viewport_size := get_viewport_rect().size
	var safe_width := UiTheme.safe_rect(viewport_size).size.x
	return safe_width * UiTheme.window_size().x / maxf(viewport_size.x, 1.0) <= 690.0


func _build_profile() -> Button:
	var portrait := HBoxContainer.new()
	portrait.add_theme_constant_override("separation", 12)
	_avatar_slot = Control.new()
	_avatar_slot.custom_minimum_size = Vector2.ONE * UiTheme.fs(56, 36)
	_avatar_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.add_child(_avatar_slot)

	var identity := VBoxContainer.new()
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.add_theme_constant_override("separation", 4)
	portrait.add_child(identity)
	_name_label = UiTheme.label("Joueur", UiTheme.fs(22, 12))
	_name_label.custom_minimum_size.x = UiTheme.fs(150, 57)
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	identity.add_child(_name_label)
	var progress := HBoxContainer.new()
	progress.add_theme_constant_override("separation", 8)
	identity.add_child(progress)
	_level_label = UiTheme.label("Niv. 1", UiTheme.fs(16, 10), UiTheme.TEXT_SOFT)
	progress.add_child(_level_label)
	_xp_bar = ProgressBar.new()
	_xp_bar.custom_minimum_size = Vector2(UiTheme.fs(100, 24), UiTheme.fs(14, 4))
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp_bar.show_percentage = false
	_xp_bar.value = 0.0
	_xp_bar.add_theme_stylebox_override("background", _flat(Color("#526173"), 7))
	_xp_bar.add_theme_stylebox_override("fill", _flat(UiTheme.GREEN, 7))
	progress.add_child(_xp_bar)

	var inset := MarginContainer.new()
	# Marges du cartouche de profil d’origine.
	inset.add_theme_constant_override("margin_left", 14)
	inset.add_theme_constant_override("margin_right", 14)
	inset.add_theme_constant_override("margin_top", 10)
	inset.add_theme_constant_override("margin_bottom", 10)
	inset.add_child(portrait)
	var player := _resource_button("PlayerPill", "Profil du joueur", "hud_profile", inset, nav_pressed.emit.bind("profile"))
	player.flat = false
	UiTheme.atlas_button(player, "secondary", 0, 0)
	return player


func _build_top_bar() -> void:
	var narrow := _narrow_status_bar()
	_top_bar = HBoxContainer.new()
	_top_bar.name = "StatusBar"
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_bar)
	_top_bar.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)

	var player := _build_profile()
	player.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_top_bar.add_child(player)
	_search_slot = Control.new()
	_search_slot.name = "SearchSlot"
	_search_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_search_slot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_top_bar.add_child(_search_slot)
	var size_search := func() -> void:
		var side := UiTheme.tap() if narrow else player.get_combined_minimum_size().y
		_search_slot.custom_minimum_size = Vector2.ONE * side if UiTheme.compact_mode() else Vector2(335, side)
	player.minimum_size_changed.connect(size_search)
	size_search.call()

	var strip := PanelContainer.new()
	strip.name = "ResourceStrip"
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	strip.custom_minimum_size.y = UiTheme.tap() if UiTheme.compact_mode() else 76.0
	var panel := UiTheme.a_box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 0)
	panel.content_margin_top = 0
	panel.content_margin_bottom = 0
	strip.add_theme_stylebox_override("panel", panel)
	_top_bar.add_child(strip)
	_top_resources = HBoxContainer.new()
	_top_resources.alignment = BoxContainer.ALIGNMENT_END
	_top_resources.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(_top_resources)
	_energy_label = UiTheme.label("—", UiTheme.fs(24, 11 if narrow else 12))
	_energy_label.name = "EnergyLabel"
	_parcels_label = UiTheme.label("0", UiTheme.fs(24, 11 if narrow else 12))
	_money_label = UiTheme.label("—", UiTheme.fs(24, 11 if narrow else 13))
	_tokens_label = UiTheme.label("0", UiTheme.fs(24, 11 if narrow else 13), Color("#eac16e"))
	if narrow:
		# Sur les petits téléphones, resserrer les chiffres garde les centimes et les cibles de 44 unités.
		var figures := FontVariation.new()
		figures.base_font = UiTheme.bold_font()
		figures.spacing_glyph = -UiTheme.sp(0.8)
		for label: Label in [_energy_label, _money_label, _tokens_label]:
			label.add_theme_font_override("font", figures)
	var icon_side := UiTheme.fs(32, 13 if narrow else 16)
	_top_resources.add_child(_resource_button("EnergyPill", "Énergie", "hud_energy", _counter(UiIcon.make(UiIcon.Kind.BOLT, icon_side), _energy_label), energy_pressed.emit))
	_top_resources.add_child(_resource_button("ParcelPill", "Mes parcelles", "hud_parcels", _counter(UiIcon.make(UiIcon.Kind.PIN, icon_side), _parcels_label), properties_pressed.emit))
	var money := _counter(_coin(preload("res://empire/atlas/monnaies/ducat.png")), _money_label)
	money.name = "Ducats"
	money.tooltip_text = "Ducats"
	money.accessibility_name = "Ducats"
	_top_resources.add_child(_resource_button("DucatBalance", "Ducats · Finance", "hud_cash", money, nav_pressed.emit.bind("finance")))
	var premium := _counter(_coin(preload("res://empire/atlas/monnaies/jeton_empire.png")), _tokens_label)
	_top_resources.add_child(_resource_button("EmpireTokens", "Jetons d’Empire · Boutique", "hud_tokens", premium, nav_pressed.emit.bind("shop")))
	for counter: Control in _top_resources.get_children():
		counter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mail := _top_action(UiIcon.Kind.BELL, "Notifications", "notifications")
	mail.name = "NotificationsButton"
	_top_resources.add_child(mail)
	_unread_badge = UiTheme.a_label("", UiTheme.fs(14, 10), Color.WHITE, true)
	var badge_face := UiTheme.a_box(UiTheme.RED, UiTheme.RED, 0, 32, 3)
	badge_face.content_margin_top = 1
	badge_face.content_margin_bottom = 1
	_unread_badge.add_theme_stylebox_override("normal", badge_face)
	_unread_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mail.add_child(_unread_badge)
	mail.resized.connect(_fit_unread_badge)
	_top_bar.item_rect_changed.connect(status_bar_changed.emit)
	_unread_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_unread_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_unread_badge.hide()
	_top_resources.add_child(_top_action(UiIcon.Kind.GEAR, "Paramètres", "settings"))
	for index in range(_top_resources.get_child_count() - 1, 0, -1):
		var divider := _bar_separator()
		_top_resources.add_child(divider)
		_top_resources.move_child(divider, index)
	resized.connect(_fit_status_bar)
	_fit_status_bar()


func _top_action_size() -> float:
	return UiTheme.tap() if UiTheme.compact_mode() else 62.0


func _top_action(kind: UiIcon.Kind, caption: String, destination: String) -> Button:
	var center := CenterContainer.new()
	center.custom_minimum_size.x = _top_action_size()
	center.add_child(UiIcon.make(kind, UiTheme.fs(30, 20)))
	var button := _resource_button(destination.capitalize(), caption, "", center, nav_pressed.emit.bind(destination))
	return button


func _bar_separator() -> Control:
	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = Color("#8696a9")
	line.custom_minimum_size = Vector2(maxf(1, UiTheme.sp(1)), UiTheme.fs(40, 19))
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return line


func _fit_status_bar() -> void:
	var compact := UiTheme.compact_mode()
	var narrow := _narrow_status_bar()
	var margin := UiTheme.sp(2 if narrow else 5) if compact else 14
	var gap := UiTheme.sp(2 if narrow else 5) if compact else 12
	_top_bar.add_theme_constant_override("separation", gap)
	_top_resources.add_theme_constant_override("separation", 0 if compact else 7)
	var full := get_viewport_rect().size
	var safe := UiTheme.safe_rect(full)
	var row := UiTheme.row_area(full, safe, safe.position.y, safe.position.y + maxf(UiTheme.sp(58), _top_bar.get_combined_minimum_size().y + margin))
	_top_bar.offset_left = margin + row.position.x - safe.position.x
	_top_bar.offset_right = -margin + row.end.x - safe.end.x
	_top_bar.offset_top = UiTheme.sp(2) if compact else 0
	_top_bar.offset_bottom = _top_bar.offset_top + _top_bar.get_combined_minimum_size().y
	status_bar_changed.emit()
	queue_redraw()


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
	var mail := _unread_badge.get_parent() as Button
	var icon := mail.get_child(0) as CenterContainer
	if not _unread_badge.visible:
		icon.position = Vector2.ZERO
		return
	if mail.size.x <= 0 or mail.size.y <= 0:
		return
	var unit := minf(mail.size.x, mail.size.y)
	var badge_size := _unread_badge.get_combined_minimum_size()
	badge_size.x = maxf(badge_size.x, badge_size.y)
	var factor := minf(1.0, minf(mail.size.x * 0.62 / badge_size.x, unit * 0.38 / badge_size.y))
	_unread_badge.size = badge_size
	_unread_badge.scale = Vector2.ONE * factor
	var inset := unit * 0.07
	_unread_badge.position = Vector2(mail.size.x - inset - badge_size.x * factor, inset)
	icon.position = Vector2(-0.08, 0.09) * unit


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
	if count <= 0:
		if badge != null:
			badge.hide()
		return
	var tall := roundi((17.0 if UiTheme.narrow_layout() else 21.0) * get_viewport_rect().size.x / maxf(UiTheme.window_size().x, 1))
	if badge == null:
		badge = UiTheme.a_label("", roundi(tall * 0.62), Color.WHITE, true)
		badge.name = "NavBadge"
		var pill := StyleBoxFlat.new()
		pill.bg_color = Color("#d9534f")
		pill.set_corner_radius_all(64)
		pill.content_margin_left = tall * 0.28
		pill.content_margin_right = tall * 0.28
		badge.add_theme_stylebox_override("normal", pill)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(badge)
	badge.text = str(count) if count < 100 else "99+"
	badge.show()
	# Pastille entière dans le coin du bouton ; à côté du témoin d'arrêt quand il y en a un.
	var wide := maxf(tall, badge.get_combined_minimum_size().x)
	var right := -tall * (1.15 if company and _company_idle else 0.3)
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_right = right
	badge.offset_left = right - wide
	badge.offset_top = tall * 0.25
	badge.offset_bottom = badge.offset_top + tall


func _resource_button(id: String, caption: String, target: String, content: Control, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.flat = true
	button.accessibility_name = caption
	button.tooltip_text = caption
	if not target.is_empty():
		button.set_meta("tut", target)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Control in content.find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit := func() -> void:
		button.custom_minimum_size = content.get_combined_minimum_size().max(Vector2.ONE * UiTheme.tap())
	content.minimum_size_changed.connect(fit)
	fit.call()
	button.pressed.connect(action)
	return button


func _coin(texture: Texture2D) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = Vector2.ONE * UiTheme.fs(55, 18 if _narrow_status_bar() else 23)
	image.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image


func _counter(icon: Control, label: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", UiTheme.fs(8, 1 if _narrow_status_bar() else 3))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	row.add_child(label)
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
	_nav_row = HBoxContainer.new()
	UiTheme.ignore_mouse(_nav_row)
	_nav_row.add_theme_constant_override("separation", 14)
	add_child(_nav_row)
	_nav_row.item_rect_changed.connect(queue_redraw)
	_anchor_bottom_center(_nav_row, 0)
	set_nav(NAV)


## Remplace les boutons du menu du bas : items = [[id, texte, UiIcon.Kind, "#couleur"], …].
func set_nav(items: Array, active: String = "") -> void:
	_nav_items = items
	_nav_shape = UiTheme.window_size()
	var full := get_viewport_rect().size
	var safe := UiTheme.safe_rect(full)
	var band := _nav_area(full, safe)
	_nav_width = band.size.x
	var landscape := _landscape_parcel()
	_anchor_bottom_center(_nav_row, 0)
	_center_nav(band, safe)
	_nav_row.add_theme_constant_override("separation", UiTheme.sp(3))
	_base_nav = active if active != "" else "map"
	for c in _nav_row.get_children():
		_nav_row.remove_child(c)
		c.queue_free()
	_nav_buttons.clear()
	# Téléphone : tous les boutons s'élargissent juste assez pour que le plus long libellé tienne dans sa boîte.
	var px := get_viewport_rect().size.x / maxf(UiTheme.window_size().x, 1)
	var nav_w := minf(143 if not UiTheme.narrow_layout() else 112, UiTheme.window_size().x / (items.size() + 1)) * px
	if UiTheme.compact_mode():
		for spec in items:
			var tw: float = UiTheme.bold_font().get_string_size(str((spec as Array)[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, UiTheme.fs(18, 9)).x
			nav_w = maxf(nav_w, tw + 28.0)
	var world_face := not _parcel_mode or not UiTheme.compact_mode()   # sur PC, la parcelle garde la barre du monde
	if world_face:
		var safe_width := _nav_width / maxf(px, .001)
		nav_w = (safe_width - 16) * (.16 if UiTheme.narrow_layout() else .12) * px
		_nav_row.add_theme_constant_override("separation", 0)
	if UiTheme.narrow_layout() and items.size() > 0:
		var gaps := _nav_row.get_theme_constant("separation") * (items.size() - 1)
		nav_w = minf(nav_w, floorf((_nav_width - gaps) / items.size()))
	for spec in items:
		var id: String = str((spec as Array)[0])
		var b := Button.new()
		b.custom_minimum_size = Vector2(nav_w, (53 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().y * 0.082, 64, 84)) * px)
		if world_face:
			b.custom_minimum_size.y = (54 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().y * .085, 56, 90)) * px
		UiTheme.style_button(b, UiTheme.NAVY_LIGHT)
		_nav_face(b, id == _base_nav)
		var col := BoxContainer.new()
		col.vertical = UiTheme.narrow_layout()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		col.offset_bottom -= 6.0
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 2 if col.vertical else roundi(8 * px))
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon: Control
		if not world_face and NAV_ART.has(id):
			var illustration := TextureRect.new()
			illustration.texture = nav_texture(id)
			illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			illustration.custom_minimum_size = Vector2(UiTheme.fs(40,32),UiTheme.fs(40,22))
			illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon = illustration
		else:
			var kind: UiIcon.Kind = (spec as Array)[2]
			if id in ["p:upgrade", "p:zone", "p:build"]:
				kind = UiIcon.Kind.PICKAXE
			icon = UiIcon.make(kind, UiTheme.sp(18) if landscape else UiTheme.fs(36,22))
		if world_face:
			icon.custom_minimum_size = Vector2.ONE * (19 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().x*.016, 21, 28)) * px
		icon.name = "NavigationIcon"
		icon.modulate = ScreenModal.GOLD if world_face and id == _base_nav else Color.WHITE
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var name_label: Label = UiTheme.label(str((spec as Array)[1]), UiTheme.fs(18,9), UiTheme.A_ACTION if id == _base_nav else UiTheme.A_TEXT, 4)
		name_label.name = "Caption"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if landscape:
			name_label.add_theme_font_size_override("font_size", UiTheme.sp(12))
			name_label.add_theme_constant_override("outline_size", 0)
		if world_face:
			name_label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
			name_label.add_theme_font_size_override("font_size", roundi(px * (11 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().x*.0096, 13, 17))))
			name_label.add_theme_constant_override("outline_size", 0)
			col.offset_top = 0
			col.offset_bottom = 0
		col.add_child(name_label)
		b.accessibility_name = name_label.text
		b.add_child(col)
		b.pressed.connect(func() -> void: nav_pressed.emit(id))
		b.set_meta("tut", "nav_" + id)   # cible du tutoriel
		_nav_row.add_child(b)
		_nav_buttons[id] = b
		_apply_nav_badge(id)
	_center_nav(band, safe)   # la rangée peut avoir gardé la largeur de l'ancien menu


func highlight_nav(id: String = "") -> void:
	var active := id if _nav_buttons.has(id) else _base_nav
	for key: String in _nav_buttons:
		var button: Button = _nav_buttons[key]
		_nav_face(button, key == active)
		var icon := button.find_child("NavigationIcon", true, false) as Control
		if icon and (not _parcel_mode or not UiTheme.compact_mode()):
			icon.modulate = ScreenModal.GOLD if key == active else Color.WHITE
		var caption := button.find_child("Caption", true, false) as Label
		caption.add_theme_color_override("font_color", UiTheme.A_ACTION if key == active else UiTheme.A_TEXT)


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
	_fit_map_filter()


func _landscape_parcel() -> bool:
	return _parcel_mode and UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1


func _nav_face(button: Button, active: bool) -> void:
	var face := UiTheme.a_box(ScreenModal.RAISED if active else ScreenModal.BAR, ScreenModal.LINE, 0, 3, 0)
	face.set_border_width_all(0)
	face.border_width_left = 1
	if active:
		face.border_color = Color("#e8cb94")
		face.border_width_top = UiTheme.sp(2)
	for state in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(state, face)


func _draw() -> void:
	if not is_instance_valid(_top_bar) or not is_instance_valid(_nav_row):
		return
	# Les cibles restent dans le HUD sûr. Seul le fond va jusqu'aux bords physiques.
	var full := get_viewport_rect().size
	var origin := -global_position
	var top := status_bottom() - global_position.y
	var bottom := _nav_row.position.y
	draw_rect(Rect2(origin, Vector2(full.x, top - origin.y)), ScreenModal.BAR)
	draw_rect(Rect2(origin.x, bottom, full.x, origin.y + full.y - bottom), ScreenModal.BAR)
	for y in [top, bottom]:
		draw_line(Vector2(origin.x, y), Vector2(origin.x + full.x, y), ScreenModal.LINE, UiTheme.sp(1))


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
	_parcel_filter.set_available(true)
	_parcel_filter.changed.connect(func(hidden: Dictionary) -> void: parcel_filter_changed.emit(hidden))
	_parcel_filter.opened.connect(hide_card)
	add_child(_parcel_filter)


func _fit_map_filter() -> void:
	if not is_instance_valid(_parcel_filter):
		return
	var center_shift := get_viewport_rect().size.x * 0.5 - global_position.x - size.x * 0.5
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


## Bas du bandeau en coordonnées du viewport, utilisé pour placer le filtre de la carte.
func top_inset() -> float:
	return _top_bar.get_global_rect().end.y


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
		_server_chip.position = _back_button.position + Vector2(0, 0 if on_globe else UiTheme.sp(48))
		_server_chip.size = Vector2(UiTheme.sp(172 if on_globe else 92), UiTheme.sp(44))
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
	var w: float = UiTheme.sp(68) if square else UiTheme.fs(164, 60)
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
	_nav_row.item_rect_changed.connect(func() -> void:
		var px := size.x / maxf(UiTheme.window_size().x, 1)
		_shop_tab.offset_bottom = -_nav_row.size.y - 12 * px
		_shop_tab.offset_top = _shop_tab.offset_bottom - (h if square else 44 * px)
		_shop_tab.offset_left = _shop_tab.offset_right - (w if square else 104 * px))
	card_changed.connect(_update_shop_tab)


## Masqué dans la vue parcelle et, sur téléphone, quand la fiche occupe le coin inférieur droit.
func _update_shop_tab() -> void:
	if _shop_tab != null:
		_shop_tab.visible = not _parcel_mode and not (_card.visible and _card.on_right and UiTheme.compact_mode())


## Bord droit de la fiche ouverte à gauche sur téléphone, sinon 0.
func map_left() -> float:
	return _card.get_global_rect().end.x if _card.visible and not _card.on_right and UiTheme.compact_mode() else 0.0


## Bord gauche de ce qui occupe le coin inférieur droit (boutique ou fiche), en coordonnées du viewport.
func map_right() -> float:
	return (_shop_tab if _shop_tab.visible else _card).get_global_rect().position.x
