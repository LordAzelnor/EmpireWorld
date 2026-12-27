class_name GlobeView
extends Control
## Le monde en globe (maquette EW-068) : toucher un continent zoome dessus, puis `continent_chosen` est émis.
## La vue ne connaît ni les règles ni les propriétaires : les compteurs affichés viennent de main.gd.
## Toutes les mesures sont celles de la maquette, dans son cadre de 1920×1080 centré sur l'écran.

signal continent_chosen(title: String)

const MATERIAL_SHADER := preload("res://empire/features/world_map/globe/globe.gdshader")
const MASK := preload("res://empire/features/world_map/globe/cont.png")
const TEXTURES := {
	"geo_map": preload("res://empire/features/world_map/globe/geo.webp"),
	"base_map": preload("res://empire/features/world_map/globe/base.webp"),
	"veg_map": preload("res://empire/features/world_map/globe/veg.webp"),
	"misc_map": preload("res://empire/features/world_map/globe/misc.webp"),
	"continent_map": MASK,
}
const HALF_HEIGHT := 540.0
const FOCAL := 2.4
const DISTANCE := 3.35
const NEAREST := 3.1
const FARTHEST := 4.2
const FLY_DISTANCE := 1.55      # au plus près du continent touché, avant le fondu
const RETURN_DISTANCE := 1.7    # au retour d'un continent, avant le recul
const FLY_SECONDS := 0.8
const LEAVE_SECONDS := 0.62     # le fondu commence avant la fin du vol
const SOUTH := -55.0
const NORTH := 62.0
const IDLE_DEGREES := 0.02      # par image à 60 images/s
const DRAG_THRESHOLD := 8.0
const MOVING_SCALE := 0.6       # définition pendant un mouvement, pleine 180 ms après l'arrêt
const SETTLE_SECONDS := 0.18
const SLOW_FRAME := 0.045
const FIRST_CONTINENT := "Europe"
const NUDGE := {"Europe": Vector2(0, -26), "Afrique": Vector2(0, 18)}

## Étiquette d'un continent : nom, puis parcelles libres et possédées.
class ContinentLabel extends Button:
	var title := ""
	var detail := ""
	var unit := 1.0
	var lit := false

	func _init() -> void:
		focus_mode = Control.FOCUS_ALL
		add_theme_stylebox_override("focus", _face(Color(0, 0, 0, 0), Color("#ffd687"), 3, 4.0))

	func _face(fill: Color, border: Color, width: float, grow := 0.0) -> StyleBoxFlat:
		var face := StyleBoxFlat.new()
		face.bg_color = fill
		face.border_color = border
		face.set_border_width_all(roundi(width * unit))
		face.set_corner_radius_all(roundi((12.0 + grow) * unit))
		face.set_expand_margin_all(grow * unit)
		return face

	func write(name_text: String, detail_text: String, scale_unit: float) -> void:
		if title == name_text and detail == detail_text and unit == scale_unit:
			return
		title = name_text
		detail = detail_text
		unit = scale_unit
		accessibility_name = "%s, %s" % [title, detail]
		var wide := maxf(_width(UiTheme.bold_font(), title, 22), _width(ScreenModal.POPPINS_MEDIUM, detail, 15))
		size = Vector2(wide + 40.0 * unit, 66.6 * unit)
		light(lit, true)

	func _width(font: Font, text_line: String, px: float) -> float:
		return font.get_string_size(text_line, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(px * unit)).x

	func light(on: bool, force := false) -> void:
		if lit == on and not force:
			return
		lit = on
		var gold := Color("#dcc18c")
		var face := _face(gold if lit else Color(20 / 255.0, 31 / 255.0, 48 / 255.0, 0.9), gold, 2)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			add_theme_stylebox_override(state, face)
		queue_redraw()

	func _draw() -> void:
		# Lignes de base de la maquette : 22 px et 15 px, interligne 1,2, marges 8 et 9.
		_line(UiTheme.bold_font(), title, 22, 30.9, Color("#1e2937") if lit else Color("#e9f1ff"))
		_line(ScreenModal.POPPINS_MEDIUM, detail, 15, 52.0, Color("#27354a") if lit else Color("#b9c6da"))

	func _line(font: Font, text_line: String, px: float, baseline: float, color: Color) -> void:
		draw_string(font, Vector2(0, baseline * unit), text_line, HORIZONTAL_ALIGNMENT_CENTER, size.x, roundi(px * unit), color)


