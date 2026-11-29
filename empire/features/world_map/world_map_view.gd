class_name WorldMapView
extends Control
## Carte du monde réel (continents colorés par biome). Dézoomé : une bulle par région avec le
## nombre de parcelles disponibles. Zoomer sur une région ou toucher sa bulle révèle ses parcelles.
## Le HUD (barres, boutons, fiches) est dans empire/ui/hud.gd.
## La vue ne modifie aucun état de jeu : elle émet seulement des signaux.

signal region_opened(region: Dictionary)
signal region_closed()
signal parcel_selected(parcel: Dictionary)
signal empty_tapped()
signal parcel_zoomed(parcel: Dictionary)   # zoom assez proche : on entre dans la vue parcelle

const FAMILY_COLORS: Dictionary = {
	"agriculture": Color("#6fae4f"),
	"extraction": Color("#8c6f4e"),
	"transformation": Color("#e08a2e"),
	"manufacturing": Color("#4f86d6"),
	"commerce": Color("#d9506a"),
	"services_tech": Color("#9a6fe0"),
}
const RARITY_COLORS: Dictionary = {
	"S": Color("#ffd34d"), "A": Color("#c77dff"), "B": Color("#4da3ff"),
	"C": Color("#4fd1a5"), "D": Color("#e6edf3"), "E": Color("#cfd8e0"),
	"F": Color("#b3bec8"), "G": Color("#98a4af"), "H": Color("#808b96"),
}

## Calque de dessin : le contenu est peint par la vue (painter), dans cet ordre de superposition :
## mer (la vue), terres (shader), détails (lacs, décors, fleuves, côtes), surcouche (parcelles).
class Layer extends Control:
	var painter: Callable

	func _draw() -> void:
		if painter.is_valid():
			painter.call(self)


const RIVER_WIDTH: Dictionary = {1: 3.4, 2: 2.8, 3: 2.3, 4: 1.9, 5: 1.5, 6: 1.2}
const SEA_COLOR: Color = Color("#1b3a5c")
const MAX_ZOOM: float = 260.0
const ENTER_ZOOM: float = 210.0          # au-delà, la parcelle sous le centre s'ouvre en vue détaillée
const REGION_ENTER_RATIO: float = 0.8   # fraction du zoom qui cadre toute la région
const REGION_EXIT_RATIO: float = 0.6    # évite les bascules répétées lors d'un petit mouvement inverse
const DRAG_THRESHOLD: float = 10.0
const DOUBLE_TAP_MS: int = 350

var _index: WorldIndex = WorldIndex.new()
var _rules: Ruleset
var _region_bounds: Array[Rect2] = []
var _map_tex: ImageTexture = null
var _white_tex: ImageTexture = null
var _land_mesh: ArrayMesh = null
var _lake_mesh: ArrayMesh = null
var _coast_lines: Array[PackedVector2Array] = []
var _lake_lines: Array[PackedVector2Array] = []
var _land_layer: Layer = null
var _detail_layer: Layer = null
var _ov: Layer = null
var _bm: BiomeMap = null
var _rivers: Array = []       # [{rank, rect, line}]
var _decor: Dictionary = {}   # région -> ArrayMesh
var _map_rect: Rect2 = Rect2(-180, -84, 360, 142)   # en unités carte (x = lon, y = -lat)
var _camera: Vector2 = Vector2.ZERO
var _zoom: float = 4.0
var _min_zoom: float = 2.0
var _fit_zoom: float = 3.0
var _fitted: bool = false
var _pressed: bool = false
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _touches: Dictionary = {}        # index du doigt -> position
var _pinching: bool = false
var _pinch_dist: float = 0.0
var _pinch_mid: Vector2 = Vector2.ZERO
# Un bord peut décaler le terrain sous le pointeur entre deux crans du même geste.
var _zoom_pointer := Vector2.INF
var _zoom_world := Vector2.ZERO
var _zoom_region := -1
var _zoom_time := 0
var _fling: Vector2 = Vector2.ZERO   # inertie du déplacement (px/s)
var _last_velocity: Vector2 = Vector2.ZERO
var _last_tap_ms: int = 0
var _last_tap_pos: Vector2 = Vector2(-999, -999)
var _open_region: int = -1
var _selected: int = -1
var _auto_latched: bool = false
var _hover_parcel: int = -1
var _hover_bubble: int = -1
var _owned: Dictionary = {}
var _pies: Dictionary = {}   # région -> [[couleur, part], …] : répartition des parcelles par métier
var _status: Dictionary = {}   # id de parcelle -> "buyable" | "auction" | "locked"
var _anim: bool = false
var _target_camera: Vector2 = Vector2.ZERO
var _target_zoom: float = 4.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)
	_land_layer = _make_layer(_paint_land)
	_detail_layer = _make_layer(_paint_detail)
	_ov = _make_layer(_paint_overlay)


