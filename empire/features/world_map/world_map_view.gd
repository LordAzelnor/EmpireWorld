class_name WorldMapView
extends Control
## Carte du monde réel (continents colorés par biome). Dézoomé : une bulle par région avec le
## nombre de parcelles disponibles. Zoomer sur une région ou toucher sa bulle révèle ses parcelles.
## Le HUD (barres, boutons, fiches) est dans empire/ui/hud.gd.
## La vue ne modifie aucun état de jeu : elle émet seulement des signaux.

signal region_opened(region: Dictionary)
signal region_closed()
signal continent_changed(continent: String)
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
## Une teinte franche par rareté (S la plus rare → H) : le badge se lit à la couleur ET à la lettre, sans avoir à comparer des gris.
const RARITY_COLORS: Dictionary = {
	"S": Color("#ffc93c"), "A": Color("#b45cff"), "B": Color("#3fa0ff"),
	"C": Color("#2fd1b0"), "D": Color("#8edb4b"), "E": Color("#f29a3c"),
	"F": Color("#e2553f"), "G": Color("#a9876a"), "H": Color("#8d98a5"),
}
const NAMES_ZOOM: float = 150.0   # les noms de parcelles n'apparaissent qu'au zoom maximal (juste avant l'ouverture de la vue parcelle)
static var _badge_boxes: Dictionary = {}


## Badge de rareté : carré arrondi (rayon 4, comme les boutons Atlas) plein de la teinte de la rareté, liseré sombre ;
## les raretés S, A et B ont en plus un halo de leur couleur.
static func rarity_box(rarity: String, dim: float) -> StyleBoxFlat:
	var key: String = "%s%d" % [rarity, int(dim * 100.0)]
	if _badge_boxes.has(key):
		return _badge_boxes[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(RARITY_COLORS.get(rarity, Color.GRAY), dim)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(2)
	sb.border_color = Color("#0a1226", dim)
	if rarity in ["S", "A", "B"]:
		sb.shadow_color = Color(RARITY_COLORS[rarity], 0.55 * dim)
		sb.shadow_size = 5
	_badge_boxes[key] = sb
	return sb

## Calque de dessin : le contenu est peint par la vue (painter), dans cet ordre de superposition :
## mer (la vue), terres (shader), détails (lacs, décors, fleuves, côtes), surcouche (parcelles).
class Layer extends Node2D:
	var painter: Callable

	func _draw() -> void:
		if painter.is_valid():
			painter.call(self)


class RegionBubble extends Node2D:
	var region_name := ""
	var count := -1
	var radius := 0.0
	var hot := false
	var label_visible := false
	var pie: Array = []

	func configure(region: Dictionary, slices: Array, hovered: bool, show_label: bool) -> void:
		show_label = show_label or hovered
		if count == int(region.available_count) and hot == hovered and label_visible == show_label and is_same(pie, slices):
			return
		region_name = region.name
		count = int(region.available_count)
		radius = WorldMapView._bubble_radius(region)
		hot = hovered
		label_visible = show_label
		pie = slices
		queue_redraw()


class ParcelMarker extends Node2D:
	var radius := 0.0
	var status := ""

	func place(center: Vector2, screen_radius: float, state: String) -> void:
		position = center
		var drawing_radius := clampf(14.0 + snappedf(screen_radius - 14.0, 3.0), 14.0, 28.0)
		if drawing_radius != radius or state != status:
			radius = drawing_radius
			status = state
			queue_redraw()
		scale = Vector2.ONE * (screen_radius / drawing_radius)


const RIVER_WIDTH: Dictionary = {1: 3.4, 2: 2.8, 3: 2.3, 4: 1.9, 5: 1.5, 6: 1.2}
const MAX_ZOOM: float = 260.0
const ENTER_ZOOM: float = 210.0          # au-delà, la parcelle sous le centre s'ouvre en vue détaillée
const REGION_ENTER_RATIO: float = 0.8   # fraction du zoom qui cadre toute la région
const REGION_EXIT_RATIO: float = 0.6    # évite les bascules répétées lors d'un petit mouvement inverse
const DRAG_THRESHOLD: float = 10.0
const DOUBLE_TAP_MS: int = 350

var _index: WorldIndex = WorldIndex.new()
var _rules: Ruleset
var _region_bounds: Array[Rect2] = []
const OCEAN_SHADER := preload("res://empire/features/world_map/atlas_ocean.gdshader")
const LAND_SHADER := preload("res://empire/features/world_map/atlas_land.gdshader")
const OVERVIEW := preload("res://empire/atlas/monde.webp")
var _ocean := ShaderMaterial.new()
var _ink: AtlasInk
var _plots_by_id := {}
var _retired_by_id := {}
var _land_layer: Layer
var _land_view := Rect2()
var _land_zoom := 0.0
var _land_region := -1
var _land_continent := ""
var _land_selection := -1
var _land_settle := Timer.new()
var _bubble_layer := Node2D.new()
var _marker_layer := Node2D.new()
var _markers := {}
var _ov: Layer
var _map_rect: Rect2 = Rect2(-180, -84, 360, 144)   # en unités carte (x = lon, y = -lat)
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
var continents: MapContinents
var continent := ""
var continent_parcels := false  # Après une flèche depuis les parcelles, afficher tout le continent au même niveau de détail.
var _count_ids: Dictionary = {}
var _count_excludes := true
var _open_region: int = -1
var _selected: int = -1
var _auto_latched: bool = false
var _hover_parcel: int = -1
var _hover_bubble: int = -1
var _owned: Dictionary = {}
var _pies: Dictionary = {}   # région -> [[couleur, part], …] : répartition des parcelles par métier
var _status: Dictionary = {}   # id de parcelle -> "buyable" | "auction" | "locked"
var _filters: Dictionary = {}   # filtre du HUD : {"state": {…}, "family": {…}, "rarity": {…}} (seuls les éléments masqués y figurent)
var _anim: bool = false
var _anim_last_ms := 0
var _anim_elapsed := 0.0
var _anim_from_camera := Vector2.ZERO
var _anim_from_zoom := 1.0
var _target_camera: Vector2 = Vector2.ZERO
var _target_zoom: float = 4.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)
	_ocean.shader = OCEAN_SHADER
	material = _ocean
	_land_layer = _make_layer(_paint_land)
	var land := ShaderMaterial.new()
	land.shader = LAND_SHADER
	_land_layer.material = land
	_land_settle.one_shot = true
	_land_settle.wait_time = 0.14
	_land_settle.timeout.connect(_settle_land)
	add_child(_land_settle)
	add_child(_bubble_layer)
	add_child(_marker_layer)
	_ov = _make_layer(_paint_overlay)


