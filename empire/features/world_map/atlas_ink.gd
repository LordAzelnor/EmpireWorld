class_name AtlasInk
extends RefCounted
## Limites des parcelles, lues dans geometrie.bin (tools/bake_map_geometry.gd).
## Le fichier est chargé par morceaux pendant l'écran d'ouverture, puis reste en mémoire.

const ROOT := "res://empire/atlas/"
const CHUNK_BYTES := 512 * 1024
var _cell_offsets: PackedInt32Array
var _geometry: FileAccess
var _geometry_size := 0
var _bytes_loaded := 0
var _resident := StreamPeerBuffer.new()
var _cadastre: Dictionary = {}
var _outlines := {}


func _init() -> void:
	_geometry = FileAccess.open_compressed(ROOT + "geometrie.bin", FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if _geometry == null:
		return
	var header_offset := _geometry.get_32()
	if header_offset < 4 or header_offset >= _geometry.get_length():
		return
	_geometry.seek(header_offset)
	var header: Variant = _geometry.get_var()
	if not header is Dictionary or not header.has("cells"):
		return
	_cell_offsets = header.cells
	_geometry_size = _geometry.get_length()


func chunks_to_load() -> int:
	return ceili(float(_geometry_size - _bytes_loaded) / CHUNK_BYTES)


func load_next_chunk() -> bool:
	if _geometry == null:
		return false
	if _bytes_loaded == 0:
		_resident.resize(_geometry_size)
	_geometry.seek(_bytes_loaded)
	var length := mini(CHUNK_BYTES, _geometry_size - _bytes_loaded)
	var data := _geometry.get_buffer(length)
	if data.size() != length or _resident.put_data(data) != OK:
		return false
	_bytes_loaded += length
	if _bytes_loaded == _geometry_size:
		_geometry = null
	return true


func _read_at(offset: int) -> Variant:
	if _geometry != null:
		_geometry.seek(offset)
		return _geometry.get_var()
	_resident.seek(offset)
	return _resident.get_var()


## Contours fermés d'une parcelle (le dernier point répète le premier).
func rings(pid: int) -> Array:
	if not _cadastre.has(pid):
		_cadastre[pid] = _read_at(_cell_offsets[pid])
	return _cadastre[pid]


## Maillage des limites d'une région, pour contours.gdshader : deux points par sommet, de part et d'autre du trait.
## Positions en degrés, relatives au centre de la région. Préparé une seule fois, pendant l'écran d'ouverture.
func trace(region: Dictionary, plots: Array, members: PackedInt32Array) -> bool:
	if _outlines.has(int(region.index)):
		return true
	var anchor := Vector2(region.cx, region.cy)
	var points := PackedVector2Array()
	var sides := PackedVector2Array()
	var segments := PackedFloat32Array()
	var slices := {}
	var bounds := Rect2()
	for i in members:
		var triangles := PackedInt32Array()
		for ring: PackedVector2Array in rings(int(plots[i].id)):
			var line := PackedVector2Array()
			for k in ring.size() - 1:
				var at := Vector2(wrapf(ring[k].x - anchor.x, -180.0, 180.0), ring[k].y - anchor.y)
				if line.is_empty() or not at.is_equal_approx(line[-1]):
					line.append(at)
			var first := points.size()
			var last := 2 * line.size()
			for k in line.size():
				var at := line[k]
				var before := at - line[k - 1]
				var after := line[(k + 1) % line.size()] - at
				bounds = bounds.expand(at)
				points.append(at)
				points.append(at)
				sides.append(Vector2(1, 0))
				sides.append(Vector2(-1, 0))
				var a := first + 2 * k
				var b := first + (2 * k + 2) % last
				segments.append_array([before.x, before.y, after.x, after.y, before.x, before.y, after.x, after.y])
				triangles.append_array([a, a + 1, b, a + 1, b + 1, b])
		slices[i] = triangles
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = sides
	arrays[Mesh.ARRAY_CUSTOM0] = segments
	_outlines[int(region.index)] = {"arrays": arrays, "slices": slices, "bounds": bounds}
	return true


func outline(region: int) -> Dictionary:
	return _outlines[region]
