class_name Hud
extends Control
## Interface de jeu façon jeu mobile : la carte occupe tout l'écran, avec par-dessus
## une barre du haut (profil, ressources, actions), une barre de navigation en bas
## et une fiche flottante (région / parcelle). Aucun état de jeu ici : le HUD
## affiche ce qu'on lui donne et émet des signaux.

signal nav_pressed(id: String)
signal back_pressed()
signal action_pressed(kind: String, parcel_id: int)
signal purchase_requested(parcel_id: int, price_cents: int, rank: int)
signal modal_choice(id: String)
signal card_changed()
signal status_bar_changed()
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
var _modal: Control
var _tokens_label: Label
var _back_button: Button
var _card: PanelContainer
var _card_box: VBoxContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _conn: PanelContainer = null     # bandeau de connexion (monde en ligne) : « Reconnexion… », actions en attente
var _conn_label: Label = null
var _shop_tab: Button = null         # onglet « Boutique », coin inférieur droit
var _card_tween: Tween
var _nav_row: HBoxContainer
var _nav_buttons: Dictionary = {}
var _nav_items: Array = []
var _nav_shape := Vector2.ZERO
var _nav_width := -1.0
var _base_nav := "map"
var _nav_badges: Dictionary = {}
var _company_idle := false
var _help_slot: VBoxContainer = null
var _card_pid := -1
var _terrain_details_open := false
var _other_activities_open := false
var _terrain_scroll: ScrollContainer
var _parcel_card: bool = false
var _k: float = 1.0          # facteur d'unités : 1 sur grand écran, 1/échelle sur écran compact (pour garder des cibles de 44 px)
var _compact: bool = false


func _ready() -> void:
	add_to_group("world_navigation")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top_bar()
	_build_nav()
	_build_back()
	_build_parcel_filter()
	_build_card()
	_build_toast()
	_build_connection_banner()
	_build_shop_tab()
	resized.connect(_fit_preview, CONNECT_DEFERRED)
	resized.connect(_fit_map_filter, CONNECT_DEFERRED)
	card_changed.connect(_fit_map_filter)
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
	_toast.visible = true
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func() -> void: _toast.visible = false)


func hide_card() -> void:
	_card_pid = -1
	_card.visible = false
	_parcel_card = false
	_help_slot = null
	card_changed.emit()


## Emplacement réel de l'aide dans la fiche de parcelle (au-dessus des actions) ; null si aucune fiche de parcelle n'est ouverte.
func help_slot() -> VBoxContainer:
	if _card.visible and _parcel_card and _help_slot != null and is_instance_valid(_help_slot):
		return _help_slot
	return null


func is_compact() -> bool:
	return _compact


func ui_k() -> float:
	return _k


func _measure() -> void:
	var win: Vector2 = UiTheme.window_size()
	var sc: float = maxf(minf(win.x / 1920.0, win.y / 1080.0), 0.1)
	_compact = win.x < 1100.0
	_k = (1.0 / sc) if _compact else 1.0


## Taille en unités de conception : les valeurs de la maquette (px écran) sont multipliées par _k sur écran compact.
func _s(px: float) -> int:
	return int(round(px * _k))


## Fiche docked à droite (parcelle) ou flottante (région).
func _layout_card(docked: bool) -> void:
	_measure()
	_parcel_card = docked
	if docked and _compact and UiTheme.window_size().aspect() > 1:
		var w := roundf(size.x * 0.33)
		_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_card.custom_minimum_size = Vector2(w, 0)
		_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_card.offset_right = -_s(5)
		_card.offset_left = _card.offset_right - w
		_card.offset_bottom = _nav_row.position.y - size.y - _s(4)
	elif docked:
		var w: float = 360.0 * _k if _compact else 570.0
		_card.custom_minimum_size = Vector2(w, 0)
		_card.anchor_left = 1.0
		_card.anchor_right = 1.0
		_card.anchor_top = 0.0
		_card.anchor_bottom = 1.0
		_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_card.grow_vertical = Control.GROW_DIRECTION_BOTH
		_card.offset_right = -16.0
		_card.offset_left = -16.0 - w
		_card.offset_top = float(UiTheme.sp(60)) if _compact else 112.0   # téléphone : sous la barre du haut
		_card.offset_bottom = -150.0 if _compact else -160.0
	else:
		_card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 28))
		_card.custom_minimum_size = Vector2(UiTheme.sp(215) if UiTheme.compact_mode() else 480, 0)
		_card.anchor_left = 1.0
		_card.anchor_right = 1.0
		_card.anchor_top = 0.5
		_card.anchor_bottom = 0.5
		_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_card.grow_vertical = Control.GROW_DIRECTION_BOTH
		_card.offset_left = -24.0
		_card.offset_right = -24.0
		_card.offset_top = -20.0
		_card.offset_bottom = 20.0