func _make_layer(painter: Callable) -> Layer:
	var l := Layer.new()
	l.painter = painter
	add_child(l)
	return l


func set_world(world: Dictionary, rs: Ruleset, prepared_ink: AtlasInk = null) -> void:
	if prepared_ink != null:
		_ink = prepared_ink
	_land_view = Rect2()
	for marker: ParcelMarker in _markers.values():
		marker.hide()
		marker.queue_free()
	_markers.clear()
	_plots_by_id.clear()
	_retired_by_id.clear()
	for pid in world.get("retired", []):
		_retired_by_id[int(pid)] = ParcelAtlas.historical_plot(int(pid))
	var display := world.duplicate(false)
	display.parcels = []
	for original: Dictionary in world.parcels:
		var plot := original.duplicate()
		plot.x = plot.get("display_x", plot.x)
		plot.y = plot.get("display_y", plot.y)
		display.parcels.append(plot)
		_plots_by_id[int(plot.id)] = plot
	_index = WorldIndex.from_world(display)
	for child in _bubble_layer.get_children():
		_bubble_layer.remove_child(child)
		child.queue_free()
	for region in _index.regions:
		var bubble := RegionBubble.new()
		bubble.hide()
		bubble.draw.connect(_draw_bubble.bind(bubble))
		_bubble_layer.add_child(bubble)
	continents = MapContinents.new(_index)
	_count_ids = {}
	_count_excludes = true
	_set_continent("")
	_pies.clear()
	_rules = rs
	_region_bounds.clear()
	for i in _index.regions.size():
		_region_bounds.append(_index.region_bounds(i))
	for groups: Dictionary in continents.regions.values():
		for group: Dictionary in groups.values():
			_region_bounds[group.index] = group.bounds
	_selected = -1
	_open_region = -1
	_fitted = false
	_try_fit()
	queue_redraw()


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
	close_region(false)
	continent_parcels = false
	_set_continent("")
	_zoom_pointer = Vector2.INF
	if size.x < 10.0 or size.y < 10.0:
		return
	var z: float = minf(size.x / _map_rect.size.x, size.y / _map_rect.size.y)
	_fit_zoom = z
	_min_zoom = z
	_fitted = true
	var center: Vector2 = _map_rect.get_center()
	if animated:
		_animate_to(center, z)
	else:
		_camera = _bounded_camera(center, z)
		_zoom = z
		_anim = false
	queue_redraw()


func _set_continent(name: String) -> void:
	if continent == name:
		return
	continent = name
	_selected = -1
	_hover_parcel = -1
	_hover_bubble = -1
	_pies.clear()
	_update_continent_counts()
	continent_changed.emit(name)
	queue_redraw()


