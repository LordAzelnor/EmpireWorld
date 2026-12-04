class_name MapContinents
extends RefCounted
## Chaque parcelle contribue au cadrage et à la pastille de sa région dans son propre continent.
var bounds: Dictionary[String, Rect2] = {}
var regions: Dictionary = {}
var names: Array = []


func _init(index: WorldIndex) -> void:
	for i in index.parcels.size():
		var plot: Dictionary = index.parcels[i]
		var continent := str(plot.get("continent", ""))
		if continent.is_empty():
			continue
		var point := Vector2(plot.x, plot.y)
		var ri := int(plot.region)
		if not regions.has(continent):
			regions[continent] = {}
			bounds[continent] = Rect2(point, Vector2.ZERO)
		bounds[continent] = bounds[continent].expand(point)
		var groups: Dictionary = regions[continent]
		if not groups.has(ri):
			groups[ri] = {"index":ri, "name":index.regions[ri].name, "bounds":Rect2(point, Vector2.ZERO),
				"members":PackedInt32Array(), "cx":0.0, "cy":0.0, "available_count":0}
		var group: Dictionary = groups[ri]
		group.members.append(i)
		group.bounds = group.bounds.expand(point)
		group.cx += point.x
		group.cy += point.y
	for groups: Dictionary in regions.values():
		for group: Dictionary in groups.values():
			group.cx /= group.members.size()
			group.cy /= group.members.size()
	names = bounds.keys()
	names.sort()


func nearest(point: Vector2, parcels: Array) -> String:
	var distance := INF
	var name := ""
	for plot: Dictionary in parcels:
		var squared := point.distance_squared_to(Vector2(plot.x, plot.y))
		if squared < distance:
			distance = squared
			name = str(plot.get("continent", ""))
	return name
