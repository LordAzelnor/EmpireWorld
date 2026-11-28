class_name MapDecor
extends RefCounted
## Décors de la carte (arbres, montagnes, cactus, vagues…) : un seul ArrayMesh coloré par région,
## en coordonnées carte (degrés), donc mis à l'échelle par le zoom comme le reste de la carte.
## Placement déterministe (hachage des coordonnées de case) : aucune donnée de jeu.
## Seules les cases entourées de terre (ou d'eau, pour les vagues) reçoivent un décor : rien ne
## déborde sur la côte.

const STEP: float = 0.25     # une case candidate par case de la grille de biomes

var _v: PackedVector2Array = PackedVector2Array()
var _c: PackedColorArray = PackedColorArray()


static func build(bm: BiomeMap, bounds: Rect2, salt: int) -> ArrayMesh:
	var d := MapDecor.new()
	d._fill(bm, bounds, salt)
	var mesh := ArrayMesh.new()
	if d._v.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d._v
	arrays[Mesh.ARRAY_COLOR] = d._c
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _h(x: int, y: int, k: int) -> float:
	var n: int = (x * 73856093) ^ (y * 19349663) ^ (k * 83492791) ^ 0x5bd1e995
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 0xffffff) / 16777216.0


func _fill(bm: BiomeMap, bounds: Rect2, salt: int) -> void:
	# Bornes en cases de la grille (x = lon, y = -lat dans les coordonnées carte).
	var cx0: int = clampi(int(floor((bounds.position.x - bm.lon_min) / STEP)), 1, bm.width - 2)
	var cx1: int = clampi(int(ceil((bounds.end.x - bm.lon_min) / STEP)), 1, bm.width - 2)
	var cy0: int = clampi(int(floor((bm.lat_max + bounds.position.y) / STEP)), 1, bm.height - 2)
	var cy1: int = clampi(int(ceil((bm.lat_max + bounds.end.y) / STEP)), 1, bm.height - 2)
	var w: int = bm.width
	var cells: PackedByteArray = bm.cells
	for cy in range(cy0, cy1 + 1):
		for cx in range(cx0, cx1 + 1):
			var id: int = cells[cy * w + cx]
			var r1: float = _h(cx, cy, salt)
			if id == 0:
				if r1 < 0.1 and _all_around(cells, w, cx, cy, 2, 0, bm.height):
					_wave(_pos(bm, cx, cy, r1, _h(cx, cy, salt + 1)), 0.05 + 0.06 * _h(cx, cy, salt + 2))
				continue
			var chance: float = _chance(id)
			if r1 > chance:
				continue
			if not _all_around(cells, w, cx, cy, 1, -1, bm.height):
				continue
			var at: Vector2 = _pos(bm, cx, cy, _h(cx, cy, salt + 3), _h(cx, cy, salt + 4))
			var sz: float = 0.75 + 0.5 * _h(cx, cy, salt + 5)
			_draw_biome(id, at, sz, _h(cx, cy, salt + 6))


## Vrai si toutes les cases à distance `reach` ont (id == `want`, ou, si want = -1, sont de la terre).
func _all_around(cells: PackedByteArray, w: int, cx: int, cy: int, reach: int, want: int, h: int) -> bool:
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var x: int = cx + dx
			var y: int = cy + dy
			if x < 0 or y < 0 or x >= w or y >= h:
				return false
			var v: int = cells[y * w + x]
			if want == 0:
				if v != 0:
					return false
			elif v == 0:
				return false
	return true


func _pos(bm: BiomeMap, cx: int, cy: int, jx: float, jy: float) -> Vector2:
	return Vector2(bm.lon_min + (float(cx) + jx) * STEP, -bm.lat_max + (float(cy) + jy) * STEP)


static func _chance(id: int) -> float:
	match id:
		1: return 0.10
		2: return 0.16
		3: return 0.60
		4: return 0.40
		5: return 0.20
		6: return 0.30
		7: return 0.16
		8: return 0.24
		9: return 0.66
		10: return 0.42
		11: return 0.16
	return 0.0


