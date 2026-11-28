class_name ParcelScene
extends Control
## Terrain d'une parcelle vu de dessus : le bâtiment de l'entreprise au centre, le terrain autour.
## Dessin 100 % procédural et animé (fumée, employés qui travaillent, grue pendant les travaux).
## Le bâtiment évolue visuellement avec son niveau (1 → 3) et affiche l'activité en cours.
## Affichage pur : ParcelView fournit les données (voir `ParcelView._push_scene`).

signal spot_pressed(id: String)

var ground: Color = Color("#4a8f3c")
var accent: Color = Color("#3d9bff")
var family: String = "agriculture"
var built: bool = false
var level: int = 1
var running: bool = false
var blocked: bool = false          # à l'arrêt faute d'employé ou de matières
var upgrading: bool = false
var up_to: int = 0
var up_ratio: float = 0.0
var up_text: String = ""
var workers: Array = []            # couleur de chaque employé au poste
var stock_fill: float = 0.0        # 0..1 : remplissage visuel des caisses
var seed_value: int = 1
var contract_truck: bool = false    # un contrat est en cours pour ce bâtiment : camion décoratif en boucle
var hq_pads: Array = []            # 3 emplacements d'entreprise : {} (libre) ou {kind, level, working, ratio}
var _hover_pad: int = -1
var _hover: bool = false
var _t: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	queue_redraw()


func _k() -> float:
	return clampf(size.y / 560.0, 0.55, 1.5)


func _c() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.54)


func _iso() -> IsoKit:
	return IsoKit.new().setup(self, size)


func _is_iso() -> bool:
	return true


const BARN := Rect2(3.0, 2.5, 2.2, 1.5)


func _pad_cell(i: int) -> Rect2:
	return Rect2(0.35, 0.9 + 1.75 * float(i), 1.5, 1.5)


func _hit_rect() -> Rect2:
	if _is_iso():
		var kit: IsoKit = _iso()
		if built:
			return kit.bounds(BARN.position.x, BARN.position.y, BARN.size.x, BARN.size.y, 70.0)
		return kit.bounds(3.0, 3.0, 2.0, 2.0, 0.0).grow(10.0)
	var k: float = _k()
	var c: Vector2 = _c()
	if not built:
		return Rect2(c + Vector2(-120, -40) * k, Vector2(240, 150) * k)
	return Rect2(c + Vector2(-200, -150) * k, Vector2(400, 240) * k)


func _pad_rect(i: int) -> Rect2:
	if _is_iso():
		var pc: Rect2 = _pad_cell(i)
		return _iso().bounds(pc.position.x, pc.position.y, pc.size.x, pc.size.y, 42.0)
	var k: float = _k()
	var c: Vector2 = _c()
	return Rect2(c + Vector2(-445, -185 + 185 * i) * k - Vector2(75, 65) * k, Vector2(150, 130) * k)


func _pad_at(p: Vector2) -> int:
	if not built:
		return -1
	for i in 3:
		if _pad_rect(i).grow(8).has_point(p):
			return i
	return -1


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion:
		var pos: Vector2 = (ev as InputEventMouseMotion).position
		var h: bool = _hit_rect().has_point(pos)
		var hp: int = _pad_at(pos)
		if h != _hover or hp != _hover_pad:
			_hover = h
			_hover_pad = hp
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if (h or hp >= 0) else Control.CURSOR_ARROW
	elif ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mp: Vector2 = (ev as InputEventMouseButton).position
		var pi: int = _pad_at(mp)
		if pi >= 0:
			spot_pressed.emit("hq:%d" % pi)
		elif _hit_rect().has_point(mp):
			spot_pressed.emit("building" if built else "zone")


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = false
		_hover_pad = -1


# --- Outils de dessin --------------------------------------------------------------------------

func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 48:
		var a: float = TAU * float(i) / 48.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, color)


func _box(r: Rect2, fill: Color, edge: Color, w: float = 3.0) -> void:
	draw_rect(r, fill)
	draw_rect(r, edge, false, w)


func _person(pos: Vector2, color: Color, k: float, bob: float = 0.0) -> void:
	var p: Vector2 = pos + Vector2(0, bob)
	draw_rect(Rect2(p + Vector2(-4, 4) * k, Vector2(3, 9) * k), Color("#2b2b3a"))
	draw_rect(Rect2(p + Vector2(1, 4) * k, Vector2(3, 9) * k), Color("#2b2b3a"))
	draw_rect(Rect2(p + Vector2(-6, -9) * k, Vector2(12, 14) * k), color)
	draw_circle(p + Vector2(0, -14) * k, 5.5 * k, Color("#f1c9a0"))
	draw_arc(p + Vector2(0, -15) * k, 5.5 * k, PI, TAU, 10, color.darkened(0.4), 3.0 * k)


func _crate(pos: Vector2, k: float) -> void:
	var r := Rect2(pos - Vector2(11, 9) * k, Vector2(22, 18) * k)
	draw_rect(r, Color("#b07a3c"))
	draw_rect(r, Color("#5e3d17"), false, 2.0)
	draw_line(r.position + Vector2(0, 9) * k, r.end - Vector2(0, 9) * k, Color("#5e3d17"), 2.0)


# --- Dessin ------------------------------------------------------------------------------------

func _draw() -> void:
	if size.x < 50.0 or size.y < 50.0:
		return
	if _is_iso():
		_draw_agri()
		return
	var k: float = _k()
	var c: Vector2 = _c()
	draw_rect(Rect2(Vector2.ZERO, size), ground.darkened(0.12))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in 40:
		var p := Vector2(rng.randf() * size.x, rng.randf() * size.y)
		var col: Color = ground.lightened(0.12) if rng.randf() < 0.5 else ground.darkened(0.28)
		draw_circle(p, rng.randf_range(10.0, 40.0) * k, Color(col, 0.32))
	var rx: float = (195.0 + 16.0 * float(level)) * k
	var ry: float = (110.0 + 11.0 * float(level)) * k
	var dirt: Color = ground.lightened(0.25).lerp(Color("#cdb98a"), 0.5)
	for a in [0.0, PI, -PI / 2.0, PI * 0.8]:   # chemins vers les bords
		draw_line(c + Vector2(0, 30) * k, c + Vector2(cos(a), sin(a) * 0.8) * size.x * 0.6, dirt.darkened(0.05), 34.0 * k)
	_ellipse(c + Vector2(0, 24) * k, rx, ry, dirt)
	_ellipse(c + Vector2(0, 24) * k, rx * 0.96, ry * 0.94, dirt.lightened(0.07))
	var slots: Array = _slots(k, c)
	var used: int = [1, 1, 1, 2, 2, 2, 3, 3, 3, 3][clampi(level, 1, 10) - 1] if built else 0
	for i in used:
		_draw_slot(i, slots[i] as Rect2, k)
	var all_slots: Array = slots.slice(0, used)
	if built:
		for i in 3:
			all_slots.append(_pad_rect(i))
	_draw_trees(k, c, rx, ry, all_slots, all_slots.size())
	if level >= 4 and built:
		_draw_fence(c + Vector2(0, 24) * k, rx * 0.97, ry * 0.95, k)
	if not built:
		_draw_free_zone(c, k)
		return
	for i in 3:
		_draw_pad(i, k)
	_draw_crates(c, k)
	_draw_building(c, k)
	_draw_people(c, k)
	if upgrading:
		_draw_works(c, k)
	elif blocked:
		var bp: Vector2 = c + Vector2(0, -170.0 * k + sin(_t * 4.0) * 4.0)
		draw_circle(bp, 17.0 * k, Color(UiTheme.RED))
		draw_arc(bp, 17.0 * k, 0.0, TAU, 20, Color(0, 0, 0, 0.5), 2.5)
		draw_string(UiTheme.bold_font(), bp + Vector2(-17, 9) * k, "!", HORIZONTAL_ALIGNMENT_CENTER, 34.0 * k, int(26.0 * k), Color.WHITE)
	if _hover:
		draw_rect(_hit_rect(), Color(1, 1, 1, 0.7), false, 3.0)


func _slots(k: float, c: Vector2) -> Array:
	var out: Array = []
	for off in [Vector2(445, 0), Vector2(445, -185), Vector2(445, 185)]:   # champs/zones de production, colonne de droite
		out.append(Rect2(c + (off as Vector2) * k - Vector2(75, 65) * k, Vector2(150, 130) * k))
	return out