func show_continent(name: String, with_parcels: bool = false, animated: bool = true) -> void:
	if continents == null or not continents.bounds.has(name):
		return
	close_region(false)
	continent_parcels = with_parcels
	_auto_latched = with_parcels
	_set_continent(name)
	var area: Rect2 = continents.bounds[name].grow(3.0)
	var zoom := clampf(minf(size.x / area.size.x, size.y / area.size.y), _fit_zoom, MAX_ZOOM)
	var center := area.get_center()
	if with_parcels:
		# Continuer à l’échelle des parcelles, sur une terre même si le centre géométrique est en mer.
		zoom = maxf(zoom, _target_zoom if _anim else _zoom)
		var plot := continents.nearest_plot(center, -1, name)
		center = Vector2(plot.x, plot.y)
	if animated:
		_animate_to(center, zoom)
	else:
		_zoom = zoom
		_camera = _bounded_camera(center, zoom)
		_target_zoom = _zoom
		_target_camera = _camera
		_anim = false
		queue_redraw()


func step_continent(direction: int) -> void:
	if continent != "":
		var i := continents.names.find(continent)
		show_continent(continents.names[posmod(i + direction, continents.names.size())], parcels_visible())


func set_counted_parcels(ids: Dictionary, excludes: bool) -> void:
	_count_ids = ids
	_count_excludes = excludes
	_update_continent_counts()


func _update_continent_counts() -> void:
	if continent.is_empty():
		return
	for group: Dictionary in continents.regions[continent].values():
		var count := 0
		for i: int in group.members:
			if _count_ids.has(int(_index.parcels[i].id)) != _count_excludes:
				count += 1
		group.available_count = count


func _bubble_regions() -> Array:
	return _index.regions if continent.is_empty() else continents.regions[continent].values()


func _region_fit_zoom(index: int) -> float:
	var extent: Vector2 = _region_bounds[index].grow(3.0).size
	return clampf(minf(size.x / extent.x, size.y / extent.y), _fit_zoom, MAX_ZOOM)


func parcels_visible() -> bool:
	return _open_region >= 0 or continent_parcels


func shows_parcel(plot: Dictionary) -> bool:
	if continent_parcels:
		return plot.get("continent", "") == continent
	return _open_region >= 0 and int(plot.region) == _open_region


func _parcel_indices() -> PackedInt32Array:
	if continent_parcels:
		return continents.members[continent]
	return _index.by_region.get(_open_region, PackedInt32Array())


func _show_region(index: int, name: String) -> void:
	continent_parcels = false
	_set_continent(name)
	_open_region = index
	_selected = -1
	_hover_parcel = -1
	_hover_bubble = -1
	_auto_latched = false
	queue_redraw()
	region_opened.emit(_index.regions[index])


func open_region(index: int, animated: bool = true, focus: Vector2 = Vector2.INF) -> void:
	_zoom_pointer = Vector2.INF
	if index < 0 or index >= _index.regions.size():
		return
	var area := _region_bounds[index]
	var name := continent
	if name.is_empty() or not continents.regions[name].has(index):
		var region: Dictionary = _index.regions[index]
		if focus == Vector2.INF:
			focus = Vector2(region.cx, region.cy)
		name = continents.continent_at(focus, index)
	if name != "":
		area = continents.regions[name][index].bounds
	var center := area.get_center()
	var extent := area.grow(3.0).size
	var z := clampf(minf(size.x / extent.x, size.y / extent.y), _fit_zoom, MAX_ZOOM)
	if animated:
		_animate_to(center, z)
	else:
		_camera = _bounded_camera(center, z)
		_zoom = z
		_anim = false
	_show_region(index, name)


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
	var bubble: int = -1 if parcels_visible() else _bubble_at(screen_pos)
	if bubble >= 0:
		return bubble
	if not BiomeMap.load_default().is_land(world_pos.x, -world_pos.y):
		return -1
	if not continents.names.is_empty():
		var plot := _atlas_plot_at(world_pos)
		return int(plot.get("region", -1))
	var index: int = WorldGenerator.region_for_block(_rules, world_pos.x, -world_pos.y)
	return index if _index.by_region.has(index) else -1


