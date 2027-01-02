class_name NightMedallion
extends Control
## Le médaillon du jeu : disque ivoire et anneau qui se remplit (vert pour une production, orange pour une vente).
## Ligne libre : anneau doré en tirets et un plus. Fermé : anneau éteint et cadenas. Seul un changement visible le redessine.

enum Mode { LOT, BARE, FREE, LOCKED, RING }

const IVORY := Color("#fffaf0")
const IVORY_EDGE := Color("#eadfc6")
const FAN := 48

var mode := Mode.FREE
var ratio := 0.0
var tint := UiNight.MAKE
var ring := 3.0            # largeur de l'anneau
var gap := 2.0             # vide entre l'anneau et le disque
var picture: Texture2D

var _drawn_step := -1


static func make(side: float, ring_width: float, k: float) -> NightMedallion:
	var made := NightMedallion.new()
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.resize(side, ring_width, k)
	return made


func resize(side: float, ring_width: float, k: float) -> void:
	custom_minimum_size = Vector2.ONE * side
	ring = ring_width
	gap = 2.0 * k
	queue_redraw()


## Lot en cours : image du produit et part faite, de 0 à 1.
func show_lot(image: Texture2D, part: float, color: Color) -> void:
	_show(Mode.LOT, image, part, color)


func show_free() -> void:
	_show(Mode.FREE, null, 0.0, UiNight.GOLD)


func show_locked() -> void:
	_show(Mode.LOCKED, null, 0.0, UiNight.PALE)


## Image seule, sans anneau.
func show_energy() -> void:
	show_product(null)
	var bolt := UiNight.icon("bolt", custom_minimum_size.x * 0.60, UiNight.INK)
	add_child(bolt)
	bolt.set_anchors_preset(Control.PRESET_CENTER)
	var half := bolt.custom_minimum_size * 0.5
	bolt.offset_left = -half.x
	bolt.offset_top = -half.y
	bolt.offset_right = half.x
	bolt.offset_bottom = half.y


func show_product(image: Texture2D) -> void:
	_show(Mode.BARE, image, 0.0, UiNight.GOLD)


## Anneau seul, autour d'un portrait posé par-dessus.
func show_ring(part: float, color: Color) -> void:
	_show(Mode.RING, null, part, color)


func _show(next: Mode, image: Texture2D, part: float, color: Color) -> void:
	part = clampf(part, 0.0, 1.0)
	var step := roundi(part * PI * maxf(custom_minimum_size.x, 1.0))   # un pas : une unité de longueur sur l'anneau
	if next == mode and image == picture and color == tint and step == _drawn_step:
		return
	mode = next
	picture = image
	ratio = part
	tint = color
	_drawn_step = step
	queue_redraw()


func _draw() -> void:
	var side := minf(size.x, size.y)
	var centre := size * 0.5
	var radius := side * 0.5
	var inner := radius - ring - gap
	match mode:
		Mode.LOT, Mode.RING:
			draw_arc(centre, radius - ring * 0.5, 0.0, TAU, 64, Color(1, 1, 1, 0.15), ring, true)
			if ratio > 0.0:
				draw_arc(centre, radius - ring * 0.5, -PI * 0.5, -PI * 0.5 + TAU * ratio, maxi(3, ceili(64 * ratio)), tint, ring, true)
			if mode == Mode.LOT:
				_plate(centre, inner)
		Mode.BARE:
			_plate(centre, radius)
		Mode.FREE:
			var width := maxf(1.0, gap * 0.6)
			var dashes := maxi(12, roundi(TAU * radius / (gap * 2.8)))
			for i in dashes:
				var from := TAU * i / dashes
				draw_arc(centre, radius - width * 0.5, from, from + TAU / dashes * 0.6, 4, Color(UiNight.GOLD, 0.75), width, true)
			draw_circle(centre, inner, Color(UiNight.GOLD, 0.13), true, -1.0, true)
			var arm := inner * 0.26
			var stroke := maxf(1.0, inner * 0.085)
			draw_line(centre - Vector2(arm, 0), centre + Vector2(arm, 0), UiNight.GOLD, stroke, true)
			draw_line(centre - Vector2(0, arm), centre + Vector2(0, arm), UiNight.GOLD, stroke, true)
		Mode.LOCKED:
			draw_arc(centre, radius - ring * 0.5, 0.0, TAU, 64, Color(1, 1, 1, 0.12), ring, true)
			draw_circle(centre, inner, UiNight.TONE, true, -1.0, true)
			_picture(UiIcon.atlas_texture(UiIcon.Kind.LOCK), centre, inner * 0.84, UiNight.PALE)


## Disque ivoire, plus clair vers le haut à gauche.
func _plate(centre: Vector2, radius: float) -> void:
	var points := PackedVector2Array([centre + Vector2(-0.24, -0.44) * radius])
	var colors := PackedColorArray([IVORY])
	var indices := PackedInt32Array()
	for i in FAN:
		var point := centre + Vector2.from_angle(TAU * i / FAN) * radius
		points.append(point)
		colors.append(IVORY.lerp(IVORY_EDGE, clampf(point.distance_to(points[0]) / (radius * 1.9), 0.0, 1.0)))
		indices.append_array([0, i + 1, (i + 1) % FAN + 1])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, points, colors)
	draw_arc(centre, radius - 0.5, 0.0, TAU, FAN, IVORY_EDGE, 1.5, true)
	if picture != null:
		_picture(picture, centre, radius * 1.48, Color.WHITE)


func _picture(image: Texture2D, centre: Vector2, side: float, color: Color) -> void:
	var shape := Vector2(image.get_size())
	shape *= side / maxf(shape.x, shape.y)
	draw_texture_rect(image, Rect2(centre - shape * 0.5, shape), false, color)