func _draw_slot(i: int, r: Rect2, k: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + i
	match family:
		"agriculture":
			var gold: bool = rng.randf() < 0.4
			draw_rect(r, Color("#6b4a2b"))
			var n: int = 8
			for j in n:
				var x: float = r.position.x + (float(j) + 0.5) * r.size.x / float(n)
				var col: Color = Color("#e0b84a") if gold else Color("#5fbf4a")
				draw_line(Vector2(x, r.position.y + 6 * k), Vector2(x, r.end.y - 6 * k), col.darkened(0.15 * float(j % 2)), r.size.x / float(n) * 0.55)
			draw_rect(r, Color("#3a2a17"), false, 3.0)
		"extraction":
			draw_rect(r, ground.darkened(0.2))
			_ellipse(r.get_center() + Vector2(0, 14) * k, 52 * k, 28 * k, Color("#2a2420"))
			for j in 4:
				var p: Vector2 = r.get_center() + Vector2(rng.randf_range(-60, 60), rng.randf_range(-50, 10)) * k
				var pts := PackedVector2Array([p + Vector2(-18, 8) * k, p + Vector2(-6, -16) * k, p + Vector2(14, -10) * k, p + Vector2(20, 8) * k])
				draw_colored_polygon(pts, Color("#8d8f96") if j % 2 == 0 else Color("#6f7279"))
		"transformation":
			for j in 2:
				var p2: Vector2 = r.get_center() + Vector2(-34 + 68 * j, 0) * k
				draw_rect(Rect2(p2 + Vector2(-22, -40) * k, Vector2(44, 80) * k), Color("#c9ced6"))
				_ellipse(p2 + Vector2(0, -40) * k, 22 * k, 10 * k, Color("#e6eaf0"))
				draw_rect(Rect2(p2 + Vector2(-22, -40) * k, Vector2(44, 80) * k), Color("#5a606b"), false, 2.0)
			for j in 3:
				draw_circle(r.get_center() + Vector2(-50 + 50 * j, 55) * k, 9 * k, Color("#a0522d"))
		"manufacturing":
			for j in 6:
				_crate(r.get_center() + Vector2(-44 + 44 * (j % 3), -20 + 38 * (j / 3)) * k, k * 1.2)
			draw_line(r.position + Vector2(0, 8) * k, r.position + Vector2(r.size.x, 8 * k), Color("#7d8794"), 7.0 * k)
		"commerce":
			draw_rect(r, Color("#4b4f58"))
			for j in 4:
				var x2: float = r.position.x + (float(j) + 0.5) * r.size.x / 4.0
				draw_line(Vector2(x2, r.position.y + 8 * k), Vector2(x2, r.end.y - 8 * k), Color(1, 1, 1, 0.7), 2.0)
			draw_rect(Rect2(r.position + Vector2(12, 28) * k, Vector2(26, 46) * k), accent.lightened(0.2))
			draw_rect(Rect2(r.position + Vector2(86, 52) * k, Vector2(26, 46) * k), Color("#ff6b6b"))
		_:
			draw_rect(r, ground.darkened(0.15))
			for j in 6:
				var q := Rect2(r.position + Vector2(10 + 44 * (j % 3), 12 + 52 * (j / 3)) * k, Vector2(38, 44) * k)
				draw_rect(q, Color("#1f4e8c"))
				draw_rect(q, Color("#9fc4ee"), false, 2.0)


func _draw_pad(i: int, k: float) -> void:
	var r: Rect2 = _pad_rect(i)
	var d: Dictionary = hq_pads[i] if i < hq_pads.size() else {}
	var hov: bool = _hover_pad == i
	var gold: Color = UiTheme.GOLD
	if d.is_empty():
		draw_rect(r, Color(0, 0, 0, 0.16))
		var q: Rect2 = r.grow(-8)
		for x in range(0, int(q.size.x), 22):
			draw_line(Vector2(q.position.x + x, q.position.y), Vector2(q.position.x + x + 11, q.position.y), Color(1, 1, 1, 0.85), 3.0)
			draw_line(Vector2(q.position.x + x, q.end.y), Vector2(q.position.x + x + 11, q.end.y), Color(1, 1, 1, 0.85), 3.0)
		for y in range(0, int(q.size.y), 22):
			draw_line(Vector2(q.position.x, q.position.y + y), Vector2(q.position.x, q.position.y + y + 11), Color(1, 1, 1, 0.85), 3.0)
			draw_line(Vector2(q.end.x, q.position.y + y), Vector2(q.end.x, q.position.y + y + 11), Color(1, 1, 1, 0.85), 3.0)
		var ctr: Vector2 = r.get_center()
		draw_circle(ctr + Vector2(0, -8) * k, 24 * k, Color("#4cd137"))
		draw_arc(ctr + Vector2(0, -8) * k, 24 * k, 0.0, TAU, 20, Color(0, 0, 0, 0.45), 3.0)
		draw_line(ctr + Vector2(-12, -8) * k, ctr + Vector2(12, -8) * k, Color.WHITE, 5.0)
		draw_line(ctr + Vector2(0, -20) * k, ctr + Vector2(0, 4) * k, Color.WHITE, 5.0)
		draw_string(UiTheme.bold_font(), r.position + Vector2(0, r.size.y - 14 * k), "Emplacement", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, int(17.0 * k), Color(1, 1, 1, 0.95))
	else:
		var kind: String = str(d["kind"])
		var lv: int = int(d["level"])
		var working: bool = bool(d.get("working", false))
		var base: Color = {"management": Color("#7a5cc8"), "warehouse": Color("#c98a3c"), "logistics": Color("#2f9bd1")}.get(kind, accent)
		draw_rect(Rect2(r.position + Vector2(5, 7), r.size), Color(0, 0, 0, 0.2))
		draw_rect(r, ground.lightened(0.18).lerp(Color("#cdb98a"), 0.45))
		var gw: float = (96.0 + 5.0 * float(lv)) * k
		var gh: float = (62.0 + 3.0 * float(lv)) * k
		var body := Rect2(r.get_center().x - gw * 0.5, r.end.y - 36 * k - gh, gw, gh)
		_box(body, base.lightened(0.3), base.darkened(0.55), 3.0)
		match kind:
			"management":
				draw_colored_polygon(PackedVector2Array([body.position + Vector2(-8, 0) * k, body.position + Vector2(body.size.x + 8 * k, 0), body.position + Vector2(body.size.x - 12 * k, -22 * k), body.position + Vector2(12, -22) * k]), base.darkened(0.3))
				for wi in 3:
					draw_rect(Rect2(body.position + Vector2(10 + 28 * wi, 12) * k, Vector2(18, 16) * k), Color("#ffe27a") if working else Color("#d6f0ff"))
				draw_line(body.position + Vector2(body.size.x * 0.5, -22 * k), body.position + Vector2(body.size.x * 0.5, -52 * k), Color("#444"), 3.0)
				draw_colored_polygon(PackedVector2Array([body.position + Vector2(body.size.x * 0.5, -52 * k), body.position + Vector2(body.size.x * 0.5 + 22 * k, -46 * k), body.position + Vector2(body.size.x * 0.5, -38 * k)]), gold)
			"warehouse":
				draw_colored_polygon(PackedVector2Array([body.position + Vector2(-6, 0) * k, body.position + Vector2(body.size.x + 6 * k, 0), body.position + Vector2(body.size.x * 0.5, -26 * k)]), base.darkened(0.3))
				draw_rect(Rect2(body.position + Vector2(body.size.x * 0.5 - 22 * k, body.size.y - 36 * k), Vector2(44, 36) * k), base.darkened(0.55))
				for ci in 3:
					_crate(r.position + Vector2(16 + 40 * ci, r.size.y - 8 * k) , k * 0.7)
			_:
				draw_rect(Rect2(body.position + Vector2(8, body.size.y - 34 * k), Vector2(30, 34) * k), base.darkened(0.55))
				draw_rect(Rect2(body.position + Vector2(body.size.x - 38 * k, body.size.y - 34 * k), Vector2(30, 34) * k), base.darkened(0.55))
				var tx: float = r.position.x + 8 * k + (sin(_t * 0.7) * 30.0 * k if working else 0.0) + 30.0 * k
				_box(Rect2(tx, r.end.y - 22 * k, 30 * k, 14 * k), Color("#e8ecf2"), Color("#555a64"), 2.0)
				draw_circle(Vector2(tx + 6 * k, r.end.y - 8 * k), 4 * k, Color("#222"))
				draw_circle(Vector2(tx + 24 * k, r.end.y - 8 * k), 4 * k, Color("#222"))
		if lv == 0:   # chantier en cours (premier niveau)
			draw_rect(body, Color(0.72, 0.53, 0.29, 0.35))
			draw_line(body.position, body.end, Color("#b8864a"), 3.0)
			draw_line(Vector2(body.end.x, body.position.y), Vector2(body.position.x, body.end.y), Color("#b8864a"), 3.0)
		# badge de niveau + jauge de travaux
		var bp: Vector2 = Vector2(r.end.x - 4, r.position.y + 6)
		draw_circle(bp, 15 * k, gold)
		draw_arc(bp, 15 * k, 0.0, TAU, 20, gold.darkened(0.5), 3.0)
		draw_string(UiTheme.bold_font(), bp + Vector2(-15, 7) * k, str(lv), HORIZONTAL_ALIGNMENT_CENTER, 30 * k, int(19.0 * k), Color("#3a2a00"))
		if bool(d.get("building", false)):
			var bar := Rect2(r.position.x, r.position.y - 14 * k, r.size.x, 10 * k)
			draw_rect(bar, Color(0, 0, 0, 0.55))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(d.get("ratio", 0.0)), bar.size.y)), gold)
			draw_rect(bar, Color.WHITE, false, 1.5)
		draw_string(UiTheme.bold_font(), r.position + Vector2(0, r.size.y + 18 * k), str(d["name"]), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, int(17.0 * k), Color.WHITE)
	if hov:
		draw_rect(r.grow(4), Color(1, 1, 1, 0.8), false, 3.0)


