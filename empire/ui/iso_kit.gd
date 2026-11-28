class_name IsoKit
extends RefCounted
## Boîte à outils de dessin 2.5D isométrique (projection 2:1) partagée par toutes les scènes d'Empire World.
## Règles communes à tous les assets : lumière venant du haut-gauche (dessus clair, face gauche = teinte de base,
## face droite plus sombre), contour discret de la même teinte assombrie, ombres douces au sol.
## Coordonnées : grille (gx, gy) ; gx va vers le bas-droite, gy vers le bas-gauche ; z = hauteur en pixels (à k = 1).

var ci: CanvasItem
var ox: float = 0.0
var oy: float = 0.0
var hw: float = 64.0
var hh: float = 32.0
var k: float = 1.0
var n: float = 8.0


func setup(canvas: CanvasItem, size: Vector2, cells: float = 8.0) -> IsoKit:
	ci = canvas
	n = cells
	k = minf(size.x / (n * 128.0 + 60.0), (size.y - 16.0) / (n * 64.0 + 120.0))
	hw = 64.0 * k
	hh = 32.0 * k
	ox = size.x * 0.5
	oy = (size.y - n * 2.0 * hh - 24.0 * k) * 0.5 + 40.0 * k
	return self


func P(gx: float, gy: float, z: float = 0.0) -> Vector2:
	return Vector2(ox + (gx - gy) * hw, oy + (gx + gy) * hh - z * k)


## Rectangle écran englobant une emprise au sol (pour les zones cliquables).
func bounds(gx: float, gy: float, w: float, d: float, h: float = 0.0) -> Rect2:
	var a: Vector2 = P(gx, gy, h)
	var r: Rect2 = Rect2(a, Vector2.ZERO)
	for p in [P(gx + w, gy, h), P(gx + w, gy + d, h), P(gx, gy + d, h), P(gx, gy + d, 0.0), P(gx + w, gy + d, 0.0), P(gx + w, gy, 0.0)]:
		r = r.expand(p as Vector2)
	return r


func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color, edge: Color = Color(0, 0, 0, 0)) -> void:
	ci.draw_colored_polygon(PackedVector2Array([a, b, c, d]), col)
	if edge.a > 0.0:
		ci.draw_polyline(PackedVector2Array([a, b, c, d, a]), edge, maxf(1.4 * k, 1.0))


func tile(gx: float, gy: float, w: float, d: float, col: Color, z: float = 0.0, edge: Color = Color(0, 0, 0, 0)) -> void:
	quad(P(gx, gy, z), P(gx + w, gy, z), P(gx + w, gy + d, z), P(gx, gy + d, z), col, edge)


func shadow(gx: float, gy: float, w: float, d: float, a: float = 0.22) -> void:
	var o: Vector2 = Vector2(0.18, 0.12)
	quad(P(gx + o.x, gy + o.y), P(gx + w + o.x + 0.25, gy + o.y), P(gx + w + o.x + 0.25, gy + d + o.y + 0.2), P(gx + o.x, gy + d + o.y + 0.2), Color(0, 0, 0, a))


## Volume : dessus clair, face gauche (gy+d), face droite (gx+w).
func box(gx: float, gy: float, w: float, d: float, h: float, col: Color, z0: float = 0.0, with_top: bool = true) -> void:
	var edge: Color = Color(col.darkened(0.6), 0.85)
	var z1: float = z0 + h
	quad(P(gx, gy + d, z0), P(gx + w, gy + d, z0), P(gx + w, gy + d, z1), P(gx, gy + d, z1), col, edge)
	quad(P(gx + w, gy + d, z0), P(gx + w, gy, z0), P(gx + w, gy, z1), P(gx + w, gy + d, z1), col.darkened(0.3), edge)
	if with_top:
		quad(P(gx, gy, z1), P(gx + w, gy, z1), P(gx + w, gy + d, z1), P(gx, gy + d, z1), col.lightened(0.22), edge)


