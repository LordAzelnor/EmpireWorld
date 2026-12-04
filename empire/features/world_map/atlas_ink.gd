class_name AtlasInk
extends RefCounted
## Chaque tuile rassemble les aplats pair-impair précalculés, puis les traits à largeur écran.
const ROOT := "res://empire/atlas/"
const ORIGIN := Vector2(-180, -84)
const STEP := 8
const CACHE_SIZE := 96
const RELIEF := preload("res://empire/features/world_map/atlas_relief.svg")
var _tiles: Dictionary
var _cell_offsets: PackedInt32Array
var _bounds: Array[Rect2]
var _grid: Dictionary
var _geometry: FileAccess
var _cache: Dictionary = {}
# Une grande fenêtre garde toutes ses tuiles visibles, même au-delà du cache de déplacement.
var _visible_tiles := {}
var _cadastre: Dictionary = {}
var _biomes := BiomeMap.load_default()

func _init() -> void:
	_geometry = FileAccess.open_compressed(ROOT + "geometrie.bin", FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	_geometry.seek(_geometry.get_32())
	var header: Dictionary = _geometry.get_var()
	_grid = header.grid
	_tiles = header.tiles
	_cell_offsets = header.cells
	_bounds = header.bounds

func _tile(key: Vector2i) -> Dictionary:
	if _cache.has(key):
		return _cache[key]
	_geometry.seek(_tiles[key])
	var tile: Dictionary = _geometry.get_var()
	var points: PackedVector2Array = tile.points
	tile.mesh = ArrayMesh.new()
	if not points.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_COLOR] = tile.colors
		tile.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	tile.erase("points")
	tile.erase("colors")
	if _cache.size() >= CACHE_SIZE:
		_cache.erase(_cache.keys()[0])
	_cache[key] = tile
	return tile

func paint(layer: CanvasItem, view: Rect2, zoom: float) -> void:
	var start := Vector2i(((view.position - ORIGIN) / STEP).floor()).max(Vector2i.ZERO)
	var finish := Vector2i(((view.end - ORIGIN) / STEP).floor()).min(Vector2i(44,17))
	var previous := _visible_tiles
	_visible_tiles = {}
	for y in range(start.y, finish.y + 1):
		for x in range(start.x, finish.x + 1):
			var key := Vector2i(x, y)
			if _tiles.has(key):
				_visible_tiles[key] = previous[key] if previous.has(key) else _tile(key)
	var drawn := _visible_tiles.values()
	for tile: Dictionary in drawn:
		for line: PackedVector2Array in tile.coasts:
			layer.draw_polyline(line, Color("#426566"), 8 / zoom, true)
	for tile: Dictionary in drawn:
		if tile.mesh.get_surface_count():
			layer.draw_mesh(tile.mesh, null)
	_relief(layer, view, zoom)
	for tile: Dictionary in drawn:
		for line: PackedVector2Array in tile.coasts:
			layer.draw_polyline(line, Color("#536653"), 1.1 / zoom, true)
		for line: PackedVector2Array in tile.lakeEdges:
			layer.draw_polyline(line, Color("#3a6060"), 0.9 / zoom, true)
		for line: PackedVector2Array in tile.rivers:
			layer.draw_polyline(line, Color("#517b7a"), clampf(0.65 + zoom * 0.011, 0.8, 2.5) / zoom, true)

func _relief(layer: CanvasItem, view: Rect2, zoom: float) -> void:
	var spacing := pow(2.0, floorf(log(52.0 / zoom) / log(2.0)))
	var extent := Vector2(20, 16) / zoom
	var origin := Vector2(10, 12) / zoom
	for j in range(floori(view.position.y / spacing) - 1, ceili(view.end.y / spacing)):
		for i in range(floori(view.position.x / spacing) - 1, ceili(view.end.x / spacing)):
			var h := absi(hash(Vector2i(i,j)))
			var p := (Vector2(i,j) + Vector2(h % 97, (h >> 8) % 97) / 97.0) * spacing
			var biome := _biomes.biome_at(p.x, -p.y)
			var symbol: int
			if biome == 10:
				symbol = h % 5
			elif biome in [3,4,8,9]:
				symbol = 5
			elif biome in [7,11]:
				symbol = 6
			else:
				continue
			layer.draw_texture_rect_region(RELIEF, Rect2(p - origin, extent), Rect2(symbol * 40, 0, 40, 32))

func _rings(pid: int) -> Array:
	if _cadastre.has(pid):
		return _cadastre[pid]
	_geometry.seek(_cell_offsets[pid])
	var rings: Array = _geometry.get_var()
	_cadastre[pid] = rings
	return rings

func plots_near(point: Vector2) -> PackedInt32Array:
	var tile := Vector2i(((point - ORIGIN) / STEP).floor())
	return _grid.get(tile, PackedInt32Array())

func contains_point(pid: int, point: Vector2) -> bool:
	if pid < 1 or pid >= _bounds.size() or not _bounds[pid].has_point(point):
		return false
	var inside := false
	for ring: PackedVector2Array in _rings(pid):
		if Geometry2D.is_point_in_polygon(point, ring):
			inside = not inside
	return inside

func cell_at(point: Vector2, plots: Array, indices: PackedInt32Array) -> int:
	var nearby := plots_near(point)
	for i in indices:
		if nearby.has(plots[i].id) and contains_point(plots[i].id, point):
			return i
	return -1

func boundaries(layer: CanvasItem, plots: Array, indices: PackedInt32Array, view: Rect2, zoom: float, selected: int) -> void:
	for i in indices:
		var pid := int(plots[i].id)
		if pid > 0 and pid < _bounds.size() and view.intersects(_bounds[pid]):
			var color := Color("#7d643c") if selected == i else Color("#574c34ab")
			var width := 2.0 if selected == i else 1.15
			for ring: PackedVector2Array in _rings(pid):
				layer.draw_polyline(ring, color, width / zoom, true)