func _draw_trees(k: float, c: Vector2, rx: float, ry: float, slots: Array, used: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 3
	for i in 26:
		var p := Vector2(rng.randf_range(20, size.x - 20), rng.randf_range(20, size.y - 20))
		var d: Vector2 = (p - (c + Vector2(0, 24) * k)) / Vector2(rx * 1.2, ry * 1.25)
		var blocked_by_slot: bool = false
		for j in used:
			if (slots[j] as Rect2).grow(14 * k).has_point(p):
				blocked_by_slot = true
		if d.length() < 1.0 or blocked_by_slot:
			continue
		var s: float = rng.randf_range(0.8, 1.3) * k
		draw_rect(Rect2(p + Vector2(-3, 6) * s, Vector2(6, 12) * s), Color("#5e3d17"))
		draw_circle(p + Vector2(0, -2) * s, 16 * s, ground.darkened(0.4))
		draw_circle(p + Vector2(-3, -6) * s, 12 * s, ground.darkened(0.25))


func _draw_fence(center: Vector2, rx: float, ry: float, k: float) -> void:
	for i in 40:
		var a: float = TAU * float(i) / 40.0
		var p: Vector2 = center + Vector2(cos(a) * rx, sin(a) * ry)
		draw_rect(Rect2(p + Vector2(-2, -7) * k, Vector2(4, 12) * k), Color("#6b4a2b"))


func _draw_free_zone(c: Vector2, k: float) -> void:
	var r: Rect2 = Rect2(c + Vector2(-120, -40) * k, Vector2(240, 150) * k)
	draw_rect(Rect2(r.position + Vector2(6, 8), r.size), Color(0, 0, 0, 0.2))
	draw_rect(r, ground.lightened(0.3))
	var dash := Color(1, 1, 1, 0.85)
	var q: Rect2 = r.grow(-16)
	for x in range(0, int(q.size.x), 26):
		draw_line(Vector2(q.position.x + x, q.position.y), Vector2(q.position.x + x + 14, q.position.y), dash, 3.0)
		draw_line(Vector2(q.position.x + x, q.end.y), Vector2(q.position.x + x + 14, q.end.y), dash, 3.0)
	for y in range(0, int(q.size.y), 26):
		draw_line(Vector2(q.position.x, q.position.y + y), Vector2(q.position.x, q.position.y + y + 14), dash, 3.0)
		draw_line(Vector2(q.end.x, q.position.y + y), Vector2(q.end.x, q.position.y + y + 14), dash, 3.0)
	for corner in [q.position, Vector2(q.end.x, q.position.y), Vector2(q.position.x, q.end.y), q.end]:
		draw_rect(Rect2((corner as Vector2) - Vector2(5, 14) * k, Vector2(10, 28) * k), Color("#d4a24a"))
	draw_string(UiTheme.bold_font(), r.position + Vector2(0, r.size.y * 0.55), "Terrain libre", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, int(24.0 * k), Color(1, 1, 1, 0.95))
	if _hover:
		draw_rect(r.grow(5), Color(1, 1, 1, 0.75), false, 3.0)


func _draw_crates(c: Vector2, k: float) -> void:
	var n: int = int(ceil(stock_fill * 6.0))
	var base: Vector2 = c + Vector2(310, 100) * k
	for i in n:
		_crate(base + Vector2(float(i % 3) * 26.0 - 26.0, -float(i / 3) * 20.0 + 10.0) * k, k)
	if n == 0:
		draw_rect(Rect2(base + Vector2(-34, -4) * k, Vector2(68, 22) * k), Color(1, 1, 1, 0.25), false, 2.0)


## Corps du bâtiment selon `lv` (1 petit atelier → 10 siège d'entreprise) : grandit en continu.
func _body_geometry(lv: int, c: Vector2, k: float) -> Rect2:
	var l: int = clampi(lv, 1, 10)
	var w: float = 150.0 + 15.0 * float(l - 1)
	var h: float = 88.0 + 5.5 * float(l - 1)
	return Rect2(c.x - w * 0.5 * k, c.y + 70.0 * k - h * k, w * k, h * k)


func _tower(x: float, bottom: float, w: float, h: float, k: float, fill: Color, edge: Color) -> void:
	var tr := Rect2(x, bottom - h * k, w * k, h * k)
	_box(tr, fill, edge)
	_ellipse(tr.position + Vector2(tr.size.x * 0.5, 0), tr.size.x * 0.5, 11 * k, fill.lightened(0.15))
	draw_arc(tr.position + Vector2(tr.size.x * 0.5, 0), tr.size.x * 0.5, PI, TAU, 14, edge, 2.5)


func _shed(r: Rect2, k: float, wall: Color, roof: Color, trim: Color) -> void:
	_box(r, wall.darkened(0.06), trim)
	draw_colored_polygon(PackedVector2Array([r.position + Vector2(-6, 0) * k, r.position + Vector2(r.size.x + 6 * k, 0), r.position + Vector2(r.size.x - 8 * k, -20 * k), r.position + Vector2(8, -20) * k]), roof)
	draw_rect(Rect2(r.position + Vector2(r.size.x * 0.5 - 12 * k, r.size.y - 38 * k), Vector2(24, 38) * k), trim)


func _draw_building(c: Vector2, k: float) -> void:
	var lv: int = clampi(level, 1, 10)
	var body: Rect2 = _body_geometry(lv, c, k)
	var wall: Color = accent.lightened(0.28)
	var roof: Color = accent.darkened(0.35)
	var trim: Color = accent.darkened(0.6)
	var bottom: float = body.end.y
	var top_y: float = body.position.y
	_ellipse(Vector2(c.x + 10 * k, bottom + 6 * k), body.size.x * 0.8, 20.0 * k, Color(0, 0, 0, 0.22))
	# dépendances qui s'ajoutent au fil des niveaux
	if lv >= 3:
		_shed(Rect2(body.position.x - (70.0 + 3.0 * float(lv)) * k, bottom - 62 * k, (70.0 + 3.0 * float(lv)) * k, 62 * k), k, wall, roof, trim)
	if lv >= 5:
		_shed(Rect2(body.end.x, bottom - 62 * k, (70.0 + 3.0 * float(lv)) * k, 62 * k), k, wall, roof, trim)
		_tower(body.end.x + (70.0 + 3.0 * float(lv)) * k, bottom, 40.0, 100.0 + 6.0 * float(lv), k, Color("#d7dce4"), Color("#5a606b"))
	if lv >= 8:
		_tower(body.position.x - (70.0 + 3.0 * float(lv)) * k - 40.0 * k, bottom, 40.0, 90.0 + 6.0 * float(lv), k, Color("#e3d6c0"), Color("#6b5a40"))
	if lv >= 10:   # tour de verre derrière le corps principal
		var gt := Rect2(c.x - 46 * k, top_y - 150 * k, 92 * k, 150 * k)
		_box(gt, Color("#6fb6e8"), Color("#2d5d86"), 4.0)
		for gy in 5:
			for gx in 3:
				draw_rect(Rect2(gt.position + Vector2(8 + 28 * gx, 10 + 27 * gy) * k, Vector2(20, 18) * k), Color("#d6f0ff", 0.75))
	# corps principal
	_box(body, wall, trim, 4.0)
	var roof_pts := PackedVector2Array([Vector2(body.position.x - 12 * k, top_y), Vector2(body.end.x + 12 * k, top_y), Vector2(body.end.x - 26 * k, top_y - 42 * k), Vector2(body.position.x + 26 * k, top_y - 42 * k)])
	draw_colored_polygon(roof_pts, roof)
	draw_polyline(PackedVector2Array([roof_pts[0], roof_pts[3], roof_pts[2], roof_pts[1]]), trim, 3.0)
	if lv >= 7:   # panneaux solaires
		var n_pan: int = mini(2 + (lv - 7), 5)
		var span: float = body.size.x - 90.0 * k
		for i in n_pan:
			var px: float = body.position.x + 45 * k + span * (float(i) / float(n_pan)) 
			var pw: float = span / float(n_pan) - 8 * k
			draw_colored_polygon(PackedVector2Array([Vector2(px, top_y - 6 * k), Vector2(px + pw, top_y - 6 * k), Vector2(px + pw - 8 * k, top_y - 34 * k), Vector2(px + 8 * k, top_y - 34 * k)]), Color("#1f4e8c"))
	# cheminées : 1 puis 2 (niv. 4) puis 3 (niv. 8)
	var stacks: Array = [body.end.x - 44 * k]
	if lv >= 4:
		stacks.append(body.position.x + 44 * k)
	if lv >= 8:
		stacks.append(c.x - 10 * k)
	for sx in stacks:
		draw_rect(Rect2(Vector2(float(sx), top_y - 78 * k), Vector2(20 * k, 50 * k)), trim.lightened(0.15))
		draw_rect(Rect2(Vector2(float(sx) - 3 * k, top_y - 82 * k), Vector2(26 * k, 8 * k)), trim)
	# porte et fenêtres (allumées si l'activité tourne)
	draw_rect(Rect2(c.x - 17 * k, bottom - 46 * k, 34 * k, 46 * k), trim)
	var lit: bool = running and not upgrading
	var flick: float = 0.75 + 0.25 * sin(_t * 5.0)
	var win_col: Color = Color("#ffe27a").darkened(1.0 - flick) if lit else Color("#9ec9e8")
	var cols: int = 2 + lv / 3
	var rows: int = 1 + lv / 4
	var ww: float = 22.0 if cols < 5 else 17.0
	for rr in rows:
		for i in cols:
			var side_gap: float = (body.size.x * 0.5 / k - 30.0) / float(cols)
			for sgn in [-1.0, 1.0]:
				var wx: float = c.x + float(sgn) * (30 * k + float(i) * side_gap * k) - ww * 0.5 * k
				var wy: float = top_y + 12 * k + float(rr) * 34 * k
				if rr == rows - 1 and absf(wx + ww * 0.5 * k - c.x) < 24 * k and lv >= 1 and wy + 20 * k > bottom - 48 * k:
					continue
				draw_rect(Rect2(wx, wy, ww * k, 20 * k), win_col)
				draw_rect(Rect2(wx, wy, ww * k, 20 * k), trim, false, 2.0)
	# fumée
	if lit:
		for sx2 in stacks:
			for j in 4:
				var ph: float = fmod(_t * 0.45 + float(j) * 0.25 + float(sx2) * 0.01, 1.0)
				var pos := Vector2(float(sx2) + 10 * k + sin(_t + float(j)) * 8.0 * k + ph * 16.0 * k, top_y - 88 * k - ph * 95.0 * k)
				draw_circle(pos, (7.0 + ph * 14.0) * k, Color(1, 1, 1, 0.5 * (1.0 - ph)))
	# drapeau (niv. 6+), antenne (niv. 9+), héliport (niv. 10)
	if lv >= 6:
		var fx: float = c.x + (60 * k if lv >= 10 else 0.0)
		draw_line(Vector2(fx, top_y - 42 * k), Vector2(fx, top_y - 92 * k), trim, 3.0)
		draw_colored_polygon(PackedVector2Array([Vector2(fx, top_y - 92 * k), Vector2(fx + 30 * k + sin(_t * 3.0) * 3.0, top_y - 84 * k), Vector2(fx, top_y - 74 * k)]), accent)
	if lv >= 9:
		var ax: float = body.position.x + 70 * k
		draw_line(Vector2(ax, top_y - 42 * k), Vector2(ax, top_y - 110 * k), Color("#444"), 3.0)
		draw_arc(Vector2(ax, top_y - 100 * k), 14 * k, PI * 0.9, PI * 2.1, 12, Color("#444"), 3.0)
		draw_circle(Vector2(ax, top_y - 112 * k), 4 * k + absf(sin(_t * 3.0)) * 2.0, UiTheme.RED)
	if lv >= 10:
		var hp: Vector2 = c + Vector2(-330, 120) * k
		_ellipse(hp, 46 * k, 28 * k, Color("#555a64"))
		draw_arc(hp, 40 * k, 0.0, TAU, 28, UiTheme.GOLD, 3.0)
		draw_string(UiTheme.bold_font(), hp + Vector2(-12, 10) * k, "H", HORIZONTAL_ALIGNMENT_CENTER, 24 * k, int(28.0 * k), UiTheme.GOLD)
	# camion d'expédition (niv. 8+) qui fait des allers-retours quand ça produit
	if lv >= 8:
		var tx: float = c.x - 120 * k + (sin(_t * 0.6) * 90.0 * k if lit else 0.0)
		var ty: float = bottom + 62 * k
		_box(Rect2(tx, ty - 22 * k, 56 * k, 26 * k), Color("#e8ecf2"), Color("#555a64"), 2.0)
		_box(Rect2(tx + 56 * k, ty - 16 * k, 20 * k, 20 * k), accent, trim, 2.0)
		draw_circle(Vector2(tx + 12 * k, ty + 5 * k), 6 * k, Color("#222"))
		draw_circle(Vector2(tx + 62 * k, ty + 5 * k), 6 * k, Color("#222"))
	# écusson du niveau au pied du bâtiment
	var bp := Vector2(c.x, bottom + 30 * k)
	draw_circle(bp, 15 * k, UiTheme.GOLD)
	draw_arc(bp, 15 * k, 0.0, TAU, 24, UiTheme.GOLD.darkened(0.5), 3.0)
	draw_string(UiTheme.bold_font(), bp + Vector2(-15, 7) * k, str(lv), HORIZONTAL_ALIGNMENT_CENTER, 30 * k, int(20.0 * k), Color("#3a2a00"))


func _draw_people(c: Vector2, k: float) -> void:
	var door: Vector2 = c + Vector2(0, 100) * k
	var crates: Vector2 = c + Vector2(300, 110) * k
	for i in workers.size():
		var col: Color = workers[i]
		var phase: float = fmod(_t * 0.3 + float(i) * 0.5, 1.0)
		if running and not upgrading:
			var u: float = absf(phase * 2.0 - 1.0)
			var pos: Vector2 = door.lerp(crates, u) + Vector2(0, float(i) * 12.0 * k)
			_person(pos, col, k * 1.25, sin(_t * 9.0 + float(i)) * 1.5)
			if phase > 0.5:   # revient avec une caisse
				_crate(pos + Vector2(14, -6) * k, k * 0.55)
		else:
			_person(door + Vector2(-26.0 + float(i) * 52.0, 4) * k, col, k * 1.25)


func _draw_works(c: Vector2, k: float) -> void:
	var nxt: int = clampi(up_to, 1, 10)
	var body: Rect2 = _body_geometry(nxt, c, k)
	var frame: Rect2 = Rect2(body.position + Vector2(-26, -62) * k, body.size + Vector2(52, 62) * k)
	var wood := Color("#b8864a")
	draw_rect(frame, Color(wood, 0.12))
	draw_rect(frame, wood, false, 4.0)
	for i in 5:
		var x: float = frame.position.x + frame.size.x * float(i) / 4.0
		draw_line(Vector2(x, frame.position.y), Vector2(x, frame.end.y), wood, 3.0)
	draw_line(frame.position, frame.end, wood, 3.0)
	draw_line(Vector2(frame.end.x, frame.position.y), Vector2(frame.position.x, frame.end.y), wood, 3.0)
	# grue
	var bx: float = frame.end.x + 50.0 * k
	var by: float = frame.end.y
	draw_rect(Rect2(bx - 6 * k, by - 230 * k, 12 * k, 230 * k), Color("#f0b429"))
	var arm: Vector2 = Vector2(bx - 150.0 * k + sin(_t * 0.8) * 20.0 * k, by - 230 * k)
	draw_line(Vector2(bx, by - 226 * k), arm, Color("#f0b429"), 7.0 * k)
	draw_line(arm, arm + Vector2(0, 70 * k + sin(_t * 1.6) * 8.0 * k), Color("#444"), 2.0)
	_crate(arm + Vector2(0, 84 * k + sin(_t * 1.6) * 8.0 * k), k * 0.8)
	# ouvriers
	for i in 3:
		var bxp: float = frame.position.x + 30 * k + (frame.size.x - 60 * k) * (0.5 + 0.5 * sin(_t * 0.9 + float(i) * 2.1))
		_person(Vector2(bxp, frame.end.y + 12 * k), Color("#ff9f1c"), k * 1.2, sin(_t * 8.0 + float(i)) * 1.5)
	# poussière
	for j in 5:
		var ph: float = fmod(_t * 0.6 + float(j) * 0.2, 1.0)
		draw_circle(Vector2(frame.position.x + frame.size.x * (0.15 + 0.17 * float(j)), frame.end.y - ph * 40 * k), (6.0 + ph * 10.0) * k, Color(0.85, 0.78, 0.62, 0.45 * (1.0 - ph)))
	# jauge d'avancement
	var bar := Rect2(c.x - 190 * k, frame.position.y - 46 * k, 380 * k, 20 * k)
	draw_rect(bar, Color(0, 0, 0, 0.55))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * up_ratio, bar.size.y)), UiTheme.GOLD)
	draw_rect(bar, Color.WHITE, false, 2.0)
	draw_string(UiTheme.bold_font(), bar.position + Vector2(0, -8 * k), up_text, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, int(20.0 * k), Color.WHITE)


