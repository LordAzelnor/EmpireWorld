class_name ScreenModal
extends Control
## Fenêtre de gestion quasi plein écran, copie fidèle de la maquette « Champ de blé » : cadre doré fin, en-tête (icône, titre
## serif, niveau, sous-titre, onglets segmentés, monnaies, croix), corps, pied (statut à gauche, action à droite).
## Composant commun : chaque écran de gestion remplit `body` et `footer_actions` sans refaire le cadre.
## Toutes les cotes viennent de la maquette (1142 × 510 px) et sont mises à l'échelle de l'écran : `r(px)` pour un décor,
## `rc(px)` pour une commande tactile (jamais sous 44 px logiques). Polices de la maquette : Poppins et Playfair Display (OFL).

signal closed()
signal tab_picked(id: String)

const POPPINS := preload("res://empire/fonts/Poppins-Regular.ttf")
const POPPINS_MEDIUM := preload("res://empire/fonts/Poppins-Medium.ttf")
const POPPINS_SEMI := preload("res://empire/fonts/Poppins-SemiBold.ttf")
const PLAYFAIR := preload("res://empire/fonts/PlayfairDisplay.ttf")
const DUCAT := preload("res://empire/atlas/monnaies/ducat.png")
const TOKEN := preload("res://empire/atlas/monnaies/jeton_empire.png")

# Palette relevée sur la maquette.
const GOLD := Color("#dbbf83")
const GOLD_EDGE := Color("#8b743f")
const SOFT := Color("#a0acbe")
const TEXT := Color("#e9f1ff")
const INK := Color("#1e2a38")
const BODY := Color("#202d3c")
const BAR := Color("#263446")
const RAISED := Color("#2c3b52")
const CARD := Color("#1d2937")
const LINE := Color("#3c4857")
const RULE := Color("#3b4756")
const ORANGE := Color("#e8793a")

const REF_W := 1142.0   # cadre de la maquette, en pixels
const REF_H := 510.0
const MARGIN := 10.0

var body: VBoxContainer
var footer_actions: HBoxContainer
var close_button: Button

var _panel: PanelContainer
var _icon: TextureRect
var _title: Label
var _level: Label
var _sub: Label
var _tabs_box: HBoxContainer
var _cash: Label
var _tokens: Label
var _foot: VBoxContainer
var _pad: MarginContainer
var _dot: Panel
var _status: Label
var _tab_id := ""
var _last_area := Rect2()
var _last_display := Vector2.ZERO
var _body_insets := Vector2i.ZERO
var _keyboard_open := false
var _header_bar: PanelContainer
var _footer_bar: PanelContainer


# --- Échelle et briques graphiques (partagées avec les écrans qui remplissent le cadre) --------------------------------

## Pixels réels par pixel de maquette.
static func k() -> float:
	var w := UiTheme.window_size()
	if not UiTheme.phone_layout():
		return 1.0
	return maxf(minf(w.x / (REF_W + 2.0 * MARGIN), w.y / (REF_H + 2.0 * MARGIN)), 0.2)


## Cote de maquette → unités de conception.
static func r(px: float) -> int:
	return _units(px * k())


## Cote d'une commande tactile : proportionnelle, mais jamais sous 44 px logiques.
static func rc(px: float) -> int:
	return _units(maxf(px * k(), 44.0))


## Taille de texte : proportionnelle à la maquette, mais jamais sous 11 px réels (lisibilité sur téléphone).
static func fs(px: float) -> int:
	return _units(maxf(px * k(), 11.0 if UiTheme.phone_layout() else 15.0))


static func _units(value: float) -> int:
	return UiTheme.sp(value) if UiTheme.phone_layout() else roundi(value)


static func hair() -> int:
	return maxi(1, UiTheme.sp(1))


static func font_for(weight: String) -> Font:
	match weight:
		"medium": return POPPINS_MEDIUM
		"semi": return POPPINS_SEMI
		"serif": return PLAYFAIR
	return POPPINS


