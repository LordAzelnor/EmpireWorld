extends Control
## Surface décorative de l'écran d'entrée. Toutes les mesures sont en unités logiques.
const PORT := preload("res://empire/ui/login/port-marchand.webp")
const COAST := preload("res://empire/ui/loading/coastlines.svg")
const SERIF := preload("res://empire/fonts/PlayfairDisplay.ttf")
const INK := Color("#0c1a28")
const BRASS := Color("#ddbb79")
var frame := Rect2()
var picture := Rect2()
var small := false
var shade := GradientTexture2D.new()
var logo := TextureRect.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.gradient = Gradient.new()
	shade.gradient.offsets = PackedFloat32Array([0.0, 0.26, 0.58, 1.0])
	shade.gradient.colors = PackedColorArray([Color("#0817249c"), Color("#0c202a0a"), Color("#0a1c250a"), Color("#071622f7")])
	shade.fill_from = Vector2(0, 0)
	shade.fill_to = Vector2(0, 1)
	logo.texture = preload("res://empire/ui/loading/logo-empire-world.png")
	var metal := ShaderMaterial.new()
	metal.shader = preload("res://empire/ui/loading/logo.gdshader")
	logo.material = metal
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo)


func arrange(area: Vector2, page: Rect2, art: Rect2, compact: bool) -> void:
	size = area
	frame = page
	picture = art
	small = compact
	logo.visible = art.has_area()
	if logo.visible:
		logo.size = Vector2(105, 70) if small else Vector2(156, 104)
		logo.position = art.position + (Vector2(12, 12) if small else Vector2(24, 22))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	draw_texture_rect(COAST, Rect2(Vector2.ZERO, size), false, Color(0.65, 0.8, 0.85, 0.12))
	for x in range(0, ceili(size.x), 32):
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color("#536f8021"))
	for y in range(0, ceili(size.y), 32):
		draw_line(Vector2(0, y), Vector2(size.x, y), Color("#536f8021"))
	draw_rect(frame, Color("#162a3b"))
	if picture.has_area():
		var tex_size := PORT.get_size()
		var crop := picture.size / maxf(picture.size.x / tex_size.x, picture.size.y / tex_size.y)
		draw_texture_rect_region(PORT, picture, Rect2((tex_size - crop) * 0.5, crop))
		draw_texture_rect(shade, picture, false)
		var inset := 18.0 if small else 35.0
		var point := Vector2(picture.position.x + inset, picture.end.y - inset - 8)
		var name_size := 27 if small else 52
		draw_line(point - Vector2(0, name_size + 9), point + Vector2(23, -name_size - 9), BRASS, 2)
		draw_string(ThemeDB.fallback_font, point + Vector2(31, -name_size - 5), "COMMERCE", HORIZONTAL_ALIGNMENT_LEFT, -1, 10 if small else 12, Color("#f0d7a4"))
		draw_string(SERIF, point, "Port marchand", HORIZONTAL_ALIGNMENT_LEFT, -1, name_size, Color("#fff1d7"))
		var pos := picture.end - Vector2(42, 42)
		if picture.size.x > 340:
			draw_arc(pos, 18, 0, TAU, 48, Color("#e0c591b0"), 1, true)
			for i in 4:
				var axis := Vector2.UP.rotated(i * PI / 2)
				draw_line(pos + axis * 14, pos + axis * 24, BRASS, 1, true)
			draw_colored_polygon(PackedVector2Array([pos + Vector2(6,-14), pos + Vector2(1,2), pos - Vector2(4,1)]), BRASS)
	draw_rect(frame, Color("#66747b"), false, 1)
	for vertex in [frame.position, Vector2(frame.end.x, frame.position.y), frame.end, Vector2(frame.position.x, frame.end.y)]:
		var sign_x := 1 if vertex.x == frame.position.x else -1
		var sign_y := 1 if vertex.y == frame.position.y else -1
		draw_line(vertex, vertex + Vector2(14 * sign_x, 0), BRASS, 2)
		draw_line(vertex, vertex + Vector2(0, 14 * sign_y), BRASS, 2)