func _atlas_plot_at(point: Vector2) -> Dictionary:
	var nearby := _index.parcel_at(point, 4.0)
	var ink := _detail_ink()
	if nearby >= 0 and ink.contains_point(_index.parcels[nearby].id, point):
		return _index.parcels[nearby]
	# Frontières continentales, îles et coupure du méridien : le contour fait foi.
	var retired := {}
	for pid: int in ink.plots_near(point):
		if ink.contains_point(pid, point):
			if _plots_by_id.has(pid):
				return _plots_by_id[pid]
			if retired.is_empty():
				retired = _retired_by_id.get(pid, {})
	return retired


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
		_show_region(_zoom_region, continents.continent_at(_zoom_world, _zoom_region))
	elif factor < 1.0 and _open_region >= 0 and _zoom <= maxf(_min_zoom, _region_fit_zoom(_open_region) * REGION_EXIT_RATIO):
		close_region(false)
	if _open_region < 0:
		if _zoom <= _fit_zoom * 1.05:
			continent_parcels = false
			_set_continent("")
		elif continent.is_empty() and _zoom_region >= 0 and _zoom >= _fit_zoom * 1.25:
			_set_continent(continents.continent_at(_zoom_world, _zoom_region))
	queue_redraw()


## Parcelles possédées par le joueur (id -> id d'entreprise), affichées avec un liseré doré.
func set_owned(owned: Dictionary) -> void:
	_owned = owned
	queue_redraw()


## État d'acquisition des parcelles de la région ouverte (pour les distinguer d'un coup d'œil).
func set_status(status: Dictionary) -> void:
	_status = status
	queue_redraw()


## Filtre de la vue région : une parcelle disparaît (ni dessinée, ni touchable) si son état ("owned", "buyable", "auction",
## "locked") ou sa rareté est masqué, ou si tous ses types (famille, et seconde famille s'il y en a une) le sont.
## La parcelle sélectionnée reste visible.
func set_filter(filters: Dictionary) -> void:
	_filters = filters
	_pies.clear()   # le camembert des bulles suit le filtre (type, rareté)
	if _hover_parcel >= 0 and _is_hidden(_hover_parcel):
		_hover_parcel = -1
	queue_redraw()


func _is_hidden(index: int) -> bool:
	if _filters.is_empty() or index == _selected:
		return false
	var d: Dictionary = _index.parcels[index]
	var pid: int = int(d["id"])
	var key := "owned" if _owned.has(pid) else str(_status.get(pid, ""))
	return ParcelFilter.hides(_filters, "auction" if key == "player_auction" else key, str(d["rarity"]), str(d["family"]), str(d.get("family2", "")))


## La recherche manipule le numéro persistant. Le dessin et les outils de cadrage utilisent un indice.
func focus_parcel_by_id(pid: int) -> void:
	var index := _index.parcels.find_custom(func(plot: Dictionary) -> bool: return int(plot.id) == pid)
	focus_parcel(index)


## Centre la carte sur une parcelle (indice), ouvre sa région, la sélectionne et émet le signal.
func focus_parcel(index: int, zoom: float = 90.0) -> void:
	_zoom_pointer = Vector2.INF
	if index < 0 or index >= _index.parcels.size():
		return
	var d: Dictionary = _index.parcels[index]
	var name := str(d.get("continent", ""))
	if _open_region != int(d.region) or name != continent:
		_show_region(int(d.region), name)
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
	_anim_last_ms = Time.get_ticks_msec()
	_anim_elapsed = 0.0
	_anim_from_camera = _camera
	_anim_from_zoom = _zoom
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
	# Le chargement du cadastre peut coûter une image lors du premier passage.
	# Le temps réel borne la durée du trajet même sur une grande étendue continentale.
	var now := Time.get_ticks_msec()
	_anim_elapsed += maxf(delta, (now - _anim_last_ms) / 1000.0)
	_anim_last_ms = now
	var progress := minf(_anim_elapsed / 0.8, 1.0)
	var w := 1.0 - pow(1.0 - progress, 3.0)
	_camera = _anim_from_camera.lerp(_target_camera, w)
	_zoom = exp(lerpf(log(_anim_from_zoom), log(_target_zoom), w))
	_camera = _bounded_camera(_camera, _zoom)
	if progress >= 1.0:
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


static func _bubble_radius(region: Dictionary) -> float:
	return clampf(14.0 + sqrt(float(int(region["available_count"]))) * 1.1, 17.0, 38.0)


## Répartition (fixe) des parcelles de la région par métier, dans l'ordre des métiers.
func _pie_of(region_index: int) -> Array:
	if _pies.has(region_index):
		return _pies[region_index]
	var counts: Dictionary = {}
	var total: int = 0
	var members: PackedInt32Array = _index.by_region[region_index] if continent.is_empty() else continents.regions[continent][region_index].members
	for i in members:
		var pd: Dictionary = _index.parcels[i]
		if ParcelFilter.hides(_filters, "", str(pd["rarity"]), str(pd["family"]), str(pd.get("family2", ""))):
			continue   # type / rareté masqués : ces parcelles ne comptent plus dans le camembert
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


