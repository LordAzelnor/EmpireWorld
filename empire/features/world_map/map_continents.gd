class_name MapContinents
extends RefCounted
## Cadrage de chaque continent, avec les formules de la maquette EW-068 : centre, échelle fixe, limites de
## déplacement et mini-carte. Coordonnées du jeu : x = longitude, y = −latitude, en degrés.

const FLATTEN := 0.82          # écrasement vertical de la carte
const SPACING := 104.0         # écart voulu entre deux parcelles voisines, en unités
const MINI_SIZE := Vector2(340, 220)

class Frame:
	var title := ""
	var members := PackedInt32Array()
	var center := Vector2.ZERO
	var scale := Vector2.ONE   # unités par degré
	var limits := Rect2()      # centres de vue permis, x relatif à `center`
	var extent := Rect2()      # toutes les parcelles, x relatif à `center`
	var middle := Vector2.ZERO # centre de la mini-carte
	var mini := Vector2.ONE    # unités de mini-carte par degré

	## Limites élargies juste assez pour que chaque parcelle, même très isolée, puisse entrer dans `room` :
	## la place dégagée autour du centre de l'écran, en degrés.
	func reachable(room: Rect2) -> Rect2:
		var from := limits.position.min(extent.position - room.position)
		return Rect2(from, limits.end.max(extent.end - room.end) - from)

	func clamp_view(at: Vector2, inside: Rect2) -> Vector2:
		var x := clampf(wrapf(at.x - center.x, -180.0, 180.0), inside.position.x, inside.end.x)
		return Vector2(center.x + x, clampf(at.y, inside.position.y, inside.end.y))

var names: Array = []
var frames: Dictionary[String, Frame] = {}
var _points := PackedVector2Array()
var _index: WorldIndex


func _init(index: WorldIndex) -> void:
	_index = index
	for i in index.parcels.size():
		var plot: Dictionary = index.parcels[i]
		_points.append(Vector2(plot.x, plot.y))
		var title := str(plot.get("continent", ""))
		if title.is_empty():
			continue
		if not frames.has(title):
			frames[title] = Frame.new()
			frames[title].title = title
		frames[title].members.append(i)
	names = frames.keys()
	names.sort()
	for frame: Frame in frames.values():
		_fit(frame)


func _fit(frame: Frame) -> void:
	var sum := Vector3.ZERO
	for i in frame.members:
		sum += GlobeView.direction(_points[i].x, -_points[i].y)
	frame.center = Vector2(rad_to_deg(atan2(sum.x, sum.z)), -rad_to_deg(asin(sum.y / sum.length())))
	var narrow := maxf(0.55, cos(deg_to_rad(frame.center.y)))
	var near := PackedFloat64Array()
	for k in range(0, frame.members.size(), 4):
		near.append(_nearest(frame, frame.members[k], Vector2(narrow, FLATTEN)))
	near.sort()
	frame.scale = clampf(SPACING / near[near.size() >> 1], 34.0, 90.0) * Vector2(narrow, FLATTEN)
	var xs := PackedFloat64Array()
	var ys := PackedFloat64Array()
	for i in frame.members:
		xs.append(wrapf(_points[i].x - frame.center.x, -180.0, 180.0))
		ys.append(-_points[i].y)
	xs.sort()
	ys.sort()
	var first := floori(0.005 * (xs.size() - 1))
	var last := floori(0.995 * (xs.size() - 1))
	frame.limits = Rect2(xs[first], -ys[last], xs[last] - xs[first], ys[last] - ys[first])
	frame.extent = Rect2(xs[0], -ys[-1], xs[-1] - xs[0], ys[-1] - ys[0])
	frame.middle = Vector2(frame.center.x, 0) + frame.limits.get_center()
	var mini_narrow := maxf(0.45, cos(deg_to_rad(frame.middle.y)))
	var zoom := minf((MINI_SIZE.x - 20.0) / (frame.limits.size.x * mini_narrow), (MINI_SIZE.y - 20.0) / frame.limits.size.y)
	frame.mini = Vector2(mini_narrow, 1.0) * zoom


## Distance à la parcelle la plus proche du même continent, une fois les axes mis à l'échelle.
func _nearest(frame: Frame, i: int, axes: Vector2) -> float:
	var best := INF
	for reach: float in [4.0, 16.0, 360.0]:
		for j: int in _index.around(_points[i], reach):
			if j != i and _index.parcels[j].get("continent", "") == frame.title:
				var gap := _points[j] - _points[i]
				best = minf(best, (Vector2(wrapf(gap.x, -180.0, 180.0), gap.y) * axes).length())
		if best <= reach * minf(axes.x, axes.y):
			break
	return best
