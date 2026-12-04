class_name MapContinents
extends RefCounted
## Chaque parcelle contribue au cadrage et à la pastille de sa région dans son propre continent.
var bounds: Dictionary[String, Rect2] = {}
var regions: Dictionary = {}
var names: Array = []
var _plots: Array
var members: Dictionary[String, PackedInt32Array] = {}


func _init(index: WorldIndex) -> void:
	_plots = index.parcels
	for i in index.parcels.size():
		var plot: Dictionary = index.parcels[i]
		var continent := str(plot.get("continent", ""))
		if continent.is_empty():
			continue
		var point := Vector2(plot.x, plot.y)
		var ri := int(plot.region)
		if not regions.has(continent):
			regions[continent] = {}
			members[continent] = PackedInt32Array()
			bounds[continent] = Rect2(point, Vector2.ZERO)
		members[continent].append(i)
		bounds[continent] = bounds[continent].expand(point)
		var groups: Dictionary = regions[continent]
		if not groups.has(ri):
			groups[ri] = {"index":ri, "name":index.regions[ri].name, "bounds":Rect2(point, Vector2.ZERO),
				"members":PackedInt32Array(), "cx":index.regions[ri].cx, "cy":index.regions[ri].cy, "available_count":0}
		var group: Dictionary = groups[ri]
		group.members.append(i)
		group.bounds = group.bounds.expand(point)
	for name: String in regions:
		bounds[name] = _framing_bounds(bounds[name], members[name])
		for group: Dictionary in regions[name].values():
			group.bounds = _framing_bounds(group.bounds, group.members)
	names = bounds.keys()
	names.sort()


## Le planisphère est coupé à 180°. Cadrer la partie principale, en gardant les îles
## de l’autre bord accessibles au déplacement et à la recherche.
func _framing_bounds(area: Rect2, indices: PackedInt32Array) -> Rect2:
	if area.size.x <= 180.0:
		return area
	var longitudes := PackedFloat32Array()
	for i in indices:
		longitudes.append(_plots[i].x)
	longitudes.sort()
	var middle := longitudes[longitudes.size() >> 1]
	var frame := Rect2()
	var first := true
	for i in indices:
		var point := Vector2(_plots[i].x, _plots[i].y)
		if absf(point.x - middle) <= 180.0:
			frame = Rect2(point, Vector2.ZERO) if first else frame.expand(point)
			first = false
	return frame


func nearest_plot(point: Vector2, region: int = -1, continent: String = "") -> Dictionary:
	var nearest := {}
	var distance := INF
	for plot: Dictionary in _plots:
		if region >= 0 and int(plot.region) != region:
			continue
		if continent != "" and plot.get("continent", "") != continent:
			continue
		var squared := point.distance_squared_to(Vector2(plot.x, plot.y))
		if squared < distance:
			distance = squared
			nearest = plot
	return nearest


func continent_at(point: Vector2, region: int = -1) -> String:
	return str(nearest_plot(point, region).get("continent", ""))