var names: Array = []
var covered := false                       # une fenêtre recouvre le globe : la rotation attend
var keys_allowed: Callable = Callable()    # → vrai quand aucune fenêtre n'a la main
var _centers: Array[Vector2] = []          # longitude, latitude de chaque continent
var _labels: Array[ContinentLabel] = []
var _hint := PanelContainer.new()
var _hint_label: Label
var _label_top := 0.0
var _mask: Image
var _canvas := SubViewport.new()
var _world := ColorRect.new()
var _material := ShaderMaterial.new()
var _picture := TextureRect.new()
var _lon := 12.0
var _lat := 20.0
var _distance := DISTANCE
var _highlight := -1
var _idle := false
var _busy := false
var _pressed := false
var _dragging := false
var _press := Vector2.ZERO
var _velocity := Vector2.ZERO              # degrés par image à 60 images/s
var _touches := {}
var _pinch := 0.0
var _fly := {}
var _drawn := []
var _still := 0.0
var _sharp := false
var _slow := false
var _slow_frames := 0
@onready var _settings := get_node("/root/GameSettings")
var _system_still := OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))


func _init() -> void:
	name = "Globe"
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_DRAG
	clip_contents = true
	_material.shader = MATERIAL_SHADER
	for key: String in TEXTURES:
		_material.set_shader_parameter(key, TEXTURES[key])
	_material.set_shader_parameter("focal", FOCAL)
	_canvas.disable_3d = true
	_canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_canvas)
	_world.material = _material
	_canvas.add_child(_world)
	_picture.texture = _canvas.get_texture()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.texture_filter = TEXTURE_FILTER_LINEAR
	_picture.mouse_filter = MOUSE_FILTER_IGNORE
	_picture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_picture)
	_build_hint()
	_mask = MASK.get_image()


func _build_hint() -> void:
	_hint.name = "GlobeHint"
	_hint.mouse_filter = MOUSE_FILTER_IGNORE
	_hint_label = UiTheme.label("Touche un continent pour y aller", 20, Color("#e9f1ff"))
	_hint_label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_child(_hint_label)
	add_child(_hint)


func set_world(world: Dictionary) -> void:
	var sums := {}
	for plot: Dictionary in world.parcels:
		var title := str(plot.get("continent", ""))
		if not title.is_empty():
			var at := direction(plot.get("display_x", plot.x), -float(plot.get("display_y", plot.y)))
			sums[title] = sums.get(title, Vector3.ZERO) + at
	names = sums.keys()
	names.sort()   # l'ordre du masque des continents
	_centers.clear()
	for label in _labels:
		label.queue_free()
	_labels.clear()
	for i in names.size():
		var sum: Vector3 = sums[names[i]]
		_centers.append(Vector2(rad_to_deg(atan2(sum.x, sum.z)), rad_to_deg(asin(sum.y / sum.length()))))
		var label := ContinentLabel.new()
		label.name = "Continent%d" % i
		label.pressed.connect(open.bind(i))
		label.mouse_entered.connect(_light.bind(i))
		label.mouse_exited.connect(_light.bind(-1))
		add_child(label)
		_labels.append(label)
	set_counts({}, {})
	restart()


## Parcelles libres et possédées par continent : {nom: nombre}.
func set_counts(free: Dictionary, mine: Dictionary) -> void:
	var unit := UiTheme.fs(22, 14) / 22.0
	for i in _labels.size():
		var text := "%s libres" % Money.grouped(int(free.get(names[i], 0)))
		if int(mine.get(names[i], 0)) > 0:
			text += " · %d à toi" % int(mine[names[i]])
		_labels[i].write(names[i], text, unit)
	_drawn = []


