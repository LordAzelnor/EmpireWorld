class_name WorldIndex
extends RefCounted
## Index spatial d'un monde généré : parcelles proches d'un point et parcelles de chaque région.
## Logique pure, testable sans interface.

const CELL: float = 4.0

var parcels: Array = []
var regions: Array = []
var by_region: Dictionary = {}
var _grid: Dictionary = {}


static func from_world(world: Dictionary) -> WorldIndex:
	var index := WorldIndex.new()
	index.parcels = world.get("parcels", [])
	index.regions = world.get("regions", [])
	for i in index.parcels.size():
		var d: Dictionary = index.parcels[i]
		var x: float = float(d["x"])
		var y: float = float(d["y"])
		var key: Vector2i = _cell_of(x, y)
		if not index._grid.has(key):
			index._grid[key] = PackedInt32Array()
		var list: PackedInt32Array = index._grid[key]
		list.append(i)
		index._grid[key] = list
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


## Rangs des parcelles des cases situées à moins de `reach` degrés du point.
func around(point: Vector2, reach: float) -> PackedInt32Array:
	var from := _cell_of(point.x - reach, point.y - reach)
	var to := _cell_of(point.x + reach, point.y + reach)
	var found := PackedInt32Array()
	for x in range(from.x, to.x + 1):
		for y in range(from.y, to.y + 1):
			found.append_array(_grid.get(Vector2i(x, y), PackedInt32Array()))
	return found
