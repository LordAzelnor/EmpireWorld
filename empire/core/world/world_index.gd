class_name WorldIndex
extends RefCounted
## Index spatial d'un monde généré : retrouve une parcelle à partir d'un point (clic) et
## donne l'emprise totale. Logique pure, testable sans interface.

const CELL: float = 4.0

var parcels: Array = []
var regions: Array = []
var bounds: Rect2 = Rect2()
var by_region: Dictionary = {}
var _grid: Dictionary = {}


static func from_world(world: Dictionary) -> WorldIndex:
	var index := WorldIndex.new()
	index.parcels = world.get("parcels", [])
	index.regions = world.get("regions", [])
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for i in index.parcels.size():
		var d: Dictionary = index.parcels[i]
		var x: float = float(d["x"])
		var y: float = float(d["y"])
		min_p = Vector2(minf(min_p.x, x), minf(min_p.y, y))
		max_p = Vector2(maxf(max_p.x, x), maxf(max_p.y, y))
		var key: Vector2i = _cell_of(x, y)
		if not index._grid.has(key):
			index._grid[key] = PackedInt32Array()
		var list: PackedInt32Array = index._grid[key]
		list.append(i)
		index._grid[key] = list
	if not index.parcels.is_empty():
		index.bounds = Rect2(min_p - Vector2.ONE, (max_p - min_p) + Vector2(2, 2))
	index.by_region = {}
	for i in index.parcels.size():
		var r: int = int((index.parcels[i] as Dictionary)["region"])
		if not index.by_region.has(r):
			index.by_region[r] = PackedInt32Array()
		var lst: PackedInt32Array = index.by_region[r]
		lst.append(i)
		index.by_region[r] = lst
	return index


static func _cell_of(x: float, y: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(y / CELL))


## Indice (dans parcels) de la parcelle la plus proche du point, à moins de `max_dist`
## (unités carte = degrés), ou -1. Si `only_region` >= 0, ignore les autres régions.
func parcel_at(point: Vector2, max_dist: float = 0.5, only_region: int = -1, only_continent: String = "") -> int:
	var c: Vector2i = _cell_of(point.x, point.y)
	var best: int = -1
	var best_d: float = max_dist * max_dist
	var reach: int = int(ceil(max_dist / CELL))
	for dx in range(-reach, reach + 1):
		for dy in range(-reach, reach + 1):
			var key := Vector2i(c.x + dx, c.y + dy)
			if not _grid.has(key):
				continue
			for i in (_grid[key] as PackedInt32Array):
				var d: Dictionary = parcels[i]
				if only_region >= 0 and int(d["region"]) != only_region:
					continue
				if only_continent != "" and d.get("continent", "") != only_continent:
					continue
				var dist: float = point.distance_squared_to(Vector2(float(d["x"]), float(d["y"])))
				if dist <= best_d:
					best_d = dist
					best = i
	return best


## Emprise (Rect2) des parcelles d'une région.
func region_bounds(region: int) -> Rect2:
	if not by_region.has(region):
		return Rect2()
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for i in (by_region[region] as PackedInt32Array):
		var d: Dictionary = parcels[i]
		min_p = Vector2(minf(min_p.x, float(d["x"])), minf(min_p.y, float(d["y"])))
		max_p = Vector2(maxf(max_p.x, float(d["x"])), maxf(max_p.y, float(d["y"])))
	return Rect2(min_p, max_p - min_p)