func _draw_pie(layer: CanvasItem, c: Vector2, r: float, slices: Array) -> void:
	var a0: float = -PI / 2.0
	for s in slices:
		var frac: float = float((s as Array)[1])
		var a1: float = a0 + TAU * frac
		var steps: int = maxi(3, int(ceil(frac * 36.0)))
		var pts := PackedVector2Array([c])
		for k in steps + 1:
			var a: float = lerpf(a0, a1, float(k) / float(steps))
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		layer.draw_colored_polygon(pts, (s as Array)[0])
		a0 = a1





func _bubble_at(screen_pos: Vector2) -> int:
	var regions := _bubble_regions()
	for i in range(regions.size() - 1, -1, -1):
		var r: Dictionary = regions[i]
		if int(r["available_count"]) <= 0:
			continue
		var c: Vector2 = _world_to_screen(Vector2(float(r["cx"]), float(r["cy"])))
		if c.distance_to(screen_pos) <= _bubble_radius(r) + 14.0:
			return int(r.index)
	return -1


func _parcel_radius_px() -> float:
	return clampf(_zoom * 0.36, 14.0, 28.0)


func _parcel_at_screen(pos: Vector2) -> int:
	var found: int = _parcel_at_screen_any(pos)
	return -1 if found >= 0 and _is_hidden(found) else found


func _parcel_at_screen_any(pos: Vector2) -> int:
	var reach: float = (_parcel_radius_px() + 16.0) / _zoom
	var point := _screen_to_world(pos)
	var marker := _index.parcel_at(point, reach, _open_region, continent if continent_parcels else "")
	if marker >= 0 or not parcels_visible() or _zoom < 14:
		return marker
	return _detail_ink().cell_at(point, _index.parcels, _parcel_indices())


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
	if not parcels_visible():
		_hover_bubble = _bubble_at(pos)
		_hover_parcel = -1
	else:
		_hover_bubble = -1
		_hover_parcel = _parcel_at_screen(pos)
	if old_parcel != _hover_parcel or old_bubble != _hover_bubble:
		queue_redraw()


func _click_at(pos: Vector2) -> void:
	if not parcels_visible():
		var b: int = _bubble_at(pos)
		if b >= 0:
			open_region(b, true, _screen_to_world(pos))
		elif continent.is_empty():
			var point := _screen_to_world(pos)
			if BiomeMap.load_default().is_land(point.x, -point.y):
				show_continent(str(_atlas_plot_at(point).get("continent", "")))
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
		_set_continent(str(_index.parcels[i].get("continent", "")))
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
	if _anim or not parcels_visible() or _index == null:
		return
	if _zoom < ENTER_ZOOM * 0.7:
		_auto_latched = false
		return
	if _auto_latched or _zoom < ENTER_ZOOM:
		return
	var i: int = _index.parcel_at(_camera, (_parcel_radius_px() * 2.0) / _zoom, _open_region, continent if continent_parcels else "")
	if i >= 0:
		_auto_latched = true
		parcel_zoomed.emit(_index.parcels[i])


func _draw() -> void:
	_check_auto_enter.call_deferred()
	_ocean.set_shader_parameter("northwest", _screen_to_world(Vector2.ZERO))
	_ocean.set_shader_parameter("extent", size / _zoom)
	_ocean.set_shader_parameter("grid_degrees", 15.0 if _zoom < 14 else pow(2.0, floorf(log(92.0 / _zoom) / log(2.0))))
	_ocean.set_shader_parameter("overview", _zoom < 14.0)
	draw_texture_rect(OVERVIEW, Rect2(Vector2.ZERO, size), false)
	if _land_layer:
		_update_land_layer()
		_ov.queue_redraw()


func _detail_ink() -> AtlasInk:
	if _ink == null:
		_ink = AtlasInk.new()
	return _ink


func _update_land_layer() -> void:
	_land_layer.visible = _zoom >= 14.0 and not _index.regions.is_empty()
	if not _land_layer.visible:
		_land_settle.stop()
		return
	# Les tracés restent en coordonnées du monde. Godot déplace le calque entre deux préparations.
	_land_layer.position = size / 2.0 - _camera * _zoom
	_land_layer.scale = Vector2.ONE * _zoom
	var view := Rect2(_screen_to_world(Vector2.ZERO), size / _zoom)
	var group := continent if continent_parcels else ""
	var new_scale := _zoom > _land_zoom * 1.3 or _zoom < _land_zoom / 1.3
	var new_boundaries := _land_region != _open_region or _land_continent != group or _land_selection != _selected
	if new_scale or new_boundaries or not _land_view.encloses(view):
		_land_region = _open_region
		_land_continent = group
		_land_selection = _selected
		_land_zoom = _zoom
		_land_view = Rect2(view.position - view.size * 0.12, view.size * 1.24)
		_land_layer.queue_redraw()
	if not is_equal_approx(_land_zoom, _zoom):
		_land_settle.start()

