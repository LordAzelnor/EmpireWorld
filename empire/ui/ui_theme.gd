class_name UiTheme
extends RefCounted
## Style « jeu mobile » : carrés arrondis épais, couleurs vives, texte blanc cerné.
## Tout le style passe par ici pour pouvoir le changer à un seul endroit.

const NAVY_DARK: Color = Color("#0e1a33")
const NAVY: Color = Color("#1b2d52")
const NAVY_LIGHT: Color = Color("#2c4f8c")
const OUTLINE: Color = Color("#0a1226")
const TEXT: Color = Color("#ffffff")
const TEXT_SOFT: Color = Color("#b9cdf0")

const GREEN: Color = Color("#4cd137")
const BLUE: Color = Color("#3d9bff")
const ORANGE: Color = Color("#ff9f1c")
const RED: Color = Color("#ff4757")
const PURPLE: Color = Color("#a55eea")
const GOLD: Color = Color("#ffd32a")
const TEAL: Color = Color("#1dd1a1")
const PINK: Color = Color("#ff6b9d")
const GREY: Color = Color("#7f8fa6")

static var _bold: FontVariation = null


static func bold_font() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.55
	return _bold


## Fond arrondi avec « lèvre » plus sombre en bas (effet bouton en relief) et ombre portée.
static func box(color: Color, radius: int = 18, lip: int = 6, border: Color = Color(-1, 0, 0), shadow: bool = true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	var b: Color = border if border.r >= 0.0 else color.darkened(0.45)
	s.border_color = b
	s.set_border_width_all(3)
	s.border_width_bottom = 3 + lip
	if shadow:
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = 7
		s.shadow_offset = Vector2(0, 5)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10 + lip
	return s


static func panel(color: Color = NAVY, radius: int = 24) -> StyleBoxFlat:
	return box(color, radius, 6, OUTLINE)


## Hauteur minimale d'un bouton pour un appui tactile confortable.
const TOUCH_MIN_H: float = 58.0


## Défilement au doigt : seuil avant de considérer un glissement (évite de scroller en appuyant) et barre plus large.
static func touch_scroll(sc: ScrollContainer) -> void:
	sc.scroll_deadzone = 14
	sc.get_v_scroll_bar().custom_minimum_size.x = 14.0


static func style_button(b: Button, color: Color, radius: int = 18, lip_color: Color = Color(-1, 0, 0)) -> void:
	b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, TOUCH_MIN_H)
	var lip: Color = lip_color if lip_color.r >= 0.0 else color.darkened(0.4)
	var normal: StyleBoxFlat = box(color, radius, 7, lip)
	var hover: StyleBoxFlat = box(color.lightened(0.15), radius, 7, lip)
	var pressed: StyleBoxFlat = box(color.darkened(0.08), radius, 2, lip, false)
	pressed.content_margin_top = 10 + 5
	pressed.content_margin_bottom = 10 + 2
	var disabled: StyleBoxFlat = box(Color("#5b6b86"), radius, 5, Color("#3a465c"), false)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", bold_font())
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
	b.add_theme_color_override("font_disabled_color", Color("#c3cde0"))
	b.add_theme_color_override("font_outline_color", OUTLINE)
	b.add_theme_constant_override("outline_size", 6)


static func label(text: String, size: int = 20, color: Color = TEXT, outline: int = 5) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", bold_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", OUTLINE)
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Conteneur de mise en page : laisse passer les clics vers la carte.
static func ignore_mouse(c: Control) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func chip(text: String, color: Color, size: int = 18) -> PanelContainer:
	var p := PanelContainer.new()
	var s: StyleBoxFlat = box(color, 14, 3, color.darkened(0.45), false)
	s.content_margin_top = 4
	s.content_margin_bottom = 4 + 3
	s.content_margin_left = 12
	s.content_margin_right = 12
	p.add_theme_stylebox_override("panel", s)
	p.add_child(label(text, size, TEXT, 4))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p