# --- Agriculture : rendu isométrique (référence de la nouvelle direction artistique) --------------------

func _draw_agri() -> void:
	var kit: IsoKit = _iso()
	var kk: float = kit.k
	draw_rect(Rect2(Vector2.ZERO, size), Color("#10294d"))
	var grass: Color = Color("#62a443").lerp(ground, 0.25)
	var soil: Color = Color("#7b5a38")
	var yard: Color = Color("#cdbd91")
	match family:
		"extraction":
			grass = Color("#a39270").lerp(ground, 0.12)
			soil = Color("#6a5238")
			yard = Color("#c2b08a")
		"transformation":
			grass = Color("#8e96a1")
			soil = Color("#58606c")
			yard = Color("#b9bfc8")
		"manufacturing":
			grass = Color("#8793a3")
			soil = Color("#4f5a6a")
			yard = Color("#b4bdc9")
		"commerce":
			grass = Color("#7a8492")
			soil = Color("#4f5560")
			yard = Color("#c3c6cc")
		"services_tech":
			grass = Color("#7fb06a").lerp(ground, 0.15)
			soil = Color("#5a6b7c")
			yard = Color("#d3d9e0")
	kit.plate(grass, soil)
	# routes et cours
	var river: bool = seed_value % 2 == 0
	if river:
		kit.tile(7.15, 0.0, 0.85, 7.0, Color("#2f7fc0"), 0.0, Color("#1f5f94", 0.9))
		kit.tile(7.3, 0.0, 0.55, 7.0, Color("#5fb3e6"))
	kit.road(0.0, 7.0, 8.0, 1.0)
	kit.tile(2.6, 1.9, 3.8, 3.0, yard, 0.0, Color(yard.darkened(0.25), 0.6))
	kit.tile(4.4, 4.9, 0.9, 2.1, yard)
	if not built:
		var r: Rect2 = Rect2(kit.P(3.0, 3.0), Vector2.ZERO)
		for pt in [kit.P(5.0, 3.0), kit.P(5.0, 5.0), kit.P(3.0, 5.0)]:
			r = r.expand(pt as Vector2)
		kit.tile(3.0, 3.0, 2.0, 2.0, Color(1, 1, 1, 0.22))
		var dash: Color = Color(1, 1, 1, 0.9)
		for i in 10:
			var f0: float = float(i) / 10.0
			var f1: float = f0 + 0.05
			kit.ci.draw_line(kit.P(3.0 + 2.0 * f0, 3.0), kit.P(3.0 + 2.0 * f1, 3.0), dash, 3.0)
			kit.ci.draw_line(kit.P(3.0 + 2.0 * f0, 5.0), kit.P(3.0 + 2.0 * f1, 5.0), dash, 3.0)
			kit.ci.draw_line(kit.P(3.0, 3.0 + 2.0 * f0), kit.P(3.0, 3.0 + 2.0 * f1), dash, 3.0)
			kit.ci.draw_line(kit.P(5.0, 3.0 + 2.0 * f0), kit.P(5.0, 3.0 + 2.0 * f1), dash, 3.0)
		for tp in [Vector2(1.0, 5.5), Vector2(6.5, 1.2), Vector2(7.0, 5.0), Vector2(1.2, 1.2)]:
			kit.tree(tp.x, tp.y)
		draw_string(UiTheme.bold_font(), kit.P(4.0, 4.1, 0.0) + Vector2(-110, 8), "Terrain libre", HORIZONTAL_ALIGNMENT_CENTER, 220.0, int(26.0 * kk), Color(1, 1, 1, 0.95))
		if _hover:
			draw_rect(_hit_rect(), Color(1, 1, 1, 0.7), false, 3.0)
		return
	var used: int = [1, 1, 1, 2, 2, 2, 3, 3, 3, 3][clampi(level, 1, 10) - 1]
	var fields: Array = [Rect2(5.3, 0.3, 2.5, 1.3), Rect2(5.3, 1.75, 2.5, 1.3), Rect2(5.3, 3.2, 2.5, 1.3)]
	for i in used:
		var fr: Rect2 = fields[i]
		_slot_draw(kit, i, fr)
	# emplacements d'entreprise (flat) d'abord
	for i in 3:
		_agri_pad_ground(kit, i)
	# objets triés en profondeur
	var items: Array = []
	_decor(kit, items)
	_extras(kit, items)
	var n_crates: int = int(ceil(stock_fill * 6.0))
	items.append([6.6 + 5.6, func() -> void:
		kit.tile(6.0, 5.3, 1.5, 1.2, yard.darkened(0.08))
		for ci2 in n_crates:
			kit.crate(6.15 + 0.4 * float(ci2 % 3), 5.45 + 0.42 * float(ci2 / 3), 0.0 if ci2 < 6 else 13.0)])
	# bâtiment principal (grange)
	var bg: Rect2 = BARN
	items.append([bg.position.x + bg.position.y + bg.size.x * 0.5 + bg.size.y * 0.5, func() -> void: _main_building(kit, bg)])
	for i in 3:
		var pi: int = i
		var pcell: Rect2 = _pad_cell(pi)
		items.append([pcell.position.x + pcell.position.y + 0.75, func() -> void: _agri_pad_building(kit, pi)])
	if contract_truck:
		items.append([4.0 + 7.45, func() -> void: kit.truck(0.5 + 7.0 * fposmod(_t * 0.12, 1.0), 7.45, Color("#ffd32a"))])
	items.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for it in items:
		(it[1] as Callable).call()
	# employés
	var door: Vector2 = kit.P(3.9, 4.15)
	var yard_pos: Vector2 = kit.P(6.2, 5.6)
	for i in workers.size():
		var col: Color = workers[i]
		var phase: float = fmod(_t * 0.25 + float(i) * 0.5, 1.0)
		if running and not upgrading:
			var u: float = absf(phase * 2.0 - 1.0)
			var pos: Vector2 = door.lerp(yard_pos, u) + Vector2(0, float(i) * 12.0 * kk)
			kit.person(pos, col, kk * 1.1, sin(_t * 9.0 + float(i)) * 1.5)
			if phase > 0.5:
				kit.crate(3.9 + (6.2 - 3.9) * u - 0.1, 4.15 + (5.6 - 4.15) * u, 10.0, 0.22)
		else:
			kit.person(door + Vector2(-24.0 + float(i) * 48.0, 6.0 * kk), col, kk * 1.1)
	# état au-dessus de la grange
	var top: Vector2 = kit.P(BARN.position.x + 1.1, BARN.position.y + 0.75, 80.0)
	if upgrading:
		_agri_works(kit, top)
	elif blocked:
		var bp: Vector2 = top + Vector2(0, sin(_t * 4.0) * 4.0 - 30.0 * kk)
		draw_circle(bp, 17.0 * kk, Color(UiTheme.RED))
		draw_arc(bp, 17.0 * kk, 0.0, TAU, 20, Color(0, 0, 0, 0.5), 2.5)
		draw_string(UiTheme.bold_font(), bp + Vector2(-17, 9) * kk, "!", HORIZONTAL_ALIGNMENT_CENTER, 34.0 * kk, int(26.0 * kk), Color.WHITE)
	# écusson de niveau
	var lp: Vector2 = kit.P(BARN.position.x + 1.1, BARN.position.y + BARN.size.y + 0.55)
	draw_circle(lp, 15 * kk, UiTheme.GOLD)
	draw_arc(lp, 15 * kk, 0.0, TAU, 24, UiTheme.GOLD.darkened(0.5), 3.0)
	draw_string(UiTheme.bold_font(), lp + Vector2(-15, 7) * kk, str(level), HORIZONTAL_ALIGNMENT_CENTER, 30 * kk, int(20.0 * kk), Color("#3a2a00"))
	if _hover:
		draw_rect(_hit_rect(), Color(1, 1, 1, 0.7), false, 3.0)


