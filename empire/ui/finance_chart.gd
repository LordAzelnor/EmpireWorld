class_name FinanceChart
extends Control
## Courbe du solde : une observation par jour UTC, dans l'ordre. L'échelle conserve les centimes. Toucher la courbe, ou les flèches du
## clavier, choisit un jour ; son montant se lit dans la bulle.
signal selected(index: int)

const MONTHS := ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]

var points: Array = []
var chosen := -1
var low := 0
var high := 0
var bubble := ""                  # texte du jour choisi ; vide, pas de bulle
var _k := 1.0


func _init(k: float) -> void:
	_k = k
	custom_minimum_size.y = NightKit.px(200.0, 96.0) * k
	size_flags_vertical = SIZE_EXPAND_FILL
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	accessibility_name = "Courbe de trésorerie, flèches pour parcourir les dates"
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func series(values: Array, index: int) -> void:
	points = values
	chosen = index
	if not points.is_empty():
		low = int(points[0].cents)
		high = low
		for point: Dictionary in points:
			low = mini(low, int(point.cents))
			high = maxi(high, int(point.cents))
	queue_redraw()


static func date_fr(day: String, year: bool = true) -> String:
	return day.substr(8, 2) + "/" + day.substr(5, 2) + ("/" + day.left(4) if year else "")


static func day_name(day: String) -> String:
	return "%d %s" % [int(day.substr(8, 2)), MONTHS[clampi(int(day.substr(5, 2)) - 1, 0, 11)]]


func _px() -> int:
	return roundi(NightKit.px(14.0, 12.0) * _k)


## Pas rond de l'échelle : 1, 2 ou 5 fois une puissance de dix, pour trois à cinq lignes.
func _scale() -> Dictionary:
	var spread := maxf(high - low, maxf(absf(high) * 0.02, 100.0))
	var raw := spread / 3.0
	var ten := pow(10.0, floorf(log(raw) / log(10.0)))
	var step := ten
	for part: float in [1.0, 2.0, 5.0, 10.0]:
		if ten * part >= raw:
			step = ten * part
			break
	var from := floorf(low / step) * step
	var to := ceilf(high / step) * step
	if to <= from:
		to = from + step
	return {"from": from, "to": to, "step": step}


func _axis(cents: float, step: float) -> String:
	var units := cents / 100.0
	for unit: Array in [[1e9, "Md"], [1e6, "M"], [1e3, "k"]]:
		if absf(units) >= unit[0] or step / 100.0 >= unit[0]:
			var digits := clampi(ceili(-log(step / 100.0 / unit[0]) / log(10.0) - 0.001), 0, 2)
			return (("%." + str(digits) + "f") % (units / unit[0])).replace(".", ",") + Money.NBSP + str(unit[1])
	return Money.amount(roundi(cents), true)


## Surface tracée : à droite des montants, au-dessus des dates.
func _area() -> Rect2:
	var font := UiNight.font(UiNight.POPPINS)
	var range := _scale()
	var wide := 0.0
	for edge: float in [range.from, range.to, range.from + range.step]:
		wide = maxf(wide, font.get_string_size(_axis(edge, range.step), HORIZONTAL_ALIGNMENT_LEFT, -1, _px()).x)
	var left := wide + 12.0 * _k
	var top := NightKit.px(34.0, 16.0) * _k
	return Rect2(left, top, maxf(1.0, size.x - left - 10.0 * _k), maxf(1.0, size.y - top - NightKit.px(34.0, 24.0) * _k))


func _height(cents: float, area: Rect2, range: Dictionary) -> float:
	return area.position.y + area.size.y * (1.0 - (cents - range.from) / (range.to - range.from))


func _point(i: int, area: Rect2) -> Vector2:
	var x := 0.5 if points.size() == 1 else float(i) / float(points.size() - 1)
	return Vector2(area.position.x + x * area.size.x, _height(float(points[i].cents), area, _scale()))


## Courbe adoucie qui passe par chaque point sans jamais dépasser ses voisins.
func _curve(dots: PackedVector2Array) -> PackedVector2Array:
	if dots.size() < 3:
		return dots
	var slopes := PackedFloat32Array()
	for i in dots.size() - 1:
		slopes.append((dots[i + 1].y - dots[i].y) / (dots[i + 1].x - dots[i].x))
	var lean := PackedFloat32Array([slopes[0]])
	for i in range(1, slopes.size()):
		lean.append(0.0 if slopes[i - 1] * slopes[i] <= 0.0 else 2.0 * slopes[i - 1] * slopes[i] / (slopes[i - 1] + slopes[i]))
	lean.append(slopes[-1])
	var steps := clampi(ceili(240.0 / dots.size()), 4, 24)
	var line := PackedVector2Array()
	for i in dots.size() - 1:
		var third := (dots[i + 1].x - dots[i].x) / 3.0
		for s in steps:
			line.append(dots[i].bezier_interpolate(dots[i] + Vector2(third, lean[i] * third), dots[i + 1] - Vector2(third, lean[i + 1] * third), dots[i + 1], float(s) / steps))
	line.append(dots[-1])
	return line


