class_name AtlasInk
extends RefCounted
## Chaque tuile rassemble les aplats pair-impair précalculés, puis les traits à largeur écran.
const ROOT := "res://empire/atlas/"
const ORIGIN := Vector2(-180, -84)
const STEP := 8
const CACHE_SIZE := 96
var _tiles: Dictionary
var _offsets: Dictionary
var _shapes: Dictionary
var _fills: FileAccess
var _palette := PackedColorArray()
var _cache: Dictionary = {}
# Les commandes de dessin gardent un RID. Une vue large peut dépasser le cache de 96 tuiles.
var _drawn_tiles: Array[Dictionary] = []
var _cadastre: Dictionary = {}
var _biomes := BiomeMap.load_default()

func _init() -> void:
	_tiles = DataLoader.load_json(ROOT + "tuiles.json").tiles
	_shapes = DataLoader.load_json(ROOT + "parcelles.json")
	_offsets = DataLoader.load_json(ROOT + "fills.json")
	_fills = FileAccess.open(ROOT + "fills.bin", FileAccess.READ)
	for biome: Dictionary in DataLoader.load_json(ROOT + "monde.json").biomes:
		_palette.append(Color(biome.color))
	_palette.append(Color("#b4b88e"))
	_palette.append(Color("#587b79"))

func _tile(key: String, origin: Vector2) -> Dictionary:
	if _cache.has(key):
		return _cache[key]
	var data: Dictionary = _tiles[key]
	var tile := {"mesh": ArrayMesh.new()}
	var colors := PackedColorArray()
	var points := PackedVector2Array()
	var offset: Array = _offsets[key]
	_fills.seek(int(offset[0]))
	var bytes := _fills.get_buffer(int(offset[1]))
	var cursor := 0
	while cursor < bytes.size():
		var ink := _palette[bytes[cursor]]
		var count := bytes.decode_u32(cursor + 1)
		cursor += 5
		for i in count:
			points.append(origin + Vector2(bytes.decode_u16(cursor), bytes.decode_u16(cursor + 2)) / 1000)
			colors.append(ink)
			cursor += 4
	if not points.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_COLOR] = colors
		tile.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	for layer in ["coasts", "rivers", "lakeEdges"]:
		var lines := []
		for ring: Array in data.get(layer, []):
			var line := PackedVector2Array()
			for k in range(0, ring.size(), 2):
				line.append(ORIGIN + Vector2(ring[k], ring[k+1]) / 1000)
			if line.size() >= 2:
				lines.append(line)
		tile[layer] = lines
	if _cache.size() >= CACHE_SIZE:
		_cache.erase(_cache.keys()[0])
	_cache[key] = tile
	return tile

func paint(layer: CanvasItem, view: Rect2, zoom: float) -> void:
	var start := Vector2i(((view.position - ORIGIN) / STEP).floor()).max(Vector2i.ZERO)
	var finish := Vector2i(((view.end - ORIGIN) / STEP).floor()).min(Vector2i(44,17))
	_drawn_tiles.clear()
	for y in range(start.y, finish.y + 1):
		for x in range(start.x, finish.x + 1):
			var key := "%d,%d" % [x,y]
			if _tiles.has(key):
				_drawn_tiles.append(_tile(key, ORIGIN + Vector2(x,y) * STEP))
	for tile: Dictionary in _drawn_tiles:
		for line: PackedVector2Array in tile.coasts:
			layer.draw_polyline(line, Color("#426566"), 8 / zoom, true)
	for tile: Dictionary in _drawn_tiles:
		if tile.mesh.get_surface_count():
			layer.draw_mesh(tile.mesh, null)
	_relief(layer, view, zoom)
	for tile: Dictionary in _drawn_tiles:
		for line: PackedVector2Array in tile.coasts:
			layer.draw_polyline(line, Color("#536653"), 1.1 / zoom, true)
		for line: PackedVector2Array in tile.lakeEdges:
			layer.draw_polyline(line, Color("#3a6060"), 0.9 / zoom, true)
		for line: PackedVector2Array in tile.rivers:
			layer.draw_polyline(line, Color("#517b7a"), clampf(0.65 + zoom * 0.011, 0.8, 2.5) / zoom, true)

func _relief(layer: CanvasItem, view: Rect2, zoom: float) -> void:
	var spacing := pow(2.0, floorf(log(52.0 / zoom) / log(2.0)))
	for j in range(floori(view.position.y / spacing) - 1, ceili(view.end.y / spacing)):
		for i in range(floori(view.position.x / spacing) - 1, ceili(view.end.x / spacing)):
			var h := absi(hash(Vector2i(i,j)))
			var p := (Vector2(i,j) + Vector2(h % 97, (h >> 8) % 97) / 97.0) * spacing
			var biome := _biomes.biome_at(p.x, -p.y)
			var u := 1.0 / zoom
			if biome == 10:
				var peak := p - Vector2(0, 7 + h % 5) * u
				layer.draw_colored_polygon(PackedVector2Array([p - Vector2(9,0)*u,peak,p + Vector2(8,0)*u]), Color("#dcd8bb"))
				layer.draw_polyline(PackedVector2Array([p - Vector2(9,0)*u,peak,p + Vector2(8,0)*u]), Color("#747762"), u, true)
			elif biome in [3,4,8,9]:
				layer.draw_line(p, p + Vector2.DOWN*3*u, Color("#4c6950"), u, true)
				layer.draw_circle(p + Vector2.UP * 1.5 * u, 2.3*u, Color("#5d805b"), true, -1, true)
			elif biome in [7,11]:
				layer.draw_polyline(PackedVector2Array([p-Vector2(7,0)*u,p-Vector2(1,2.5)*u,p+Vector2(7,0)*u]), Color("#aa8c61"), u, true)

func _cell(pid: String) -> Dictionary:
	if _cadastre.has(pid):
		return _cadastre[pid]
	var rings := []
	var bounds := Rect2()
	for path in str(_shapes.get(pid, "")).split("M", false):
		var points := PackedVector2Array()
		for pair in path.trim_suffix("Z").split(" ", false):
			var xy := pair.split(",")
			var p := ORIGIN + Vector2(float(xy[0]), float(xy[1]))
			bounds = Rect2(p, Vector2.ZERO) if points.is_empty() and rings.is_empty() else bounds.expand(p)
			points.append(p)
		if points.size() > 2:
			points.append(points[0])
			rings.append(points)
	var cell := {"bounds": bounds, "rings": rings}
	_cadastre[pid] = cell
	return cell

func cell_at(point: Vector2, plots: Array, indices: PackedInt32Array) -> int:
	for i in indices:
		var cell := _cell(str(plots[i].id))
		if not cell.bounds.has_point(point):
			continue
		var inside := false
		for ring: PackedVector2Array in cell.rings:
			if Geometry2D.is_point_in_polygon(point, ring):
				inside = not inside
		if inside:
			return i
	return -1

func boundaries(layer: CanvasItem, plots: Array, indices: PackedInt32Array, view: Rect2, zoom: float, selected: int) -> void:
	for i in indices:
		var cell := _cell(str(plots[i].id))
		if view.intersects(cell.bounds):
			var color := Color("#7d643c") if selected == i else Color("#574c34ab")
			var width := 2.0 if selected == i else 1.15
			for ring: PackedVector2Array in cell.rings:
				layer.draw_polyline(ring, color, width / zoom, true)