func is_card_open() -> bool:
	return _card.visible


## biomes : Array de [nom, Color].
func show_region(region_name: String, available: int, biomes: Array) -> void:
	_reset_card()
	_layout_card(false)
	_card_box.add_child(_header(region_name, UiTheme.ORANGE, UiIcon.make(UiIcon.Kind.MAP, 54)))
	var count_row := HBoxContainer.new()
	count_row.add_theme_constant_override("separation", 12)
	count_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_region_count = UiTheme.label(str(available), 56, UiTheme.GOLD, 8)
	count_row.add_child(_region_count)
	var tail: Label = UiTheme.label("parcelles\ndisponibles", 22, UiTheme.TEXT, 5)
	tail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count_row.add_child(tail)
	_card_box.add_child(count_row)
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	for b in biomes:
		flow.add_child(UiTheme.chip(str((b as Array)[0]), (b as Array)[1]))
	_card_box.add_child(flow)
	var hint: Label = UiTheme.label("Touche un rond pour voir la parcelle.", 18, UiTheme.TEXT_SOFT, 3)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_box.add_child(hint)
	_help_slot = null
	_pop()
	card_changed.emit()


## info : title, id, region, biome, biome_color, family, family_color, family2, family2_color,
## rarity, rarity_color, mode ("purchase"/"system_auction"), required_level, can_acquire.
## Fiche « Atlas » : métier / biome, parcelle, disponibilité, détails, aide (emplacement réel), puis actions toujours visibles.
func show_parcel(info: Dictionary) -> void:
	var same_parcel := _card_pid == int(info.id) and _parcel_card
	var scroll_pos := _terrain_scroll.scroll_vertical if same_parcel and is_instance_valid(_terrain_scroll) else 0
	if not same_parcel:
		_other_activities_open = false
		_terrain_details_open = false
	_card_pid = int(info.id)
	var narrow := UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1
	_reset_card(narrow)
	_layout_card(true)
	var k: float = _k
	var pid: int = int(info["id"])
	var owned_here: bool = bool(info.get("owned", false))
	var action: String = str(info.get("action", "blocked"))
	_card.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, _s(7 if narrow else 16)))
	_card_box.add_theme_constant_override("separation", _s(4 if _compact else 8))
	# --- zone défilante : métier, parcelle, disponibilité, détails
	var scroll := ParcelLandscape.PreviewScroll.new()
	_terrain_scroll = scroll
	if scroll_pos > 0:
		scroll.set_deferred("scroll_vertical", scroll_pos)
	UiTheme.touch_scroll(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_box.add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", _s(3 if narrow else (12 if _compact else 20)))
	scroll.add_child(pad)
	var body := ParcelLandscape.new()
	var art := ParcelLandscape.for_parcel(pid, int(info.get("biome_id", -1)))
	if narrow:
		scroll.landscape = art
		if art != null:
			pad.add_theme_constant_override("margin_left", _s(5))
	else:
		body.landscape = art
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", _s(3 if _compact else 12))
	pad.add_child(body)
	if art != null:
		var theme := Theme.new()
		theme.set_color("font_outline_color", "Label", UiTheme.A_BG)
		theme.set_constant("outline_size", "Label", _s(2 if _compact else 3))
		body.theme = theme
	var top := HBoxContainer.new()
	body.add_child(top)
	var crumb: String = str(info["family"]) + ("  /  " + str(info["family2"]) if str(info["family2"]) != "" else "") + "  /  " + str(info["biome"])
	var cl: Label = UiTheme.a_label(crumb.to_upper(), _s(11 if _compact else 20), UiTheme.A_ACTION, true)
	cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not narrow:
		top.add_child(cl)
	var close: Button = Button.new()
	close.text = "✕"
	close.tooltip_text = "Fermer la fiche"
	close.custom_minimum_size = Vector2(UiTheme.min_target(1.0 / k if _compact else 1.0), UiTheme.min_target(1.0 / k if _compact else 1.0))
	UiTheme.atlas_button(close, "secondary", close.custom_minimum_size.y, _s(14 if _compact else 22))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "parcel_preview_close")
	close.pressed.connect(hide_card)
	close.visible = not _compact   # écran compact : on referme par la carte, le menu ou Retour
	top.add_child(close)
	var heading := str(info.get("short_title", info.title)) if _compact else str(info.title)
	var tl: Label = UiTheme.a_label(heading, _s(16 if narrow else (22 if _compact else 52)), UiTheme.A_TEXT, true)
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if narrow:
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(tl)
		top.move_child(tl, 0)
	else:
		body.add_child(tl)
	# disponibilité : pictogramme + texte (information, pas un bouton)
	var st_kind: UiIcon.Kind = UiIcon.Kind.PIN
	var st_text: String = "Libre · achetable"
	if owned_here:
		st_kind = UiIcon.Kind.STAR
		st_text = "À toi"
	elif info.get("foreign_owner", false):
		st_kind = UiIcon.Kind.LOCK
		st_text = "Occupée · %s" % str(info.owner_text)
	elif action == "blocked":
		st_kind = UiIcon.Kind.LOCK
		st_text = "Libre · verrouillée"
	elif action == "bid":
		st_kind = UiIcon.Kind.HAMMER
		st_text = "Libre · aux enchères"
	if info.get("sale_id","") != "":
		st_kind = UiIcon.Kind.HAMMER
		st_text = "Aux enchères · " + str(info.get("sale_price",""))
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", _s(8))
	srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	srow.add_child(UiIcon.make(st_kind, _s(14 if _compact else 30)))
	var sl: Label = UiTheme.a_label(st_text, _s(14 if _compact else 26), UiTheme.A_ACTION, true)
	if narrow:
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	srow.add_child(sl)
	if not _compact:
		body.add_child(srow)
	# bâtiments : phrase courte + détail à la demande
	var details := VBoxContainer.new()
	if narrow:
		details.add_child(cl)
	var extended := details if narrow else body
	var buildings: Array = info.get("adapted", [])
	for bonus: String in info.get("bonuses", []):
		var bonus_label := UiTheme.a_label(bonus, _s(13 if _compact else 22), UiTheme.A_ACTION, true)
		bonus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		extended.add_child(bonus_label)
	var built: Dictionary = info.get("building", {})
	if owned_here and not built.is_empty():
		if narrow:
			var activity := UiTheme.a_label("%s · %s" % [built.name, built.status], _s(13), UiTheme.A_TEXT)
			activity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_child(activity)
		else:
			body.add_child(_a_row("Bâtiment", str(built["name"])))
			body.add_child(_a_row("État", str(built["status"])))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, _s(6))
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = float(built["ratio"])
		bar.add_theme_stylebox_override("background", _flat(UiTheme.A_BG, 2))
		bar.add_theme_stylebox_override("fill", _flat(UiTheme.A_ACTION, 2))
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		extended.add_child(bar)
		var recipe_font := _s(12 if _compact else 20)
		if built.get("recipe", {}).is_empty():
			var rt := UiTheme.a_label(str(built["recipe_text"]), recipe_font, UiTheme.A_SOFT)
			rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			extended.add_child(rt)
		else:
			extended.add_child(ProductPortrait.recipe(built.recipe, built.recipe_suffix, recipe_font))
		extended.add_child(_a_row("Équipe", "%s · niveau %d" % [str(built.get("team_text", "")), int(built.get("level", 1))]))
	elif not buildings.is_empty():
		extended.add_child(UiTheme.a_label("Bâtiments adaptés", _s(12 if _compact else 20), UiTheme.A_SOFT, true))
		var bl := UiTheme.a_label(str(info.recommendation), _s(16 if _compact else 24), UiTheme.A_TEXT, true)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		extended.add_child(bl)
	if _compact:
		body.add_child(srow)
	# détails du terrain (repliés sur écran compact)
	details.add_theme_constant_override("separation", _s(4))
	details.visible = not _compact or _terrain_details_open
	body.add_child(details)
	if heading != str(info.title):
		var full_title := UiTheme.a_label(str(info.title), _s(14), UiTheme.A_TEXT)
		full_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(full_title)
	details.add_child(_a_row("Région", str(info.get("region", ""))))
	details.add_child(_a_row("Rareté", "Rareté " + str(info["rarity"])))
	details.add_child(_a_row("Propriétaire", str(info.get("owner_text", "")) if owned_here or info.get("foreign_owner",false) else "Aucun"))
	details.add_child(_a_row("Niveau requis", str(info.get("required_level", 1))))
	if not buildings.is_empty():
		details.add_child(UiTheme.a_label("Bâtiments adaptés", _s(12 if _compact else 20), UiTheme.A_SOFT, true))
		_add_construction_rows(details, buildings)
	var others: Array = info.get("others", [])
	if not others.is_empty():
		var more := Button.new()
		more.text = "Autres activités autorisées"
		more.toggle_mode = true
		more.button_pressed = _other_activities_open
		UiTheme.atlas_button(more, "secondary", UiTheme.tap(), _s(13 if _compact else 20))
		details.add_child(more)
		var other_rows := VBoxContainer.new()
		details.add_child(other_rows)
		if _other_activities_open:
			_add_construction_rows(other_rows, others)
		more.toggled.connect(func(open: bool) -> void:
			_other_activities_open = open
			if open and other_rows.get_child_count() == 0:
				_add_construction_rows(other_rows, others)
			other_rows.visible = open)
	var toggle: Button = Button.new()
	toggle.flat = true
	toggle.text = "Masquer les détails ‹" if details.visible else "Détails du terrain ›"
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.custom_minimum_size.y = UiTheme.min_target(1.0 / k if _compact else 1.0)
	UiTheme.atlas_button(toggle, "secondary", toggle.custom_minimum_size.y, _s(13 if _compact else 20))
	toggle.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	toggle.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	toggle.add_theme_color_override("font_color", UiTheme.A_TEXT)
	toggle.add_theme_color_override("font_hover_color", UiTheme.A_ACTION)
	toggle.visible = _compact
	toggle.pressed.connect(func() -> void:
		details.visible = not details.visible
		_terrain_details_open = details.visible
		toggle.text = "Masquer les détails ‹" if details.visible else "Détails du terrain ›")
	body.add_child(toggle)
	if narrow:
		body.move_child(toggle, details.get_index())
	# --- aide (emplacement réel du layout) puis actions
	_help_slot = VBoxContainer.new()
	_help_slot.add_theme_constant_override("separation", 0)
	_card_box.add_child(_help_slot)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", _s(4 if _compact else 8))
	_card_box.add_child(actions)
	var min_h: float = maxf(UiTheme.min_target(1.0 / k if _compact else 1.0), 44.0 if _compact else 60.0)
	var auction: bool = info.get("sale_id","") != ""
	if auction:
		actions.add_child(_a_action("Aux enchères", "", UiIcon.Kind.HAMMER, "primary", min_h, func() -> void: action_pressed.emit("auction", pid), "auction"))
	if owned_here:
		actions.add_child(_a_action("Ouvrir la parcelle", "", UiIcon.Kind.PIN, "primary", min_h, func() -> void: action_pressed.emit("view", pid), "open"))
	else:
		actions.add_child(_a_action("Voir la parcelle", "", UiIcon.Kind.PIN, "secondary", min_h, func() -> void: action_pressed.emit("view", pid), "view"))
		match "auction" if auction else action:
			"auction":
				pass
			"acquire":
				actions.add_child(_a_action("Acquérir", str(info["price_text"]), UiIcon.Kind.COINS, "primary", min_h, func() -> void: purchase_requested.emit(pid, int(info.price), int(info.rank)), "acquire"))
			"bid":
				actions.add_child(_a_action("Enchérir", "", UiIcon.Kind.HAMMER, "primary", min_h, func() -> void: action_pressed.emit("bid", pid), "bid"))
			_:
				var lock: Button = _a_action(str(info["blocked_text"]), "", UiIcon.Kind.LOCK, "locked", min_h, Callable(), "locked")
				lock.disabled = true
				actions.add_child(lock)
	if narrow:
		# La barre d’actions reste fixe. Seul le résumé et ses détails peuvent défiler.
		body.minimum_size_changed.connect(_fit_preview, CONNECT_DEFERRED)
		_card_box.minimum_size_changed.connect(_fit_preview, CONNECT_DEFERRED)
		_fit_preview.call_deferred()
	if not same_parcel or not _card.visible:
		_pop()
	card_changed.emit()


