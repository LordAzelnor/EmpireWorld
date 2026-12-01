class_name ParcelScene
extends Control
## Vue isométrique en lecture seule. La simulation et l'horloge de production restent dans l'autorité.
signal spot_pressed(id: String)

const ROOT := "res://empire/atlas/"
const BOARD := Rect2(0, 0, 800, 440)
const BUILDING := Rect2(169, 12, 462, 346.5)
const FRAME := Vector2(384, 288)
const WALK := preload("res://empire/atlas/marche.svg")
const PAD_CENTERS := [Vector2(243, 156), Vector2(193, 184), Vector2(143, 212)]
static var _textures: Dictionary = {}
static var _chimneys: Dictionary = {}
var _ground: Texture2D
var _foreground: Texture2D
var _model: Texture2D
var _frame := Rect2()
var _pads: Array = []
var _smoke := Vector2.INF
var _workers := 0
var _active := false
var _reduced := false
var _elapsed := 0.0
var _pid := -1
var _built := false
var _hover := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)

func _ready() -> void:
	visibility_changed.connect(_refresh_motion)
	mouse_exited.connect(func() -> void: _highlight(""))
	var settings := get_node_or_null("/root/GameSettings")
	if settings:
		settings.changed.connect(func(key: String) -> void:
			if key == "reduced_motion":
				_set_motion(bool(settings.get_value(key))))
		_set_motion(bool(settings.get_value("reduced_motion")))

func _set_motion(reduced: bool) -> void:
	_reduced = reduced
	if OS.has_feature("web"):
		_reduced = _reduced or bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))
	_refresh_motion()

func _refresh_motion() -> void:
	set_process(is_visible_in_tree() and _active and not _reduced and (_workers > 0 or _smoke.is_finite()))
	queue_redraw()

func _process(delta: float) -> void:
	_elapsed = fmod(_elapsed + delta, 3600.0)
	queue_redraw()

func _texture(relative: String) -> Texture2D:
	var path := ROOT + relative + ".webp"
	if not _textures.has(path):
		if _textures.size() >= 12:
			_textures.erase(_textures.keys()[0])
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]

func _level_frame(level: int) -> Rect2:
	var n := clampi(level, 1, 10) - 1
	return Rect2(Vector2(n % 5, floori(n / 5.0)) * FRAME, FRAME)

func configure(info: Dictionary, selected: int, preview: String = "") -> void:
	if _pid != int(info.id):
		_elapsed = float(int(info.id) % 17)
	_pid = int(info.id)
	var biome := str(info.get("biome_key", "temperate"))
	_ground = _texture("terrain/" + biome + "-sol")
	_foreground = _texture("terrain/" + biome + "-premier_plan")
	_built = bool(info.built)
	var building: Dictionary = info.get("building", {})
	var kind := str(building.get("type", preview))
	var level := int(building.get("level", 1))
	var lines: Array = building.get("lines", [])
	var line: Dictionary = lines[selected] if selected >= 0 and selected < lines.size() else {}
	_workers = 0
	for person: Dictionary in line.get("staff", []):
		if not bool(person.suspended):
			_workers += 1
	_active = bool(line.get("running", false))
	var shelves: Array = info.get("sales_lines", [])
	if selected >= 0 and selected < shelves.size():
		var shelf: Dictionary = shelves[selected]
		_active = bool(shelf.get("busy", false)) and bool(shelf.get("speed_ok", false))
	_active = _built and _active and not bool(building.get("upgrading", false))
	_frame = _level_frame(level)
	_model = _texture("buildings/" + kind) if kind != "" else null
	var orders: Array = line.get("queue", [])
	if _built and not orders.is_empty():
		var crop := _texture("crops/" + kind + "-" + str(orders[0].product_id))
		if crop:
			_model = crop
			var ratio := float(line.order_ratio)
			if ratio < 0:
				ratio = float(line.ratio)
			var stage := clampi(floori(4 * ratio), 0, 3)
			_frame = Rect2(Vector2(stage, level - 1) * FRAME, FRAME)
	if _chimneys.is_empty():
		_chimneys = DataLoader.load_json(ROOT + "ancrages.json").cheminees
	var point: Array = _chimneys.get(kind, {}).get(str(level), [])
	_smoke = BUILDING.position + Vector2(point[0], point[1]) * BUILDING.size / Vector2(240, 180) if point.size() == 2 else Vector2.INF
	_pads.clear()
	for pad: Dictionary in info.get("hq_pads", []):
		_pads.append({"tex": _texture("buildings/" + str(pad.kind)), "frame": _level_frame(int(pad.level))} if pad.has("kind") else {})
	_refresh_motion()

