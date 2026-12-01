class_name ChatSkin
extends RefCounted
## Palette et pictogrammes de la maquette Tchat.html, limités au tiroir.

const PAPER := Color("#f7f5eb")
const BAND := Color("#eeefe3")
const ENTRY := Color("#fbfbf5")
const INK := Color("#203d30")
const BODY := Color("#27372f")
const MUTED := Color("#5e705e")
const HAIR := Color("#d9dfd2")
const FOREST := Color("#193c30")
const GOLD := Color("#dfc78b")
const GREEN := Color("#236044")
const SAGE := Color("#e6efdf")
const ALERT := Color("#8e382e")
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
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var bg := fill
		match state:
			"hover": bg = fill.lerp(ink, 0.09)
			"pressed": bg = fill.lerp(ink, 0.18)
			"disabled": bg = Color("#d0d9c9")
		b.add_theme_stylebox_override(state, box(bg, radius, 6, 0))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_color_override("icon_disabled_color", MUTED)
	var focus := box(Color.TRANSPARENT, radius, 0, 0, Color("#71977f"))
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
		bar.add_theme_stylebox_override(state, box(Color("#b6c1ac"), 3, 3))