func _fit_preview() -> void:
	if not _parcel_card or not is_instance_valid(_terrain_scroll) or not _card_box.is_ancestor_of(_terrain_scroll):
		return
	if not UiTheme.compact_mode() or UiTheme.window_size().aspect() <= 1:
		return
	var bottom := _nav_row.position.y - _s(4)
	var max_height := maxf(_s(96), bottom - (top_inset() - global_position.y) - _s(4))
	var content := _terrain_scroll.get_child(0) as Control
	var height := minf(max_height, _card.get_combined_minimum_size().y + content.get_combined_minimum_size().y + _s(3))
	_card.offset_right = -_s(5)
	_card.custom_minimum_size.x = roundf(size.x * 0.33)
	_card.offset_left = _card.offset_right - _card.custom_minimum_size.x
	_card.offset_bottom = bottom - size.y
	_card.offset_top = _card.offset_bottom - height


func _add_construction_rows(parent: Control, rows: Array) -> void:
	for building: Dictionary in rows:
		parent.add_child(_a_row(str(building.name), "Niv. %d" % building.level))


func _a_row(key: String, value: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var kl: Label = UiTheme.a_label(key, _s(12 if _compact else 21), UiTheme.A_SOFT)
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(kl)
	var vl: Label = UiTheme.a_label(value, _s(12 if _compact else 21), UiTheme.A_TEXT, true)
	if _compact:
		vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		kl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r.add_child(vl)
	return r


## Bouton d'action Atlas : pièce / pictogramme à gauche, libellé, montant aligné à droite. Les enfants décoratifs
## ignorent la souris : le clic atteint toujours le bouton lui-même.
func _a_action(text: String, amount: String, kind: UiIcon.Kind, role: String, min_h: float, cb: Callable, tag: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, min_h)
	b.tooltip_text = text if amount == "" else "%s · %s" % [text, amount]
	b.set_meta("atlas_action", tag)
	UiTheme.atlas_button(b, role, min_h, _s(15 if _compact else 26))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, _s(8 if _compact else 16))
	row.add_theme_constant_override("separation", _s(8))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var ic: UiIcon = UiIcon.make(kind, _s(16 if _compact else 32))
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var tl: Label = UiTheme.a_label(text, _s(15 if _compact else 26), UiTheme.A_BG if role == "primary" else (UiTheme.A_SOFT if role == "locked" else UiTheme.A_TEXT), true)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tl.clip_text = true
	row.add_child(tl)
	if amount != "":
		var al: Label = UiTheme.a_label(amount, _s(15 if _compact else 26), UiTheme.A_BG, true)
		al.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(al)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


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
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 30))
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(620, 0)
	box.add_theme_constant_override("separation", 18)
	card.add_child(box)
	var t: Label = UiTheme.label(title, 36, UiTheme.GOLD, 8)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var m: Label = UiTheme.label(text, 22, UiTheme.TEXT, 4)
	m.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(m)
	for c in choices:
		var id: String = str((c as Array)[0])
		var b := Button.new()
		b.text = str((c as Array)[1])
		b.custom_minimum_size = Vector2(0, 68)
		UiTheme.style_button(b, (c as Array)[2], 22)
		b.add_theme_font_size_override("font_size", 28)
		if id == "close":
			b.set_meta("tut", "modal_close")
		b.pressed.connect(func() -> void:
			hide_modal()
			modal_choice.emit(id))
		box.add_child(b)
	add_child(_modal)