## Texte de la maquette : taille de maquette, couleur, graisse (regular / medium / semi / serif).
static func text(content: String, px: float, color: Color = TEXT, weight: String = "regular") -> Label:
	var l := Label.new()
	l.text = content
	l.add_theme_font_override("font", font_for(weight))
	l.add_theme_font_size_override("font_size", fs(px))
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Boîte arrondie à bord fin ; `pad_*` en pixels de maquette.
static func box(fill: Color, edge: Color, radius_px: float = 10.0, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(hair() if edge.a > 0.0 else 0)
	s.set_corner_radius_all(r(radius_px))
	s.content_margin_left = r(pad_x)
	s.content_margin_right = r(pad_x)
	s.content_margin_top = r(pad_y)
	s.content_margin_bottom = r(pad_y)
	return s


static func rule() -> ColorRect:
	var c := ColorRect.new()
	c.color = RULE
	c.custom_minimum_size = Vector2(0, hair())
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Bouton de la maquette : « primary » (or plein, texte sombre) ou « secondary » (contour discret).
static func style_button(b: Button, role: String, px: float = 17.0) -> void:
	var primary := role == "primary"
	var fill := GOLD if primary else BODY
	var edge := GOLD_EDGE if primary else LINE
	var ink := INK if primary else SOFT
	var normal := box(fill, edge, 8.0, 18.0, 0.0)
	var hover := box(fill.lightened(0.06), edge, 8.0, 18.0, 0.0)
	var down := box(fill.darkened(0.08), edge, 8.0, 18.0, 0.0)
	var off := box(RAISED if not primary else GOLD.darkened(0.45), edge, 8.0, 18.0, 0.0)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", down)
	b.add_theme_stylebox_override("focus", hover)
	b.add_theme_stylebox_override("disabled", off)
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, ink)
	b.add_theme_color_override("font_disabled_color", Color(ink.r, ink.g, ink.b, 0.55))
	b.add_theme_font_override("font", POPPINS_MEDIUM)
	b.add_theme_font_size_override("font_size", fs(px))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER


static func style_selected(button: Button) -> void:
	for state: String in ["normal", "hover", "focus", "pressed"]:
		button.add_theme_stylebox_override(state, box(RAISED, GOLD_EDGE, 7, 12, 0))
	for key: String in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(key, GOLD)


# --- Construction ----------------------------------------------------------------------------------------------------

func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = ModalBackdrop.SCRIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.clip_contents = true
	_panel.add_theme_stylebox_override("panel", box(BODY, GOLD_EDGE, 14.0))
	add_child(_panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	_panel.add_child(root)
	_header_bar = _build_header()
	root.add_child(_header_bar)
	root.add_child(rule())
	_pad = MarginContainer.new()
	_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_pad)
	set_body_padding(24, 22, 24, 22)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", r(12))
	_pad.add_child(body)
	_foot = VBoxContainer.new()
	_foot.add_theme_constant_override("separation", 0)
	root.add_child(_foot)
	_foot.add_child(rule())
	_footer_bar = _build_footer()
	_foot.add_child(_footer_bar)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var area := UiTheme.modal_rect(size)
	_last_area = area
	_last_display = UiTheme.layout_size()
	if not area.has_area():
		return
	var keyboard := DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and DisplayServer.virtual_keyboard_get_height() > 0
	if keyboard != _keyboard_open:
		_keyboard_open = keyboard
		for bar: PanelContainer in [_header_bar, _footer_bar]:
			var frame := bar.get_theme_stylebox("panel") as StyleBoxFlat
			if keyboard:
				bar.set_meta("ime_padding", Vector3(frame.content_margin_top, frame.content_margin_bottom, bar.custom_minimum_size.y))
			var original: Vector3 = bar.get_meta("ime_padding")
			frame.content_margin_top = 0 if keyboard else original.x
			frame.content_margin_bottom = 0 if keyboard else original.y
			bar.custom_minimum_size.y = 0 if keyboard else original.z
		_pad.add_theme_constant_override("margin_top", 0 if keyboard else _body_insets.x)
		_pad.add_theme_constant_override("margin_bottom", 0 if keyboard else _body_insets.y)
	_panel.position = area.position
	# La maquette PC est dessinée dans son propre repère. Redimensionner
	# la fenêtre conserve la saisie et ne reconstruit pas les contrôles.
	var unit := 1.0 if UiTheme.phone_layout() else UiTheme.panel_unit(size) * .8
	_panel.scale = Vector2.ONE * unit
	_panel.size = area.size / unit


func _process(_delta: float) -> void:
	if is_visible_in_tree() and (UiTheme.modal_rect(size) != _last_area or UiTheme.layout_size() != _last_display):
		_layout()
		var field := get_viewport().gui_get_focus_owner()
		if field is LineEdit and is_ancestor_of(field):
			var ancestor := field.get_parent()
			while ancestor != null and ancestor != self:
				if ancestor is ScrollContainer:
					_reveal_field(field, ancestor)
					break
				ancestor = ancestor.get_parent()


