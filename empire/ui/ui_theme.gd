class_name UiTheme
extends RefCounted
## Style commun, tiré de la maquette EW-068 : panneaux bleu nuit à coins de 10, boutons à coins de 6 posés sur un bord
## inférieur plus sombre, or pour l'action, rouge pour fermer. Tout le style passe par ici pour le changer à un seul endroit.
const NAVY_DARK: Color = Color("#1e2a38")
const NAVY: Color = Color("#202d3c")
const NAVY_LIGHT: Color = Color("#2c3b52")
const OUTLINE: Color = Color("#3c4857")
const TEXT: Color = Color("#e9f1ff")
const TEXT_SOFT: Color = Color("#a0acbe")

const GREEN: Color = Color("#dcc18c")
const BLUE: Color = Color("#6fb7d6")
const ORANGE: Color = Color("#e8a04a")
const RED: Color = Color("#d9554a")
const PURPLE: Color = Color("#9c8ad6")
const GOLD: Color = Color("#dbbf83")
const TEAL: Color = Color("#5fc9b0")
const PINK: Color = Color("#d98aa8")
const GREY: Color = Color("#5e7478")

static var _bold: FontVariation = null


static var _symbols_ready: bool = false


## Police de secours (sous-ensemble DejaVu, licence libre : empire/fonts) pour les flèches, ✓, ★, ⚡… que la police par défaut du moteur
## n'a pas : sans elle, ces signes n'apparaissent que si l'appareil en possède (absents sur le Web et certains mobiles).
static func install_symbol_font() -> void:
	if _symbols_ready:
		return
	_symbols_ready = true
	var symbols: Font = load("res://empire/fonts/symboles.ttf") as Font
	if symbols != null:
		var chain: Array[Font] = ThemeDB.fallback_font.fallbacks.duplicate()
		chain.append(symbols)
		ThemeDB.fallback_font.fallbacks = chain
	_install_base_theme()


## Contrôles du moteur sans habillage propre (listes, saisies, infobulles, barres de défilement) : mêmes couleurs que le jeu.
static func _install_base_theme() -> void:
	var base := ThemeDB.get_default_theme()
	var text := FontVariation.new()
	text.base_font = preload("res://empire/fonts/Poppins-Medium.ttf")
	text.fallbacks = [ThemeDB.fallback_font]
	base.default_font = text
	for kind: String in ["VScrollBar", "HScrollBar"]:
		base.set_stylebox("scroll", kind, scroll_face(false, false))
		base.set_stylebox("scroll_focus", kind, scroll_face(false, false))
		for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
			base.set_stylebox(state, kind, scroll_face(true, state != "grabber"))
	var field := a_box(Color("#17212d"), A_BORDER, 0, 6, 12)
	var chosen := a_box(Color("#17212d"), A_ACTION, 0, 6, 12)
	for kind: String in ["LineEdit", "TextEdit"]:
		base.set_stylebox("normal", kind, field)
		base.set_stylebox("read_only", kind, field)
		base.set_stylebox("focus", kind, chosen)
		base.set_color("font_color", kind, A_TEXT)
		base.set_color("font_placeholder_color", kind, Color(A_SOFT, 0.75))
		base.set_color("caret_color", kind, A_ACTION)
		base.set_color("selection_color", kind, Color(A_ACTION, 0.35))
	for kind: String in ["Button", "OptionButton", "MenuButton"]:
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			base.set_stylebox(state, kind, button_face("locked" if state == "disabled" else "secondary", state))
		base.set_stylebox("focus", kind, focus_face())
		for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
			base.set_color(state, kind, A_TEXT)
		base.set_color("font_pressed_color", kind, A_ACTION)
		base.set_color("font_disabled_color", kind, A_SOFT)
	var list := map_panel()
	list.set_content_margin_all(8)
	base.set_stylebox("panel", "PopupMenu", list)
	base.set_stylebox("hover", "PopupMenu", a_box(NAVY_LIGHT, Color.TRANSPARENT, 0, 6, 10))
	base.set_color("font_color", "PopupMenu", A_TEXT)
	base.set_color("font_hover_color", "PopupMenu", A_ACTION)
	base.set_constant("v_separation", "PopupMenu", 10)
	var tip := a_box(Color("#17212d"), A_BORDER, 0, 6, 12)
	base.set_stylebox("panel", "TooltipPanel", tip)
	base.set_color("font_color", "TooltipLabel", A_TEXT)