func hide_modal() -> void:
	if _modal != null:
		_modal.queue_free()
		_modal = null


# --- Construction ------------------------------------------------------------

func _manage_button(pid: int, text: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 72)
	UiTheme.style_button(b, UiTheme.BLUE, 20)
	b.text = text
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(func() -> void: action_pressed.emit("view", pid))
	return b


func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	return s


func _icon_button(kind: UiIcon.Kind, color: Color, px: float, icon_px: float = 0.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(px, px)
	UiTheme.style_button(b, color, 20)
	var icon: UiIcon = UiIcon.make(kind, icon_px if icon_px > 0.0 else px * 0.6)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(px * 0.2))
	icon.offset_bottom -= 4.0
	if kind == UiIcon.Kind.HOME:
		icon.self_modulate = b.get_theme_color("font_color")
	b.add_child(icon)
	return b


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
	if badge == null:
		badge = UiTheme.a_label("", UiTheme.fs(19, 12), Color.WHITE, true)
		badge.name = "NavBadge"
		badge.add_theme_stylebox_override("normal", UiTheme.a_box(UiTheme.RED, UiTheme.A_BG, 0, 32, 5))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_child(badge)
		badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		badge.offset_top = -6.0
		badge.offset_right = 6.0
	# Conserver le compteur de l’historique à côté du témoin d’état.
	if company:
		badge.offset_right = -UiTheme.sp(17) if _company_idle else 6.0
		badge.offset_left = badge.offset_right
	badge.text = str(count) if count < 100 else "99+"
	badge.show()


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
	if not _parcel_mode:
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
		if not _parcel_mode:
			b.custom_minimum_size.y = (54 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().y * .085, 56, 90)) * px
		UiTheme.style_button(b, UiTheme.NAVY_LIGHT)
		_nav_face(b, id == _base_nav)
		var col := BoxContainer.new()
		col.vertical = UiTheme.narrow_layout()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		col.offset_bottom -= 6.0
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon: Control
		if _parcel_mode and NAV_ART.has(id):
			var illustration := TextureRect.new()
			illustration.texture = nav_texture(id)
			illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			illustration.custom_minimum_size = Vector2(UiTheme.fs(40,32),UiTheme.fs(40,22))
			illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
			icon = illustration
		else:
			var kind: UiIcon.Kind = (spec as Array)[2]
			if landscape and id in ["p:upgrade", "p:zone", "p:build"]:
				kind = UiIcon.Kind.PICKAXE
			icon = UiIcon.make(kind, UiTheme.sp(18) if landscape else UiTheme.fs(36,22))
		if not _parcel_mode:
			icon.custom_minimum_size = Vector2.ONE * (19 if UiTheme.narrow_layout() else clampf(UiTheme.window_size().x*.016, 21, 28)) * px
		icon.name = "NavigationIcon"
		icon.modulate = ScreenModal.GOLD if not _parcel_mode and id == _base_nav else Color.WHITE
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var name_label: Label = UiTheme.label(str((spec as Array)[1]), UiTheme.fs(18,9), UiTheme.A_ACTION if id == _base_nav else UiTheme.A_TEXT, 4)
		name_label.name = "Caption"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if landscape:
			name_label.add_theme_font_size_override("font_size", UiTheme.sp(12))
			name_label.add_theme_constant_override("outline_size", 0)
		if not _parcel_mode:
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