## Bâtiment à toit à deux pans (faîtage le long de gx).
func gabled(gx: float, gy: float, w: float, d: float, h: float, rh: float, wall: Color, roof: Color) -> void:
	var edge: Color = Color(wall.darkened(0.6), 0.85)
	box(gx, gy, w, d, h, wall, 0.0, false)
	var mid: float = gy + d * 0.5
	ci.draw_colored_polygon(PackedVector2Array([P(gx + w, gy + d, h), P(gx + w, gy, h), P(gx + w, mid, h + rh)]), wall.darkened(0.3))
	quad(P(gx - 0.05, gy, h), P(gx + w + 0.05, gy, h), P(gx + w + 0.05, mid, h + rh), P(gx - 0.05, mid, h + rh), roof.darkened(0.3), Color(roof.darkened(0.6), 0.85))
	quad(P(gx - 0.05, gy + d + 0.1, h - 3.0), P(gx + w + 0.05, gy + d + 0.1, h - 3.0), P(gx + w + 0.05, mid, h + rh), P(gx - 0.05, mid, h + rh), roof, Color(roof.darkened(0.6), 0.85))
	ci.draw_polyline(PackedVector2Array([P(gx + w, gy + d, h), P(gx + w, gy, h), P(gx + w, mid, h + rh), P(gx + w, gy + d, h)]), edge, maxf(1.4 * k, 1.0))


func ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for i in 28:
		var a: float = TAU * float(i) / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_colored_polygon(pts, col)


func silo(gx: float, gy: float, r: float, h: float, col: Color) -> void:
	var c0: Vector2 = P(gx, gy)
	var rx: float = r * hw
	var ry: float = r * hh
	var top: float = h * k
	ellipse(c0 + Vector2(rx * 0.25, ry * 0.3), rx * 1.1, ry * 1.1, Color(0, 0, 0, 0.2))
	ellipse(c0, rx, ry, col.darkened(0.35))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-rx, 0), c0 + Vector2(0, 0), c0 + Vector2(0, -top), c0 + Vector2(-rx, -top)]), col.lightened(0.08))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(0, 0), c0 + Vector2(rx, 0), c0 + Vector2(rx, -top), c0 + Vector2(0, -top)]), col.darkened(0.25))
	for i in 3:   # cerclages
		var yy: float = -top * (0.25 + 0.25 * float(i))
		ci.draw_line(c0 + Vector2(-rx, yy), c0 + Vector2(rx, yy), Color(col.darkened(0.45), 0.5), 1.5)
	ellipse(c0 + Vector2(0, -top), rx, ry, col.lightened(0.28))
	ci.draw_arc(c0 + Vector2(0, -top), rx * 0.99, PI, TAU, 14, Color(col.darkened(0.2), 0.9), 2.0)
	ellipse(c0 + Vector2(0, -top - 6.0 * k), rx * 0.55, ry * 0.55, col.lightened(0.4))
	ci.draw_arc(c0, rx, 0.0, PI, 14, Color(col.darkened(0.6), 0.85), maxf(1.4 * k, 1.0))


func tree(gx: float, gy: float, s: float = 1.0) -> void:
	var c0: Vector2 = P(gx, gy)
	var u: float = k * s
	ellipse(c0 + Vector2(6, 3) * u, 22 * u, 9 * u, Color(0, 0, 0, 0.2))
	ci.draw_rect(Rect2(c0 + Vector2(-3, -16) * u, Vector2(6, 17) * u), Color("#6b4a2b"))
	ci.draw_circle(c0 + Vector2(0, -34) * u, 19 * u, Color("#2f7a3a"))
	ci.draw_circle(c0 + Vector2(8, -28) * u, 14 * u, Color("#27683a"))
	ci.draw_circle(c0 + Vector2(-6, -40) * u, 14 * u, Color("#4fa64a"))
	ci.draw_circle(c0 + Vector2(-8, -44) * u, 7 * u, Color("#7cc65a"))


func pine(gx: float, gy: float, s: float = 1.0) -> void:
	var c0: Vector2 = P(gx, gy)
	var u: float = k * s
	ellipse(c0 + Vector2(5, 3) * u, 18 * u, 7 * u, Color(0, 0, 0, 0.2))
	ci.draw_rect(Rect2(c0 + Vector2(-3, -10) * u, Vector2(6, 11) * u), Color("#5e3d17"))
	for i in 3:
		var yb: float = -10.0 - 20.0 * float(i)
		var w: float = 22.0 - 5.0 * float(i)
		ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-w, yb) * u, c0 + Vector2(w, yb) * u, c0 + Vector2(0, yb - 30) * u]), Color("#1f6a3a").lerp(Color("#4fa64a"), float(i) * 0.3))
		ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(0, yb) * u, c0 + Vector2(w, yb) * u, c0 + Vector2(0, yb - 30) * u]), Color(0, 0, 0, 0.16))


