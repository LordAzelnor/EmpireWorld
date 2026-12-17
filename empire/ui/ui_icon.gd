class_name UiIcon
extends Control
## Icônes vectorielles dessinées par code (aucune image) : formes pleines, couleurs vives,
## contour sombre. Taille libre : tout est calculé à partir de custom_minimum_size.

enum Kind { MAP, FACTORY, PIN, COINS, PERSON, CHART, TROPHY, MAIL, GEAR, STAR, CLOCK, LOCK, CLOSE, BACK, HOME, PLUS, MINUS, BADGE, HAMMER, LEAF, PICKAXE, FLASK, SHOP, CHIP, CHAT, BELL, BOLT, NEXT, DOWN, STOCK, GLOBE }

var kind: Kind = Kind.STAR
var badge_text: String = ""
var badge_color: Color = UiTheme.BLUE
var _s: float = 64.0
var _o: Vector2 = Vector2.ZERO


static func make(k: Kind, px: float = 56.0) -> UiIcon:
	var i := UiIcon.new()
	i.kind = k
	i.custom_minimum_size = Vector2(px, px)
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return i


static func family_kind(family_id: String) -> Kind:
	match family_id:
		"agriculture":
			return Kind.LEAF
		"extraction":
			return Kind.PICKAXE
		"transformation":
			return Kind.FLASK
		"manufacturing":
			return Kind.GEAR
		"commerce":
			return Kind.SHOP
	return Kind.CHIP


static func badge(text: String, color: Color, px: float = 44.0) -> UiIcon:
	var i: UiIcon = make(Kind.BADGE, px)
	i.badge_text = text
	i.badge_color = color
	return i


func _p(x: float, y: float) -> Vector2:
	return _o + Vector2(x, y) * _s


var _shadow: bool = false


func _line(a: Vector2, b: Vector2, c: Color, w: float, aa: bool = false) -> void:
	if not _shadow:
		draw_line(a, b, c, w, aa)


func _arc(c: Vector2, r: float, a0: float, a1: float, n: int, col: Color, w: float, aa: bool = false) -> void:
	if not _shadow:
		draw_arc(c, r, a0, a1, n, col, w, aa)


func _str_out(f: Font, pos: Vector2, t: String, al: int, wd: float, fs: int, sz: int, col: Color) -> void:
	if not _shadow:
		draw_string_outline(f, pos, t, al, wd, fs, sz, col)


func _str(f: Font, pos: Vector2, t: String, al: int, wd: float, fs: int, col: Color) -> void:
	if not _shadow:
		draw_string(f, pos, t, al, wd, fs, col)


func _poly(pts: Array, color: Color) -> void:
	var v := PackedVector2Array()
	for p in pts:
		v.append(_p(float((p as Array)[0]), float((p as Array)[1])))
	if _shadow:
		var sh := PackedVector2Array()
		for q in v:
			sh.append(q + Vector2(0.025, 0.05) * _s)
		draw_colored_polygon(sh, Color(0, 0, 0, 0.3))
		return
	draw_colored_polygon(v, color)
	var o: PackedVector2Array = v.duplicate()
	o.append(v[0])
	draw_polyline(o, UiTheme.OUTLINE, maxf(2.0, _s * 0.045), true)


func _rect(x: float, y: float, w: float, h: float, color: Color) -> void:
	_poly([[x, y], [x + w, y], [x + w, y + h], [x, y + h]], color)


func _circle(x: float, y: float, r: float, color: Color) -> void:
	if _shadow:
		draw_circle(_p(x, y) + Vector2(0.025, 0.05) * _s, r * _s, Color(0, 0, 0, 0.3))
		return
	draw_circle(_p(x, y), r * _s, color)
	_arc(_p(x, y), r * _s, 0.0, TAU, 32, UiTheme.OUTLINE, maxf(2.0, _s * 0.045), true)


func _arc_points(cx: float, cy: float, r: float, a0: float, a1: float, n: int = 14) -> Array:
	var pts: Array = []
	for i in n + 1:
		var a: float = lerpf(a0, a1, float(i) / float(n))
		pts.append([cx + cos(a) * r, cy + sin(a) * r])
	return pts


const ATLAS_ICONS := {
	Kind.MAP: "map", Kind.FACTORY: "building", Kind.PIN: "pin", Kind.COINS: "coin", Kind.PERSON: "people",
	Kind.CHART: "chart", Kind.TROPHY: "trophy", Kind.MAIL: "mail", Kind.GEAR: "gear", Kind.CLOCK: "clock",
	Kind.LOCK: "lock", Kind.CLOSE: "x", Kind.BACK: "left", Kind.HOME: "home", Kind.PLUS: "plus",
	Kind.MINUS: "minus", Kind.LEAF: "leaf", Kind.PICKAXE: "pick", Kind.SHOP: "market", Kind.CHAT: "chat", Kind.BELL: "bell", Kind.BOLT: "bolt", Kind.NEXT: "right", Kind.DOWN: "down", Kind.STOCK: "stocks", Kind.GLOBE: "globe"}
static var _icons: Dictionary = {}