func _agri_barn(kit: IsoKit, r: Rect2) -> void:
	var kk: float = kit.k
	var lv: int = clampi(level, 1, 10)
	var gx: float = r.position.x
	var gy: float = r.position.y
	kit.shadow(gx, gy, r.size.x, r.size.y)
	var wall: Color = Color("#c4453a")
	var h: float = 30.0 + 1.2 * float(lv)
	kit.gabled(gx, gy, r.size.x, r.size.y, h, 22.0, wall, Color("#6a7384"))
	# porte à croisillons blancs
	var d0: float = gx + 0.7
	kit.quad(kit.P(d0, gy + r.size.y, 0), kit.P(d0 + 0.8, gy + r.size.y, 0), kit.P(d0 + 0.8, gy + r.size.y, 22), kit.P(d0, gy + r.size.y, 22), Color("#8a2a24"), Color("#f2efe6"))
	kit.ci.draw_line(kit.P(d0, gy + r.size.y, 0), kit.P(d0 + 0.8, gy + r.size.y, 22), Color("#f2efe6"), 2.0)
	kit.ci.draw_line(kit.P(d0 + 0.8, gy + r.size.y, 0), kit.P(d0, gy + r.size.y, 22), Color("#f2efe6"), 2.0)
	# lucarne de grenier + fenêtres allumées si activité
	var lit: bool = running and not upgrading
	var win: Color = Color("#ffe27a") if lit else Color("#b9d4e6")
	kit.quad(kit.P(gx + r.size.x, gy + 0.45, 12), kit.P(gx + r.size.x, gy + 0.85, 12), kit.P(gx + r.size.x, gy + 0.85, 24), kit.P(gx + r.size.x, gy + 0.45, 24), win, Color("#f2efe6"))
	kit.quad(kit.P(gx + r.size.x, gy + 0.95, 12), kit.P(gx + r.size.x, gy + 1.35, 12), kit.P(gx + r.size.x, gy + 1.35, 24), kit.P(gx + r.size.x, gy + 0.95, 24), win, Color("#f2efe6"))
	if lit:   # fumée légère
		for j in 3:
			var ph: float = fmod(_t * 0.4 + float(j) * 0.33, 1.0)
			draw_circle(kit.P(gx + 0.5, gy + 0.6, h + 28.0) + Vector2(sin(_t + float(j)) * 6.0 * kk + ph * 10.0 * kk, -ph * 60.0 * kk), (5.0 + ph * 10.0) * kk, Color(1, 1, 1, 0.45 * (1.0 - ph)))
	if lv >= 4:   # annexe (hangar bas)
		kit.shadow(gx - 1.0, gy + 0.5, 0.9, 1.0)
		kit.gabled(gx - 1.0, gy + 0.5, 0.9, 1.0, 16.0, 10.0, Color("#d6d0c0"), Color("#6a7384"))


