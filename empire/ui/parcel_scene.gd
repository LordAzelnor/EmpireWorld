class_name ParcelScene
extends Control
## Vue isométrique en lecture seule. La simulation et l'horloge de production restent dans l'autorité.
signal spot_pressed(id: String)
signal site_selected(slot: int)

const ROOT := "res://empire/atlas/"
const BOARD := Rect2(0, 0, 800, 440)
const BUILDING := Rect2(169, 12, 462, 346.5)
const FRAME := Vector2(384, 288)
const WALK := preload("res://empire/atlas/marche.svg")
const PAD_CENTERS := [Vector2(243, 156), Vector2(193, 184), Vector2(143, 212)]
const ACTIVITY_CENTERS := [Vector2(386, 180), Vector2(525, 240), Vector2(348, 286)]
const LANDSCAPE_CENTERS := [Vector2(400, 216), Vector2(539, 250), Vector2(420, 305)]
const SITE_SCALE := 0.53
const MODEL_ANCHOR := Vector2(400, 227)
var _sites: Array = []
var _inspected_slot := -1
var _open_button := Button.new()
var _outline := Sprite2D.new()
var _bubble_face := Label.new()
var _pin := StyleBoxFlat.new()
var _zoom := 1.0
var _pan := Vector2.ZERO
var _contacts := {}
var _press_origin := Vector2.ZERO
var _dragging := false
var _moving := false
static var _textures: Dictionary = {}
static var _chimneys: Dictionary = {}
var _ground: Texture2D
var _foreground: Texture2D
var _model: Texture2D
var _frame := Rect2()
var _pads: Array = []
var _layers: Array = []
var _smoke := Vector2.INF
var _workers := 0
var _active := false
var _reduced := false
var _elapsed := 0.0
var _pid := -1
var _built := false
var _hover := ""
var mobile_landscape := false:
	set(value):
		mobile_landscape = value
		_bubble_face.visible = value
		_open_button.flat = value
		_open_button.text = "" if value else "Ouvrir"
		_open_button.custom_minimum_size = Vector2(UiTheme.sp(70) if value else 0, UiTheme.tap())

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)
	var outline_material := ShaderMaterial.new()
	outline_material.shader = preload("res://empire/ui/parcel_outline.gdshader")
	_outline.material = outline_material
	_outline.region_enabled = true
	_outline.hide()
	add_child(_outline)
	_pin.bg_color = Color("#405242df")
	_pin.border_color = Color("#d5d6b7")
	_pin.set_border_width_all(1)
	_pin.set_corner_radius_all(5)
	_open_button.text = "Ouvrir"
	_open_button.accessibility_name = "Ouvrir le bâtiment sélectionné"
	UiTheme.atlas_button(_open_button, "primary", UiTheme.tap(), UiTheme.fs(20, 12))
	# Le même gestionnaire de relâchement distingue un toucher d'un glissé sur la bulle.
	_open_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_open_button.pressed.connect(_open_selected)
	add_child(_open_button)
	_bubble_face.text = "Ouvrir"
	_bubble_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble_face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble_face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bubble_face.add_theme_font_override("font", UiTheme.bold_font())
	_bubble_face.add_theme_font_size_override("font_size", UiTheme.sp(13))
	_bubble_face.add_theme_color_override("font_color", Color("#253343"))
	var gold := UiTheme.a_box(Color("#ffe0a2"), Color("#ffe6af"), 0, 4, UiTheme.sp(9))
	_bubble_face.add_theme_stylebox_override("normal", gold)
	_open_button.add_child(_bubble_face)
	_bubble_face.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, UiTheme.sp(3))
	_bubble_face.offset_top = UiTheme.sp(7)
	_bubble_face.offset_bottom = -UiTheme.sp(7)
	var pointer := Polygon2D.new()
	var k := UiTheme.design_k()
	pointer.polygon = PackedVector2Array([Vector2(23, 28)*k, Vector2(33, 28)*k, Vector2(28, 35)*k])
	pointer.color = gold.bg_color
	_bubble_face.add_child(pointer)
	_bubble_face.hide()
	_open_button.hide()
	resized.connect(_view_changed)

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
	set_process(is_visible_in_tree() and _moving and not _reduced)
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

static func level_frame(level: int) -> Rect2:
	var n := clampi(level, 1, 10) - 1
	return Rect2(Vector2(n % 5, floori(n / 5.0)) * FRAME, FRAME)