func _settle_land() -> void:
	if _land_layer.visible and not is_equal_approx(_land_zoom, _zoom):
		_land_zoom = _zoom
		_land_layer.queue_redraw()

func _paint_land(l: Layer) -> void:
	if not _land_view.has_area():
		return
	var ink := _detail_ink()
	ink.paint(l, _land_view, _land_zoom)
	if parcels_visible():
		ink.boundaries(l, _index.parcels, _parcel_indices(), _land_view, _land_zoom, _selected)


## Surcouche : bulles de régions et parcelles.
func _paint_overlay(_l: Layer) -> void:
	_marker_layer.visible = parcels_visible()
	_bubble_layer.visible = not _marker_layer.visible
	if _index.regions.is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	if not parcels_visible():
		_draw_bubbles()
	else:
		_draw_parcels(font)


func _draw_bubbles() -> void:
	var groups: Dictionary = {} if continent.is_empty() else continents.regions[continent]
	for i in _index.regions.size():
		var bubble := _bubble_layer.get_child(i) as RegionBubble
		var region: Dictionary = _index.regions[i] if continent.is_empty() else groups.get(i, {})
		if region.is_empty() or int(region.available_count) <= 0:
			bubble.hide()
			continue
		var center := _world_to_screen(Vector2(region.cx, region.cy))
		bubble.visible = Rect2(Vector2.ZERO, size).grow(60.0).has_point(center)
		if bubble.visible:
			bubble.position = center
			bubble.configure(region, _pie_of(i), i == _hover_bubble, _zoom >= 11.0)


func _draw_bubble(bubble: RegionBubble) -> void:
	var c := Vector2.ZERO
	var rad := bubble.radius
	var hot := bubble.hot
	var count := bubble.count
	var rr: float = rad + (3.0 if hot else 0.0)
	bubble.draw_circle(c + Vector2(0, 4), rr + 2.0, Color(0, 0, 0, 0.35))
	bubble.draw_colored_polygon(PackedVector2Array([c + Vector2(-rr * 0.5, rr * 0.7), c + Vector2(rr * 0.5, rr * 0.7), c + Vector2(0, rr + 11.0)]), Color("#0a1226"))
	bubble.draw_circle(c, rr + 3.0, Color("#0a1226"))
	bubble.draw_circle(c, rr, Color("#16315a"))
	var pie := bubble.pie
	if pie.is_empty():
		bubble.draw_circle(c, rr, Color("#21457d") if hot else Color("#16315a"))
	else:
		_draw_pie(bubble, c, rr, pie)
	if hot:
		bubble.draw_arc(c, rr + 1.0, 0.0, TAU, 28, Color(1, 1, 1, 0.9), 3.0, true)
	bubble.draw_arc(c, rr - 1.0, PI * 1.1, PI * 1.9, 20, Color(1, 1, 1, 0.25), 3.0, true)
	var txt: String = str(count)
	var fs: int = 22 if count < 1000 else 17
	var bf: Font = UiTheme.bold_font()
	var tp: Vector2 = c + Vector2(-rad, fs * 0.36)
	bubble.draw_string_outline(bf, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, fs, 6, Color("#0a1226"))
	bubble.draw_string(bf, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, fs, Color.WHITE)
	if bubble.label_visible:
		var name_text := bubble.region_name
		bubble.draw_string_outline(UiTheme.bold_font(), c + Vector2(-90, rad + 18), name_text, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, 5, Color("#0a1226"))
		bubble.draw_string(UiTheme.bold_font(), c + Vector2(-90, rad + 18), name_text, HORIZONTAL_ALIGNMENT_CENTER, 180, 15, Color.WHITE)