func highlight_nav(id: String = "") -> void:
	var active := id if _nav_buttons.has(id) else _base_nav
	for key: String in _nav_buttons:
		var button: Button = _nav_buttons[key]
		_nav_face(button, key == active)
		var icon := button.find_child("NavigationIcon", true, false) as Control
		if not _parcel_mode and icon:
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
		_card.visible = false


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
var _region_count: Label   # nombre de parcelles disponibles de la fiche de région (suit le filtre)
var _top_bar: HBoxContainer
var _top_resources: HBoxContainer
var _parcel_mode: bool = false


func _build_parcel_filter() -> void:
	_parcel_filter = ParcelFilter.new()
	_parcel_filter.top_provider = top_inset
	_parcel_filter.set_available(true)
	_parcel_filter.changed.connect(func(hidden: Dictionary) -> void: parcel_filter_changed.emit(hidden))
	add_child(_parcel_filter)


func _fit_map_filter() -> void:
	if not is_instance_valid(_parcel_filter) or not is_instance_valid(_card):
		return
	if _parcel_card and _card.visible and UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1:
		_parcel_filter.offset_left = _back_button.get_rect().end.x + _s(4) if _back_button.visible else 0
		_parcel_filter.offset_right = -roundf(size.x * 0.33) - _s(9)
	else:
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


