class_name CoastGeometry
extends RefCounted
## Côtes vectorielles lissées (data/coast.json, voir tools/build_coast.py).
## Anneaux en coordonnées carte : x = longitude, y = -latitude (degrés).
## La triangulation est faite une fois au chargement (Geometry2D) ; l'affichage n'a plus
## qu'à dessiner les triangles.

const PATH: String = "res://empire/data/coast.json"

static var _cached: CoastGeometry = null

var land_rings: Array[PackedVector2Array] = []
var lake_rings: Array[PackedVector2Array] = []
var land_vertices: PackedVector2Array = PackedVector2Array()
var land_indices: PackedInt32Array = PackedInt32Array()
var lake_vertices: PackedVector2Array = PackedVector2Array()
var lake_indices: PackedInt32Array = PackedInt32Array()
var failed_rings: int = 0


static func load_default() -> CoastGeometry:
	if _cached == null:
		_cached = from_dict(DataLoader.load_json(PATH))
	return _cached


static func from_dict(d: Dictionary) -> CoastGeometry:
	var g := CoastGeometry.new()
	g.land_rings = _rings(d.get("land", []))
	g.lake_rings = _rings(d.get("lakes", []))
	var land: Dictionary = g._triangulate(g.land_rings)
	g.land_vertices = land["vertices"]
	g.land_indices = land["indices"]
	var lakes: Dictionary = g._triangulate(g.lake_rings)
	g.lake_vertices = lakes["vertices"]
	g.lake_indices = lakes["indices"]
	return g


static func _rings(raw: Array) -> Array[PackedVector2Array]:
	var rings: Array[PackedVector2Array] = []
	for entry in raw:
		var flat: Array = entry
		var ring := PackedVector2Array()
		for i in range(0, flat.size() - 1, 2):
			ring.append(Vector2(float(flat[i]) / 100.0, -float(flat[i + 1]) / 100.0))
		if ring.size() >= 3:
			rings.append(ring)
	return rings


## Triangule chaque anneau ; un anneau qui s'auto-intersecte est d'abord nettoyé (Clipper).
func _triangulate(rings: Array[PackedVector2Array]) -> Dictionary:
	var vertices := PackedVector2Array()
	var indices := PackedInt32Array()
	for ring in rings:
		var tri: PackedInt32Array = Geometry2D.triangulate_polygon(ring)
		if tri.is_empty():
			var fixed: Array[PackedVector2Array] = Geometry2D.offset_polygon(ring, 0.0)
			var any_ok: bool = false
			for piece in fixed:
				if Geometry2D.is_polygon_clockwise(piece):
					continue  # trou : ignoré (les lacs sont dessinés à part)
				var t2: PackedInt32Array = Geometry2D.triangulate_polygon(piece)
				if t2.is_empty():
					continue
				any_ok = true
				var base2: int = vertices.size()
				vertices.append_array(piece)
				for k in t2:
					indices.append(base2 + k)
			if not any_ok:
				failed_rings += 1
			continue
		var base: int = vertices.size()
		vertices.append_array(ring)
		for k in tri:
			indices.append(base + k)
	return {"vertices": vertices, "indices": indices}


## Vrai si le point (lon, lat) est sur la terre ferme vectorielle (anneaux lissés, hors lacs).
func contains_land(lon: float, lat: float) -> bool:
	var p := Vector2(lon, -lat)
	var inside: bool = false
	for ring in land_rings:
		if Geometry2D.is_point_in_polygon(p, ring):
			inside = true
			break
	if not inside:
		return false
	for ring in lake_rings:
		if Geometry2D.is_point_in_polygon(p, ring):
			return false
	return true