func _scale_factor() -> float:
	return maxf(0.001, minf(size.x / BOARD.size.x, size.y / BOARD.size.y))

func _origin() -> Vector2:
	return (size - BOARD.size * _scale_factor()) * 0.5

func _spot(pos: Vector2) -> String:
	var p := (pos - _origin()) / _scale_factor()
	if _built:
		for i in _pads.size():
			if Rect2(PAD_CENTERS[i] - Vector2(40, 23), Vector2(80, 46)).has_point(p):
				return "hq:%d" % i
	if Rect2(235, 90 if _built else 176, 340, 210 if _built else 100).has_point(p):
		return "building" if _built else "zone"
	return ""

func _highlight(spot: String) -> void:
	if spot != _hover:
		_hover = spot
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if spot != "" else CURSOR_ARROW
		queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_highlight(_spot(event.position))
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var spot := _spot(event.position)
		if spot != "":
			spot_pressed.emit(spot)
			accept_event()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#e8e2ce"))
	draw_set_transform(_origin(), 0, Vector2.ONE * _scale_factor())
	if _ground:
		draw_texture_rect(_ground, BOARD, false)
	if _model:
		draw_texture_rect_region(_model, BUILDING, _frame)
	for i in _pads.size():
		var c: Vector2 = PAD_CENTERS[i]
		var pad: Dictionary = _pads[i]
		if pad.is_empty():
			var points := PackedVector2Array([c + Vector2(-32,0), c + Vector2(0,-14), c + Vector2(32,0), c + Vector2(0,14), c + Vector2(-32,0)])
			draw_colored_polygon(points.slice(0,4), Color("#d3c7a6bb"))
			draw_polyline(points, Color("#80744f"), 1.4, true)
			draw_line(c - Vector2(4,0), c + Vector2(4,0), UiTheme.NAVY, 1.8)
			draw_line(c - Vector2(0,4), c + Vector2(0,4), UiTheme.NAVY, 1.8)
		elif pad.tex:
			draw_texture_rect_region(pad.tex, Rect2(c - Vector2(60, 67), Vector2(120,90)), pad.frame)
	if _active:
		_draw_activity()
	if _foreground:
		draw_texture_rect(_foreground, BOARD, false)

func _draw_activity() -> void:
	var t := 0.0 if _reduced else _elapsed
	if _smoke.is_finite() and not _reduced:
		for i in 4:
			var phase := fmod(t * 0.58 + i / 4.0, 1.0)
			var pos := _smoke + Vector2(phase * 11 + sin(phase * TAU) * 2, -phase * 27)
			draw_circle(pos, 1.8 + phase * 4.3, Color(0.92, 0.91, 0.84, 0.45 * (1.0 - phase)), true, -1, true)
	for i in range(mini(2, _workers) - 1, -1, -1):
		var phase := fmod(t * 0.11 + 0.23 * i, 1.0)
		var walk := clampf((1.0 - absf(phase * 2.0 - 1.0) - 0.1) / 0.78, 0.0, 1.0)
		var pos := Vector2(262, 292).lerp(Vector2(352, 248), walk) + Vector2(i * 5, -i * 4)
		var frame := int(t * 6) % 4 if walk > 0 and walk < 1 else 0
		draw_texture_rect_region(WALK, Rect2(pos - Vector2(12,21), Vector2(24,24)), Rect2(frame * 32, 0, 32, 32))