func bush(gx: float, gy: float, s: float = 1.0) -> void:
	var c0: Vector2 = P(gx, gy)
	var u: float = k * s
	ellipse(c0 + Vector2(3, 2) * u, 16 * u, 6 * u, Color(0, 0, 0, 0.18))
	ci.draw_circle(c0 + Vector2(-7, -7) * u, 9 * u, Color("#3f8f3f"))
	ci.draw_circle(c0 + Vector2(6, -8) * u, 10 * u, Color("#357d37"))
	ci.draw_circle(c0 + Vector2(-1, -12) * u, 8 * u, Color("#62b050"))


## Planche de culture : terre + rangs colorés (gold = blé mûr).
func crop_bed(gx: float, gy: float, w: float, d: float, gold: bool, t: float = 0.0) -> void:
	tile(gx, gy, w, d, Color("#6b4a2b"), 0.0, Color("#3a2a17", 0.9))
	var rows: int = 7
	for i in rows:
		var f: float = (float(i) + 0.5) / float(rows)
		var col: Color = Color("#e6bf4a") if gold else Color("#58b548")
		col = col.darkened(0.12 * float(i % 2))
		ci.draw_line(P(gx + 0.06, gy + d * f), P(gx + w - 0.06, gy + d * f), col, maxf(4.5 * k, 2.0))
		ci.draw_line(P(gx + 0.06, gy + d * f, 3.0), P(gx + w - 0.06, gy + d * f, 3.0), col.lightened(0.18), maxf(2.0 * k, 1.0))


func road(gx: float, gy: float, w: float, d: float, along_x: bool = true) -> void:
	tile(gx, gy, w, d, Color("#4b525e"), 0.0, Color("#2b3038", 0.8))
	if along_x:
		var m: float = gy + d * 0.5
		var x: float = gx + 0.1
		while x < gx + w - 0.1:
			ci.draw_line(P(x, m), P(minf(x + 0.28, gx + w), m), Color(1, 1, 1, 0.7), maxf(2.0 * k, 1.0))
			x += 0.56
	else:
		var m2: float = gx + w * 0.5
		var y: float = gy + 0.1
		while y < gy + d - 0.1:
			ci.draw_line(P(m2, y), P(m2, minf(y + 0.28, gy + d)), Color(1, 1, 1, 0.7), maxf(2.0 * k, 1.0))
			y += 0.56


func crate(gx: float, gy: float, z0: float = 0.0, s: float = 0.34) -> void:
	box(gx, gy, s, s, 13.0, Color("#b98a4a"), z0)


func fence(a: Vector2, b: Vector2) -> void:
	var steps: int = 6
	for i in steps + 1:
		var f: float = float(i) / float(steps)
		var p: Vector2 = P(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f)
		ci.draw_rect(Rect2(p + Vector2(-1.5, -12) * k, Vector2(3, 13) * k), Color("#e8e2d2"))
	ci.draw_line(P(a.x, a.y) + Vector2(0, -9) * k, P(b.x, b.y) + Vector2(0, -9) * k, Color("#e8e2d2"), 2.0 * k)
	ci.draw_line(P(a.x, a.y) + Vector2(0, -4) * k, P(b.x, b.y) + Vector2(0, -4) * k, Color("#c9c2ae"), 2.0 * k)


func wheel(c: Vector2, r: float) -> void:
	ci.draw_circle(c, r, Color("#1d2026"))
	ci.draw_circle(c, r * 0.45, Color("#8a919c"))


func tractor(gx: float, gy: float) -> void:
	shadow(gx, gy, 0.9, 0.5, 0.2)
	box(gx, gy, 0.8, 0.45, 12.0, Color("#3f9a4a"), 5.0)
	box(gx + 0.45, gy + 0.05, 0.32, 0.36, 12.0, Color("#2f7d3a"), 17.0)
	box(gx + 0.5, gy + 0.1, 0.22, 0.26, 7.0, Color("#bfe3f2"), 19.0)
	wheel(P(gx + 0.15, gy + 0.46, 8.0), 8.0 * k)
	wheel(P(gx + 0.68, gy + 0.46, 8.0), 11.0 * k)