func _agri_pad_ground(kit: IsoKit, i: int) -> void:
	var pc: Rect2 = _pad_cell(i)
	var d: Dictionary = hq_pads[i] if i < hq_pads.size() else {}
	kit.tile(pc.position.x, pc.position.y, pc.size.x, pc.size.y, Color("#cfc7b2") if not d.is_empty() else Color(1, 1, 1, 0.16), 0.0, Color(1, 1, 1, 0.85) if d.is_empty() else Color("#8a826c"))
	if d.is_empty():
		var c: Vector2 = kit.P(pc.position.x + 0.75, pc.position.y + 0.75)
		draw_circle(c, 18.0 * kit.k, Color("#4cd137"))
		draw_arc(c, 18.0 * kit.k, 0.0, TAU, 20, Color(0, 0, 0, 0.45), 3.0)
		draw_line(c + Vector2(-9, 0) * kit.k, c + Vector2(9, 0) * kit.k, Color.WHITE, 4.0)
		draw_line(c + Vector2(0, -9) * kit.k, c + Vector2(0, 9) * kit.k, Color.WHITE, 4.0)
	if _hover_pad == i:
		draw_rect(_pad_rect(i), Color(1, 1, 1, 0.8), false, 3.0)


func _agri_pad_building(kit: IsoKit, i: int) -> void:
	var d: Dictionary = hq_pads[i] if i < hq_pads.size() else {}
	if d.is_empty():
		return
	var pc: Rect2 = _pad_cell(i)
	var gx: float = pc.position.x + 0.15
	var gy: float = pc.position.y + 0.15
	var kind: String = str(d["kind"])
	var lv: int = int(d["level"])
	var working: bool = bool(d.get("working", false))
	var h: float = 24.0 + 2.5 * float(lv)
	kit.shadow(gx, gy, 1.2, 1.2)
	match kind:
		"management":
			var wall: Color = Color("#8ea3c9")
			kit.box(gx, gy, 1.2, 1.2, h + 14.0, wall)
			for row in 3:
				for col in 2:
					var gz: float = 8.0 + 14.0 * float(row)
					kit.quad(kit.P(gx + 0.15 + 0.5 * float(col), gy + 1.2, gz), kit.P(gx + 0.5 + 0.5 * float(col), gy + 1.2, gz), kit.P(gx + 0.5 + 0.5 * float(col), gy + 1.2, gz + 9.0), kit.P(gx + 0.15 + 0.5 * float(col), gy + 1.2, gz + 9.0), Color("#ffe27a") if working else Color("#d6f0ff"))
			var fp: Vector2 = kit.P(gx + 0.6, gy + 0.6, h + 14.0)
			draw_line(fp, fp + Vector2(0, -26 * kit.k), Color("#444"), 2.5)
			draw_colored_polygon(PackedVector2Array([fp + Vector2(0, -26) * kit.k, fp + Vector2(18, -21) * kit.k, fp + Vector2(0, -15) * kit.k]), UiTheme.GOLD)
		"warehouse":
			kit.gabled(gx, gy, 1.2, 1.2, h * 0.7, 10.0, Color("#d8dde6"), Color("#4b78b8"))
			var dz: float = gy + 1.2
			kit.quad(kit.P(gx + 0.25, dz, 0), kit.P(gx + 0.95, dz, 0), kit.P(gx + 0.95, dz, 14), kit.P(gx + 0.25, dz, 14), Color("#6b7686"), Color("#3a4350"))
			for c3 in 3:
				kit.crate(gx + 0.15 + 0.38 * float(c3), gy + 1.3)
		_:
			kit.box(gx, gy, 1.2, 0.8, h * 0.6, Color("#d8dde6"))
			kit.quad(kit.P(gx + 0.1, gy + 0.8, 0), kit.P(gx + 0.5, gy + 0.8, 0), kit.P(gx + 0.5, gy + 0.8, 12), kit.P(gx + 0.1, gy + 0.8, 12), Color("#4b78b8"), Color("#2c4b7c"))
			kit.quad(kit.P(gx + 0.62, gy + 0.8, 0), kit.P(gx + 1.02, gy + 0.8, 0), kit.P(gx + 1.02, gy + 0.8, 12), kit.P(gx + 0.62, gy + 0.8, 12), Color("#4b78b8"), Color("#2c4b7c"))
			kit.truck(gx - 0.1 + (0.2 * sin(_t * 0.8) if working else 0.0), gy + 0.95)
	var bp: Vector2 = kit.P(pc.position.x + 1.5, pc.position.y, 40.0)
	draw_circle(bp, 14 * kit.k, UiTheme.GOLD)
	draw_arc(bp, 14 * kit.k, 0.0, TAU, 20, UiTheme.GOLD.darkened(0.5), 3.0)
	draw_string(UiTheme.bold_font(), bp + Vector2(-14, 7) * kit.k, str(lv), HORIZONTAL_ALIGNMENT_CENTER, 28 * kit.k, int(18.0 * kit.k), Color("#3a2a00"))
	if bool(d.get("building", false)):
		var b0: Vector2 = kit.P(pc.position.x + 0.1, pc.position.y + 1.6, 0) + Vector2(0, -2)
		var bar: Rect2 = Rect2(b0 + Vector2(0, 8), Vector2(110 * kit.k, 9 * kit.k))
		draw_rect(bar, Color(0, 0, 0, 0.55))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(d.get("ratio", 0.0)), bar.size.y)), UiTheme.GOLD)
		draw_rect(bar, Color.WHITE, false, 1.5)
	draw_string(UiTheme.bold_font(), kit.P(pc.position.x + 0.75, pc.position.y + 1.5) + Vector2(-70, 22 * kit.k), str(d["name"]), HORIZONTAL_ALIGNMENT_CENTER, 140.0, int(16.0 * kit.k), Color.WHITE)


func _agri_works(kit: IsoKit, top: Vector2) -> void:
	var kk: float = kit.k
	var wood: Color = Color("#b8864a")
	var r: Rect2 = BARN
	for a in [Vector2(r.position.x - 0.1, r.position.y - 0.1), Vector2(r.end.x + 0.1, r.position.y - 0.1), Vector2(r.end.x + 0.1, r.end.y + 0.1), Vector2(r.position.x - 0.1, r.end.y + 0.1)]:
		var av: Vector2 = a
		draw_line(kit.P(av.x, av.y, 0), kit.P(av.x, av.y, 62), wood, 3.0)
	draw_polyline(PackedVector2Array([kit.P(r.position.x - 0.1, r.end.y + 0.1, 62), kit.P(r.end.x + 0.1, r.end.y + 0.1, 62), kit.P(r.end.x + 0.1, r.position.y - 0.1, 62)]), wood, 3.0)
	for j in 5:
		var ph: float = fmod(_t * 0.6 + float(j) * 0.2, 1.0)
		draw_circle(kit.P(r.position.x + 0.3 + 0.4 * float(j), r.end.y + 0.1, ph * 30.0), (6.0 + ph * 9.0) * kk, Color(0.85, 0.78, 0.62, 0.45 * (1.0 - ph)))
	var bar: Rect2 = Rect2(top + Vector2(-190 * kk, -40 * kk), Vector2(380 * kk, 20 * kk))
	draw_rect(bar, Color(0, 0, 0, 0.55))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * up_ratio, bar.size.y)), UiTheme.GOLD)
	draw_rect(bar, Color.WHITE, false, 2.0)
	draw_string(UiTheme.bold_font(), bar.position + Vector2(0, -8 * kk), up_text, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, int(20.0 * kk), Color.WHITE)


# --- Éléments propres à chaque secteur ---------------------------------------------------------------