## Vue d'arrivée dans le monde : face à l'Europe, en rotation lente.
func restart() -> void:
	var first := maxi(names.find(FIRST_CONTINENT), 0)
	_lon = (_centers[first].x if first < _centers.size() else 20.0) - 8.0
	_lat = 18.0
	_distance = DISTANCE
	_fly = {}
	_velocity = Vector2.ZERO
	_idle = not _reduced_motion()
	_leave()


## Retour depuis un continent : la vue recule au-dessus de lui.
func return_from(title: String) -> void:
	_leave()
	var i := names.find(title)
	if i < 0:
		return
	_lon = _centers[i].x
	_lat = clampf(_centers[i].y, SOUTH, NORTH)
	_distance = RETURN_DISTANCE
	_fly_to(_centers[i], DISTANCE)


func _leave() -> void:
	_busy = false
	_highlight = -1
	_drawn = []


func open(i: int) -> void:
	if _busy or i < 0 or i >= names.size():
		return
	_busy = true
	_light(i)
	_fly_to(_centers[i], FLY_DISTANCE)
	await get_tree().create_timer(0.01 if _reduced_motion() else LEAVE_SECONDS).timeout
	if _busy and is_visible_in_tree():
		continent_chosen.emit(names[i])
	else:
		_busy = false


func _fly_to(target: Vector2, distance: float) -> void:
	_idle = false
	_velocity = Vector2.ZERO
	_fly = {"lon": _lon, "lat": _lat, "distance": _distance, "turn": wrapf(target.x - _lon, -180.0, 180.0),
		"to_lat": clampf(target.y, SOUTH, NORTH), "to_distance": distance, "time": 0.0,
		"length": 0.001 if _reduced_motion() else FLY_SECONDS}


static func direction(lon: float, lat: float) -> Vector3:
	var a := deg_to_rad(lon)
	var b := deg_to_rad(lat)
	return Vector3(cos(b) * sin(a), sin(b), cos(b) * cos(a))


## Écran → [longitude, latitude], ou INF hors du globe.
func to_world(at: Vector2) -> Vector2:
	var p := (at - size * 0.5) / HALF_HEIGHT
	var ray := Vector3(p.x, -p.y, -FOCAL).normalized()
	var b := _distance * ray.z
	var h := b * b - (_distance * _distance - 1.0)
	if h < 0.0:
		return Vector2.INF
	var q := Vector3(0, 0, _distance) + (-b - sqrt(h)) * ray
	var lat := deg_to_rad(_lat)
	var lon := deg_to_rad(_lon)
	var z := -q.y * sin(lat) + q.z * cos(lat)
	var y := q.y * cos(lat) + q.z * sin(lat)
	return Vector2(rad_to_deg(atan2(q.x * cos(lon) + z * sin(lon), -q.x * sin(lon) + z * cos(lon))), rad_to_deg(asin(clampf(y, -1.0, 1.0))))


## [longitude, latitude] → écran ; z vaut 1 face à nous, 0 au bord visible, moins au-delà.
func to_screen(place: Vector2) -> Vector3:
	var c := direction(place.x, place.y)
	var lat := deg_to_rad(_lat)
	var lon := deg_to_rad(_lon)
	var x := c.x * cos(lon) - c.z * sin(lon)
	var z1 := c.x * sin(lon) + c.z * cos(lon)
	var y := c.y * cos(lat) - z1 * sin(lat)
	var z := c.y * sin(lat) + z1 * cos(lat)
	var k := FOCAL * HALF_HEIGHT / (_distance - z)
	var limb := 1.0 / _distance
	return Vector3(size.x * 0.5 + x * k, size.y * 0.5 - y * k, (z - limb) / (1.0 - limb))


## Rang du continent sous ce point de l'écran, ou -1.
func continent_at(at: Vector2) -> int:
	var place := to_world(at)
	if place == Vector2.INF:
		return -1
	var x := posmod(floori((place.x + 180.0) / 360.0 * _mask.get_width()), _mask.get_width())
	var y := clampi(floori((90.0 - place.y) / 180.0 * _mask.get_height()), 0, _mask.get_height() - 1)
	return roundi(_mask.get_pixel(x, y).r8 / 40.0) - 1


func _light(i: int) -> void:
	_highlight = i


