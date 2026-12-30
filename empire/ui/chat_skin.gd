class_name ChatSkin
extends RefCounted
## Couleurs, pictogrammes et contrôles du tchat.

# Languette de la carte : inchangée depuis la maquette Tchat.html.
const TAB_PAPER := Color("#1b344a")
const TAB_ENTRY := Color("#182e40")
const TAB_GOLD := Color("#dfc78b")
# Tiroir : nuit et or (maquette EW-069). Il est composé en unités de cette maquette, puis mis à l'échelle d'un bloc.
const INK := UiNight.TEXT
const BODY := Color("#dbe3eb")
const MUTED := UiNight.SOFT
const HAIR := Color(1, 1, 1, 0.07)
const GOLD := UiNight.GOLD_LIGHT
const ALERT := UiNight.ALERT
const ICONS := preload("res://empire/atlas/pictogrammes/tchat.svg")
enum Glyph { CHAT, GLOBE, MAIL, FOLD, BACK, NEXT, SEND }


static func icon(glyph: Glyph) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = ICONS
	texture.region = Rect2(glyph * 96, 0, 96, 96)
	return texture


static func box(fill: Color, radius := 0, x_pad := 0, y_pad := 0, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.border_color = border
	style.set_border_width_all(1 if border.a > 0 else 0)
	style.content_margin_left = x_pad
	style.content_margin_right = x_pad
	style.content_margin_top = y_pad
	style.content_margin_bottom = y_pad
	return style


static func band(parent: Control, style: StyleBoxFlat) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


## Fond de la languette, dans ses propres teintes.
static func tab_face(b: Button, fill: Color, ink: Color) -> void:
	b.add_theme_font_override("font", UiTheme.bold_font())
	b.add_theme_font_size_override("font_size", 13)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var bg := fill
		match state:
			"hover": bg = fill.lerp(ink, 0.09)
			"pressed", "hover_pressed": bg = fill.darkened(0.15)
			"disabled": bg = Color("#344c60")
		var face := box(bg, 8, 6, 0, Color("#49667d"))
		face.border_width_bottom = 1 if state in ["pressed", "hover_pressed"] else 2
		b.add_theme_stylebox_override(state, face)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_color_override("font_disabled_color", Color("#b1c6d6"))
	b.add_theme_color_override("icon_disabled_color", Color("#b1c6d6"))
	var focus := box(Color.TRANSPARENT, 8, 0, 0, UiTheme.A_FOCUS)
	focus.set_border_width_all(2)
	b.add_theme_stylebox_override("focus", focus)


## Bouton du tiroir : « bare » (texte doré, sans fond), « quiet » (fond au survol) ou « gold ».
static func button(b: Button, role := "bare", height := 44) -> void:
	b.custom_minimum_size.y = height
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UiNight.font(UiNight.SEMI))
	b.add_theme_font_size_override("font_size", 14)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face: StyleBox = box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 10, 8)
		if role == "gold" and state == "disabled":
			face = box(UiNight.TONE, 10, 8)
		elif role == "gold":
			face = UiNight.GoldFace.new()
			face.lift = 0.12 if state == "hover" else 0.0
			face.content_margin_left = 8
			face.content_margin_right = 8
		b.add_theme_stylebox_override(state, face)
	b.add_theme_stylebox_override("focus", UiNight.focus(1.0, 10.0))
	var ink: Color = {"gold": UiNight.INK, "quiet": INK}.get(role, GOLD)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color",
			"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_color_override("font_disabled_color", UiNight.PALE)
	b.add_theme_color_override("icon_disabled_color", UiNight.PALE)


## Texte du tiroir.
static func label(text: String, px: float, color: Color = MUTED, face: Font = UiNight.POPPINS) -> Label:
	return UiNight.label(text, px, color, face)


static func glyph_button(b: Button, glyph: Glyph, side: int, description: String) -> void:
	b.icon = icon(glyph)
	b.add_theme_constant_override("icon_max_width", side)
	b.tooltip_text = description
	b.accessibility_name = description


static func scrollbar(scroll: ScrollContainer) -> void:
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 6
	bar.add_theme_stylebox_override("scroll", box(Color.TRANSPARENT, 3, 3))
	for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(state, box(Color(1, 1, 1, 0.16 if state == "grabber" else 0.28), 3, 3))