## Barre de défilement fine : piste discrète, curseur acier arrondi.
static func scroll_face(grabber: bool, lit: bool, unit: float = 1.0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = (Color("#8a99ad") if lit else Color("#5a697c")) if grabber else Color(1, 1, 1, 0.05)
	face.set_corner_radius_all(roundi(4 * unit))
	face.set_content_margin_all(3 * unit)
	return face


static func bold_font() -> Font:
	install_symbol_font()
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = preload("res://empire/fonts/Poppins-SemiBold.ttf")
		_bold.fallbacks = [ThemeDB.fallback_font]
	return _bold


## Fond rectangulaire (coins de 6) : bord de 1, relief bas de 2. Les très grands rayons (pastilles rondes) sont conservés.
static func box(color: Color, radius: int = 18, lip: int = 6, border: Color = Color(-1, 0, 0), shadow: bool = true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius if radius >= 31 else 6)
	s.border_color = border if border.r >= 0.0 else color.darkened(0.35)
	s.set_border_width_all(1)
	s.border_width_bottom = 1 + mini(lip, 2)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10 + mini(lip, 2)
	return s


static func panel(color: Color = NAVY, radius: int = 24) -> StyleBoxFlat:
	var face := box(color, radius, 0, OUTLINE)
	face.set_corner_radius_all(maxi(face.corner_radius_top_left, 10))
	return face


## Cadre commun des fenêtres : bleu nuit, filet doré, coins de 10. `unit` : unités du conteneur par pixel.
static func window_frame(unit: float = 1.0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#1e2937")
	face.border_color = Color("#8b7a51")
	face.set_border_width_all(maxi(1, roundi(unit)))
	face.set_corner_radius_all(roundi(10 * unit))
	face.shadow_color = Color(0, 0, 0, 0.22)
	face.shadow_size = roundi(18 * unit)
	face.shadow_offset = Vector2(0, 8 * unit)
	return face


## Croix commune des fenêtres et des fiches : rouge, bord inférieur sombre. `unit` : unités du conteneur par pixel.
static func close_button(action: Callable, unit: float = 1.0, side: float = 40.0) -> Button:
	var close := Button.new()
	close.name = "Close"
	close.text = "×"
	close.accessibility_name = "Fermer"
	close.custom_minimum_size = Vector2.ONE * side * unit
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	dress_close(close, unit, side)
	close.pressed.connect(action)
	return close


static func dress_close(close: Button, unit: float = 1.0, side: float = 40.0) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := button_face("danger", state, unit)
		face.content_margin_left = 0
		face.content_margin_right = 0
		face.content_margin_top = 0
		face.content_margin_bottom = 3 * unit
		close.add_theme_stylebox_override(state, face)
	close.add_theme_stylebox_override("focus", focus_face(unit))
	close.add_theme_font_override("font", bold_font())
	close.add_theme_font_size_override("font_size", roundi(side * 0.6 * unit))
	close.add_theme_constant_override("outline_size", 0)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		close.add_theme_color_override(state, Color.WHITE)


## Titre commun des fenêtres.
static func window_title(text: String, px: int) -> Label:
	var title := label(text, px, TEXT, 0)
	title.add_theme_font_override("font", preload("res://empire/fonts/PlayfairDisplay.ttf"))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return title


## Hauteur minimale d'un bouton pour un appui tactile confortable.
const TOUCH_MIN_H: float = 58.0


## Défilement au doigt : seuil avant de considérer un glissement (évite de scroller en appuyant) et barre plus large.
static func touch_scroll(sc: ScrollContainer) -> void:
	sc.scroll_deadzone = 14
	sc.get_v_scroll_bar().custom_minimum_size.x = maxf(8.0, sp(4))
	sc.get_h_scroll_bar().custom_minimum_size.y = maxf(8.0, sp(4))
	sc.child_entered_tree.connect(_allow_scroll_gesture)
	for child in sc.get_children():
		_allow_scroll_gesture(child)


## Les cartes et boutons reçoivent toujours le toucher. Le conteneur parent peut ensuite
## reconnaître le glissé et annuler l'appui sur le bouton, y compris sur une ligne reconstruite.
static func _allow_scroll_gesture(node: Node) -> void:
	if node is LineEdit or node is TextEdit or node is Slider or node is ScrollBar or node is SpinBox:
		return
	if node is Control and node.mouse_filter == Control.MOUSE_FILTER_STOP:
		node.mouse_filter = Control.MOUSE_FILTER_PASS
	if node is ScrollContainer or node.child_entered_tree.is_connected(_allow_scroll_gesture):
		return
	node.child_entered_tree.connect(_allow_scroll_gesture)
	for child in node.get_children():
		_allow_scroll_gesture(child)


static func style_button(b: Button, color: Color, radius: int = 18, lip_color: Color = Color(-1, 0, 0)) -> void:
	b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, TOUCH_MIN_H)
	var role: String = "secondary"
	if color == GREEN or color == GOLD or color == ORANGE:
		role = "primary"
	elif color == GREY:
		role = "locked"
	elif color == RED:
		role = "danger"
	atlas_button(b, role, b.custom_minimum_size.y, 0)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER


static func label(text: String, size: int = 20, color: Color = TEXT, outline: int = 5) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", bold_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Conteneur de mise en page : laisse passer les clics vers la carte.
static func ignore_mouse(c: Control) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func chip(text: String, color: Color, size: int = 18) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#1e2937").lerp(color, 0.22)
	s.border_color = Color(color, 0.75)
	s.set_border_width_all(maxi(1, sp(1) if compact_mode() else 1))
	s.set_corner_radius_all(roundi(size * 0.35))
	s.content_margin_left = size * 0.55
	s.content_margin_right = size * 0.55
	s.content_margin_top = size * 0.12
	s.content_margin_bottom = size * 0.12
	p.add_theme_stylebox_override("panel", s)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(label(text, size, color.lerp(Color.WHITE, 0.55), 0))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


# --- Atlas de terrain (écrans pilotes : fiche de parcelle et production) ----------------------------
# Boutons de la maquette (coins de 6, bord inférieur), palette sobre, rythme 8 / 16 / 24.

const A_BG: Color = NAVY_DARK
const A_PANEL: Color = NAVY
const A_BORDER: Color = OUTLINE
const A_TEXT: Color = TEXT
const A_SOFT: Color = TEXT_SOFT
const A_ACTION: Color = Color("#dbbf83")
const A_FOCUS: Color = Color("#ffd687")
const A_LOCKED: Color = Color("#384d60")
const A_WARN: Color = Color("#F2B866")

## Cible minimale de toucher : 44 unités à l'écran (converties en unités de conception quand l'écran est réduit).
static func min_target(scale: float) -> float:
	return maxf(44.0 / maxf(scale, 0.1), 44.0)


static func a_box(fill: Color, border: Color, lip: int = 2, radius: int = 6, margin: int = 16) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(1)
	s.border_width_bottom = 1 + lip
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


static func a_panel(fill: Color = A_PANEL) -> StyleBoxFlat:
	var s: StyleBoxFlat = a_box(fill, A_BORDER, 0, 8, 16)
	s.set_border_width_all(1)
	return s


## Panneau des vues du monde (maquette EW-068) : fond, filet, coins et ombre.
static func map_panel(unit: float = 1.0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#1e2937")
	face.border_color = Color("#3b4a5c")
	face.set_border_width_all(1)
	face.set_corner_radius_all(roundi(10 * unit))
	face.shadow_color = Color(0, 0, 0, 0.18)
	face.shadow_size = roundi(18 * unit)
	face.shadow_offset = Vector2(0, 12 * unit)
	return face


## role : "primary" (action pleine), "secondary" (contour discret), "locked" (verrouillé, cause lisible).
static func atlas_button(b: Button, role: String = "primary", min_h: float = 44.0, font_size: int = 22) -> void:
	b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, min_h)
	var txt: Color = {"secondary": A_TEXT, "locked": A_SOFT, "danger": Color.WHITE}.get(role, A_BG)
	var unit := design_k()
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(state, button_face("locked" if state == "disabled" else role, state, unit))
	b.add_theme_stylebox_override("focus", focus_face(unit))
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", bold_font())
	if font_size > 0:
		b.add_theme_font_size_override("font_size", font_size)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, txt)
	b.add_theme_color_override("font_disabled_color", A_SOFT)
	b.add_theme_constant_override("outline_size", 0)