func configure(info: Dictionary, selected: int, preview: String = "") -> void:
	if _pid != int(info.id):
		_elapsed = float(int(info.id) % 17)
		_inspected_slot = -1
		_zoom = 1.0
		_pan = Vector2.ZERO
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
	_active = bool(line.get("running", false)) and _workers > 0
	var shelves: Array = info.get("sales_lines", [])
	if selected >= 0 and selected < shelves.size():
		var shelf: Dictionary = shelves[selected]
		_active = bool(shelf.get("busy", false)) and bool(shelf.get("speed_ok", false))
	_active = _built and _active and not bool(building.get("upgrading", false))
	var orders: Array = line.get("queue", [])
	var crop := str(orders[0].product_id) if _built and not orders.is_empty() else ""
	var ratio := float(line.get("order_ratio", -1.0))
	if ratio < 0:
		ratio = float(line.get("ratio", 0.0))
	var selected_art := _activity_art(kind, level, _active, _workers, crop, ratio)
	_model = selected_art.tex
	_frame = selected_art.frame
	_smoke = selected_art.smoke
	var displayed_slot := int(info.get("activity_slot", 0))
	_sites.clear()
	_moving = _active and (_workers > 0 or _smoke.is_finite())
	if info.get("owned", false):
		for site: Dictionary in info.get("sites", []):
			var art := selected_art if _sites.size() == displayed_slot else _activity_art(
				str(site.get("type", "")), int(site.get("level", 1)), bool(site.get("active", false)),
				int(site.get("workers", 0)), str(site.get("crop", "")), float(site.get("ratio", 0.0)))
			art["open"] = site.open
			art["occupied"] = site.has("id")
			art["name"] = site.get("name", "")
			_sites.append(art)
			_moving = _moving or (art.active and (art.workers > 0 or art.smoke.is_finite()))
	_pads.clear()
	for pad: Dictionary in info.get("hq_pads", []):
		_pads.append({"tex": _texture("buildings/" + str(pad.kind)), "frame": level_frame(int(pad.level))} if pad.has("kind") else {})
	_layers = ParcelDecor.pieces(info, biome)
	if _sites.is_empty() and _model:
		_layers.append({"model": true, "y": MODEL_ANCHOR.y})
	for i in _sites.size():
		_layers.append({"site": i, "y": site_center(i).y})
	for i in _pads.size():
		_layers.append({"pad": i, "y": PAD_CENTERS[i].y})
	_layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.y < b.y)
	_view_changed()
	_refresh_motion()

func _activity_art(kind: String, level: int, active: bool, workers: int, crop: String, ratio: float) -> Dictionary:
	var tex := _texture("buildings/" + kind) if kind != "" else null
	var frame := level_frame(level)
	if crop != "":
		var field := _texture("crops/" + kind + "-" + crop)
		if field:
			tex = field
			frame = Rect2(Vector2(clampi(floori(4 * ratio), 0, 3), level - 1) * FRAME, FRAME)
	if _chimneys.is_empty():
		_chimneys = DataLoader.load_json(ROOT + "ancrages.json").cheminees
	var point: Array = _chimneys.get(kind, {}).get(str(level), [])
	var smoke := BUILDING.position + Vector2(point[0], point[1]) * BUILDING.size / Vector2(240, 180) if point.size() == 2 else Vector2.INF
	return {"tex": tex, "frame": frame, "smoke": smoke, "active": active, "workers": workers}


func _scale_factor() -> float:
	if mobile_landscape:
		return maxf(0.001, minf(size.x * 0.72 / BOARD.size.x, size.y / 414.0)) * _zoom
	return maxf(0.001, minf(size.x / BOARD.size.x, size.y / BOARD.size.y)) * _zoom


func _origin() -> Vector2:
	var center := Vector2(0.537, 0.47) if mobile_landscape else Vector2(0.5, 0.5)
	return size * center - BOARD.size * _scale_factor() * 0.5 + _pan


func site_center(slot: int) -> Vector2:
	return LANDSCAPE_CENTERS[slot] if mobile_landscape else ACTIVITY_CENTERS[slot]