## Referme la liste de filtres si elle est ouverte (Retour / Échap) ; vrai si elle l'était.
func set_region_count(n: int) -> void:
	if _region_count != null and is_instance_valid(_region_count) and _region_count.is_inside_tree():
		_region_count.text = str(n)


func filter_open() -> bool:
	return _parcel_filter != null and _parcel_filter.is_open()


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


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 28))
	_card.custom_minimum_size = Vector2(UiTheme.sp(215) if UiTheme.compact_mode() else 480, 0)
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.anchor_top = 0.5
	_card.anchor_bottom = 0.5
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card.offset_left = -24.0
	_card.offset_right = -24.0
	_card.offset_top = -20.0
	_card.offset_bottom = 20.0
	_card.visible = false
	add_child(_card)
	UiTheme.mobile_fit(_card)   # téléphone : textes lisibles (les lignes ajoutées ensuite aussi)


func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY_DARK, 22))
	_toast_label = UiTheme.label("", 22)
	_toast.add_child(_toast_label)
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.offset_top = 130.0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.visible = false
	add_child(_toast)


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
	var square := UiTheme.phone_layout() and UiTheme.window_size().aspect() > 1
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


## Masqué dans la vue parcelle et quand la fiche de parcelle est ancrée à droite : ils occupent le coin inférieur droit.
func _update_shop_tab() -> void:
	if _shop_tab != null:
		_shop_tab.visible = not _parcel_mode and not (_card.visible and _parcel_card)


