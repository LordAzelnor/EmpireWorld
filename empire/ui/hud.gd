class_name Hud
extends Control
## Interface de jeu façon jeu mobile : la carte occupe tout l'écran, avec par-dessus
## une barre du haut (profil, argent, temps), une barre de navigation en bas, des boutons
## de zoom, et une fiche flottante (région / parcelle). Aucun état de jeu ici : le HUD
## affiche ce qu'on lui donne et émet des signaux.

signal nav_pressed(id: String)
signal back_pressed()
signal zoom_pressed(factor: float)
signal home_pressed()
signal action_pressed(kind: String, parcel_id: int)
signal modal_choice(id: String)

const NAV: Array = [
	["map", "Monde", UiIcon.Kind.MAP, "#3d9bff"],
	["companies", "Entreprises", UiIcon.Kind.FACTORY, "#ff9f1c"],
	["market", "Marché", UiIcon.Kind.COINS, "#4cd137"],
	["employees", "Employés", UiIcon.Kind.PERSON, "#1dd1a1"],
	["finance", "Finance", UiIcon.Kind.CHART, "#a55eea"],
	["ranking", "Social", UiIcon.Kind.TROPHY, "#ffd32a"],
	["messages", "Missions", UiIcon.Kind.MAIL, "#ff6b9d"],
]

var _level_icon: UiIcon
var _xp_bar: ProgressBar
var _money_label: Label
var _parcels_label: Label
var _modal: Control
var _time_label: Label
var _back_button: Button
var _card: PanelContainer
var _card_box: VBoxContainer
var _toast: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _card_tween: Tween
var _nav_row: HBoxContainer
var _nav_buttons: Dictionary = {}
var _zoom_col: VBoxContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_top_bar()
	_build_nav()
	_build_zoom()
	_build_back()
	_build_card()
	_build_toast()


# --- API ---------------------------------------------------------------------

func set_level(level: int, xp_ratio: float = 0.0) -> void:
	_level_icon.badge_text = str(level)
	_level_icon.queue_redraw()
	_xp_bar.value = clampf(xp_ratio, 0.0, 1.0) * 100.0


func set_money_text(text: String) -> void:
	_money_label.text = text


func set_parcels_text(text: String) -> void:
	_parcels_label.text = text


func set_time_text(text: String) -> void:
	_time_label.text = text


func set_back_visible(visible_flag: bool) -> void:
	_back_button.visible = visible_flag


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
	_card.visible = false


func is_card_open() -> bool:
	return _card.visible


## biomes : Array de [nom, Color].
func show_region(region_name: String, available: int, biomes: Array) -> void:
	_reset_card()
	_card_box.add_child(_header(region_name.to_upper(), UiTheme.ORANGE, UiIcon.make(UiIcon.Kind.MAP, 54)))
	var count_row := HBoxContainer.new()
	count_row.add_theme_constant_override("separation", 12)
	count_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_row.add_child(UiTheme.label(str(available), 56, UiTheme.GOLD, 8))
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
	_pop()


## info : title, id, region, biome, biome_color, family, family_color, family2, family2_color,
## rarity, rarity_color, mode ("purchase"/"system_auction"), required_level, can_acquire.
func show_parcel(info: Dictionary) -> void:
	_reset_card()
	var accent: Color = info["family_color"]
	_card_box.add_child(_header(str(info["title"]), accent, UiIcon.badge(str(info["rarity"]), info["rarity_color"], 56)))
	var flow := HFlowContainer.new()
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	flow.add_child(UiTheme.chip(str(info["family"]), info["family_color"]))
	if str(info["family2"]) != "":
		flow.add_child(UiTheme.chip(str(info["family2"]), info["family2_color"]))
	flow.add_child(UiTheme.chip(str(info["biome"]), info["biome_color"]))
	if bool(info.get("owned", false)):
		flow.add_child(UiTheme.chip("À TOI", UiTheme.GOLD))
	else:
		flow.add_child(UiTheme.chip("LIBRE", UiTheme.GREEN))
	_card_box.add_child(flow)
	for r in info.get("rows", []):
		_card_box.add_child(_row((r as Array)[0], str((r as Array)[1]), str((r as Array)[2])))

	var pid: int = int(info["id"])
	var buildings: Array = info.get("buildings", [])
	var built: Dictionary = info.get("building", {})
	var owned_here: bool = bool(info.get("owned", false))
	if owned_here and not built.is_empty():
		_card_box.add_child(UiTheme.label("Bâtiment", 20, UiTheme.GOLD, 4))
		_card_box.add_child(_row(UiIcon.Kind.HAMMER, str(built["name"]), str(built["status"])))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 18)
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = float(built["ratio"])
		bar.add_theme_stylebox_override("background", _flat(UiTheme.NAVY_DARK, 9))
		bar.add_theme_stylebox_override("fill", _flat(UiTheme.GREEN, 9))
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_card_box.add_child(bar)
		_card_box.add_child(UiTheme.label(str(built["recipe_text"]), 18, UiTheme.TEXT_SOFT, 3))
		_card_box.add_child(UiTheme.label("Équipe · %s · niveau %d" % [str(built.get("team_text", "")), int(built.get("level", 1))], 20, UiTheme.GOLD, 4))
	elif not buildings.is_empty():
		_card_box.add_child(UiTheme.label("Constructible ici" if owned_here else "Constructible après acquisition", 20, UiTheme.GOLD, 4))
		var bflow := HFlowContainer.new()
		bflow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bflow.add_theme_constant_override("h_separation", 8)
		bflow.add_theme_constant_override("v_separation", 8)
		for b in buildings:
			var bd: Dictionary = b
			if not bool(bd["available"]):
				bflow.add_child(UiTheme.chip("%s · bientôt" % str(bd["name"]), UiTheme.GREY, 17))
			elif bool(bd["ok"]):
				bflow.add_child(UiTheme.chip(str(bd["name"]), bd["color"], 17))
			else:
				bflow.add_child(UiTheme.chip("%s · niv. %d" % [str(bd["name"]), int(bd["level"])], UiTheme.GREY, 17))
		_card_box.add_child(bflow)

	_card_box.add_child(_manage_button(pid, "VOIR LA PARCELLE"))
	var action: String = str(info.get("action", "blocked"))
	if action != "owned":
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 78)
		match action:
			"acquire":
				_style_action(button, UiTheme.GREEN, UiIcon.Kind.COINS, "ACQUÉRIR · " + str(info["price_text"]))
				button.pressed.connect(func() -> void: action_pressed.emit("acquire", pid))
			"bid":
				_style_action(button, UiTheme.ORANGE, UiIcon.Kind.HAMMER, "ENCHÉRIR")
				button.pressed.connect(func() -> void: action_pressed.emit("bid", pid))
			_:
				_style_action(button, UiTheme.GREY, UiIcon.Kind.LOCK, str(info["blocked_text"]))
				button.disabled = true
		_card_box.add_child(button)
	_pop()