func _make_layer(painter: Callable) -> Layer:
	var l := Layer.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.painter = painter
	add_child(l)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return l


func set_world(world: Dictionary, rs: Ruleset) -> void:
	_index = WorldIndex.from_world(world)
	_rules = rs
	_region_bounds.clear()
	for i in _index.regions.size():
		_region_bounds.append(_index.region_bounds(i))
	var bm: BiomeMap = BiomeMap.load_default()
	_bm = bm
	_decor.clear()
	_map_tex = ImageTexture.create_from_image(bm.to_id_image())
	var mat := ShaderMaterial.new()
	mat.shader = load("res://empire/features/world_map/biome_land.gdshader")
	mat.set_shader_parameter("ids", _map_tex)
	mat.set_shader_parameter("palette", ImageTexture.create_from_image(BiomeMap.palette_image(rs.biome_palette())))
	mat.set_shader_parameter("grid_size", Vector2(bm.width, bm.height))
	_land_layer.material = mat
	_load_rivers()
	_map_rect = Rect2(bm.lon_min, -bm.lat_max, bm.lon_max - bm.lon_min, bm.lat_max - bm.lat_min)
	_build_coast(CoastGeometry.load_default())
	_selected = -1
	_open_region = -1
	_fitted = false
	_try_fit()
	queue_redraw()


func _load_rivers() -> void:
	_rivers.clear()
	var data: Dictionary = DataLoader.load_json("res://empire/data/rivers.json")
	for entry in data.get("rivers", []):
		var pts: Array = (entry as Dictionary)["pts"]
		var line := PackedVector2Array()
		for k in range(0, pts.size() - 1, 2):
			line.append(Vector2(float(pts[k]) / 100.0, -float(pts[k + 1]) / 100.0))
		if line.size() < 2:
			continue
		var minp: Vector2 = line[0]
		var maxp: Vector2 = line[0]
		for v in line:
			minp = minp.min(v)
			maxp = maxp.max(v)
		_rivers.append({"rank": int((entry as Dictionary)["rank"]), "rect": Rect2(minp, maxp - minp).grow(0.5), "line": line})


func _build_coast(coast: CoastGeometry) -> void:
	var white: Image = Image.create(2, 2, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	_white_tex = ImageTexture.create_from_image(white)

	var uvs := PackedVector2Array()
	for v in coast.land_vertices:
		uvs.append(Vector2((v.x - _map_rect.position.x) / _map_rect.size.x, (v.y - _map_rect.position.y) / _map_rect.size.y))
	var land_arrays: Array = []
	land_arrays.resize(Mesh.ARRAY_MAX)
	land_arrays[Mesh.ARRAY_VERTEX] = coast.land_vertices
	land_arrays[Mesh.ARRAY_TEX_UV] = uvs
	land_arrays[Mesh.ARRAY_INDEX] = coast.land_indices
	_land_mesh = ArrayMesh.new()
	if not coast.land_indices.is_empty():
		_land_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, land_arrays)

	var colors := PackedColorArray()
	colors.resize(coast.lake_vertices.size())
	colors.fill(SEA_COLOR)
	var lake_arrays: Array = []
	lake_arrays.resize(Mesh.ARRAY_MAX)
	lake_arrays[Mesh.ARRAY_VERTEX] = coast.lake_vertices
	lake_arrays[Mesh.ARRAY_COLOR] = colors
	lake_arrays[Mesh.ARRAY_INDEX] = coast.lake_indices
	_lake_mesh = ArrayMesh.new()
	if not coast.lake_indices.is_empty():
		_lake_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lake_arrays)

	_coast_lines = _closed(coast.land_rings)
	_lake_lines = _closed(coast.lake_rings)