func _reduced_motion() -> bool:
	return _system_still or bool(_settings.get_value("reduced_motion"))


func zoom_by(factor: float) -> void:
	if _fly.is_empty():
		_distance = clampf(_distance * factor, NEAREST, FARTHEST)


func _degrees_per_unit() -> float:
	return rad_to_deg((_distance - 1.0) / (FOCAL * HALF_HEIGHT))


func _turn(degrees: Vector2) -> void:
	_lon = wrapf(_lon - degrees.x, -180.0, 180.0)
	_lat = clampf(_lat + degrees.y, SOUTH, NORTH)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _labels.is_empty():
		return
	_advance(delta)
	_render(delta)
	_place_labels()


func _advance(delta: float) -> void:
	var frames := delta * 60.0
	if not _fly.is_empty():
		_fly.time += delta
		var e := minf(_fly.time / _fly.length, 1.0)
		var s := 4.0 * e * e * e if e < 0.5 else 1.0 - pow(2.0 - 2.0 * e, 3.0) / 2.0
		_lon = wrapf(_fly.lon + _fly.turn * s, -180.0, 180.0)
		_lat = lerpf(_fly.lat, _fly.to_lat, s)
		_distance = lerpf(_fly.distance, _fly.to_distance, s)
		if e >= 1.0:
			_fly = {}
	elif _velocity != Vector2.ZERO:
		# Somme des pas de la maquette (×0,93 par image à 60 images/s), quelle que soit la cadence.
		var kept := pow(0.93, frames)
		_turn(_velocity * (1.0 - kept) / (1.0 - 0.93))
		_velocity *= kept
		if absf(_velocity.x) + absf(_velocity.y) < 0.003:
			_velocity = Vector2.ZERO
	elif _turning() and not covered:
		_lon = wrapf(_lon + IDLE_DEGREES * frames, -180.0, 180.0)


func _turning() -> bool:
	return _idle and not _pressed and _highlight < 0 and _fly.is_empty()


## Une image du globe n'est calculée que s'il a bougé : au repos, il ne coûte rien.
func _render(delta: float) -> void:
	var pixels := _pixels_per_unit()
	var state := [_lon, _lat, _distance, _highlight, size, pixels]
	if state != _drawn:
		_drawn = state
		_still = 0.0
		_sharp = false
		if _turning():
			_slow_frames = _slow_frames + 1 if delta > SLOW_FRAME else 0
			_slow = _slow or _slow_frames >= 8
		_draw_world(pixels * (MOVING_SCALE if _slow or not _turning() else 1.0))
		return
	_still += delta
	if not _sharp and _still > SETTLE_SECONDS:
		_sharp = true
		_draw_world(pixels)


## Pixels rendus par unité de conception, avec les plafonds de la maquette (densité 2, ×1,35).
func _pixels_per_unit() -> float:
	var density := UiTheme.pixel_ratio()
	return minf(get_window().get_final_transform().get_scale().x * minf(density, 2.0) / density, 1.35)


func _draw_world(pixels: float) -> void:
	var target := Vector2i((size * pixels).round()).maxi(2)
	if _canvas.size != target:
		_canvas.size = target
	_world.size = target
	_material.set_shader_parameter("resolution", Vector2(target))
	_material.set_shader_parameter("half_height", HALF_HEIGHT * target.y / size.y)
	_material.set_shader_parameter("distance_to_center", _distance)
	_material.set_shader_parameter("longitude", deg_to_rad(_lon))
	_material.set_shader_parameter("latitude", deg_to_rad(_lat))
	_material.set_shader_parameter("clouds", clampf(_distance - 2.1, 0.0, 1.0))
	_material.set_shader_parameter("highlight", float(_highlight + 1))
	_canvas.render_target_update_mode = SubViewport.UPDATE_ONCE


func _place_labels() -> void:
	for i in _labels.size():
		var label := _labels[i]
		var at := to_screen(_centers[i])
		label.visible = at.z >= 0.2 and _fly.is_empty()
		label.position = Vector2(at.x, at.y) + NUDGE.get(names[i], Vector2.ZERO) - label.size * 0.5
		if UiTheme.compact_mode():   # téléphone : ni sous le filtre, ni sous le message
			label.position.y = clampf(label.position.y, _label_top, maxf(_label_top, _hint.position.y - label.size.y - UiTheme.sp(4)))
		label.light(i == _highlight)