func _decor(kit: IsoKit, items: Array) -> void:
	var river: bool = seed_value % 2 == 0
	if level >= 4:
		items.append([1.0, func() -> void: kit.fence(Vector2(2.4, 0.2), Vector2(7.0 if river else 7.6, 0.2))])
	if river:
		items.append([15.0, func() -> void:
			kit.box(7.15, 7.0, 0.85, 0.07, 7.0, Color("#d9d2c0"))
			kit.box(7.15, 7.93, 0.85, 0.07, 7.0, Color("#d9d2c0"))])
	var spots: Array = [Vector3(2.5, 0.5, 0), Vector3(3.4, 0.4, 1), Vector3(4.6, 0.6, 0), Vector3(0.5, 0.3, 1), Vector3(0.4, 6.6, 1), Vector3(1.3, 6.5, 0), Vector3(2.5, 6.6, 2), Vector3(7.5, 5.0, 0), Vector3(7.6, 6.3, 1), Vector3(6.6, 6.5, 2), Vector3(5.7, 6.4, 2)]
	for tp2 in spots:
		var tpv: Vector3 = tp2
		var kind: int = int(tpv.z)
		var fam: String = family
		if river and tpv.x > 7.0:
			continue
		if fam == "extraction":
			kind = 3 if kind != 2 else 4
		elif fam == "transformation" or fam == "manufacturing" or fam == "commerce":
			if (int(tpv.x * 10.0) + int(tpv.y * 10.0)) % 2 == 0:
				continue
		items.append([tpv.x + tpv.y, func() -> void:
			if kind == 0:
				kit.tree(tpv.x, tpv.y)
			elif kind == 1:
				kit.pine(tpv.x, tpv.y)
			elif kind == 2:
				kit.bush(tpv.x, tpv.y)
			elif kind == 3:
				kit.rock(tpv.x, tpv.y, 1.2)
			else:
				kit.rock(tpv.x, tpv.y, 0.8)])


func _slot_draw(kit: IsoKit, i: int, fr: Rect2) -> void:
	var gx: float = fr.position.x
	var gy: float = fr.position.y
	match family:
		"agriculture":
			kit.crop_bed(gx, gy, fr.size.x, fr.size.y, (seed_value + i) % 3 == 0)
		"extraction":
			kit.tile(gx, gy, fr.size.x, fr.size.y, Color("#5b5144"), 0.0, Color("#3a3128", 0.9))
			kit.pile(gx + 0.7, gy + 0.75, 1.0, [Color("#8d9097"), Color("#c9a02c"), Color("#a0522d")][(seed_value + i) % 3])
			kit.pile(gx + 1.8, gy + 0.65, 0.75, Color("#6d7077"))
		"transformation":
			kit.tile(gx, gy, fr.size.x, fr.size.y, Color("#a5acb6"), 0.0, Color("#6b727d", 0.8))
			kit.silo(gx + 0.6, gy + 0.65, 0.3, 40.0, Color("#dfe4ea"))
			kit.silo(gx + 1.4, gy + 0.65, 0.3, 46.0, Color("#c9d1da"))
			kit.silo(gx + 2.1, gy + 0.65, 0.3, 34.0, Color("#dfe4ea"))
		"manufacturing":
			kit.tile(gx, gy, fr.size.x, fr.size.y, Color("#9ba5b3"), 0.0, Color("#6b7686", 0.8))
			var cols: Array = [Color("#3d7fd0"), Color("#d6422f"), Color("#f0b429"), Color("#2f9a7a")]
			kit.container(gx + 0.15, gy + 0.1, cols[(seed_value + i) % 4])
			kit.container(gx + 1.2, gy + 0.1, cols[(seed_value + i + 1) % 4])
			kit.container(gx + 0.15, gy + 0.7, cols[(seed_value + i + 2) % 4])
			kit.container(gx + 1.2, gy + 0.7, cols[(seed_value + i + 3) % 4])
			kit.container(gx + 0.55, gy + 0.4, cols[(seed_value + i) % 4], 14.0)
		"commerce":
			kit.parking(gx, gy, fr.size.x, fr.size.y)
			var carcols: Array = [Color("#3d7fd0"), Color("#d6422f"), Color("#f0b429"), Color("#eef1f5"), Color("#2f9a7a")]
			for ci3 in 4:
				if (seed_value + i + ci3) % 3 != 0:
					kit.car(gx + 0.3 + 0.5 * float(ci3), gy + 0.4 + 0.5 * float((ci3 + i) % 2), carcols[(seed_value + ci3 + i) % 5])
		_:
			kit.tile(gx, gy, fr.size.x, fr.size.y, Color("#d3d9e0"), 0.0, Color("#9aa4b0", 0.8))
			kit.box(gx + 0.5, gy + 0.3, 1.5, 0.7, 20.0 + 6.0 * float(i), Color("#7fa6d8"))
			kit.windows(gx + 0.5, gy + 0.3, 1.5, 0.7, 20.0 + 6.0 * float(i), 2, 4, Color("#d6f0ff"))


func _extras(kit: IsoKit, items: Array) -> void:
	var lv: int = level
	var lit: bool = running and not upgrading
	match family:
		"agriculture":
			if lv >= 3:
				items.append([3.3 + 1.6, func() -> void: kit.silo(3.35, 1.75, 0.36, 66.0, Color("#c9d1da"))])
			if lv >= 5:
				items.append([4.3 + 1.6, func() -> void: kit.silo(4.2, 1.7, 0.36, 78.0, Color("#c9d1da"))])
			if lv >= 7:
				items.append([2.7 + 5.2 + 1.1, func() -> void:
					kit.shadow(2.7, 5.2, 1.6, 1.1)
					kit.box(2.7, 5.2, 1.6, 1.1, 24.0, Color("#8fd0e8"))
					for gi in 4:
						kit.ci.draw_line(kit.P(2.7 + 0.32 * float(gi + 1), 6.3, 0.0), kit.P(2.7 + 0.32 * float(gi + 1), 6.3, 24.0), Color(1, 1, 1, 0.55), 1.5)])
			if lv >= 9:
				items.append([6.0 + 5.0, func() -> void:
					kit.shadow(5.6, 5.0, 1.6, 1.0)
					kit.gabled(5.6, 5.0, 1.6, 1.0, 22.0, 14.0, Color("#b83a30"), Color("#5b6574"))])
			if lv >= 2:
				items.append([6.0 + 5.2, func() -> void: kit.tractor(5.2 + (1.3 * (0.5 + 0.5 * sin(_t * 0.5)) if lit else 0.0), 4.7)])
		"extraction":
			if lv >= 3:
				items.append([3.4 + 3.2, func() -> void: kit.excavator(3.5, 3.2, _t if lit else 0.0)])
			if lv >= 5:
				items.append([6.0 + 4.9, func() -> void: kit.dump_truck(5.0 + (1.2 * (0.5 + 0.5 * sin(_t * 0.5)) if lit else 0.0), 4.8)])
			if lv >= 7:
				items.append([2.3 + 5.3, func() -> void: kit.pumpjack(2.3, 5.3, _t if lit else 0.0)])
			if lv >= 8:
				items.append([4.0 + 7.1, func() -> void: kit.dump_truck(1.5 + (4.5 * (0.5 + 0.5 * sin(_t * 0.35)) if lit else 2.0), 7.15)])
			if lv >= 9:
				items.append([2.9 + 3.6, func() -> void: kit.silo(2.9, 3.6, 0.4, 60.0, Color("#b98a4a"))])
		"transformation":
			if lv >= 3:
				items.append([3.2 + 1.6, func() -> void: kit.silo(3.2, 1.7, 0.4, 62.0, Color("#dfe4ea"))])
			if lv >= 5:
				items.append([4.3 + 1.6, func() -> void: kit.silo(4.1, 1.7, 0.4, 74.0, Color("#c9d1da"))])
			if lv >= 7:
				items.append([5.1 + 1.6, func() -> void: kit.chimney(5.1, 1.8, 96.0, _t, lit)])
			if lv >= 9:
				items.append([2.7 + 5.2 + 1.1, func() -> void:
					kit.shadow(2.7, 5.2, 1.6, 1.1)
					kit.gabled(2.7, 5.2, 1.6, 1.1, 22.0, 12.0, Color("#d8dde6"), Color("#6a7384"))])
			if lv >= 8:
				items.append([4.0 + 7.1, func() -> void: kit.truck(1.5 + (4.5 * (0.5 + 0.5 * sin(_t * 0.35)) if lit else 2.0), 7.15)])
		"manufacturing":
			if lv >= 3:
				items.append([3.3 + 4.3, func() -> void: kit.robot_arm(3.3, 4.2, _t if lit else 0.0)])
			if lv >= 5:
				items.append([6.0 + 4.9, func() -> void: kit.truck(4.9 + (1.2 * (0.5 + 0.5 * sin(_t * 0.5)) if lit else 0.0), 4.8)])
			if lv >= 7:
				items.append([2.7 + 5.2 + 1.1, func() -> void:
					kit.shadow(2.7, 5.2, 1.6, 1.1)
					kit.gabled(2.7, 5.2, 1.6, 1.1, 22.0, 9.0, Color("#aeb8c6"), Color("#3d6fb4"))])
			if lv >= 9:
				items.append([5.6 + 5.0, func() -> void: kit.box(5.6, 5.0, 1.6, 1.0, 26.0, Color("#c9d1da"))])
			if lv >= 8:
				items.append([4.0 + 7.1, func() -> void: kit.truck(1.5 + (4.5 * (0.5 + 0.5 * sin(_t * 0.35)) if lit else 2.0), 7.15)])
		"commerce":
			if lv >= 3:
				items.append([2.7 + 5.1, func() -> void: kit.parking(2.6, 4.9, 1.6, 1.6)])
			if lv >= 5:
				items.append([5.4 + 4.7, func() -> void:
					kit.shadow(5.4, 4.7, 1.4, 1.0)
					kit.box(5.4, 4.7, 1.4, 1.0, 22.0, Color("#eef1f5"))
					kit.box(5.4, 5.55, 1.4, 0.3, 4.0, Color("#d6422f"), 22.0)])
			if lv >= 7:
				items.append([6.4 + 6.8, func() -> void:
					kit.box(6.5, 6.2, 1.2, 0.7, 4.0, Color("#59606c"))
					kit.box(6.55, 6.25, 1.1, 0.6, 3.0, Color("#d6422f"), 22.0)
					kit.box(6.6, 6.3, 0.1, 0.1, 22.0, Color("#eef1f5"))
					kit.box(7.5, 6.3, 0.1, 0.1, 22.0, Color("#eef1f5"))])
			if lv >= 8:
				items.append([4.0 + 7.1, func() -> void: kit.truck(1.5 + (4.5 * (0.5 + 0.5 * sin(_t * 0.35)) if lit else 2.0), 7.15, Color("#f6d3d3"))])
			if lv >= 9:
				items.append([6.8 + 3.3, func() -> void: kit.box(6.8, 3.3, 1.0, 1.0, 40.0, Color("#f0f2f6"))])
		_:
			if lv >= 3:
				items.append([3.4 + 1.7, func() -> void: kit.dish(3.6, 1.6, 0.0)])
			if lv >= 5:
				items.append([2.8 + 5.2, func() -> void:
					kit.shadow(2.7, 5.2, 1.4, 1.1)
					kit.box(2.7, 5.2, 1.4, 1.1, 48.0, Color("#6f9bd0"))
					kit.windows(2.7, 5.2, 1.4, 1.1, 48.0, 4, 3, Color("#d6f0ff"))])
			if lv >= 7:
				items.append([5.2 + 4.8, func() -> void:
					kit.shadow(5.4, 4.7, 1.6, 1.2)
					kit.box(5.4, 4.7, 1.6, 1.2, 22.0, Color("#3f4a5c"))
					for vi in 4:
						kit.quad(kit.P(5.5 + 0.35 * float(vi), 5.9, 6.0), kit.P(5.7 + 0.35 * float(vi), 5.9, 6.0), kit.P(5.7 + 0.35 * float(vi), 5.9, 16.0), kit.P(5.5 + 0.35 * float(vi), 5.9, 16.0), Color("#00d2d3") if lit else Color("#2e3a4c"))])
			if lv >= 8:
				items.append([4.0 + 7.1, func() -> void: kit.truck(1.5 + (4.5 * (0.5 + 0.5 * sin(_t * 0.35)) if lit else 2.0), 7.15, Color("#dfe9f7"))])
			if lv >= 9:
				items.append([6.4 + 6.4, func() -> void: kit.dish(6.8, 6.3, 0.0)])