func _closed(rings: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for ring in rings:
		var c: PackedVector2Array = ring.duplicate()
		c.append(ring[0])
		result.append(c)
	return result


# Les vitesses de glissé sont en pixels écran et de signe opposé au mouvement de la caméra.
func _bounded_camera(point: Vector2, zoom: float) -> Vector2:
	if zoom <= 0.0 or not _map_rect.has_area():
		return point
	var center := _map_rect.get_center()
	var travel := ((_map_rect.size - size / zoom) * 0.5).max(Vector2.ZERO)
	return point.clamp(center - travel, center + travel)


func _pan(pixels: Vector2) -> void:
	_zoom_pointer = Vector2.INF
	var next := _bounded_camera(_camera - pixels / _zoom, _zoom)
	var beyond := _bounded_camera(next - pixels.sign(), _zoom)
	for axis in [Vector2.AXIS_X, Vector2.AXIS_Y]:
		if pixels[axis] != 0.0 and next[axis] == beyond[axis]:
			_fling[axis] = 0.0
			_last_velocity[axis] = 0.0
	if next != _camera:
		_camera = next
		queue_redraw()


func fit_to_world(animated: bool = false) -> void:
	_zoom_pointer = Vector2.INF
	if size.x < 10.0 or size.y < 10.0:
		return
	var z: float = minf(size.x / _map_rect.size.x, size.y / _map_rect.size.y) * 0.98
	_fit_zoom = z
	_min_zoom = z * 0.95
	_fitted = true
	var center: Vector2 = _map_rect.get_center()
	if animated:
		_animate_to(center, z)
	else:
		_camera = _bounded_camera(center, z)
		_zoom = z
		_anim = false
	queue_redraw()


func _region_fit_zoom(index: int) -> float:
	var extent: Vector2 = _region_bounds[index].grow(3.0).size
	return clampf(minf(size.x / extent.x, size.y / extent.y), _fit_zoom, MAX_ZOOM)


func _show_region(index: int) -> void:
	_open_region = index
	_selected = -1
	_hover_parcel = -1
	_hover_bubble = -1
	_auto_latched = false
	if not _decor.has(index) and _bm != null:
		_decor[index] = MapDecor.build(_bm, _region_bounds[index].grow(4.0), index * 7 + 3)
	queue_redraw()
	region_opened.emit(_index.regions[index])


func open_region(index: int, animated: bool = true) -> void:
	_zoom_pointer = Vector2.INF
	if index < 0 or index >= _index.regions.size():
		return
	var center: Vector2 = _region_bounds[index].get_center()
	var z: float = _region_fit_zoom(index)
	if animated:
		_animate_to(center, z)
	else:
		_camera = _bounded_camera(center, z)
		_zoom = z
		_anim = false
	_show_region(index)


func close_region(recenter: bool = true) -> void:
	if _open_region < 0:
		return
	_open_region = -1
	_selected = -1
	_hover_parcel = -1
	if recenter:
		fit_to_world(true)
	region_closed.emit()
	queue_redraw()


func _region_at_focus(screen_pos: Vector2, world_pos: Vector2) -> int:
	if _index == null:
		return -1
	var bubble: int = _bubble_at(screen_pos)
	if bubble >= 0:
		return bubble
	if _bm == null or not _bm.is_land(world_pos.x, -world_pos.y):
		return -1
	var index: int = WorldGenerator.region_for_block(_rules, world_pos.x, -world_pos.y)
	return index if _index.by_region.has(index) else -1


func zoom_by(factor: float, around: Vector2 = Vector2(-1, -1), previous: Vector2 = Vector2(-1, -1)) -> void:
	if around.x < 0.0:
		around = size / 2.0
	if previous == Vector2(-1, -1):
		previous = around
	var now := Time.get_ticks_msec()
	if previous.distance_squared_to(_zoom_pointer) > 1.0 or now - _zoom_time > 600:
		_zoom_world = _screen_to_world(previous)
		_zoom_region = _region_at_focus(previous, _zoom_world)
	_zoom_pointer = around
	_zoom_time = now
	var previous_zoom := _zoom
	_zoom = clampf(_zoom * factor, _min_zoom, MAX_ZOOM)
	if _zoom == previous_zoom:
		_pan(around - previous)
		return
	_camera = _bounded_camera(_zoom_world - (around - size / 2.0) / _zoom, _zoom)
	_anim = false
	if _open_region < 0 and factor > 1.0 and _zoom_region >= 0 and _zoom >= _region_fit_zoom(_zoom_region) * REGION_ENTER_RATIO:
		_show_region(_zoom_region)
	elif factor < 1.0 and _open_region >= 0 and _zoom <= maxf(_min_zoom, _region_fit_zoom(_open_region) * REGION_EXIT_RATIO):
		close_region(false)
	queue_redraw()


## Parcelles possédées par le joueur (id -> id d'entreprise), affichées avec un liseré doré.
func set_owned(owned: Dictionary) -> void:
	_owned = owned
	queue_redraw()


## État d'acquisition des parcelles de la région ouverte (pour les distinguer d'un coup d'œil).
func set_status(status: Dictionary) -> void:
	_status = status
	queue_redraw()


## Centre la carte sur une parcelle (indice), ouvre sa région, la sélectionne et émet le signal.
func focus_parcel(index: int, zoom: float = 90.0) -> void:
	_zoom_pointer = Vector2.INF
	if index < 0 or index >= _index.parcels.size():
		return
	var d: Dictionary = _index.parcels[index]
	if _open_region != int(d["region"]):
		open_region(int(d["region"]), false)
	_zoom = clampf(zoom, _fit_zoom, MAX_ZOOM)
	_camera = _bounded_camera(Vector2(d["x"], d["y"]), _zoom)
	_fling = Vector2.ZERO
	_anim = false
	_selected = index
	queue_redraw()
	parcel_selected.emit(d)


func _animate_to(cam: Vector2, zoom: float) -> void:
	_zoom_pointer = Vector2.INF
	_fling = Vector2.ZERO
	_target_camera = _bounded_camera(cam, zoom)
	_target_zoom = zoom
	_anim = true
	set_process(true)


func _process(delta: float) -> void:
	if _fling.length() > 25.0 and not _pressed and not _pinching:
		_pan(_fling * delta)
		_fling *= exp(-4.5 * delta)
	else:
		_fling = Vector2.ZERO
	if not _anim:
		if _fling == Vector2.ZERO:
			set_process(false)
		return
	var w: float = 1.0 - exp(-9.0 * delta)
	_camera = _camera.lerp(_target_camera, w)
	_zoom = exp(lerpf(log(_zoom), log(_target_zoom), w))
	_camera = _bounded_camera(_camera, _zoom)
	if _camera.distance_to(_target_camera) * _zoom < 0.5 and absf(_zoom / _target_zoom - 1.0) < 0.003:
		_camera = _target_camera
		_zoom = _target_zoom
		_anim = false
		set_process(false)
	queue_redraw()


func _try_fit() -> void:
	if not _fitted:
		fit_to_world()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_zoom_pointer = Vector2.INF
		_try_fit()
		_camera = _bounded_camera(_camera, _zoom)
		_target_camera = _bounded_camera(_target_camera, _target_zoom)
		queue_redraw()


func _screen_to_world(p: Vector2) -> Vector2:
	return _camera + (p - size / 2.0) / _zoom


func _world_to_screen(w: Vector2) -> Vector2:
	return (w - _camera) * _zoom + size / 2.0


func _bubble_radius(region: Dictionary) -> float:
	return clampf(14.0 + sqrt(float(int(region["available_count"]))) * 1.1, 17.0, 38.0)


## Répartition (fixe) des parcelles de la région par métier, dans l'ordre des métiers.
func _pie_of(region_index: int) -> Array:
	if _pies.has(region_index):
		return _pies[region_index]
	var counts: Dictionary = {}
	var total: int = 0
	for i in _index.by_region.get(region_index, PackedInt32Array()):
		var fam: String = str((_index.parcels[i] as Dictionary)["family"])
		counts[fam] = int(counts.get(fam, 0)) + 1
		total += 1
	var out: Array = []
	var keys: Array = counts.keys()
	keys.sort()
	for k in keys:
		out.append([FAMILY_COLORS.get(k, Color.GRAY), float(counts[k]) / float(maxi(total, 1))])
	_pies[region_index] = out
	return out


func _draw_pie(c: Vector2, r: float, slices: Array) -> void:
	var a0: float = -PI / 2.0
	for s in slices:
		var frac: float = float((s as Array)[1])
		var a1: float = a0 + TAU * frac
		var steps: int = maxi(3, int(ceil(frac * 36.0)))
		var pts := PackedVector2Array([c])
		for k in steps + 1:
			var a: float = lerpf(a0, a1, float(k) / float(steps))
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon_safe(pts, (s as Array)[0])
		a0 = a1


func draw_colored_polygon_safe(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() >= 3:
		_ov.draw_colored_polygon(pts, col)


func _bubble_at(screen_pos: Vector2) -> int:
	for i in range(_index.regions.size() - 1, -1, -1):
		var r: Dictionary = _index.regions[i]
		if int(r["available_count"]) <= 0:
			continue
		var c: Vector2 = _world_to_screen(Vector2(float(r["cx"]), float(r["cy"])))
		if c.distance_to(screen_pos) <= _bubble_radius(r) + 14.0:
			return i
	return -1


func _parcel_radius_px() -> float:
	return clampf(_zoom * 0.36, 14.0, 28.0)


func _parcel_at_screen(pos: Vector2) -> int:
	var reach: float = (_parcel_radius_px() + 16.0) / _zoom
	return _index.parcel_at(_screen_to_world(pos), reach, _open_region)


func _touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_zoom_pointer = Vector2.INF
			_touches[st.index] = st.position
			_fling = Vector2.ZERO
		else:
			_touches.erase(st.index)
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			_pinching = true
			_pressed = false
			_dragging = false
			_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
			_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
		elif _touches.is_empty():
			_pinching = false
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touches.has(sd.index):
			return
		_touches[sd.index] = sd.position
		if _pinching and _touches.size() >= 2:
			var pts2: Array = _touches.values()
			var a: Vector2 = pts2[0]
			var b: Vector2 = pts2[1]
			var d: float = a.distance_to(b)
			var mid: Vector2 = (a + b) / 2.0
			if _pinch_dist > 1.0:
				zoom_by(d / _pinch_dist, mid, _pinch_mid)
			else:
				_pan(mid - _pinch_mid)
			_pinch_dist = d
			_pinch_mid = mid
			_anim = false


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input(event)
		return
	if _pinching and (event is InputEventMouseButton or event is InputEventMouseMotion):
		return   # le pincement est géré par les événements tactiles
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_by(1.15, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_by(1.0 / 1.15, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressed = true
				_last_velocity = Vector2.ZERO
				_fling = Vector2.ZERO
				_dragging = false
				_press_pos = mb.position
			else:
				if _pressed and not _dragging:
					_click_at(mb.position)
				elif _dragging and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) == false and _last_velocity.length() > 250.0:
					_fling = _last_velocity
					set_process(true)
				_pressed = false
				_dragging = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			go_home()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _pressed:
			if not _dragging and mm.position.distance_to(_press_pos) > DRAG_THRESHOLD:
				_dragging = true
			if _dragging:
				_last_velocity = mm.velocity
				_pan(mm.relative)
				_anim = false
		else:
			_update_hover(mm.position)
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		zoom_by(mg.factor, mg.position)


func _update_hover(pos: Vector2) -> void:
	var old_parcel: int = _hover_parcel
	var old_bubble: int = _hover_bubble
	if _open_region < 0:
		_hover_bubble = _bubble_at(pos)
		_hover_parcel = -1
	else:
		_hover_bubble = -1
		_hover_parcel = _parcel_at_screen(pos)
	if old_parcel != _hover_parcel or old_bubble != _hover_bubble:
		queue_redraw()


func _click_at(pos: Vector2) -> void:
	if _open_region < 0:
		var b: int = _bubble_at(pos)
		if b >= 0:
			open_region(b)
		return
	var i: int = _parcel_at_screen(pos)
	if i < 0:   # double appui dans le vide : zoom avant
		var now: int = Time.get_ticks_msec()
		if now - _last_tap_ms < DOUBLE_TAP_MS and pos.distance_to(_last_tap_pos) < 50.0:
			_animate_to(_screen_to_world(pos), clampf(_zoom * 2.2, _min_zoom, MAX_ZOOM))
			_last_tap_ms = 0
			return
		_last_tap_ms = now
		_last_tap_pos = pos
	if i >= 0:
		_selected = i
		queue_redraw()
		parcel_selected.emit(_index.parcels[i])
	else:
		_selected = -1
		queue_redraw()
		empty_tapped.emit()


## Retour au monde (ferme la région ouverte, ou recentre la carte).
func go_home() -> void:
	if _open_region >= 0:
		close_region()
	else:
		fit_to_world(true)


## Zoom très proche sur une parcelle : ouvre sa vue détaillée (une seule fois jusqu'à ce qu'on dézoome).
func _check_auto_enter() -> void:
	if _open_region < 0 or _index == null:
		return
	if _zoom < ENTER_ZOOM * 0.7:
		_auto_latched = false
		return
	if _auto_latched or _zoom < ENTER_ZOOM:
		return
	var i: int = _index.parcel_at(_camera, (_parcel_radius_px() * 2.0) / _zoom, _open_region)
	if i >= 0:
		_auto_latched = true
		parcel_zoomed.emit(_index.parcels[i])


func _draw() -> void:
	_check_auto_enter.call_deferred()
	draw_rect(Rect2(Vector2.ZERO, size), SEA_COLOR)
	# profondeur de l'océan : bandes de plus en plus sombres vers le haut et le bas
	for gi in 10:
		var ga: float = 0.04 * float(10 - gi) / 10.0 * 2.0
		var gh: float = size.y * 0.3 * float(10 - gi) / 10.0
		draw_rect(Rect2(0, 0, size.x, gh), Color(0.02, 0.06, 0.16, ga))
		draw_rect(Rect2(0, size.y - gh, size.x, gh), Color(0.02, 0.06, 0.16, ga))
	if _map_tex == null:
		return
	# Halo d'eau peu profonde autour des côtes (sous les terres).
	draw_set_transform(size / 2.0 - _camera * _zoom, 0.0, Vector2(_zoom, _zoom))
	var px: float = 1.0 / _zoom
	for line in _coast_lines:
		draw_polyline(line, Color(0.4, 0.75, 0.9, 0.1), 11.0 * px, true)
		draw_polyline(line, Color(0.5, 0.82, 0.95, 0.2), 5.0 * px, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_land_layer.queue_redraw()
	_detail_layer.queue_redraw()
	_ov.queue_redraw()


func _layer_transform(l: Layer) -> void:
	l.draw_set_transform(size / 2.0 - _camera * _zoom, 0.0, Vector2(_zoom, _zoom))


## Terres : triangles vectoriels (côtes lissées) colorés par le shader de biomes.
func _paint_land(l: Layer) -> void:
	if _map_tex == null or _land_mesh == null or _land_mesh.get_surface_count() == 0:
		return
	_layer_transform(l)
	l.draw_mesh(_land_mesh, _white_tex)


## Lacs, décors, fleuves et trait de côte.
func _paint_detail(l: Layer) -> void:
	if _map_tex == null:
		return
	_layer_transform(l)
	var px: float = 1.0 / _zoom
	if _lake_mesh != null and _lake_mesh.get_surface_count() > 0:
		l.draw_mesh(_lake_mesh, _white_tex)
	for line in _lake_lines:
		l.draw_polyline(line, Color(0.06, 0.14, 0.2, 0.5), 1.1 * px, true)
	if _open_region >= 0 and _decor.has(_open_region):
		var mesh: ArrayMesh = _decor[_open_region]
		if mesh.get_surface_count() > 0:
			l.draw_mesh(mesh, _white_tex)
	_draw_rivers(l, px)
	for line in _coast_lines:
		l.draw_polyline(line, Color(0.05, 0.12, 0.18, 0.75), 1.6 * px, true)


func _draw_rivers(l: Layer, px: float) -> void:
	var max_rank: int = 2 if _zoom < 7.0 else (4 if _zoom < 14.0 else 6)
	var scale_w: float = clampf(_zoom / 30.0, 0.65, 1.5)
	var view := Rect2(_screen_to_world(Vector2.ZERO), Vector2.ZERO)
	view.end = _screen_to_world(size)
	for rv in _rivers:
		var r: Dictionary = rv
		var rank: int = int(r["rank"])
		if rank > max_rank or not view.intersects(r["rect"]):
			continue
		var w: float = float(RIVER_WIDTH.get(rank, 1.2)) * scale_w * px
		l.draw_polyline(r["line"], Color("#2b6f9e", 0.85), w + 1.6 * px, true)
		l.draw_polyline(r["line"], Color("#79c4ee"), w, true)


## Surcouche : bulles de régions et parcelles.
func _paint_overlay(_l: Layer) -> void:
	if _map_tex == null:
		return
	var font: Font = ThemeDB.fallback_font
	if _open_region < 0:
		_draw_bubbles(font)
	else:
		_draw_parcels(font)


func _draw_bubbles(font: Font) -> void:
	for i in _index.regions.size():
		var r: Dictionary = _index.regions[i]
		var count: int = int(r["available_count"])
		if count <= 0:
			continue
		var c: Vector2 = _world_to_screen(Vector2(float(r["cx"]), float(r["cy"])))
		if c.x < -60.0 or c.y < -60.0 or c.x > size.x + 60.0 or c.y > size.y + 60.0:
			continue
		var rad: float = _bubble_radius(r)
		var hot: bool = i == _hover_bubble
		var rr: float = rad + (3.0 if hot else 0.0)
		_ov.draw_circle(c + Vector2(0, 4), rr + 2.0, Color(0, 0, 0, 0.35))
		_ov.draw_colored_polygon(PackedVector2Array([c + Vector2(-rr * 0.5, rr * 0.7), c + Vector2(rr * 0.5, rr * 0.7), c + Vector2(0, rr + 11.0)]), Color("#0a1226"))
		_ov.draw_circle(c, rr + 3.0, Color("#0a1226"))
		_ov.draw_circle(c, rr, Color("#16315a"))
		var pie: Array = _pie_of(i)
		if pie.is_empty():
			_ov.draw_circle(c, rr, Color("#21457d") if hot else Color("#16315a"))
		else:
			_draw_pie(c, rr, pie)
		if hot:
			_ov.draw_arc(c, rr + 1.0, 0.0, TAU, 28, Color(1, 1, 1, 0.9), 3.0, true)
		_ov.draw_arc(c, rr - 1.0, PI * 1.1, PI * 1.9, 20, Color(1, 1, 1, 0.25), 3.0, true)
		var txt: String = str(count)
		var fs: int = 22 if count < 1000 else 17
		var bf: Font = UiTheme.bold_font()
		var tp: Vector2 = c + Vector2(-rad, fs * 0.36)
		_ov.draw_string_outline(bf, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, fs, 6, Color("#0a1226"))
		_ov.draw_string(bf, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, fs, Color.WHITE)
		if _zoom >= 11.0 or hot:
			var name_text: String = str(r["name"])
			_ov.draw_string_outline(UiTheme.bold_font(), c + Vector2(-90, rad + 18), name_text, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, 5, Color("#0a1226"))
			_ov.draw_string(UiTheme.bold_font(), c + Vector2(-90, rad + 18), name_text, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, Color.WHITE)


func _draw_parcels(font: Font) -> void:
	var top_left: Vector2 = _screen_to_world(Vector2.ZERO)
	var bottom_right: Vector2 = _screen_to_world(size)
	var margin: float = 40.0 / _zoom
	var view_rect := Rect2(top_left - Vector2(margin, margin), (bottom_right - top_left) + Vector2(margin, margin) * 2.0)
	var rad: float = _parcel_radius_px()
	var list: PackedInt32Array = _index.by_region.get(_open_region, PackedInt32Array())
	var bold: Font = UiTheme.bold_font()
	for i in list:
		var d: Dictionary = _index.parcels[i]
		var wp := Vector2(float(d["x"]), float(d["y"]))
		if not view_rect.has_point(wp):
			continue
		var c: Vector2 = _world_to_screen(wp)
		var pid: int = int(d["id"])
		var rarity: String = str(d["rarity"])
		var owned: bool = _owned.has(pid)
		var state: String = "owned" if owned else str(_status.get(pid, ""))
		var dim: float = 0.42 if state == "locked" else 1.0
		var col1: Color = FAMILY_COLORS.get(d["family"], Color.GRAY)
		col1.a = dim
		_ov.draw_circle(c + Vector2(0, 2.0), rad + 1.0, Color(0, 0, 0, 0.4 * dim))
		# Halo d'état : achetable (vert), enchère (orange), à toi (or).
		match state:
			"owned":
				_ov.draw_circle(c, rad + 7.0, Color(UiTheme.GOLD, 0.4))
				_ov.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.GOLD, 4.0, true)
			"buyable":
				_ov.draw_circle(c, rad + 7.0, Color(UiTheme.GREEN, 0.35))
				_ov.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.GREEN, 3.5, true)
			"auction":
				_ov.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.ORANGE, 3.0, true)
		_ov.draw_circle(c, rad, col1)
		if str(d["family2"]) != "":
			var col2: Color = FAMILY_COLORS.get(d["family2"], Color.GRAY)
			col2.a = dim
			var half := PackedVector2Array()
			for k in 17:
				var a: float = -PI / 2.0 + PI * float(k) / 16.0
				half.append(c + Vector2(cos(a), sin(a)) * rad)
			_ov.draw_colored_polygon(half, col2)
			_ov.draw_line(c + Vector2(0, -rad), c + Vector2(0, rad), Color("#0a1226", dim), 2.0)
			if rad >= 12.0:
				_draw_glyph(str(d["family"]), c + Vector2(-rad * 0.45, 0), rad * 0.34, dim)
				_draw_glyph(str(d["family2"]), c + Vector2(rad * 0.45, 0), rad * 0.34, dim)
		elif rad >= 10.0:
			_draw_glyph(str(d["family"]), c, rad * 0.55, dim)
		_ov.draw_arc(c, rad + 1.5, 0.0, TAU, 28, Color("#0a1226", 0.85 * dim), 2.5, true)
		var ring_w: float = 3.5 if rarity in ["S", "A", "B"] else 2.0
		_ov.draw_arc(c, rad, 0.0, TAU, 28, Color(RARITY_COLORS[rarity], dim), ring_w, true)
		# Pastille de rareté (coin bas-droit).
		if rad >= 12.0:
			var bp: Vector2 = c + Vector2(rad * 0.72, rad * 0.72)
			var br: float = maxf(7.0, rad * 0.42)
			_ov.draw_circle(bp, br + 1.5, Color("#0a1226", dim))
			_ov.draw_circle(bp, br, Color(RARITY_COLORS[rarity], dim))
			_ov.draw_string(bold, bp + Vector2(-br, br * 0.38), rarity, HORIZONTAL_ALIGNMENT_CENTER, br * 2.0, int(br * 1.25), Color("#0a1226", dim))
	if _hover_parcel >= 0 and _hover_parcel != _selected:
		_ring(_hover_parcel, rad + 9.0, Color(1, 1, 1, 0.7), 2.0)
	if _selected >= 0:
		_ring(_selected, rad + 10.0, Color.WHITE, 3.5)
	_draw_legend()


## Pictogramme du métier (blanc, contour sombre), centré sur c, d'échelle s.
func _draw_glyph(family: String, c: Vector2, s: float, alpha: float) -> void:
	var fill := Color(1, 1, 1, alpha)
	var line := Color("#0a1226", alpha)
	match family:
		"agriculture":
			var pts := PackedVector2Array()
			for k in 16:
				var a: float = TAU * float(k) / 16.0
				var v := Vector2(cos(a) * 1.0, sin(a) * 0.5).rotated(-PI / 4.0)
				pts.append(c + v * s)
			_glyph_poly(pts, fill, line)
		"extraction":
			_glyph_poly(_pts(c, s, [[-1, 0.8], [-0.2, -0.8], [0.3, 0.0], [0.6, -0.4], [1, 0.8]]), fill, line)
		"transformation":
			_glyph_poly(_pts(c, s, [[-0.3, -0.9], [0.3, -0.9], [0.3, -0.2], [0.9, 0.8], [-0.9, 0.8], [-0.3, -0.2]]), fill, line)
		"manufacturing":
			for k in 8:
				var a: float = TAU * float(k) / 8.0
				_ov.draw_circle(c + Vector2(cos(a), sin(a)) * s * 0.85, s * 0.26, fill)
			_ov.draw_circle(c, s * 0.7, fill)
			_ov.draw_circle(c, s * 0.28, line)
		"commerce":
			_glyph_poly(_pts(c, s, [[-1, -0.1], [0, -0.95], [1, -0.1]]), fill, line)
			_glyph_poly(_pts(c, s, [[-0.7, -0.1], [0.7, -0.1], [0.7, 0.85], [-0.7, 0.85]]), fill, line)
		_:
			_glyph_poly(_pts(c, s, [[-0.75, -0.75], [0.75, -0.75], [0.75, 0.75], [-0.75, 0.75]]), fill, line)
			_ov.draw_rect(Rect2(c - Vector2(s, s) * 0.3, Vector2(s, s) * 0.6), line)


func _pts(c: Vector2, s: float, raw: Array) -> PackedVector2Array:
	var v := PackedVector2Array()
	for p in raw:
		v.append(c + Vector2(float((p as Array)[0]), float((p as Array)[1])) * s)
	return v


func _glyph_poly(pts: PackedVector2Array, fill: Color, line: Color) -> void:
	_ov.draw_colored_polygon(pts, fill)
	var o: PackedVector2Array = pts.duplicate()
	o.append(pts[0])
	_ov.draw_polyline(o, line, 1.5, true)


## Légende des pastilles (en haut, sous la barre d'état), visible quand une région est ouverte.
func _draw_legend() -> void:
	var items: Array = [["À toi", UiTheme.GOLD], ["Achetable", UiTheme.GREEN], ["Enchère", UiTheme.ORANGE], ["Verrouillé", Color("#6b7785")]]
	var font: Font = UiTheme.bold_font()
	var w: float = 640.0
	var rect := Rect2(Vector2((size.x - w) / 2.0, 116.0), Vector2(w, 46.0))
	_ov.draw_style_box(UiTheme.panel(Color(UiTheme.NAVY, 0.88), 18), rect)
	var step: float = w / float(items.size())
	for k in items.size():
		var x: float = rect.position.x + step * float(k) + 22.0
		var y: float = rect.position.y + 23.0
		var col: Color = (items[k] as Array)[1]
		_ov.draw_circle(Vector2(x, y), 9.0, Color(col, 0.35))
		_ov.draw_arc(Vector2(x, y), 9.0, 0.0, TAU, 20, col, 3.0, true)
		_ov.draw_string(font, Vector2(x + 18.0, y + 7.0), str((items[k] as Array)[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)


func _ring(index: int, radius: float, color: Color, width: float) -> void:
	var d: Dictionary = _index.parcels[index]
	var c: Vector2 = _world_to_screen(Vector2(float(d["x"]), float(d["y"])))
	_ov.draw_arc(c, radius, 0.0, TAU, 32, color, width, true)
