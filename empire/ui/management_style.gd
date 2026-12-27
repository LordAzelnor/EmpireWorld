extends RefCounted
## Mesures de la maquette EW-032. Le facteur 3 garde les petites polices nettes
## sur le canevas de conception du jeu, même sur un écran haute densité.
const D := 3
const M := preload("res://empire/ui/screen_modal.gd")
const RUN := Color("#9ed6c4")
const SEAM := Color("#536173")


static func layout(host: Control, panel: Control, _limit: Vector2) -> void:
	if not is_instance_valid(host) or not is_instance_valid(panel):
		return
	var area := UiTheme.modal_rect(host.size)
	if not area.has_area():
		return
	var unit := UiTheme.panel_unit(host.size)
	# Sur les très petits écrans, conserver la place des deux colonnes.
	unit = minf(unit, area.size.x / 550.0)
	var bounds := area.size / unit
	panel.scale = Vector2.ONE * unit / D
	panel.size = bounds * D
	panel.position = area.get_center() - panel.size * panel.scale * 0.5


static func box(fill: Color, edge: Color, radius: int, x: int = 0, y: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(D if edge.a > 0 else 0)
	s.set_corner_radius_all(radius * D)
	s.content_margin_left = x * D
	s.content_margin_right = x * D
	s.content_margin_top = y * D
	s.content_margin_bottom = y * D
	return s


static func panel(fill: Color, edge: Color = Color.TRANSPARENT, radius: int = 0, x: int = 0, y: int = 0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(fill, edge, radius, x, y))
	return p


static func col(gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap * D)
	return v


static func row(gap: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap * D)
	return h


static func flow(gap: int) -> HFlowContainer:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", gap * D)
	h.add_theme_constant_override("v_separation", gap * D)
	return h


static func expand(c: Control, ratio: float = 1.0) -> void:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_stretch_ratio = ratio


## Sur téléphone, aucun texte sous 12 pixels.
static func readable(px: int) -> int:
	return maxi(px, 12) if UiTheme.phone_layout() or UiTheme.compact_mode() else px


## Croix commune des fenêtres, au format du doigt sur téléphone.
static func close(action: Callable) -> Button:
	return UiTheme.close_button(action, D, 42 if UiTheme.phone_layout() else UiTheme.PC.button)


static func label(value: String, px: int = 12, color: Color = M.TEXT, font: Font = M.POPPINS, wrap: bool = false) -> Label:
	px = readable(px)
	var l := Label.new()
	l.text = value
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", px * D)
	l.add_theme_constant_override("line_spacing", 0)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		expand(l)
	return l


static func name_label(value: String, max_width: int) -> Label:
	return bounded_label(value, 15, M.POPPINS_SEMI, max_width)


static func bounded_label(value: String, px: int, font: Font, max_width: int) -> Label:
	var l := label(value, px, M.TEXT, font, true)
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px * D).x
	l.custom_minimum_size.x = minf(ceilf(width) + D, max_width * D)
	return l


static func badge(value: String) -> Control:
	var p := panel(M.BAR, SEAM, 4, 6, 2)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(label(value, 11, M.SOFT))
	return p


static func button(value: String, cb: Callable, role: String = "action") -> Button:
	var b := Button.new()
	b.text = value
	b.accessibility_name = value
	b.pressed.connect(cb)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_override("font", M.POPPINS_MEDIUM)
	b.add_theme_font_size_override("font_size", 12 * D)
	b.add_theme_constant_override("h_separation", 6 * D)
	skin(b, role)
	return b


static func skin(b: Button, role: String) -> void:
	var fill := M.RAISED
	var edge := SEAM
	var ink := M.TEXT
	var pad := 8
	match role:
		"compact":
			pad = 6
			b.add_theme_font_size_override("font_size", readable(11) * D)
		"gold":
			fill = M.GOLD
			edge = M.GOLD_EDGE
			ink = M.INK
		"tab", "filter":
			fill = M.CARD
			edge = M.LINE if role == "filter" else Color.TRANSPARENT
			ink = M.SOFT
		"selected_tab":
			fill = M.RAISED
			edge = M.GOLD_EDGE
			ink = M.GOLD
		"selected_filter":
			fill = Color("#3a3b36")
			edge = M.GOLD_EDGE
			ink = M.GOLD
	b.custom_minimum_size.y = (40 if UiTheme.phone_layout() else 25 if role.ends_with("filter") or role == "compact" else 30) * D
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		if role in ["gold", "action", "compact"]:
			b.add_theme_stylebox_override(state, button_box("locked" if state == "disabled" else "primary" if role == "gold" else "secondary", state, pad))
			continue
		var color := fill
		match state:
			"hover": color = fill.lightened(0.08)
			"pressed", "hover_pressed": color = fill.darkened(0.1)
			"disabled": color = M.BAR
		var face := box(color, edge, 6, pad, 2)
		if role == "selected_tab":   # onglet choisi : fond relevé, souligné d'or
			face.set_border_width_all(0)
			face.border_width_bottom = 2 * D
			face.border_color = M.GOLD
		b.add_theme_stylebox_override(state, face)
	b.add_theme_stylebox_override("focus", box(Color.TRANSPARENT, M.GOLD, 6, pad, 2))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", M.SOFT.darkened(0.25))


## Façade commune des boutons, à l'échelle des écrans de gestion.
static func button_box(role: String, state: String, pad: int = 8) -> StyleBoxFlat:
	var face := UiTheme.button_face(role, state, D)
	face.content_margin_left = pad * D
	face.content_margin_right = pad * D
	face.content_margin_top = 2 * D
	face.content_margin_bottom = 2 * D + face.border_width_bottom * 0.5
	return face


## La zone tactile englobe la face visible et sa marge verticale.
static func header_target(b: Button) -> void:
	b.custom_minimum_size = b.custom_minimum_size.max(Vector2.ONE * 44 * D)
	for key in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var face: StyleBoxFlat = b.get_theme_stylebox(key)
		face.expand_margin_top = -6 * D
		face.expand_margin_bottom = -6 * D


static func scroll() -> ScrollContainer:
	var sc := ScrollContainer.new()
	UiTheme.touch_scroll(sc)
	sc.scroll_deadzone = 5 * D
	sc.follow_focus = true
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var bar := sc.get_v_scroll_bar()
	bar.custom_minimum_size.x = 5 * D
	bar.add_theme_stylebox_override("scroll", UiTheme.scroll_face(false, false, D * 0.5))
	for key in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(key, UiTheme.scroll_face(true, key != "grabber", D * 0.5))
	return sc


static func picture(texture: Texture2D, side: int) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.custom_minimum_size = Vector2.ONE * (side * D)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## Deux cellules d'une fiche. Le trait et le fond de la cellule Actions
## s'étendent sur la hauteur réelle du contenu, y compris les textes longs.
static func cells(parent: Control, left: Control, actions: Control) -> void:
	var h := row(0)
	parent.add_child(h)
	var first := panel(M.BODY, Color.TRANSPARENT, 0, 10, 8)
	expand(first, 1.8 if UiTheme.window_size().x < 700 else 2.0)
	h.add_child(first)
	first.add_child(left)
	var second := panel(M.CARD, M.LINE, 0, 10, 8)
	var face: StyleBoxFlat = second.get_theme_stylebox("panel")
	face.set_border_width_all(0)
	face.border_width_left = D
	expand(second, 1.3 if UiTheme.phone_layout() else 1.0)
	h.add_child(second)
	second.add_child(actions)


static func clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