## Façade d'un bouton : fond uni posé sur un bord inférieur plus sombre. `unit` : unités du conteneur par pixel.
static func button_face(role: String, state: String = "normal", unit: float = 1.0) -> StyleBoxFlat:
	var fill: Color = {"secondary": Color("#27354a"), "locked": Color("#3a4758"), "danger": Color("#d9534f")}.get(role, Color("#dcc18c"))
	var lip: Color = {"secondary": Color("#3f4f66"), "locked": Color("#2c3847"), "danger": Color("#9b3330")}.get(role, Color("#a8905f"))
	if role != "locked":
		if state == "hover":
			fill = fill.lightened(0.09)
		elif state in ["pressed", "hover_pressed"]:
			fill = fill.darkened(0.08)
	var face := StyleBoxFlat.new()
	face.bg_color = fill
	face.border_color = lip
	face.set_border_width_all(maxi(1, roundi(unit)) if role == "secondary" else 0)
	face.border_width_bottom = maxi(2, roundi((2.0 if role == "secondary" else 3.0) * unit))
	face.set_corner_radius_all(roundi(6 * unit))
	face.content_margin_left = 16
	face.content_margin_right = 16
	face.content_margin_top = 8
	face.content_margin_bottom = 8 + face.border_width_bottom * 0.5
	return face