## Fenêtre modale : choices = Array de [id, texte, Color].
func show_modal(title: String, text: String, choices: Array) -> void:
	hide_modal()
	_modal = Control.new()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.06, 0.12, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(center)
	var card := PanelContainer.new()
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
	b.add_child(icon)
	return b


func _build_top_bar() -> void:
	var bar := HBoxContainer.new()
	UiTheme.ignore_mouse(bar)
	bar.add_theme_constant_override("separation", 14)
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 16)

	var player := PanelContainer.new()
	player.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 24))
	player.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			nav_pressed.emit("profile"))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 12)
	prow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_level_icon = UiIcon.badge("1", UiTheme.BLUE, 60)
	prow.add_child(_level_icon)
	var pcol := VBoxContainer.new()
	pcol.add_theme_constant_override("separation", 4)
	pcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pcol.alignment = BoxContainer.ALIGNMENT_CENTER
	pcol.add_child(UiTheme.label("Président", 22))
	_xp_bar = ProgressBar.new()
	_xp_bar.custom_minimum_size = Vector2(180, 16)
	_xp_bar.show_percentage = false
	_xp_bar.value = 0.0
	_xp_bar.add_theme_stylebox_override("background", _flat(UiTheme.NAVY_DARK, 8))
	_xp_bar.add_theme_stylebox_override("fill", _flat(UiTheme.GREEN, 8))
	pcol.add_child(_xp_bar)
	prow.add_child(pcol)
	player.add_child(prow)
	bar.add_child(player)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_parcels_label = UiTheme.label("0/3", 24)
	bar.add_child(_pill(UiIcon.Kind.PIN, _parcels_label))
	_money_label = UiTheme.label("—", 26, UiTheme.GOLD, 6)
	bar.add_child(_pill(UiIcon.Kind.COINS, _money_label))
	_time_label = UiTheme.label("", 22)
	bar.add_child(_pill(UiIcon.Kind.CLOCK, _time_label))
	var gear: Button = _icon_button(UiIcon.Kind.GEAR, UiTheme.BLUE, 70, 44)
	gear.pressed.connect(func() -> void: nav_pressed.emit("settings"))
	bar.add_child(gear)


func _pill(kind: UiIcon.Kind, label: Label) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 26))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(UiIcon.make(kind, 44))
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	p.add_child(row)
	return p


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
	_anchor_bottom_center(_nav_row, 18.0)
	set_nav(NAV)


## Remplace les boutons du menu du bas : items = [[id, texte, UiIcon.Kind, "#couleur"], …].
func set_nav(items: Array, active: String = "") -> void:
	for c in _nav_row.get_children():
		c.queue_free()
	_nav_buttons.clear()
	for spec in items:
		var id: String = str((spec as Array)[0])
		var accent := Color(str((spec as Array)[3]))
		var b := Button.new()
		b.custom_minimum_size = Vector2(132, 136)
		UiTheme.style_button(b, accent.darkened(0.2) if id == active else UiTheme.NAVY_LIGHT, 24, accent)
		var col := VBoxContainer.new()
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		col.offset_bottom -= 6.0
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon: UiIcon = UiIcon.make((spec as Array)[2], 66)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		var name_label: Label = UiTheme.label(str((spec as Array)[1]), 18, UiTheme.TEXT, 4)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(name_label)
		b.add_child(col)
		b.pressed.connect(func() -> void: nav_pressed.emit(id))
		_nav_row.add_child(b)
		_nav_buttons[id] = b