func _draw_biome(id: int, at: Vector2, sz: float, r: float) -> void:
	match id:
		1:
			_ice(at, sz)
		2:
			_tuft(at, sz, Color("#c9d3b5"))
		3:
			_conifer(at, sz, r)
		4:
			_round_tree(at, sz, r, Color("#3f7d3a"), Color("#5da04c"))
		5:
			_tuft(at, sz, Color("#8f8f45"))
		6:
			_round_tree(at, sz * 0.8, r, Color("#74803c"), Color("#93a04f"))
		7:
			if r < 0.3:
				_cactus(at, sz)
			else:
				_dune(at, sz)
		8:
			_acacia(at, sz)
		9:
			_round_tree(at, sz * 1.15, r, Color("#0f5c2c"), Color("#1f8a3f"))
		10:
			_mountain(at, sz * 1.5, r)
		11:
			_shrub(at, sz)


# --- Primitives ------------------------------------------------------------------------------

func _tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	_v.append(a)
	_v.append(b)
	_v.append(c)
	_c.append(col)
	_c.append(col)
	_c.append(col)


func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
	_tri(a, b, c, col)
	_tri(a, c, d, col)


func _disc(c: Vector2, rx: float, ry: float, col: Color, n: int = 8) -> void:
	for k in n:
		var a0: float = TAU * float(k) / float(n)
		var a1: float = TAU * float(k + 1) / float(n)
		_tri(c, c + Vector2(cos(a0) * rx, sin(a0) * ry), c + Vector2(cos(a1) * rx, sin(a1) * ry), col)


func _shadow(at: Vector2, rx: float) -> void:
	_disc(at + Vector2(0.0, 0.01), rx, rx * 0.35, Color(0, 0, 0, 0.16), 8)