func _reveal_field(field: LineEdit, scroll: ScrollContainer) -> void:
	await get_tree().process_frame
	if is_instance_valid(field) and is_instance_valid(scroll) and field.has_focus() and scroll.is_ancestor_of(field):
		scroll.ensure_control_visible(field)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _build_header() -> PanelContainer:
	var bar := PanelContainer.new()
	var flat := StyleBoxFlat.new()
	flat.bg_color = BAR
	flat.content_margin_left = r(18)
	flat.content_margin_right = r(17)
	flat.content_margin_top = r(10)
	flat.content_margin_bottom = r(10)
	bar.add_theme_stylebox_override("panel", flat)
	bar.custom_minimum_size.y = r(73)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", r(12))
	bar.add_child(row)
	# bâtiment : pastille d'icône, titre, niveau, sous-titre
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", box(RAISED, Color(0, 0, 0, 0), 8.0))
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tile)
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2.ONE * r(44)
	_icon.modulate = GOLD
	tile.add_child(_icon)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # cède la place aux onglets quand la fenêtre est étroite
	row.add_child(left)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", r(10))
	left.add_child(line)
	_title = text("", 24 if UiTheme.phone_layout() else UiTheme.PC.title / .8, GOLD, "serif")
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_title)
	_level = text("", 15, SOFT)
	_level.size_flags_vertical = Control.SIZE_SHRINK_END
	line.add_child(_level)
	_sub = text("", 14, SOFT)
	_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_sub.custom_minimum_size.x = r(40)
	left.add_child(_sub)
	# onglets segmentés
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", box(BODY, LINE, 10.0, 6.0, 6.0))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(frame)
	_tabs_box = HBoxContainer.new()
	_tabs_box.add_theme_constant_override("separation", r(8))
	frame.add_child(_tabs_box)
	var gap_b := Control.new()
	gap_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap_b.visible = false
	row.add_child(gap_b)
	# monnaies et fermeture
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", r(7))
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(right)
	_cash = text("", 15, TEXT, "semi")
	right.add_child(_pill(DUCAT, _cash))
	_tokens = text("", 15, TEXT, "semi")
	right.add_child(_pill(TOKEN, _tokens))
	close_button = Button.new()
	close_button.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	close_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close_button.expand_icon = false
	close_button.add_theme_constant_override("icon_max_width", r(18))
	close_button.add_theme_color_override("icon_normal_color", SOFT)
	close_button.add_theme_color_override("icon_hover_color", TEXT)
	close_button.add_theme_color_override("icon_pressed_color", GOLD)
	close_button.custom_minimum_size = Vector2.ONE * rc(44)
	var face := box(BODY, LINE, 10.0)
	for state: String in ["normal", "hover", "focus"]:
		close_button.add_theme_stylebox_override(state, face)
	close_button.add_theme_stylebox_override("pressed", box(CARD, GOLD_EDGE, 10.0))
	close_button.accessibility_name = "Fermer"
	close_button.set_meta("tut", "modal_close")
	close_button.pressed.connect(func() -> void: closed.emit())
	right.add_child(close_button)
	return bar


func _pill(coin: Texture2D, label: Label) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(BODY, LINE, 10.0, 12.0, 0.0))
	p.custom_minimum_size.y = r(36)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", r(8))
	p.add_child(h)
	var t := TextureRect.new()
	t.texture = coin
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2.ONE * r(22)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(t)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(label)
	return p


## Titre du bâtiment (serif doré), niveau (« niv. 3/10 »), sous-titre et icône de l'activité.
func setup(title: String, level_text: String, subtitle: String, icon: Texture2D) -> void:
	_title.text = title
	_title.tooltip_text = title
	_icon.get_parent().visible = icon != null
	_level.visible = level_text != ""
	_sub.visible = subtitle != ""
	_level.text = level_text
	_sub.text = subtitle
	_sub.tooltip_text = subtitle
	_icon.texture = icon


func hide_wallet() -> void:
	_cash.get_parent().get_parent().hide()
	_tokens.get_parent().get_parent().hide()


func set_wallet(cash_text: String, tokens_text: String) -> void:
	_wallet_value(_cash, cash_text, "Ducats")
	_wallet_value(_tokens, tokens_text, "Jetons d’Empire")


