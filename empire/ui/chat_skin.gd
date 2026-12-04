class_name ChatSkin
extends RefCounted
## Palette et pictogrammes de la maquette Tchat.html, limités au tiroir.

const PAPER := Color("#1b344a")
const BAND := Color("#213f58")
const ENTRY := Color("#182e40")
const INK := Color("#e6eff1")
const BODY := Color("#d4e5ef")
const MUTED := Color("#b1c6d6")
const HAIR := Color("#49667d")
const FOREST := Color("#143555")
const GOLD := Color("#dfc78b")
const GREEN := Color("#a7d7f0")
const SAGE := Color("#2e4c63")
const ALERT := Color("#ffb5a9")
const SERIF := preload("res://empire/fonts/tchat_serif.ttf")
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


static func button(b: Button, fill := PAPER, ink := INK, height := 44, radius := 8) -> void:
	b.custom_minimum_size.y = height
	b.add_theme_font_override("font", UiTheme.bold_font())
	b.add_theme_font_size_override("font_size", 13)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var bg := fill
		match state:
			"hover": bg = fill.lerp(ink, 0.09)
			"pressed", "hover_pressed": bg = fill.darkened(0.15)
			"disabled": bg = Color("#344c60")
		var face := box(bg, radius, 6, 0, HAIR)
		face.border_width_bottom = 1 if state in ["pressed", "hover_pressed"] else 2
		b.add_theme_stylebox_override(state, face)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_color_override("icon_disabled_color", MUTED)
	var focus := box(Color.TRANSPARENT, radius, 0, 0, UiTheme.A_FOCUS)
	focus.set_border_width_all(2)
	b.add_theme_stylebox_override("focus", focus)


static func glyph_button(b: Button, glyph: Glyph, side: int, description: String) -> void:
	b.icon = icon(glyph)
	b.add_theme_constant_override("icon_max_width", side)
	b.tooltip_text = description
	b.accessibility_name = description


static func scrollbar(scroll: ScrollContainer) -> void:
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 6
	bar.add_theme_stylebox_override("scroll", box(PAPER, 3, 3))
	for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(state, box(Color("#698da7"), 3, 3))