func _line(a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var n: Vector2 = (b - a).orthogonal().normalized() * width * 0.5
	_quad(a + n, b + n, b - n, a - n, col)


# --- Décors ---------------------------------------------------------------------------------

func _conifer(at: Vector2, s: float, r: float) -> void:
	var u: float = 0.11 * s
	var dark := Color("#1f4a33").lerp(Color("#2b6140"), r)
	var light := Color("#3a7a4e")
	_shadow(at, u * 0.9)
	_quad(at + Vector2(-u * 0.1, 0), at + Vector2(u * 0.1, 0), at + Vector2(u * 0.1, -u * 0.35), at + Vector2(-u * 0.1, -u * 0.35), Color("#4a3322"))
	_tri(at + Vector2(-u * 0.75, -u * 0.25), at + Vector2(u * 0.75, -u * 0.25), at + Vector2(0, -u * 1.5), dark)
	_tri(at + Vector2(-u * 0.55, -u * 0.8), at + Vector2(u * 0.55, -u * 0.8), at + Vector2(0, -u * 2.0), dark.lightened(0.08))
	_tri(at + Vector2(0, -u * 2.0), at + Vector2(u * 0.55, -u * 0.8), at + Vector2(u * 0.05, -u * 0.8), light)


func _round_tree(at: Vector2, s: float, r: float, dark: Color, light: Color) -> void:
	var u: float = 0.1 * s
	_shadow(at, u * 0.9)
	_quad(at + Vector2(-u * 0.12, 0), at + Vector2(u * 0.12, 0), at + Vector2(u * 0.12, -u * 0.6), at + Vector2(-u * 0.12, -u * 0.6), Color("#5a3f2a"))
	var col: Color = dark.lerp(light, r * 0.5)
	_disc(at + Vector2(0, -u * 1.15), u * 0.85, u * 0.8, col, 9)
	_disc(at + Vector2(-u * 0.25, -u * 1.4), u * 0.42, u * 0.36, light, 7)


func _acacia(at: Vector2, s: float) -> void:
	var u: float = 0.1 * s
	_shadow(at, u)
	_quad(at + Vector2(-u * 0.08, 0), at + Vector2(u * 0.08, 0), at + Vector2(u * 0.05, -u * 0.9), at + Vector2(-u * 0.05, -u * 0.9), Color("#6a4a2e"))
	_disc(at + Vector2(0, -u * 1.0), u * 1.05, u * 0.38, Color("#6f8a2e"), 9)
	_disc(at + Vector2(-u * 0.2, -u * 1.1), u * 0.5, u * 0.18, Color("#93ad43"), 7)


func _mountain(at: Vector2, s: float, r: float) -> void:
	var u: float = 0.13 * s
	_shadow(at + Vector2(u * 0.1, 0), u * 1.2)
	var rock := Color("#6f665f").lerp(Color("#857b73"), r)
	_tri(at + Vector2(-u * 1.1, 0), at + Vector2(u * 1.1, 0), at + Vector2(0, -u * 1.6), rock)
	_tri(at + Vector2(0, -u * 1.6), at + Vector2(u * 1.1, 0), at + Vector2(u * 0.15, 0), rock.darkened(0.22))
	_tri(at + Vector2(-u * 0.38, -u * 1.0), at + Vector2(u * 0.38, -u * 1.0), at + Vector2(0, -u * 1.6), Color("#f4f7fa"))
	_tri(at + Vector2(0, -u * 1.6), at + Vector2(u * 0.38, -u * 1.0), at + Vector2(u * 0.08, -u * 1.0), Color("#c9d6e0"))


func _cactus(at: Vector2, s: float) -> void:
	var u: float = 0.1 * s
	var g := Color("#4d8a45")
	_shadow(at, u * 0.8)
	_quad(at + Vector2(-u * 0.14, 0), at + Vector2(u * 0.14, 0), at + Vector2(u * 0.14, -u * 1.5), at + Vector2(-u * 0.14, -u * 1.5), g)
	_quad(at + Vector2(-u * 0.55, -u * 0.6), at + Vector2(-u * 0.14, -u * 0.6), at + Vector2(-u * 0.14, -u * 0.8), at + Vector2(-u * 0.55, -u * 0.8), g)
	_quad(at + Vector2(-u * 0.55, -u * 0.6), at + Vector2(-u * 0.4, -u * 0.6), at + Vector2(-u * 0.4, -u * 1.15), at + Vector2(-u * 0.55, -u * 1.15), g)
	_quad(at + Vector2(u * 0.14, -u * 0.9), at + Vector2(u * 0.55, -u * 0.9), at + Vector2(u * 0.55, -u * 1.1), at + Vector2(u * 0.14, -u * 1.1), g)
	_quad(at + Vector2(u * 0.4, -u * 0.9), at + Vector2(u * 0.55, -u * 0.9), at + Vector2(u * 0.55, -u * 1.4), at + Vector2(u * 0.4, -u * 1.4), g)


func _dune(at: Vector2, s: float) -> void:
	var u: float = 0.12 * s
	_disc(at + Vector2(0, -u * 0.1), u * 1.1, u * 0.4, Color("#c79f58", 0.55), 9)
	_disc(at + Vector2(-u * 0.2, -u * 0.22), u * 0.7, u * 0.22, Color("#ecd196", 0.8), 8)


func _tuft(at: Vector2, s: float, col: Color) -> void:
	var u: float = 0.09 * s
	for k in 3:
		var dx: float = (float(k) - 1.0) * u * 0.45
		_tri(at + Vector2(dx - u * 0.12, 0), at + Vector2(dx + u * 0.12, 0), at + Vector2(dx * 1.4, -u * (0.8 + 0.25 * float(k % 2))), col)


func _shrub(at: Vector2, s: float) -> void:
	var u: float = 0.08 * s
	_shadow(at, u)
	_disc(at + Vector2(0, -u * 0.5), u * 0.8, u * 0.55, Color("#8d8a4a"), 8)
	_disc(at + Vector2(-u * 0.2, -u * 0.65), u * 0.4, u * 0.3, Color("#a7a35c"), 6)


func _ice(at: Vector2, s: float) -> void:
	var u: float = 0.1 * s
	_tri(at + Vector2(-u * 0.5, 0), at + Vector2(u * 0.5, 0), at + Vector2(0, -u * 1.0), Color("#c4dcec"))
	_tri(at + Vector2(0, -u * 1.0), at + Vector2(u * 0.5, 0), at + Vector2(u * 0.1, 0), Color("#a5c4dc"))


func _wave(at: Vector2, len: float) -> void:
	var col := Color(0.8, 0.92, 1.0, 0.22)
	var n: int = 6
	var prev: Vector2 = at
	for k in range(1, n + 1):
		var t: float = float(k) / float(n)
		var pt := Vector2(at.x + t * len, at.y + sin(t * TAU) * len * 0.12)
		_line(prev, pt, 0.012, col)
		prev = pt