func _draw() -> void:
	if points.is_empty():
		return
	var font := UiNight.font(UiNight.POPPINS)
	var area := _area()
	var range := _scale()
	var value: float = range.from
	while value <= range.to + range.step * 0.01:
		var y := _height(value, area, range)
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.07), maxf(1.0, _k))
		var text := _axis(value, range.step)
		draw_string(font, Vector2(area.position.x - 12.0 * _k - font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px()).x, y + _px() * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(), UiNight.PALE)
		value += range.step
	var dots := PackedVector2Array()
	for i in points.size():
		dots.append(_point(i, area))
	var line := _curve(dots)
	if line.size() > 1:
		for i in range(1, line.size()):   # chaque bande partage ses sommets et son opacité avec la suivante
			var a := line[i - 1]
			var b := line[i]
			draw_polygon(PackedVector2Array([a, b, Vector2(b.x, area.end.y), Vector2(a.x, area.end.y)]), PackedColorArray([
				Color(UiNight.GOLD, 0.30 * (area.end.y - a.y) / area.size.y), Color(UiNight.GOLD, 0.30 * (area.end.y - b.y) / area.size.y), Color(UiNight.GOLD, 0.0), Color(UiNight.GOLD, 0.0)]))
		draw_polyline(line, UiNight.GOLD_LIGHT, 2.5 * _k, true)
	if points.size() <= 31:
		for i in points.size():
			if i != chosen:
				draw_circle(dots[i], 2.6 * _k, UiNight.GOLD_LIGHT, true, -1.0, true)
	if chosen >= 0 and chosen < dots.size():
		if has_focus(true):
			draw_arc(dots[chosen], 10.0 * _k, 0.0, TAU, 40, UiNight.GOLD_LIGHT, 2.0 * _k, true)
		draw_circle(dots[chosen], 7.0 * _k, Color("#142231"), true, -1.0, true)
		draw_circle(dots[chosen], 5.0 * _k, Color.WHITE, true, -1.0, true)
	_draw_days(font, area, dots)
	if not bubble.is_empty() and chosen >= 0 and chosen < dots.size():
		var face := UiNight.font(UiNight.SEMI)
		var room := Vector2(face.get_string_size(bubble, HORIZONTAL_ALIGNMENT_LEFT, -1, _px()).x + 24.0 * _k, _px() * 1.9)
		var at := Vector2(clampf(dots[chosen].x - room.x * 0.5, 0.0, size.x - room.x), dots[chosen].y - room.y - 14.0 * _k)
		if at.y < 0.0:
			at.y = dots[chosen].y + 14.0 * _k
		var paper := UiNight.box(Color("#0c1724"), 10.0 * _k)
		paper.border_color = Color(UiNight.GOLD, 0.5)
		paper.set_border_width_all(maxi(1, roundi(_k)))
		draw_style_box(paper, Rect2(at, room))
		draw_string(face, at + Vector2(12.0 * _k, room.y * 0.5 + _px() * 0.35), bubble, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(), UiNight.GOLD_LIGHT)


## Quelques dates sous la courbe, sans qu'elles se touchent ; la dernière est aujourd'hui.
func _draw_days(font: Font, area: Rect2, dots: PackedVector2Array) -> void:
	var last := points.size() - 1
	var every := maxi(1, ceili(points.size() / clampf(floorf(area.size.x / (110.0 * _k)), 2.0, 6.0)))
	var y := size.y - 6.0 * _k
	var limit := area.end.x
	for i in range(last, -1, -every):
		var text := "Aujourd’hui" if i == last else day_name(str(points[i].day))
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px()).x
		var x := clampf(dots[i].x - wide * 0.5, area.position.x, area.end.x - wide)
		if i == last or x + wide + 14.0 * _k < limit:
			draw_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, _px(), UiNight.PALE)
			limit = x


func _gui_input(event: InputEvent) -> void:
	if points.is_empty():
		return
	var index := chosen
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
			or event is InputEventScreenTouch and event.pressed):
		var area := _area()
		index = clampi(roundi((event.position.x - area.position.x) / area.size.x * (points.size() - 1)), 0, points.size() - 1)
		grab_focus(true)
	elif event.is_action_pressed("ui_left"):
		index = maxi(chosen - 1, 0)
	elif event.is_action_pressed("ui_right"):
		index = mini(chosen + 1, points.size() - 1)
	else:
		return
	accept_event()
	selected.emit(index)