func _wallet_value(label: Label, amount: String, currency: String) -> void:
	if label.text == amount:
		return
	label.text = amount
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var width := label.get_theme_font("font").get_string_size(amount, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
	label.custom_minimum_size.x = minf(ceilf(width), r(118))
	var pill := label.get_parent().get_parent() as Control
	pill.tooltip_text = "%s · %s" % [currency, amount]
	pill.accessibility_name = pill.tooltip_text


## Onglets segmentés : entries = [[id, texte], …]. L'onglet actif est doré, souligné, sur fond relevé.
func set_tabs(entries: Array, active: String) -> void:
	_tab_id = active
	_tabs_box.get_parent().visible = not entries.is_empty()
	for c in _tabs_box.get_children():
		_tabs_box.remove_child(c)
		c.queue_free()
	for e: Array in entries:
		var id := str(e[0])
		var on := id == active
		var b := Button.new()
		b.text = str(e[1])
		b.custom_minimum_size = Vector2(0, rc(36))
		b.add_theme_font_override("font", POPPINS_MEDIUM)
		b.add_theme_font_size_override("font_size", fs(15))
		var ink := GOLD if on else SOFT
		for c: String in ["font_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, ink)
		b.add_theme_color_override("font_hover_color", GOLD if on else TEXT)
		var face := box(RAISED if on else Color(0, 0, 0, 0), Color(0, 0, 0, 0), 6.0, 14.0, 0.0)
		if on:
			face.border_color = GOLD
			face.border_width_bottom = maxi(2, UiTheme.sp(2))
		for state: String in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(state, face)
		b.set_meta("tab_id", id)
		b.pressed.connect(func() -> void:
			if id != _tab_id:
				tab_picked.emit(id))
		_tabs_box.add_child(b)


# --- Corps et pied ---------------------------------------------------------------------------------------------------

## Marges du corps (pixels de maquette) : gauche, haut, droite, bas. Par défaut 24 / 22 / 24 / 22.
func set_body_padding(left: float, top: float, right: float, bottom: float) -> void:
	_body_insets = Vector2i(r(top), r(bottom))
	_pad.add_theme_constant_override("margin_left", r(left))
	_pad.add_theme_constant_override("margin_top", r(top))
	_pad.add_theme_constant_override("margin_right", r(right))
	_pad.add_theme_constant_override("margin_bottom", r(bottom))


func clear_body() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()


func _build_footer() -> PanelContainer:
	var bar := PanelContainer.new()
	var flat := StyleBoxFlat.new()
	flat.bg_color = BAR
	flat.content_margin_left = r(24)
	flat.content_margin_right = r(24)
	flat.content_margin_top = r(11)
	flat.content_margin_bottom = r(11)
	bar.add_theme_stylebox_override("panel", flat)
	bar.custom_minimum_size.y = r(72)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", r(13))
	row.alignment = BoxContainer.ALIGNMENT_END   # sans statut, les actions restent alignées à droite
	bar.add_child(row)
	_dot = Panel.new()
	_dot.custom_minimum_size = Vector2.ONE * r(12)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_dot)
	_status = text("", 16, SOFT, "medium")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.custom_minimum_size.x = r(40)
	row.add_child(_status)
	footer_actions = HBoxContainer.new()
	footer_actions.add_theme_constant_override("separation", r(12))
	row.add_child(footer_actions)
	return bar


## Statut du pied de fenêtre (pastille + texte).
func set_status(content: String, color: Color = GOLD) -> void:
	_dot.visible = true
	_status.visible = true
	_status.text = content
	_status.tooltip_text = content
	var dot := StyleBoxFlat.new()
	dot.bg_color = color
	dot.set_corner_radius_all(r(6))
	_dot.add_theme_stylebox_override("panel", dot)


## Pied sans statut (écran de configuration) : seules les actions restent, alignées à droite.
func hide_status() -> void:
	_dot.visible = false
	_status.visible = false


func compact_note(content: String, color: Color) -> void:
	var bar := _foot.get_child(1) as PanelContainer
	bar.custom_minimum_size.y = r(35)
	var style := bar.get_theme_stylebox("panel") as StyleBoxFlat
	style.content_margin_top = r(4)
	style.content_margin_bottom = r(4)
	set_status(content, color)


func set_footer_visible(on: bool) -> void:
	_foot.visible = on


func clear_footer() -> void:
	for c in footer_actions.get_children():
		footer_actions.remove_child(c)
		c.queue_free()


## Bouton d'action du pied (aligné à droite) : « primary » or plein, « secondary » discret.
func add_footer_button(label: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(r(259) if role == "primary" else r(120), rc(50))
	style_button(b, role)
	b.pressed.connect(cb)
	footer_actions.add_child(b)
	return b