func truck(gx: float, gy: float, body: Color = Color("#eef1f5")) -> void:
	shadow(gx, gy, 1.5, 0.55, 0.2)
	box(gx, gy, 1.0, 0.55, 22.0, body, 7.0)
	box(gx + 1.02, gy + 0.05, 0.42, 0.45, 15.0, Color("#3d9bff"), 7.0)
	box(gx + 1.2, gy + 0.08, 0.2, 0.38, 6.0, Color("#bfe3f2"), 18.0)
	wheel(P(gx + 0.2, gy + 0.56, 7.0), 8.0 * k)
	wheel(P(gx + 1.25, gy + 0.56, 7.0), 8.0 * k)


func person(pos: Vector2, color: Color, s: float, bob: float = 0.0) -> void:
	var p: Vector2 = pos + Vector2(0, bob)
	ci.draw_rect(Rect2(p + Vector2(-4, 4) * s, Vector2(3, 9) * s), Color("#2b2b3a"))
	ci.draw_rect(Rect2(p + Vector2(1, 4) * s, Vector2(3, 9) * s), Color("#2b2b3a"))
	ci.draw_rect(Rect2(p + Vector2(-6, -9) * s, Vector2(12, 14) * s), color)
	ci.draw_circle(p + Vector2(0, -14) * s, 5.5 * s, Color("#f1c9a0"))
	ci.draw_arc(p + Vector2(0, -15) * s, 5.5 * s, PI, TAU, 10, color.darkened(0.4), 3.0 * s)


## Plaque de terrain flottante : dessus en damier doux + tranche de terre.
func plate(grass: Color, soil: Color) -> void:
	var t: float = 24.0 * k
	var tl: Vector2 = P(0, 0)
	var tr: Vector2 = P(n, 0)
	var bt: Vector2 = P(n, n)
	var lf: Vector2 = P(0, n)
	ci.draw_colored_polygon(PackedVector2Array([lf + Vector2(10, 22) * k, bt + Vector2(0, 40 * k), tr + Vector2(-10, 22) * k, bt + Vector2(0, 14 * k)]), Color(0, 0, 0, 0.25))
	ci.draw_colored_polygon(PackedVector2Array([lf, bt, bt + Vector2(0, t), lf + Vector2(0, t)]), soil)
	ci.draw_colored_polygon(PackedVector2Array([bt, tr, tr + Vector2(0, t), bt + Vector2(0, t)]), soil.darkened(0.3))
	ci.draw_line(lf + Vector2(0, t * 0.45), bt + Vector2(0, t * 0.45), Color(soil.darkened(0.25), 0.7), 2.0)
	ci.draw_line(bt + Vector2(0, t * 0.45), tr + Vector2(0, t * 0.45), Color(soil.darkened(0.5), 0.7), 2.0)
	for i in int(n):
		for j in int(n):
			var col: Color = grass if (i + j) % 2 == 0 else grass.darkened(0.06)
			tile(float(i), float(j), 1.0, 1.0, col)
	ci.draw_polyline(PackedVector2Array([tl, tr, bt, lf, tl]), Color(grass.darkened(0.5), 0.9), maxf(2.0 * k, 1.5))
	ci.draw_line(lf, lf + Vector2(0, t), Color(soil.darkened(0.5), 0.9), 2.0)
	ci.draw_line(bt, bt + Vector2(0, t), Color(soil.darkened(0.5), 0.9), 2.0)
	ci.draw_line(tr, tr + Vector2(0, t), Color(soil.darkened(0.5), 0.9), 2.0)
	ci.draw_line(lf + Vector2(0, t), bt + Vector2(0, t), Color(soil.darkened(0.6), 0.9), 2.0)
	ci.draw_line(bt + Vector2(0, t), tr + Vector2(0, t), Color(soil.darkened(0.6), 0.9), 2.0)


## Fenêtres en grille sur la face gauche (gy+d) et la face droite (gx+w) d'un volume.
func windows(gx: float, gy: float, w: float, d: float, h: float, rows: int, cols: int, col: Color, z0: float = 0.0) -> void:
	for r in rows:
		var z: float = z0 + 8.0 + (h - 16.0) * float(r) / float(maxi(rows, 1))
		var zh: float = (h - 16.0) / float(maxi(rows, 1)) * 0.62
		for c in cols:
			var f: float = (float(c) + 0.2) / float(cols)
			var f2: float = (float(c) + 0.8) / float(cols)
			quad(P(gx + w * f, gy + d, z), P(gx + w * f2, gy + d, z), P(gx + w * f2, gy + d, z + zh), P(gx + w * f, gy + d, z + zh), col, Color(0, 0, 0, 0.25))
			quad(P(gx + w, gy + d - d * f, z), P(gx + w, gy + d - d * f2, z), P(gx + w, gy + d - d * f2, z + zh), P(gx + w, gy + d - d * f, z + zh), col.darkened(0.2), Color(0, 0, 0, 0.25))