## `top` : bas du bouton de filtre ; `bottom` : haut de la barre du bas, au-dessus de laquelle se place le message.
func fit_between(top: float, bottom: float) -> void:
	_label_top = top + UiTheme.sp(4)
	var unit := UiTheme.fs(20, 13) / 20.0
	if _hint.size.y != roundf(54.0 * unit):
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#1e2937")
		face.border_color = Color("#3b4a5c")
		face.set_border_width_all(1)
		face.set_corner_radius_all(roundi(10 * unit))
		face.shadow_color = Color(0, 0, 0, 0.18)
		face.shadow_size = roundi(18 * unit)
		face.shadow_offset = Vector2(0, 12 * unit)
		_hint.add_theme_stylebox_override("panel", face)
		_hint_label.add_theme_font_size_override("font_size", roundi(20 * unit))
		_hint.size = Vector2(520, 54) * unit
	_hint.position = Vector2((size.x - _hint.size.x) * 0.5, bottom - 20.0 - _hint.size.y).round()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch(event)
	elif _touches.size() >= 2:
		return
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_press_at(event.position) if event.pressed else _release_at(event.position)
			# Un cran de molette vaut 100 dans la maquette, soit un facteur exp(0,06).
			MOUSE_BUTTON_WHEEL_UP when event.pressed:
				zoom_by(exp(-0.06 * maxf(event.factor, 1.0)))
			MOUSE_BUTTON_WHEEL_DOWN when event.pressed:
				zoom_by(exp(0.06 * maxf(event.factor, 1.0)))
	elif event is InputEventMouseMotion:
		_move_to(event)
	elif event is InputEventMagnifyGesture:
		zoom_by(1.0 / maxf(event.factor, 0.01))


func _press_at(at: Vector2) -> void:
	_idle = false
	_fly = {}
	_velocity = Vector2.ZERO
	_pressed = true
	_dragging = false
	_press = at


func _move_to(event: InputEventMouseMotion) -> void:
	if _pressed:
		if not _dragging and event.position.distance_to(_press) > maxf(DRAG_THRESHOLD, UiTheme.sp(6)):
			_dragging = true
		if _dragging:
			_velocity = event.relative * _degrees_per_unit()
			_turn(_velocity)
	elif event.device != InputEvent.DEVICE_ID_EMULATION and not _busy:
		_light(continent_at(event.position))
		mouse_default_cursor_shape = CURSOR_DRAG if _highlight < 0 else CURSOR_POINTING_HAND


func _release_at(at: Vector2) -> void:
	var tapped := _pressed and not _dragging
	_pressed = false
	_dragging = false
	if tapped:
		open(continent_at(at))


func _touch(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif _touches.has(event.index):
		_touches[event.index] = event.position
	if _touches.size() < 2:
		_pinch = 0.0
		return
	_pressed = false
	_idle = false
	var fingers: Array = _touches.values()
	var span: float = fingers[0].distance_to(fingers[1])
	if _pinch > 1.0 and span > 1.0:
		zoom_by(_pinch / span)
	_pinch = span


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or not is_visible_in_tree() or keys_allowed.is_valid() and not keys_allowed.call():
		return
	var key := event as InputEventKey
	var step := Vector2.ZERO
	match key.keycode:
		KEY_LEFT: step.x = 1
		KEY_RIGHT: step.x = -1
		KEY_UP: step.y = 1
		KEY_DOWN: step.y = -1
	if step != Vector2.ZERO:
		_turn(step * _degrees_per_unit() * 60.0)
	elif key.unicode == 43 or key.keycode == KEY_KP_ADD:
		zoom_by(0.92)
	elif key.unicode == 45 or key.keycode == KEY_KP_SUBTRACT:
		zoom_by(1.08)
	else:
		return
	_idle = false
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT_SELF and not _pressed and not _busy:
		_highlight = -1
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_pressed = false
		_dragging = false
		_touches.clear()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touches.clear()