## Mode « vue parcelle » : la carte n'est plus visible, donc ni zoom, ni retour, ni fiche flottante.
func set_parcel_mode(on: bool) -> void:
	_zoom_col.visible = not on
	if on and _legend != null and is_instance_valid(_legend):
		toggle_legend()
	if on:
		_back_button.visible = false
		_card.visible = false


func _build_zoom() -> void:
	var col := VBoxContainer.new()
	_zoom_col = col
	UiTheme.ignore_mouse(col)
	col.add_theme_constant_override("separation", 12)
	add_child(col)
	var plus: Button = _icon_button(UiIcon.Kind.PLUS, UiTheme.BLUE, 70)
	plus.pressed.connect(func() -> void: zoom_pressed.emit(1.5))
	var minus: Button = _icon_button(UiIcon.Kind.MINUS, UiTheme.BLUE, 70)
	minus.pressed.connect(func() -> void: zoom_pressed.emit(1.0 / 1.5))
	var home: Button = _icon_button(UiIcon.Kind.HOME, UiTheme.GREEN, 70)
	home.pressed.connect(func() -> void: home_pressed.emit())
	var legend_btn := Button.new()
	legend_btn.custom_minimum_size = Vector2(70, 70)
	UiTheme.style_button(legend_btn, UiTheme.PURPLE, 20)
	legend_btn.text = "?"
	legend_btn.add_theme_font_size_override("font_size", 34)
	legend_btn.pressed.connect(toggle_legend)
	col.add_child(plus)
	col.add_child(minus)
	col.add_child(home)
	col.add_child(legend_btn)
	col.anchor_left = 0.0
	col.anchor_right = 0.0
	col.anchor_top = 1.0
	col.anchor_bottom = 1.0
	col.grow_horizontal = Control.GROW_DIRECTION_END
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_left = 24.0
	col.offset_right = 24.0
	col.offset_top = -24.0
	col.offset_bottom = -24.0


var _legend: PanelContainer = null


## Légende de la carte (couleurs des parcelles et des repères), ouverte par le bouton « ? ».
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
	v.add_child(UiTheme.label("LÉGENDE", 26, UiTheme.GOLD, 6))
	v.add_child(UiTheme.label("Couleur = activité de la parcelle", 17, UiTheme.TEXT_SOFT, 2))
	for f in EmployeeRules.FAMILIES:
		v.add_child(_legend_row("dot", WorldMapView.FAMILY_COLORS.get(f, UiTheme.GREY), rs.family_name(f)))
	v.add_child(UiTheme.label("Contour = rareté (S la plus rare → H)", 17, UiTheme.TEXT_SOFT, 2))
	v.add_child(_legend_row("ring", WorldMapView.RARITY_COLORS["S"], "S / A / B : parcelles rares"))
	v.add_child(_legend_row("ring", WorldMapView.RARITY_COLORS["D"], "C à H : parcelles courantes"))
	v.add_child(UiTheme.label("Halo = état", 17, UiTheme.TEXT_SOFT, 2))
	v.add_child(_legend_row("halo", UiTheme.GOLD, "Ta parcelle"))
	v.add_child(_legend_row("halo", UiTheme.GREEN, "Libre : tu peux l'acheter"))
	v.add_child(_legend_row("ring", UiTheme.ORANGE, "Enchère système"))
	v.add_child(_legend_row("dim", UiTheme.GREY, "Pas encore accessible (niveau)"))
	v.add_child(_legend_row("ring", Color.WHITE, "Parcelle sélectionnée"))
	v.add_child(_legend_row("dim", UiTheme.BLUE, "Parcelles d'autres joueurs : bientôt"))
	_legend.anchor_left = 0.0
	_legend.anchor_top = 1.0
	_legend.anchor_bottom = 1.0
	_legend.offset_left = 110.0
	_legend.offset_bottom = -150.0
	_legend.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_legend)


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


func _build_back() -> void:
	_back_button = Button.new()
	_back_button.custom_minimum_size = Vector2(190, 66)
	UiTheme.style_button(_back_button, UiTheme.ORANGE, 22)
	_back_button.text = "      Monde"
	_back_button.add_theme_font_size_override("font_size", 26)
	var icon: UiIcon = UiIcon.make(UiIcon.Kind.BACK, 38)
	icon.position = Vector2(16, 12)
	_back_button.add_child(icon)
	_back_button.position = Vector2(18, 130)
	_back_button.visible = false
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	add_child(_back_button)


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 28))
	_card.custom_minimum_size = Vector2(480, 0)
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


# --- Fiche -------------------------------------------------------------------

func _reset_card() -> void:
	if _card_box != null:
		_card_box.queue_free()
	_card_box = VBoxContainer.new()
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