func rock(gx: float, gy: float, s: float = 1.0) -> void:
	var c0: Vector2 = P(gx, gy)
	var u: float = k * s
	ellipse(c0 + Vector2(4, 2) * u, 20 * u, 7 * u, Color(0, 0, 0, 0.2))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-18, 0) * u, c0 + Vector2(-10, -18) * u, c0 + Vector2(6, -22) * u, c0 + Vector2(20, -4) * u, c0 + Vector2(14, 3) * u]), Color("#8d9097"))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-10, -18) * u, c0 + Vector2(6, -22) * u, c0 + Vector2(2, -8) * u]), Color("#b4b7bd"))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(6, -22) * u, c0 + Vector2(20, -4) * u, c0 + Vector2(14, 3) * u, c0 + Vector2(2, -8) * u]), Color("#6d7077"))


func pile(gx: float, gy: float, s: float, col: Color) -> void:
	var c0: Vector2 = P(gx, gy)
	var u: float = k * s
	ellipse(c0 + Vector2(6, 3) * u, 36 * u, 12 * u, Color(0, 0, 0, 0.2))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-34, 2) * u, c0 + Vector2(-12, -26) * u, c0 + Vector2(6, -34) * u, c0 + Vector2(26, -14) * u, c0 + Vector2(36, 4) * u]), col)
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-12, -26) * u, c0 + Vector2(6, -34) * u, c0 + Vector2(0, -12) * u]), col.lightened(0.3))
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(6, -34) * u, c0 + Vector2(26, -14) * u, c0 + Vector2(36, 4) * u, c0 + Vector2(0, -2) * u]), col.darkened(0.25))


func excavator(gx: float, gy: float, t: float = 0.0) -> void:
	shadow(gx, gy, 0.9, 0.6, 0.2)
	box(gx, gy, 0.9, 0.55, 8.0, Color("#3a3f48"), 0.0)
	box(gx + 0.1, gy + 0.05, 0.55, 0.45, 14.0, Color("#f0b429"), 8.0)
	box(gx + 0.12, gy + 0.08, 0.2, 0.3, 8.0, Color("#bfe3f2"), 22.0)
	var base: Vector2 = P(gx + 0.7, gy + 0.3, 20.0)
	var tip: Vector2 = base + Vector2(42 + 6.0 * sin(t), -22 + 8.0 * sin(t * 1.3)) * k
	ci.draw_line(base, base + Vector2(22, -30) * k, Color("#f0b429"), 6.0 * k)
	ci.draw_line(base + Vector2(22, -30) * k, tip, Color("#d99a1a"), 5.0 * k)
	ci.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(12, 4) * k, tip + Vector2(4, 12) * k]), Color("#555a64"))


func dump_truck(gx: float, gy: float) -> void:
	shadow(gx, gy, 1.5, 0.6, 0.2)
	box(gx, gy, 0.95, 0.6, 16.0, Color("#f0b429"), 8.0)
	box(gx + 1.0, gy + 0.05, 0.42, 0.5, 14.0, Color("#d99a1a"), 8.0)
	box(gx + 1.2, gy + 0.1, 0.2, 0.4, 6.0, Color("#bfe3f2"), 18.0)
	wheel(P(gx + 0.2, gy + 0.62, 8.0), 9.0 * k)
	wheel(P(gx + 1.2, gy + 0.62, 8.0), 9.0 * k)


func pumpjack(gx: float, gy: float, t: float) -> void:
	shadow(gx, gy, 0.8, 0.5, 0.2)
	box(gx, gy, 0.8, 0.5, 6.0, Color("#6d7077"))
	var pv: Vector2 = P(gx + 0.4, gy + 0.25, 30.0)
	ci.draw_line(P(gx + 0.4, gy + 0.25, 6.0), pv, Color("#c9a02c"), 5.0 * k)
	var a: float = sin(t * 1.4) * 0.22
	ci.draw_line(pv + Vector2(-34, 10 + a * 40) * k, pv + Vector2(34, 10 - a * 40) * k, Color("#2f6fb0"), 6.0 * k)
	ci.draw_circle(pv + Vector2(-34, 10 + a * 40) * k, 6.0 * k, Color("#d6422f"))