func _spot(pos: Vector2) -> String:
	var p := (pos - _origin()) / _scale_factor()
	if not _pads.is_empty():
		for i in _pads.size():
			if Rect2(PAD_CENTERS[i] - Vector2(40, 23), Vector2(80, 46)).has_point(p):
				return "hq:%d" % i
	if not _sites.is_empty():
		for i in range(_sites.size() - 1, -1, -1):
			var center := site_center(i)
			var factor := _site_scale() / SITE_SCALE if _sites[i].tex != null else 1.0
			var above := 91 if _sites[i].tex != null else 26
			if Rect2(center - Vector2(63, above) * factor, Vector2(126, above + 26) * factor).has_point(p):
				return "activity:%d" % i
		if mobile_landscape:
			# Les formes exactes restent prioritaires quand les cibles de 44 px se recouvrent.
			var radius := UiTheme.tap() / (2 * _scale_factor())
			var nearest := ""
			var distance := INF
			for i in _sites.size():
				var delta := p - site_center(i)
				if maxf(absf(delta.x), absf(delta.y)) <= radius and delta.length_squared() < distance:
					nearest = "activity:%d" % i
					distance = delta.length_squared()
			return nearest
		return ""
	if Rect2(235, 90 if _built else 176, 340, 210 if _built else 100).has_point(p):
		return "building" if _built else "zone"
	return ""

func _highlight(spot: String) -> void:
	if spot != _hover:
		_hover = spot
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if spot != "" else CURSOR_ARROW
		queue_redraw()

func select_site(slot: int) -> void:
	_inspected_slot = slot
	_view_changed()
	if slot >= 0:
		site_selected.emit(slot)


func _open_selected() -> void:
	if _open_button.visible:
		spot_pressed.emit("activity:%d" % _inspected_slot)


func _view_changed() -> void:
	var extent := BOARD.size * _scale_factor()
	var limit := (extent - size).max(Vector2.ZERO) * 0.5 + size * 0.22
	_pan = _pan.clamp(-limit, limit)
	_open_button.visible = _inspected_slot >= 0 and _inspected_slot < _sites.size() and _sites[_inspected_slot].occupied
	_outline.visible = mobile_landscape and _open_button.visible and _sites[_inspected_slot].tex != null
	if _open_button.visible:
		_open_button.accessibility_name = "Ouvrir · " + str(_sites[_inspected_slot].name)
		_open_button.reset_size()
		var anchor := _origin() + site_center(_inspected_slot) * _scale_factor()
		var offset := Vector2(32 * _scale_factor(), -_open_button.size.y - 20 * _scale_factor())
		if mobile_landscape:
			offset = Vector2(-_open_button.size.x * 0.21, -_open_button.size.y - 52 * _scale_factor())
		if _outline.visible:
			var site: Dictionary = _sites[_inspected_slot]
			var scale_art := _scale_factor() * _site_scale()
			_outline.texture = site.tex
			_outline.region_rect = site.frame
			_outline.scale = BUILDING.size / FRAME * scale_art
			_outline.position = anchor + (BUILDING.get_center() - MODEL_ANCHOR) * scale_art
		_open_button.position = (anchor + offset).clamp(Vector2.ZERO, (size - _open_button.size).max(Vector2.ZERO))
	queue_redraw()


func _tap_at(point: Vector2) -> void:
	if _open_button.visible and _open_button.get_rect().has_point(point):
		_open_selected()
		return
	var spot := _spot(point)
	if spot.begins_with("activity:"):
		var slot := int(spot.get_slice(":", 1))
		if _sites[slot].occupied:
			select_site(slot)
			return
	if spot == "" or not mobile_landscape:
		select_site(-1)
	if not spot.is_empty():
		spot_pressed.emit(spot)


func _zoom_at(from: Vector2, to: Vector2, ratio: float) -> void:
	var world := (from - _origin()) / _scale_factor()
	_zoom = clampf(_zoom * ratio, 1.0, 4.0)
	_pan += to - (_origin() + world * _scale_factor())
	_view_changed()


func _contact(id: int, point: Vector2, down: bool, cancelled: bool) -> void:
	if down:
		if _contacts.is_empty():
			_press_origin = point
			_dragging = false
		else:
			_dragging = true
		_contacts[id] = point
	elif _contacts.has(id):
		_contacts.erase(id)
		if _contacts.is_empty() and not _dragging and not cancelled and point.distance_to(_press_origin) <= UiTheme.sp(6):
			_tap_at(point)


func _move_contact(id: int, point: Vector2) -> void:
	if not _contacts.has(id):
		return
	var previous: Vector2 = _contacts[id]
	_contacts[id] = point
	if _contacts.size() == 2:
		var ids := _contacts.keys()
		var other: Vector2 = _contacts[ids[1] if ids[0] == id else ids[0]]
		_zoom_at((previous + other) / 2, (point + other) / 2, point.distance_to(other) / maxf(1, previous.distance_to(other)))
	elif _contacts.size() == 1:
		_dragging = _dragging or point.distance_to(_press_origin) > UiTheme.sp(6)
		if _dragging:
			_pan += point - previous
			_view_changed()


