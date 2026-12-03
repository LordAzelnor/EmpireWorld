class_name FinanceChart
extends Control
## Une observation par jour UTC, dans l'ordre. L'échelle conserve les centimes.
signal selected(index: int)

var points: Array = []
var chosen := -1
var low := 0
var high := 0

func _init() -> void:
	custom_minimum_size.y = UiTheme.sp(clampf(UiTheme.window_size().y - 250, 65, 140)) if UiTheme.compact_mode() else 330.0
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
	var font := UiTheme.bold_font()
	var fs := UiTheme.fs(18, 11)
	var left := maxf(font.get_string_size(Money.format_short(low), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
		font.get_string_size(Money.format_short(high), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x) + UiTheme.sp(7)
	return Rect2(left, fs, maxf(1, size.x - left - UiTheme.sp(22)), maxf(1, size.y - fs * 2.8))

func _point(i: int, area: Rect2) -> Vector2:
	var x := 0.5 if points.size() == 1 else float(i) / float(points.size() - 1)
	var y := 0.5 if high == low else float(int(points[i].cents) - low) / float(high - low)
	return area.position + Vector2(x, 1.0 - y) * area.size

func _draw() -> void:
	if points.is_empty():
		return
	var area := _area()
	var font := UiTheme.bold_font()
	var fs := UiTheme.fs(18, 11)
	for cents: int in ([low] if low == high else [low, high]):
		var y := area.get_center().y if low == high else (area.end.y if cents == low else area.position.y)
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), UiTheme.A_BORDER, UiTheme.sp(1))
		draw_string(font, Vector2(0, y + fs * 0.35), Money.format_short(cents), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.A_SOFT)
	var vertices := PackedVector2Array()
	for i in points.size():
		vertices.append(_point(i, area))
	if vertices.size() > 1:
		draw_polyline(vertices, UiTheme.A_ACTION, UiTheme.sp(2), true)
	for i in points.size():
		if points.size() <= 15 or chosen == i:
			draw_circle(vertices[i], UiTheme.sp(4 if chosen == i else 2), UiTheme.GOLD if chosen == i else UiTheme.A_ACTION)
	for i: int in ([0] if points.size() == 1 else [0, points.size() - 1]):
		var date := date_fr(str(points[i].day), false)
		var width := font.get_string_size(date, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(clampf(vertices[i].x - width / 2, 0, size.x - width), size.y - 2), date, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.A_SOFT)

func _gui_input(event: InputEvent) -> void:
	if points.is_empty():
		return
	var index := chosen
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var area := _area()
		index = clampi(roundi((event.position.x - area.position.x) / area.size.x * (points.size() - 1)), 0, points.size() - 1)
	elif event.is_action_pressed("ui_left"):
		index = maxi(chosen - 1, 0)
	elif event.is_action_pressed("ui_right"):
		index = mini(chosen + 1, points.size() - 1)
	else:
		return
	accept_event()
	selected.emit(index)
