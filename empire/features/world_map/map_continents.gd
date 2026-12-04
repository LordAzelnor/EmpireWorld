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


## Les régions transcontinentales suivent la parcelle la plus proche du point visé.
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