## Bâtiment principal selon le secteur ; grandit et s'enrichit avec le niveau.
func _main_building(kit: IsoKit, r: Rect2) -> void:
	if family == "agriculture":
		_agri_barn(kit, r)
		return
	var kk: float = kit.k
	var lv: int = clampi(level, 1, 10)
	var gx: float = r.position.x
	var gy: float = r.position.y
	var w: float = r.size.x
	var d: float = r.size.y
	var lit: bool = running and not upgrading
	var win: Color = Color("#ffe27a") if lit else Color("#b9d4e6")
	var h: float = 30.0 + 1.5 * float(lv)
	kit.shadow(gx, gy, w, d)
	match family:
		"extraction":
			# fosse d'extraction à gradins + bâtiment technique + convoyeur
			kit.tile(gx - 0.2, gy - 0.1, w + 0.9, d + 0.8, Color("#7a6a52"), 0.0, Color("#4d4234", 0.9))
			kit.tile(gx, gy + 0.1, w + 0.5, d + 0.4, Color("#5b5144"), 0.0, Color("#3a3128", 0.9))
			kit.tile(gx + 0.25, gy + 0.3, w, d, Color("#3f372e"), 0.0, Color("#2a241e", 0.9))
			kit.box(gx + w + 0.2, gy + 0.1, 1.0, 1.0, h, Color("#e08a2e"))
			kit.windows(gx + w + 0.2, gy + 0.1, 1.0, 1.0, h, 1, 2, win)
			kit.box(gx + w - 0.4, gy + 0.55, 1.3, 0.22, 8.0, Color("#3a3f48"), 14.0)
			if lit:
				for j in 3:
					var ph: float = fmod(_t * 0.5 + float(j) * 0.33, 1.0)
					kit.ci.draw_circle(kit.P(gx + w - 0.2 + 1.0 * ph, gy + 0.66, 24.0), 4.0 * kk, Color("#8d9097"))
		"transformation":
			kit.gabled(gx, gy, w, d, h, 10.0, Color("#dfe4ea"), Color("#5f6b7d"))
			kit.windows(gx, gy, w, d, h, 1, 4, win)
			kit.chimney(gx + 0.3, gy + 0.35, 84.0 + 2.0 * float(lv), _t, lit)
			kit.silo(gx + w + 0.4, gy + 0.4, 0.34, 56.0, Color("#c9d1da"))
			kit.box(gx + 0.2, gy + d + 0.15, w - 0.4, 0.14, 5.0, Color("#4b525e"), 8.0)
		"manufacturing":
			kit.box(gx, gy, w, d, h, Color("#e1e6ee"))
			kit.box(gx, gy + d - 0.05, w, 0.05, 10.0, Color("#3d7fd0"), 12.0)
			for sj in 3:   # toit en dents de scie
				var sx: float = gx + w * float(sj) / 3.0
				kit.quad(kit.P(sx, gy, h), kit.P(sx + w / 3.0, gy, h), kit.P(sx + w / 3.0, gy + d, h + 8.0), kit.P(sx, gy + d, h + 8.0), Color("#3d7fd0"), Color("#1f4e8c", 0.9))
			for dj in 3:
				var dx0: float = gx + 0.25 + 0.65 * float(dj)
				kit.quad(kit.P(dx0, gy + d, 0), kit.P(dx0 + 0.5, gy + d, 0), kit.P(dx0 + 0.5, gy + d, 15), kit.P(dx0, gy + d, 15), Color("#6b7686"), Color("#3a4350"))
			kit.windows(gx, gy, w, d, h - 14.0, 1, 4, win, 14.0)
			if lit:
				kit.chimney(gx + w - 0.3, gy + 0.3, 50.0, _t, true)
		"commerce":
			kit.box(gx, gy, w, d, h, Color("#f3f0e8"))
			kit.box(gx - 0.05, gy + d - 0.02, w + 0.1, 0.22, 9.0, Color("#d6422f"), h - 9.0)
			kit.quad(kit.P(gx, gy + d + 0.35, 20), kit.P(gx + w, gy + d + 0.35, 20), kit.P(gx + w, gy + d, 28), kit.P(gx, gy + d, 28), Color("#d6422f"), Color("#8a2a24", 0.9))
			kit.quad(kit.P(gx + 0.15, gy + d, 0), kit.P(gx + w - 0.15, gy + d, 0), kit.P(gx + w - 0.15, gy + d, 16), kit.P(gx + 0.15, gy + d, 16), Color("#bfe3f2") if not lit else Color("#fff1b0"), Color("#555a64"))
			draw_string(UiTheme.bold_font(), kit.P(gx + w * 0.5, gy + d, h - 3.0) + Vector2(-60, 0), "MARKET", HORIZONTAL_ALIGNMENT_CENTER, 120.0, int(14.0 * kk), Color.WHITE)
		_:
			var floors: int = 3 + lv / 3
			var fh: float = 16.0
			kit.box(gx + 0.3, gy + 0.2, w - 0.6, d - 0.4, fh * float(floors), Color("#6fa3dc"))
			kit.windows(gx + 0.3, gy + 0.2, w - 0.6, d - 0.4, fh * float(floors), floors, 4, win)
			kit.box(gx + 0.5, gy + 0.35, w - 1.0, d - 0.7, 10.0, Color("#4a6fa5"), fh * float(floors))
			kit.dish(gx + w * 0.5, gy + d * 0.5, fh * float(floors) + 10.0)
	# porte / entrée + écusson de niveau gérés par la scène (écusson dessiné ailleurs)


## Plaque de couleur propre au secteur pour l'écusson et les éléments d'interface de la scène.