# --- Fiche -------------------------------------------------------------------

func _reset_card(explicit_mobile_sizes: bool = false) -> void:
	if _card_box != null:
		_card.remove_child(_card_box)
		_card_box.queue_free()
	_card_box = VBoxContainer.new()
	if explicit_mobile_sizes:
		_card_box.set_meta("mfit_skip", true)
	_card_box.add_theme_constant_override("separation", 14)
	_card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_card_box)


func _header(title: String, color: Color, icon: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var s: StyleBoxFlat = UiTheme.box(color, 20, 5, color.darkened(0.5), false)
	s.content_margin_top = 8
	s.content_margin_bottom = 8 + 5
	p.add_theme_stylebox_override("panel", s)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var t: Label = UiTheme.label(title, 28, UiTheme.TEXT, 6)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(t)
	var close: Button = _icon_button(UiIcon.Kind.CLOSE, UiTheme.RED, 50, 28)
	close.set_meta("tut", "parcel_preview_close")
	close.pressed.connect(hide_card)
	row.add_child(close)
	p.add_child(row)
	return p


func _row(kind: UiIcon.Kind, key: String, value: String) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(UiIcon.make(kind, 34))
	var k: Label = UiTheme.label(key, 20, UiTheme.TEXT_SOFT, 3)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(k)
	var v: Label = UiTheme.label(value, 22, UiTheme.TEXT, 4)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(v)
	return r


func _style_action(b: Button, color: Color, kind: UiIcon.Kind, text: String) -> void:
	UiTheme.style_button(b, color, 24)
	b.text = "      " + text
	b.add_theme_font_size_override("font_size", 30)
	var icon: UiIcon = UiIcon.make(kind, 46)
	icon.position = Vector2(24, 13)
	b.add_child(icon)


func _pop() -> void:
	_card.visible = true
	_card.modulate.a = 0.0
	if _card_tween != null:
		_card_tween.kill()
	await get_tree().process_frame
	_card.pivot_offset = _card.size / 2.0
	_card.scale = Vector2(0.9, 0.9)
	_card_tween = create_tween().set_parallel(true)
	_card_tween.tween_property(_card, "modulate:a", 1.0, 0.15)
	_card_tween.tween_property(_card, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