func chimney(gx: float, gy: float, h: float, t: float = 0.0, smoke: bool = true) -> void:
	var c0: Vector2 = P(gx, gy)
	var rx: float = 0.2 * hw
	var top: float = h * k
	ci.draw_colored_polygon(PackedVector2Array([c0 + Vector2(-rx, 0), c0, c0 + Vector2(0, -top), c0 + Vector2(-rx, -top)]), Color("#e6e9ee"))
	ci.draw_colored_polygon(PackedVector2Array([c0, c0 + Vector2(rx, 0), c0 + Vector2(rx, -top), c0 + Vector2(0, -top)]), Color("#b9bec8"))
	for i in 3:
		var y0: float = -top * (0.55 + 0.15 * float(i))
		ci.draw_rect(Rect2(c0 + Vector2(-rx, y0), Vector2(rx * 2.0, 6.0 * k)), Color("#d6422f"))
	ellipse(c0 + Vector2(0, -top), rx, rx * 0.5, Color("#4b525e"))
	if smoke:
		for j in 4:
			var ph: float = fmod(t * 0.4 + float(j) * 0.25, 1.0)
			ci.draw_circle(c0 + Vector2(sin(t + float(j)) * 7.0 * k + ph * 14.0 * k, -top - ph * 70.0 * k), (6.0 + ph * 13.0) * k, Color(1, 1, 1, 0.5 * (1.0 - ph)))


func car(gx: float, gy: float, col: Color) -> void:
	box(gx, gy, 0.5, 0.26, 7.0, col, 2.0)
	box(gx + 0.1, gy + 0.03, 0.28, 0.2, 6.0, col.lightened(0.15), 9.0)
	box(gx + 0.12, gy + 0.05, 0.24, 0.16, 4.0, Color("#bfe3f2"), 9.5)


func parking(gx: float, gy: float, w: float, d: float) -> void:
	tile(gx, gy, w, d, Color("#59606c"), 0.0, Color("#2b3038", 0.8))
	var x: float = gx + 0.25
	while x < gx + w - 0.1:
		ci.draw_line(P(x, gy + 0.05), P(x, gy + d - 0.05), Color(1, 1, 1, 0.55), maxf(1.6 * k, 1.0))
		x += 0.5


func dish(gx: float, gy: float, z: float) -> void:
	var c0: Vector2 = P(gx, gy, z)
	ci.draw_line(c0, c0 + Vector2(0, -14) * k, Color("#555a64"), 3.0 * k)
	ellipse(c0 + Vector2(0, -22) * k, 17 * k, 10 * k, Color("#eef1f5"))
	ci.draw_arc(c0 + Vector2(0, -22) * k, 17 * k, 0.0, TAU, 20, Color("#8a919c"), 2.0)
	ci.draw_line(c0 + Vector2(0, -22) * k, c0 + Vector2(10, -34) * k, Color("#555a64"), 2.0)
	ci.draw_circle(c0 + Vector2(10, -34) * k, 3.0 * k, Color("#d6422f"))


func container(gx: float, gy: float, col: Color, z0: float = 0.0) -> void:
	box(gx, gy, 0.8, 0.36, 14.0, col, z0)
	for i in 4:
		var f: float = 0.15 + 0.2 * float(i)
		ci.draw_line(P(gx + 0.8 * f, gy + 0.36, z0 + 2.0), P(gx + 0.8 * f, gy + 0.36, z0 + 12.0), Color(0, 0, 0, 0.22), 1.5)


func robot_arm(gx: float, gy: float, t: float) -> void:
	box(gx, gy, 0.4, 0.4, 6.0, Color("#3a3f48"))
	var b0: Vector2 = P(gx + 0.2, gy + 0.2, 6.0)
	var j1: Vector2 = b0 + Vector2(10 * sin(t), -34) * k
	var j2: Vector2 = j1 + Vector2(24 + 10 * sin(t * 1.4), -10 + 8 * cos(t)) * k
	ci.draw_line(b0, j1, Color("#f0b429"), 6.0 * k)
	ci.draw_line(j1, j2, Color("#d99a1a"), 5.0 * k)
	ci.draw_circle(j1, 5.0 * k, Color("#555a64"))
	ci.draw_circle(j2, 4.0 * k, Color("#555a64"))
