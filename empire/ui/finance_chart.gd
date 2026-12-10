class_name FinanceChart
extends Control
## Une observation par jour UTC, dans l'ordre. L'échelle conserve les centimes.
signal selected(index: int)

const S := preload("res://empire/ui/management_style.gd")
const AXIS_SIZE := 11 * S.D

var points: Array = []
var chosen := -1
var low := 0
var high := 0

func _init() -> void:
	custom_minimum_size.y = 56 * S.D
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	accessibility_name = "Courbe de trésorerie, flèches pour parcourir les dates"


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


func _area() -> Rect2:
	var font := ScreenModal.POPPINS
	var label_width := maxf(font.get_string_size(Money.amount(low), HORIZONTAL_ALIGNMENT_LEFT, -1, AXIS_SIZE).x,
		font.get_string_size(Money.amount(high), HORIZONTAL_ALIGNMENT_LEFT, -1, AXIS_SIZE).x)
	var left := maxf(0.13 * size.x, label_width + 12 * S.D)
	var top := maxf(6 * S.D, size.y * 0.15)
	var bottom := maxf(20 * S.D, size.y * 0.25)
	return Rect2(left, top, maxf(1, size.x - left - 0.045 * size.x), maxf(1, size.y - top - bottom))


func _point(i: int, area: Rect2) -> Vector2:
	var x := 0.5 if points.size() == 1 else float(i) / float(points.size() - 1)
	var y := 0.5 if high == low else float(int(points[i].cents) - low) / float(high - low)
	return area.position + Vector2(x, 1.0 - y) * area.size


func _guide(cents: int, y: float, area: Rect2) -> void:
	var start := Vector2(area.position.x - 7 * S.D, y)
	draw_dashed_line(start, Vector2(area.end.x + 5 * S.D, y), ScreenModal.LINE, S.D, 3 * S.D)
	draw_string(ScreenModal.POPPINS, Vector2(0, y + AXIS_SIZE * 0.35), Money.amount(cents),
		HORIZONTAL_ALIGNMENT_RIGHT, start.x - 10 * S.D, AXIS_SIZE, ScreenModal.SOFT)


func _draw() -> void:
	if points.is_empty():
		return
	var area := _area()
	var vertices := PackedVector2Array()
	for i in points.size():
		vertices.append(_point(i, area))
	if low == high:
		_guide(low, area.get_center().y, area)
	else:
		_guide(high, area.position.y, area)
		@warning_ignore("integer_division")
		var mid := low + (high - low) / 2
		if mid > low:
			var y := area.end.y - area.size.y * float(mid - low) / float(high - low)
			_guide(mid, y, area)
		_guide(low, area.end.y, area)
	if vertices.size() > 1:
		# Chaque bande partage ses sommets et son opacité avec la suivante.
		var floor_y := area.end.y + S.D
		var clear := Color(ScreenModal.GOLD, 0)
		for i in range(1, vertices.size()):
			var a := vertices[i - 1]
			var b := vertices[i]
			var ca := Color(ScreenModal.GOLD, 0.19 * (floor_y - a.y) / area.size.y)
			var cb := Color(ScreenModal.GOLD, 0.19 * (floor_y - b.y) / area.size.y)
			draw_polygon(PackedVector2Array([a, b, Vector2(b.x, floor_y), Vector2(a.x, floor_y)]),
				PackedColorArray([ca, cb, clear, clear]))
		draw_polyline(vertices, ScreenModal.GOLD, 2 * S.D, true)
	var spacing := area.size.x / maxi(1, points.size() - 1)
	var radius := clampf(spacing * 0.32, 1.5 * S.D, 4 * S.D)
	for i in points.size():
		if i != chosen:
			draw_circle(vertices[i], radius, ScreenModal.GOLD, true, -1, true)
			draw_circle(vertices[i], radius * 0.60, ScreenModal.CARD, true, -1, true)
	if chosen >= 0:
		draw_circle(vertices[chosen], 5.5 * S.D, ScreenModal.CARD, true, -1, true)
		draw_circle(vertices[chosen], 4 * S.D, ScreenModal.GOLD, true, -1, true)
	var stride := maxi(1, ceili(55 * S.D / maxf(1, spacing)))
	var last := points.size() - 1
	for i in points.size():
		if i != 0 and i != last and (i % stride != 0 or last - i < stride):
			continue
		var date := date_fr(str(points[i].day), false)
		var width := ScreenModal.POPPINS.get_string_size(date, HORIZONTAL_ALIGNMENT_LEFT, -1, AXIS_SIZE).x
		draw_string(ScreenModal.POPPINS, Vector2(clampf(vertices[i].x - width / 2, 0, size.x - width), area.end.y + 20 * S.D),
			date, HORIZONTAL_ALIGNMENT_LEFT, -1, AXIS_SIZE, ScreenModal.SOFT)


func _gui_input(event: InputEvent) -> void:
	if points.is_empty():
		return
	var index := chosen
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
			or event is InputEventScreenTouch and event.pressed):
		var area := _area()
		index = clampi(roundi((event.position.x - area.position.x) / area.size.x * (points.size() - 1)), 0, points.size() - 1)
		grab_focus()
	elif event.is_action_pressed("ui_left"):
		index = maxi(chosen - 1, 0)
	elif event.is_action_pressed("ui_right"):
		index = mini(chosen + 1, points.size() - 1)
	else:
		return
	accept_event()
	if index != chosen:
		selected.emit(index)
