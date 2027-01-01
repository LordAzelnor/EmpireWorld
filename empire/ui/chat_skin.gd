class_name ChatSkin
extends RefCounted
## Couleurs, pictogrammes et contrôles du tchat.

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


## Le liseré et le focus restent dans la cible, y compris au bord d'une découpe.
static func tab_face(button: Button, unit: float) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var shape := UiNight.box(UiNight.BAR_TOP[0], 14.0 * unit)
		shape.set_border_width_all(maxi(1, roundi(unit)))
		shape.border_color = UiNight.FRAME
		match state:
			"hover":
				shape.bg_color = shape.bg_color.lerp(UiNight.GOLD, 0.1)
				shape.border_color = UiNight.GOLD_LIGHT
			"pressed", "hover_pressed":
				shape.bg_color = UiNight.BAR_BOTTOM[1]
				shape.border_color = UiNight.GOLD
			"disabled":
				shape.border_color = UiNight.PALE
			"focus":
				shape = UiNight.focus(unit, 12.0 * unit)
				shape.set_expand_margin_all(0)
		shape.corner_radius_top_left = 0
		shape.corner_radius_bottom_left = 0
		button.add_theme_stylebox_override(state, shape)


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