func _draw_parcels(font: Font) -> void:
	var top_left: Vector2 = _screen_to_world(Vector2.ZERO)
	var bottom_right: Vector2 = _screen_to_world(size)
	var margin: float = 40.0 / _zoom
	var view_rect := Rect2(top_left - Vector2(margin, margin), (bottom_right - top_left) + Vector2(margin, margin) * 2.0)
	var rad: float = _parcel_radius_px()
	var list := _parcel_indices()
	var visible_markers := {}
	for i in list:
		var plot: Dictionary = _index.parcels[i]
		var point := Vector2(plot.x, plot.y)
		if not view_rect.has_point(point) or _is_hidden(i):
			continue
		var marker: ParcelMarker = _markers.get(i)
		if marker == null:
			marker = ParcelMarker.new()
			marker.draw.connect(_draw_parcel_marker.bind(marker, plot))
			_marker_layer.add_child(marker)
		var pid := int(plot.id)
		var state := "owned" if _owned.has(pid) else str(_status.get(pid, ""))
		if _status.get(pid) == "player_auction":
			state = "player_auction"
		marker.place(_world_to_screen(point), rad, state)
		if marker.get_index() != visible_markers.size():
			_marker_layer.move_child(marker, visible_markers.size())
		visible_markers[i] = marker
	for i in _markers:
		if not visible_markers.has(i):
			_markers[i].hide()
			_markers[i].queue_free()
	_markers = visible_markers
	if _zoom >= NAMES_ZOOM:
		_draw_names(list, font, rad)
	if _hover_parcel >= 0 and _hover_parcel != _selected:
		_ring(_hover_parcel, rad + 9.0, Color(1, 1, 1, 0.7), 2.0)
	if _selected >= 0:
		_ring(_selected, rad + 10.0, Color.WHITE, 3.5)


## Les libellés proches restent en pixels écran et laissent de la place au repère sélectionné.
func _draw_names(indices: PackedInt32Array, font: Font, radius: float) -> void:
	var occupied: Array[Rect2] = []
	var viewport := Rect2(Vector2.ZERO, size)
	var font_size := UiTheme.fs(16, 11)
	for index in indices:
		if index == _selected or index == _hover_parcel or _is_hidden(index):
			continue
		var plot: Dictionary = _index.parcels[index]
		if not plot.has("name"):
			continue
		var center := _world_to_screen(Vector2(plot.x, plot.y)) + Vector2.DOWN * (radius + 4)
		if not viewport.has_point(center):
			continue
		var text := str(plot.name)
		var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var box := Rect2(center - Vector2(extent.x * 0.5, 0), extent).grow(2)
		if occupied.any(func(other: Rect2) -> bool: return other.intersects(box)):
			continue
		occupied.append(box)
		var baseline := box.position + Vector2(2, font.get_ascent(font_size))
		_ov.draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 3, Color("#f3ead4"))
		_ov.draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UiTheme.NAVY_DARK)


func _draw_parcel_marker(layer: ParcelMarker, d: Dictionary) -> void:
	var c := Vector2.ZERO
	var rad := layer.radius
	var state := layer.status
	var rarity := str(d.rarity)
	var bold := UiTheme.bold_font()
	var dim: float = 0.42 if state == "locked" else 1.0
	var col1: Color = FAMILY_COLORS.get(d["family"], Color.GRAY)
	col1.a = dim
	layer.draw_circle(c + Vector2(0, 2.0), rad + 1.0, Color(0, 0, 0, 0.4 * dim))
	# Halo d'état : achetable (vert), enchère (orange), à toi (or).
	match state:
		"owned":
			layer.draw_circle(c, rad + 7.0, Color(UiTheme.GOLD, 0.4))
			layer.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.GOLD, 4.0, true)
		"buyable":
			layer.draw_circle(c, rad + 7.0, Color(UiTheme.GREEN, 0.35))
			layer.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.GREEN, 3.5, true)
		"player_auction":
			layer.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.ORANGE, 3.0, true)
			layer.draw_arc(c, rad + 9.0, 0.0, TAU, 36, UiTheme.GOLD if _owned.has(int(d.id)) else Color("#81dbcf"), 2.0, true)
		"auction":
			layer.draw_arc(c, rad + 5.0, 0.0, TAU, 36, UiTheme.ORANGE, 3.0, true)
	layer.draw_circle(c, rad, col1)
	if str(d["family2"]) != "":
		var col2: Color = FAMILY_COLORS.get(d["family2"], Color.GRAY)
		col2.a = dim
		var half := PackedVector2Array()
		for k in 17:
			var a: float = -PI / 2.0 + PI * float(k) / 16.0
			half.append(c + Vector2(cos(a), sin(a)) * rad)
		layer.draw_colored_polygon(half, col2)
		layer.draw_line(c + Vector2(0, -rad), c + Vector2(0, rad), Color("#0a1226", dim), 2.0)
		if rad >= 12.0:
			_draw_glyph(layer, str(d["family"]), c + Vector2(-rad * 0.45, 0), rad * 0.34, dim)
			_draw_glyph(layer, str(d["family2"]), c + Vector2(rad * 0.45, 0), rad * 0.34, dim)
	elif rad >= 10.0:
		_draw_glyph(layer, str(d["family"]), c, rad * 0.55, dim)
	layer.draw_arc(c, rad + 1.5, 0.0, TAU, 28, Color("#0a1226", 0.85 * dim), 2.5, true)
	var ring_w: float = 3.5 if rarity in ["S", "A", "B"] else 2.0
	layer.draw_arc(c, rad, 0.0, TAU, 28, Color(RARITY_COLORS[rarity], dim), ring_w, true)
	# Badge de rareté (coin bas-droit) : carré arrondi coloré, lettre blanche cernée de sombre.
	if rad >= 9.0:
		var bdim: float = maxf(dim, 0.92)   # même sur une parcelle verrouillée, la rareté reste lisible
		var br: float = maxf(8.5, rad * 0.5)
		var bp: Vector2 = c + Vector2(rad * 0.78, rad * 0.78)
		layer.draw_style_box(rarity_box(rarity, bdim), Rect2(bp - Vector2(br, br), Vector2(br, br) * 2.0))
		var letter_size: int = int(br * 1.3)
		var letter_pos: Vector2 = bp + Vector2(-br, br * 0.42)
		layer.draw_string_outline(bold, letter_pos, rarity, HORIZONTAL_ALIGNMENT_CENTER, br * 2.0, letter_size, 4, Color("#0a1226", bdim))
		layer.draw_string(bold, letter_pos, rarity, HORIZONTAL_ALIGNMENT_CENTER, br * 2.0, letter_size, Color(1, 1, 1, bdim))