func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_contact(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_move_contact(event.index, event.position)
	elif event is InputEventMouseMotion:
		_move_contact(-1, event.position)
		_highlight(_spot(event.position))
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_contact(-1, event.position, event.pressed, event.canceled)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_at(event.position, event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
		else:
			return
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.position, event.factor)
	else:
		return
	accept_event()

func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	if not mobile_landscape:
		draw_rect(bounds, Color("#e8e2ce"))
	draw_set_transform(_origin(), 0, Vector2.ONE * _scale_factor())
	if _ground:
		draw_texture_rect(_ground, BOARD, false)
	if _foreground:
		draw_texture_rect(_foreground, BOARD, false)
	for layer: Dictionary in _layers:
		draw_set_transform(_origin(), 0, Vector2.ONE * _scale_factor())
		if layer.has("decor"):
			draw_texture_rect(layer.tex, layer.rect, false)
		elif layer.has("site"):
			_draw_site(int(layer.site))
		elif layer.has("pad"):
			_draw_pad(int(layer.pad))
		else:
			draw_texture_rect_region(_model, BUILDING, _frame)


func _draw_pad(i: int) -> void:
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

func _draw_site(slot: int) -> void:
	var site: Dictionary = _sites[slot]
	var c := site_center(slot)
	var k := _scale_factor()
	draw_set_transform(_origin(), 0, Vector2.ONE * k)
	var points := PackedVector2Array([c + Vector2(-72, 0), c - Vector2(0, 34), c + Vector2(72, 0), c + Vector2(0, 34), c + Vector2(-72, 0)])
	var selected := slot == _inspected_slot
	draw_colored_polygon(points.slice(0, 4), Color("#e6dabb99") if site.open else Color("#81786170"))
	draw_polyline(points, UiTheme.GOLD if selected else Color("#82764f"), 3 if selected else 1.4, true)
	if site.tex == null:
		if mobile_landscape:
			var pin_size := Vector2(23, 21) * UiTheme.design_k() / k
			draw_style_box(_pin, Rect2(c - pin_size * 0.5, pin_size))
			var icon_size := Vector2.ONE * UiTheme.sp(13) / k
			draw_texture_rect(UiIcon.atlas_texture(UiIcon.Kind.PLUS if site.open else UiIcon.Kind.LOCK), Rect2(c - icon_size / 2, icon_size), false)
			return
		var mark := "+" if site.open else "Verrouillé"
		draw_string(ThemeDB.fallback_font, c + Vector2(-55, 6), mark, HORIZONTAL_ALIGNMENT_CENTER, 110, 18, UiTheme.NAVY)
		return
	draw_set_transform(_origin() + (c - MODEL_ANCHOR * _site_scale()) * k, 0, Vector2.ONE * k * _site_scale())
	draw_texture_rect_region(site.tex, BUILDING, site.frame, Color(1.12, 1.10, 0.88) if selected else Color.WHITE)
	if site.active:
		_draw_activity(site.smoke, site.workers)


func _site_scale() -> float:
	return 0.86 if mobile_landscape else SITE_SCALE


func _draw_activity(smoke: Vector2, workers: int) -> void:
	var t := 0.0 if _reduced else _elapsed
	if smoke.is_finite() and not _reduced:
		for i in 4:
			var phase := fmod(t * 0.58 + i / 4.0, 1.0)
			var pos := smoke + Vector2(phase * 11 + sin(phase * TAU) * 2, -phase * 27)
			draw_circle(pos, 1.8 + phase * 4.3, Color(0.92, 0.91, 0.84, 0.45 * (1.0 - phase)), true, -1, true)
	for i in range(mini(2, workers) - 1, -1, -1):
		var phase := fmod(t * 0.11 + 0.23 * i, 1.0)
		var walk := clampf((1.0 - absf(phase * 2.0 - 1.0) - 0.1) / 0.78, 0.0, 1.0)
		var pos := Vector2(262, 292).lerp(Vector2(352, 248), walk) + Vector2(i * 5, -i * 4)
		var frame := int(t * 6) % 4 if walk > 0 and walk < 1 else 0
		draw_texture_rect_region(WALK, Rect2(pos - Vector2(12,21), Vector2(24,24)), Rect2(frame * 32, 0, 32, 32))