static func atlas_texture(k: Kind) -> Texture2D:
	if not _icons.has(k):
		_icons[k] = load("res://empire/atlas/pictogrammes/%s.svg" % ATLAS_ICONS[k])
	return _icons[k]

func _draw() -> void:
	_s = minf(size.x, size.y)
	_o = Vector2((size.x - _s) / 2.0, (size.y - _s) / 2.0)
	if ATLAS_ICONS.has(kind):
		draw_texture_rect(atlas_texture(kind), Rect2(_o, Vector2.ONE * _s), false)
		return
	_shadow = true
	_shape()
	_shadow = false
	_shape()


func _shape() -> void:
	match kind:
		Kind.MAP:
			_circle(0.5, 0.5, 0.45, UiTheme.BLUE)
			_poly([[0.28, 0.24], [0.5, 0.18], [0.58, 0.34], [0.42, 0.5], [0.24, 0.44]], UiTheme.GREEN)
			_poly([[0.56, 0.56], [0.76, 0.5], [0.8, 0.7], [0.62, 0.82]], UiTheme.GREEN)
		Kind.FACTORY:
			_rect(0.68, 0.14, 0.13, 0.4, UiTheme.RED)
			_poly([[0.1, 0.86], [0.1, 0.42], [0.32, 0.58], [0.32, 0.42], [0.54, 0.58], [0.54, 0.4], [0.9, 0.4], [0.9, 0.86]], UiTheme.ORANGE)
			_rect(0.2, 0.68, 0.14, 0.12, Color("#fff3b0"))
			_rect(0.43, 0.68, 0.14, 0.12, Color("#fff3b0"))
			_rect(0.66, 0.68, 0.14, 0.12, Color("#fff3b0"))
			_circle(0.78, 0.1, 0.07, Color.WHITE)
		Kind.PIN:
			_poly([[0.24, 0.46], [0.76, 0.46], [0.5, 0.92]], UiTheme.RED)
			_circle(0.5, 0.36, 0.28, UiTheme.RED)
			_circle(0.5, 0.36, 0.11, Color.WHITE)
		Kind.COINS:
			_circle(0.38, 0.6, 0.3, Color("#e1a800"))
			_circle(0.58, 0.42, 0.34, UiTheme.GOLD)
			_circle(0.58, 0.42, 0.2, Color("#ffe97a"))
		Kind.PERSON:
			_poly(_arc_points(0.5, 0.92, 0.36, PI, TAU), UiTheme.TEAL)
			_circle(0.5, 0.32, 0.2, Color("#ffd9b3"))
		Kind.CHART:
			_rect(0.12, 0.55, 0.2, 0.33, UiTheme.GREEN)
			_rect(0.4, 0.35, 0.2, 0.53, UiTheme.GOLD)
			_rect(0.68, 0.15, 0.2, 0.73, UiTheme.BLUE)
		Kind.TROPHY:
			_poly(_arc_points(0.22, 0.3, 0.12, PI / 2.0, PI * 1.5, 8), UiTheme.GOLD)
			_poly(_arc_points(0.78, 0.3, 0.12, -PI / 2.0, PI / 2.0, 8), UiTheme.GOLD)
			_poly([[0.26, 0.1], [0.74, 0.1], [0.68, 0.46], [0.5, 0.62], [0.32, 0.46]], UiTheme.GOLD)
			_rect(0.44, 0.6, 0.12, 0.16, Color("#e1a800"))
			_rect(0.28, 0.76, 0.44, 0.12, Color("#e1a800"))
		Kind.CHAT:
			_poly([[0.08, 0.16], [0.9, 0.16], [0.9, 0.66], [0.45, 0.66], [0.22, 0.88], [0.22, 0.66], [0.08, 0.66]], UiTheme.A_ACTION)
			_rect(0.23, 0.36, 0.50, 0.08, UiTheme.NAVY)
		Kind.MAIL:
			_rect(0.1, 0.24, 0.8, 0.54, Color("#ffffff"))
			_poly([[0.1, 0.24], [0.9, 0.24], [0.5, 0.58]], Color("#cfe3ff"))
		Kind.GEAR:
			var pts: Array = []
			for i in 16:
				var a: float = TAU * float(i) / 16.0
				var r: float = 0.46 if (i / 2) % 2 == 0 else 0.34
				pts.append([0.5 + cos(a) * r, 0.5 + sin(a) * r])
			_poly(pts, Color("#9fb4d6"))
			_circle(0.5, 0.5, 0.15, UiTheme.NAVY)
		Kind.STAR:
			var pts2: Array = []
			for i in 10:
				var a2: float = -PI / 2.0 + TAU * float(i) / 10.0
				var r2: float = 0.46 if i % 2 == 0 else 0.2
				pts2.append([0.5 + cos(a2) * r2, 0.54 + sin(a2) * r2])
			_poly(pts2, UiTheme.GOLD)
		Kind.CLOCK:
			_circle(0.5, 0.5, 0.44, Color.WHITE)
			_line(_p(0.5, 0.5), _p(0.5, 0.24), UiTheme.OUTLINE, maxf(3.0, _s * 0.08), true)
			_line(_p(0.5, 0.5), _p(0.7, 0.6), UiTheme.OUTLINE, maxf(3.0, _s * 0.08), true)
		Kind.LOCK:
			_arc(_p(0.5, 0.38), 0.2 * _s, PI, TAU, 16, Color("#c9d3e6"), maxf(4.0, _s * 0.1), true)
			_rect(0.22, 0.42, 0.56, 0.44, Color("#c9d3e6"))
			_circle(0.5, 0.62, 0.07, UiTheme.OUTLINE)
		Kind.CLOSE:
			_line(_p(0.25, 0.25), _p(0.75, 0.75), Color.WHITE, maxf(4.0, _s * 0.14), true)
			_line(_p(0.75, 0.25), _p(0.25, 0.75), Color.WHITE, maxf(4.0, _s * 0.14), true)
		Kind.BACK:
			_poly([[0.12, 0.5], [0.5, 0.14], [0.5, 0.36], [0.88, 0.36], [0.88, 0.64], [0.5, 0.64], [0.5, 0.86]], Color.WHITE)
		Kind.HOME:
			_poly([[0.5, 0.1], [0.92, 0.5], [0.8, 0.5], [0.8, 0.88], [0.2, 0.88], [0.2, 0.5], [0.08, 0.5]], Color.WHITE)
		Kind.PLUS:
			_line(_p(0.2, 0.5), _p(0.8, 0.5), Color.WHITE, maxf(5.0, _s * 0.16), true)
			_line(_p(0.5, 0.2), _p(0.5, 0.8), Color.WHITE, maxf(5.0, _s * 0.16), true)
		Kind.MINUS:
			_line(_p(0.2, 0.5), _p(0.8, 0.5), Color.WHITE, maxf(5.0, _s * 0.16), true)
		Kind.HAMMER:
			_poly([[0.42, 0.46], [0.54, 0.58], [0.2, 0.9], [0.1, 0.8]], Color("#c98a4b"))
			_poly([[0.3, 0.2], [0.62, 0.1], [0.9, 0.38], [0.8, 0.7], [0.5, 0.5]], Color("#9fb4d6"))
		Kind.LEAF:
			_poly([[0.14, 0.86], [0.18, 0.4], [0.5, 0.12], [0.88, 0.14], [0.86, 0.5], [0.56, 0.84]], UiTheme.GREEN)
			_line(_p(0.2, 0.8), _p(0.7, 0.3), UiTheme.OUTLINE, maxf(2.5, _s * 0.05), true)
		Kind.PICKAXE:
			_poly([[0.16, 0.88], [0.28, 0.92], [0.64, 0.4], [0.5, 0.3]], Color("#c98a4b"))
			_poly([[0.1, 0.34], [0.5, 0.1], [0.92, 0.32], [0.84, 0.42], [0.5, 0.26], [0.18, 0.46]], Color("#c9d3e6"))
		Kind.FLASK:
			_poly([[0.38, 0.1], [0.62, 0.1], [0.62, 0.4], [0.88, 0.86], [0.12, 0.86], [0.38, 0.4]], Color("#e6f0ff"))
			_poly([[0.26, 0.62], [0.74, 0.62], [0.88, 0.86], [0.12, 0.86]], UiTheme.PINK)
		Kind.SHOP:
			_rect(0.14, 0.46, 0.72, 0.42, Color("#fff3d6"))
			_poly([[0.1, 0.22], [0.9, 0.22], [0.96, 0.48], [0.04, 0.48]], UiTheme.RED)
			_rect(0.42, 0.6, 0.16, 0.28, Color("#c98a4b"))
		Kind.CHIP:
			for t in [0.3, 0.5, 0.7]:
				_line(_p(t, 0.1), _p(t, 0.9), Color("#c9d3e6"), maxf(2.5, _s * 0.06), true)
				_line(_p(0.1, t), _p(0.9, t), Color("#c9d3e6"), maxf(2.5, _s * 0.06), true)
			_rect(0.22, 0.22, 0.56, 0.56, UiTheme.PURPLE)
			_rect(0.38, 0.38, 0.24, 0.24, Color("#e4d2ff"))
		Kind.BADGE:
			if not _shadow:
				var box := StyleBoxFlat.new()   # carré arrondi plein de la teinte de la rareté, comme sur la carte
				box.bg_color = badge_color
				box.set_corner_radius_all(maxi(3, int(_s * 0.14)))
				box.set_border_width_all(maxi(2, int(_s * 0.05)))
				box.border_color = UiTheme.OUTLINE
				draw_style_box(box, Rect2(_p(0.06, 0.06), Vector2(_s, _s) * 0.88))
			var font: Font = UiTheme.bold_font()
			var fs: int = int(_s * 0.55)
			var w: float = font.get_string_size(badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pos: Vector2 = _p(0.5, 0.5) + Vector2(-w / 2.0, float(fs) * 0.34)
			_str_out(font, pos, badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, UiTheme.OUTLINE)
			_str(font, pos, badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