## Filet de sélection au clavier, autour du bouton, sans toucher à son contenu.
static func focus_face(unit: float = 1.0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.draw_center = false
	face.border_color = A_FOCUS
	face.set_border_width_all(maxi(2, roundi(2 * unit)))
	face.set_corner_radius_all(roundi(8 * unit))
	face.set_expand_margin_all(maxi(3, roundi(2 * unit)))
	return face


## Façade sélectionnée des onglets et de la navigation, sans modifier la cible tactile.
static func tab_face(button: Button, active: bool) -> void:
	for state: String in ["normal", "hover"]:
		var fill := A_PANEL if active else A_BG
		var face := a_box(fill.lightened(0.13) if state == "hover" else fill, A_ACTION if active else A_BORDER, 2)
		button.add_theme_stylebox_override(state, face)
		button.add_theme_color_override("font_hover_color" if state == "hover" else "font_color", A_ACTION if active else A_TEXT)


## Texte sans cerne, casse normale (style Atlas).
static func a_label(text: String, size: int = 22, color: Color = A_TEXT, bold: bool = false) -> Label:
	install_symbol_font()
	var l := Label.new()
	l.text = text
	if bold:
		l.add_theme_font_override("font", bold_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# --- Mise en page adaptative (grand écran / paysage mobile compact) ------------------------------

## Onglet de gestion : couleur de sélection stable au toucher, au survol et au clavier.
static func management_tab(button: Button) -> void:
	atlas_button(button, "secondary", tap(), fs(22, 12))
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var active := a_box(A_PANEL, A_ACTION, 3)
	button.add_theme_stylebox_override("pressed", active)
	button.add_theme_stylebox_override("hover_pressed", active)
	button.add_theme_color_override("font_pressed_color", A_ACTION)
	button.add_theme_color_override("font_hover_pressed_color", A_ACTION)


## Taille réelle de la fenêtre principale (celle que lit aussi le HUD ; fonctionne aussi sans écran, pour les tests).
## Unité commune aux fenêtres PC. Les dimensions sont exprimées en pixels
## logiques avant suréchantillonnage (D). Le canevas du jeu reste indépendant.
const PC := {
	"title":24, "text":13, "amount":13, "icon":22, "button":36, "tab":34,
	"field":34, "row":44, "gap":10, "padding":14, "header":56, "caption":12,
}
static var desktop_preference := 0.0
## Part de l'écran prise par une grande fenêtre sur PC : elle remplit l'espace entre la barre du haut et celle du bas.
const WINDOW_SHARE := 0.8
## Agrandissement des textes et commandes des fenêtres PC ; à 80 % de l'écran, leur mise en page reste celle réglée à 70 %.
const WINDOW_ZOOM := WINDOW_SHARE / 0.7


static func desktop_density(available: Vector2, system: float, preference: float) -> float:
	if available.x <= 1020 or available.y <= 600:
		return 1.0
	# Le plus petit axe donne le budget, y compris sur un écran ultra-large.
	var budget := minf(available.x / 1280.0, available.y / 720.0)
	var normal := minf(clampf(system, 1.0, 3.0), maxf(1.0, budget))
	if preference > 0.0:
		return normal * preference
	return maxf(normal, clampf(1.0 + (budget - 1.0) * .28, 1.0, 1.42))


static func desktop_factor() -> float:
	if phone_layout() or narrow_layout():
		return 1.0
	var system := DisplayServer.screen_get_scale()
	if OS.has_feature("windows") and system <= 1.0:
		system = DisplayServer.screen_get_dpi() / 96.0
	# Sur le web le ratio de pixels est déjà pris en compte par window_size.
	if OS.has_feature("web"):
		system = 1.0
	var available := available_rect(physical_window_size()).size / pixel_ratio()
	return desktop_density(available, system, desktop_preference) * WINDOW_ZOOM


static func layout_size() -> Vector2:
	return window_size() / desktop_factor()


static var _icons: Dictionary = {}

## Pictogramme à la taille voulue, pour les contrôles de Godot qui dessinent leur icône sans l'agrandir.
static func scaled_icon(id: String, side: int, flip := false) -> Texture2D:
	var key := "%s:%d:%s" % [id, side, flip]
	if not _icons.has(key):
		var image := (load("res://empire/atlas/pictogrammes/%s.svg" % id) as Texture2D).get_image()
		if image.is_compressed():
			image.decompress()
		image.resize(side, side, Image.INTERPOLATE_LANCZOS)
		if flip:
			image.flip_y()
		_icons[key] = ImageTexture.create_from_image(image)
	return _icons[key]


## Champ numérique : flèches assez grandes pour le doigt. `px` : taille du texte.
static func dress_spin(box: SpinBox, px: int) -> void:
	box.get_line_edit().add_theme_font_size_override("font_size", px)
	for state: String in ["", "_hover", "_pressed", "_disabled"]:
		box.add_theme_icon_override("up" + state, scaled_icon("down", px, true))
		box.add_theme_icon_override("down" + state, scaled_icon("down", px))
	box.add_theme_constant_override("buttons_width", roundi(px * 2.4))


## Liste déroulante : flèche visible et menu lisible. `px` : taille du texte dans le repère du bouton.
static func dress_options(option: OptionButton, px: int) -> void:
	var side := maxi(8, px)
	option.add_theme_icon_override("arrow", scaled_icon("down", side))
	option.add_theme_constant_override("arrow_margin", roundi(side * 0.7))
	option.add_theme_font_size_override("font_size", px)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var face := option.get_theme_stylebox(state)
		if face is StyleBoxFlat and face.content_margin_right < side * 2.0:
			face = face.duplicate()
			face.content_margin_right = side * 2.0
			option.add_theme_stylebox_override(state, face)
	var menu := option.get_popup()
	menu.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	menu.add_theme_font_size_override("font_size", px)
	menu.add_theme_constant_override("v_separation", roundi(px * 0.9))


## En-tête commun des fenêtres : pictogramme encadré, titre, croix rouge. `unit` : unités du conteneur par pixel.
## Le contenu est une HBoxContainer (premier enfant) : les commandes propres à l'écran se placent avant la croix.
static func window_header(title: String, picture: String, unit: float, phone: bool, on_close: Callable) -> PanelContainer:
	var bar := PanelContainer.new()
	bar.name = "WindowHeader"
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#283546")
	face.border_color = Color("#3a495b")
	face.border_width_bottom = maxi(1, roundi(unit))
	face.corner_radius_top_left = roundi(9 * unit)
	face.corner_radius_top_right = roundi(9 * unit)
	face.content_margin_left = roundi((10 if phone else PC.padding) * unit)
	face.content_margin_right = face.content_margin_left
	bar.add_theme_stylebox_override("panel", face)
	bar.custom_minimum_size.y = roundi((50 if phone else PC.header) * unit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8 * unit))
	bar.add_child(row)
	row.add_child(icon_tile(picture, unit, 17 if phone else PC.icon))
	var heading := window_title(title, roundi((20 if phone else PC.title) * unit))
	heading.name = "Title"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(heading)
	var close := close_button(on_close, unit, maxf(42, tap() / unit) if phone else PC.button)
	close.set_meta("tut", "panel_close")
	row.add_child(close)
	return bar


## Pictogramme doré dans son cadre, à gauche du titre d'une fenêtre.
static func icon_tile(picture: String, unit: float, side: float) -> PanelContainer:
	var tile := PanelContainer.new()
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#303e4e")
	face.border_color = Color("#89764f")
	face.set_border_width_all(maxi(1, roundi(unit)))
	face.set_corner_radius_all(roundi(6 * unit))
	face.set_content_margin_all(roundi(4 * unit))
	tile.add_theme_stylebox_override("panel", face)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon := TextureRect.new()
	icon.texture = load("res://empire/atlas/pictogrammes/%s.svg" % picture)
	icon.modulate = Color("#e5c785")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2.ONE * roundi(side * unit)
	tile.add_child(icon)
	return tile


static func panel_unit(canvas: Vector2) -> float:
	return canvas.x / maxf(layout_size().x, 1.0)


static func window_size() -> Vector2:
	return physical_window_size() / pixel_ratio()


## Taille de la fenêtre en pixels physiques (celle du canvas ; ×2 à ×3 la taille CSS sur un téléphone).
static func physical_window_size() -> Vector2:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return Vector2(tree.root.size)
	return Vector2(DisplayServer.window_get_size())


static var _pixel_ratio: float = 0.0

## Android expose la densité logique du système en dpi (160 dpi = 1 dp par pixel).
## screen_get_scale() est bridé par la hauteur du rendu, notamment en paysage.
static func _android_density_ratio(density_dpi: int, fallback: float) -> float:
	return float(density_dpi) / 160.0 if density_dpi > 0 else maxf(1.0, fallback)


## Un dépliage peut changer la densité sans changer les dimensions annoncées.
## Les aperçus de recette conservent leur densité simulée.
static func refresh_density() -> float:
	if not preview_phone and (OS.has_feature("mobile") or OS.has_feature("web")):
		_pixel_ratio = 0.0
	return pixel_ratio()


## Pixels physiques par unité logique sur le Web et les téléphones à haute densité.
static func pixel_ratio() -> float:
	if _pixel_ratio > 0.0:
		return _pixel_ratio
	if OS.has_feature("web"):
		var r: Variant = JavaScriptBridge.eval("window.devicePixelRatio || 1", true)
		_pixel_ratio = clampf(float(r), 1.0, 4.0) if r is float or r is int else 1.0
	elif OS.has_feature("android"):
		var dpi := DisplayServer.screen_get_dpi()
		var ratio := _android_density_ratio(dpi, DisplayServer.screen_get_scale())
		if dpi > 0:
			_pixel_ratio = ratio
		return ratio
	elif OS.has_feature("mobile"):
		_pixel_ratio = maxf(1.0, DisplayServer.screen_get_scale())
	else:
		_pixel_ratio = 1.0
	return _pixel_ratio


## Écran compact : fenêtre de moins de 1100 px de large (téléphone en paysage).
static func compact_mode() -> bool:
	var w: Vector2 = window_size()
	return w.x > 0.0 and w.x < 1100.0


## Unités de conception par pixel écran (1 sur grand écran) : 11 × design_k() = 11 px réels en compact.
static func design_k() -> float:
	var w: Vector2 = window_size()
	if w.x <= 0.0 or w.x >= 1100.0:
		return 1.0
	return 1.0 / maxf(minf(w.x / 1920.0, w.y / 1080.0), 0.1)


## Agrandissement général des textes et boutons en mode compact (téléphone), appliqué à toutes les tailles passées à `fs`.
const MOBILE_BOOST: float = 1.15


## Taille de police : `desktop` en unités de conception sur grand écran, `compact` en pixels réels en compact.
static func fs(desktop: int, compact: int) -> int:
	return int(round(float(compact) * MOBILE_BOOST * design_k())) if compact_mode() else desktop


## Espacement en pixels réels (converti en unités de conception).
static func sp(px: float) -> int:
	return int(round(px * design_k()))


## Cible de toucher minimale (44 px réels en compact, 44 unités sinon).
static func tap() -> float:
	return min_target(1.0 / design_k() if compact_mode() else 1.0)

## Pastille d’état dans le coin du bouton. Ne modifie ni sa taille ni sa cible.
static func idle_dot(button: Button, detail: String, units_per_pixel: float = 0.0) -> void:
	var dot := button.get_node_or_null("IdleDot") as Panel
	if detail.is_empty():
		if dot != null:
			dot.hide()
		return
	var unit := units_per_pixel if units_per_pixel > 0.0 else design_k()
	if dot == null:
		dot = Panel.new()
		dot.name = "IdleDot"
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.focus_mode = Control.FOCUS_NONE
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#f24343")
		face.border_color = Color("#172333")
		face.set_border_width_all(maxi(1, roundi(unit)))
		face.set_corner_radius_all(64)
		dot.add_theme_stylebox_override("panel", face)
		button.add_child(dot)
		dot.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	var diameter := roundi((11 if narrow_layout() else 14) * unit)
	var inset := roundi(2 * unit)
	dot.offset_left = -diameter - inset
	dot.offset_right = -inset
	dot.offset_top = inset
	dot.offset_bottom = inset + diameter
	dot.show()
	button.accessibility_name += " · " + detail
	button.tooltip_text += ("\n" if not button.tooltip_text.is_empty() else "") + detail


## Jauge de travaux non interactive commune au terrain et à ses bâtiments.
static func work_bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.focus_mode = Control.FOCUS_NONE
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#142132")
	track.border_color = Color("#455367")
	track.set_border_width_all(1)
	track.set_corner_radius_all(sp(4))
	var gold := StyleBoxFlat.new()
	gold.bg_color = Color("#dbbf83")
	gold.set_corner_radius_all(sp(3))
	gold.expand_margin_top = -1
	gold.expand_margin_bottom = -1
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", gold)
	bar.hide()
	return bar


## Le temps de jeu vient toujours de l'autorité, y compris après accélération.
static func work_fraction(remaining: int, total: int) -> float:
	if total <= 0 or remaining < 0:
		return 0.0
	return clampf(1.0 - float(remaining) / total, 0.0, 1.0)


## Coordonnées physiques locales à la fenêtre. Un poinçon peut être détaché du bord.
## Exclure sa projection sur le bord le plus proche, sans additionner les marges.
static func cutout_safe_area(pixels: Vector2, system: Rect2, holes: Array, gap: float) -> Rect2:
	var bounds := Rect2(Vector2.ZERO, pixels)
	var usable := bounds.intersection(system) if system.has_area() else bounds
	if not usable.has_area():
		usable = bounds
	var lo := usable.position
	var hi := usable.end
	for raw: Rect2 in holes:
		var hole := bounds.intersection(raw)
		if not hole.has_area():
			continue
		var distances := [hole.position.x, hole.position.y, pixels.x - hole.end.x, pixels.y - hole.end.y]
		match distances.find(distances.min()):
			0: lo.x = maxf(lo.x, hole.end.x + gap)
			1: lo.y = maxf(lo.y, hole.end.y + gap)
			2: hi.x = minf(hi.x, hole.position.x - gap)
			3: hi.y = minf(hi.y, hole.position.y - gap)
	return Rect2(lo, hi - lo) if hi.x > lo.x and hi.y > lo.y else usable


## Découpes physiques dans la fenêtre. Une marge iOS ou CSS seule ne localise pas la caméra.
static var _preview_holes: Array = []

static func window_cutouts() -> Array:
	if preview_phone:
		return _preview_holes
	var holes: Array = []
	if OS.has_feature("android") and not OS.has_feature("web"):
		var origin := Vector2(DisplayServer.window_get_position() - DisplayServer.screen_get_position())
		for hole: Rect2 in DisplayServer.get_display_cutouts():
			holes.append(Rect2(hole.position - origin, hole.size))
	return holes


## Pour une rangée fixe seulement, récupérer le bord si la découpe connue explique
## exactement le retrait et si aucune caméra n'intersecte la rangée. Les autres
## marges système restent prioritaires, notamment sur iOS et dans les navigateurs.
static func row_area(view: Vector2, safe: Rect2, y0: float, y1: float) -> Rect2:
	var holes := window_cutouts()
	if holes.is_empty() or view.x <= 0 or view.y <= 0:
		return safe
	var px := physical_window_size()
	var scale := view / px.max(Vector2.ONE)
	var gap := ceilf(4 * pixel_ratio())
	var projected := cutout_safe_area(px, Rect2(Vector2.ZERO, px), holes, gap)
	var left := projected.position.x * scale.x
	var right := projected.end.x * scale.x
	var clear_left := left > 0 and is_equal_approx(left, safe.position.x)
	var clear_right := right < view.x and is_equal_approx(right, safe.end.x)
	for raw: Rect2 in holes:
		var r := raw.grow(gap)
		if r.position.y * scale.y < y1 and r.end.y * scale.y > y0:
			if r.position.x * scale.x <= left:
				clear_left = false
			if r.end.x * scale.x >= right:
				clear_right = false
	var start := 0.0 if clear_left else safe.position.x
	var end_x := view.x if clear_right else safe.end.x
	return Rect2(start, safe.position.y, end_x - start, safe.size.y)


## Espace utilisable entre les encoches, dans les coordonnées du contrôle.
static func safe_rect(size: Vector2) -> Rect2:
	if preview_phone and _preview_safe.has_area():
		return Rect2(_preview_safe.position * size, _preview_safe.size * size)
	var rect := Rect2(Vector2.ZERO, size)
	var pixels := physical_window_size()
	if pixels.x <= 0 or pixels.y <= 0:
		return rect
	var scale := size / pixels
	if OS.has_feature("mobile") and not OS.has_feature("web"):
		var safe := Rect2(DisplayServer.get_display_safe_area())
		var holes := window_cutouts()
		if OS.has_feature("android"):
			safe.position -= Vector2(DisplayServer.window_get_position() - DisplayServer.screen_get_position())
		var available := cutout_safe_area(pixels, safe, holes, ceilf(4.0 * pixel_ratio()))
		rect = Rect2(available.position * scale, available.size * scale)
	if OS.has_feature("web"):
		var values: Variant = JavaScriptBridge.eval("""(() => {
			const s = getComputedStyle(document.documentElement);
			return ['left','top','right','bottom'].map(k => parseFloat(s.getPropertyValue('--safe-' + k)) || 0).join(',');
		})()""")
		if values is String:
			var edges := str(values).split_floats(",")
			if edges.size() == 4:
				var k := size / window_size().max(Vector2.ONE)
				rect.position = Vector2(edges[0], edges[1]) * k
				rect.end = size - Vector2(edges[2], edges[3]) * k
	return rect


## La recette bureau peut émuler un écran tactile aux dimensions du téléphone.
static var preview_phone := false
## Rectangle normalisé réservé aux scénarios de recette sur le bureau.
static var _preview_safe := Rect2()


static func phone_layout() -> bool:
	return preview_phone or OS.has_feature("mobile") or (OS.has_feature("web") and DisplayServer.is_touchscreen_available() and compact_mode())


static func narrow_layout() -> bool:
	var pixels := window_size()
	if pixels.x <= 0 or pixels.y <= 0:
		return false
	var usable := available_rect(physical_window_size()).size / pixel_ratio()
	return usable.x <= 1020 or usable.y <= 600


static func modal_rect(view: Vector2) -> Rect2:
	if view.x <= 0 or view.y <= 0:
		return Rect2()
	var available := available_rect(view)
	if narrow_layout() or phone_layout():
		var inset := Vector2.ONE * 8 * view / window_size().max(Vector2.ONE)
		return Rect2(available.position + inset, (available.size - 2 * inset).max(Vector2.ONE))
	var target := available.size * WINDOW_SHARE
	return Rect2(available.get_center() - target * 0.5, target)


## Le clavier peut réduire la zone visible sans redimensionner le canevas.
static func available_rect(size: Vector2) -> Rect2:
	var rect := safe_rect(size)
	var scale := size / physical_window_size().max(Vector2.ONE)
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		rect.end.y = minf(rect.end.y, size.y - maxf(0, DisplayServer.virtual_keyboard_get_height()) * scale.y)
	if OS.has_feature("web"):
		var win := JavaScriptBridge.get_interface("window")
		var vp: JavaScriptObject = win.visualViewport
		if vp != null:
			var ratio := size.y / maxf(1, float(win.innerHeight))
			rect = rect.intersection(Rect2(0, float(vp.offsetTop)*ratio, size.x, float(vp.height)*ratio))
	return rect


## Taille de la fenêtre en unités de conception (≈ 2336 × 1080 sur un téléphone en paysage).
static func view_size() -> Vector2:
	var w: Vector2 = window_size()
	if w.x <= 0.0 or w.y <= 0.0:
		return Vector2(1920, 1080)
	return w / maxf(minf(w.x / 1920.0, w.y / 1080.0), 0.1)


## Largeur d'une fenêtre modale : `desktop` sur grand écran, presque toute la largeur visible en compact.
static func modal_w(desktop: float) -> float:
	return view_size().x * 0.84 if compact_mode() else desktop


## Hauteur d'une zone défilante : `desktop` sur grand écran ; en compact, la hauteur visible moins `reserve`
## (titre, marges et bords de la fenêtre, en unités de conception).
static func modal_h(desktop: float, reserve: float) -> float:
	return maxf(view_size().y - float(modal_top()) - float(sp(8)) - reserve, 120.0) if compact_mode() else desktop


## Marge haute des fenêtres modales : en compact, elles commencent sous la barre du haut (recherche, ressources, réglages).
static func modal_top() -> int:
	return sp(52) if compact_mode() else 0


## Retouche mobile (téléphone en paysage) d'un panneau : polices lisibles (≥ 12 px réels), boutons, champs et puces à la taille
## du doigt, icônes un peu plus grandes. Aucun effet sur grand écran. Les lignes ajoutées plus tard sont adaptées aussi.
## `scale` : agrandissement des polices (1,0 = seulement le plancher de lisibilité, pour les écrans déjà pensés en compact).
static func mobile_fit(node: Node, scale: float = 1.2) -> void:
	if not compact_mode() or node.has_meta("mfit_skip"):   # « mfit_skip » : composant dessiné sur mesure (bandeaux du classement), laissé tel quel
		return
	if not node.has_meta("mfit_watch"):
		node.set_meta("mfit_watch", true)
		node.child_entered_tree.connect(mobile_fit.bind(scale))
	_fit_node(node, scale)
	for child in node.get_children():
		mobile_fit(child, scale)


static func _fit_node(n: Node, scale: float) -> void:
	if n.has_meta("mfit") or not n is Control:
		return
	n.set_meta("mfit", true)
	var c := n as Control
	if n is Label and scale > 1.0 and c.custom_minimum_size.x > 0.0:   # colonnes de texte à largeur fixe : suivent la police
		c.custom_minimum_size.x *= 1.4
	if n is Label or n is Button or n is LineEdit:
		var cur: int = c.get_theme_font_size("font_size")
		var nxt: int = maxi(int(round(float(cur) * scale)), sp(12))
		if nxt > cur:
			c.add_theme_font_size_override("font_size", nxt)
	if n is Button or n is LineEdit:
		var m: Vector2 = c.custom_minimum_size
		var t: float = tap()
		c.custom_minimum_size = Vector2(maxf(m.x, t) if m.x > 0.0 else 0.0, maxf(m.y, t))
		for child in c.get_children():   # pictogramme posé à la main dans un bouton (croix de fermeture) : agrandi et recentré
			if child is UiIcon and (child as Control).anchor_right == 0.0 and (child as Control).anchor_bottom == 0.0:   # (les icônes ancrées suivent déjà le bouton)
				var ic := child as Control
				ic.set_meta("mfit", true)
				ic.custom_minimum_size *= 1.25
				ic.size = ic.custom_minimum_size
				ic.position = (c.custom_minimum_size - ic.custom_minimum_size) / 2.0
	elif n is UiIcon and scale > 1.0 and not n.get_parent() is Button:
		c.custom_minimum_size *= 1.25