## Pictogramme du métier (blanc, contour sombre), centré sur c, d'échelle s.
func _draw_glyph(layer: CanvasItem, family: String, c: Vector2, s: float, alpha: float) -> void:
	var fill := Color(1, 1, 1, alpha)
	var line := Color("#0a1226", alpha)
	match family:
		"agriculture":
			var pts := PackedVector2Array()
			for k in 16:
				var a: float = TAU * float(k) / 16.0
				var v := Vector2(cos(a) * 1.0, sin(a) * 0.5).rotated(-PI / 4.0)
				pts.append(c + v * s)
			_glyph_poly(layer, pts, fill, line)
		"extraction":
			_glyph_poly(layer, _pts(c, s, [[-1, 0.8], [-0.2, -0.8], [0.3, 0.0], [0.6, -0.4], [1, 0.8]]), fill, line)
		"transformation":
			_glyph_poly(layer, _pts(c, s, [[-0.3, -0.9], [0.3, -0.9], [0.3, -0.2], [0.9, 0.8], [-0.9, 0.8], [-0.3, -0.2]]), fill, line)
		"manufacturing":
			for k in 8:
				var a: float = TAU * float(k) / 8.0
				layer.draw_circle(c + Vector2(cos(a), sin(a)) * s * 0.85, s * 0.26, fill)
			layer.draw_circle(c, s * 0.7, fill)
			layer.draw_circle(c, s * 0.28, line)
		"commerce":
			_glyph_poly(layer, _pts(c, s, [[-1, -0.1], [0, -0.95], [1, -0.1]]), fill, line)
			_glyph_poly(layer, _pts(c, s, [[-0.7, -0.1], [0.7, -0.1], [0.7, 0.85], [-0.7, 0.85]]), fill, line)
		_:
			_glyph_poly(layer, _pts(c, s, [[-0.75, -0.75], [0.75, -0.75], [0.75, 0.75], [-0.75, 0.75]]), fill, line)
			layer.draw_rect(Rect2(c - Vector2(s, s) * 0.3, Vector2(s, s) * 0.6), line)


func _pts(c: Vector2, s: float, raw: Array) -> PackedVector2Array:
	var v := PackedVector2Array()
	for p in raw:
		v.append(c + Vector2(float((p as Array)[0]), float((p as Array)[1])) * s)
	return v


func _glyph_poly(layer: CanvasItem, pts: PackedVector2Array, fill: Color, line: Color) -> void:
	layer.draw_colored_polygon(pts, fill)
	var o: PackedVector2Array = pts.duplicate()
	o.append(pts[0])
	layer.draw_polyline(o, line, 1.5, true)


func _ring(index: int, radius: float, color: Color, width: float) -> void:
	var d: Dictionary = _index.parcels[index]
	var c: Vector2 = _world_to_screen(Vector2(float(d["x"]), float(d["y"])))
	_ov.draw_arc(c, radius, 0.0, TAU, 32, color, width, true)
	var label := ParcelAtlas.title(d)
	var font := UiTheme.bold_font()
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
	var pos := Vector2(clampf(c.x - label_width * 0.5, 6, maxf(6, size.x - label_width - 6)), c.y - radius - 7)
	_ov.draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 5, UiTheme.NAVY_DARK)
	_ov.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, UiTheme.TEXT)
