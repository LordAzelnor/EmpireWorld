class_name BiomeMap
extends RefCounted
## Carte du monde réel : pour chaque cellule de 0,25° (projection équirectangulaire), un biome.
## Indice 0 = océan. Données : data/biome_map.json (voir tools/build_biome_map.py).
## Aucune dépendance à l'arbre de scène (client, serveur headless, tests).

const PATH: String = "res://empire/data/biome_map.json"
const OCEAN: int = 0

static var _cached: BiomeMap = null

var width: int = 0
var height: int = 0
var lon_min: float = -180.0
var lon_max: float = 180.0
var lat_min: float = -58.0
var lat_max: float = 84.0
var cells: PackedByteArray = PackedByteArray()
var runs: PackedInt32Array = PackedInt32Array()
var fill_runs: PackedInt32Array = PackedInt32Array()


static func load_default() -> BiomeMap:
	if _cached == null:
		_cached = from_dict(DataLoader.load_json(PATH))
	return _cached


static func from_dict(d: Dictionary) -> BiomeMap:
	var m := BiomeMap.new()
	m.width = int(d.get("width", 0))
	m.height = int(d.get("height", 0))
	m.lon_min = float(d.get("lon_min", -180.0))
	m.lon_max = float(d.get("lon_max", 180.0))
	m.lat_min = float(d.get("lat_min", -58.0))
	m.lat_max = float(d.get("lat_max", 84.0))
	var rle: Array = d.get("rle", [])
	for v in d.get("fill_rle", []):
		m.fill_runs.append(int(v))
	var capacity := m.width * m.height
	var span := PackedByteArray()
	var i: int = 0
	while i + 1 < rle.size():
		var id: int = int(rle[i])
		var count: int = int(rle[i + 1])
		m.runs.append(id)
		m.runs.append(count)
		span.resize(clampi(count, 0, capacity - m.cells.size()))
		span.fill(id)
		m.cells.append_array(span)
		i += 2
	m.cells.resize(capacity)
	return m


func biome_at(lon: float, lat: float) -> int:
	if lon < lon_min or lon >= lon_max or lat < lat_min or lat >= lat_max:
		return OCEAN
	var x: int = int((lon - lon_min) / (lon_max - lon_min) * float(width))
	var y: int = int((lat_max - lat) / (lat_max - lat_min) * float(height))
	return int(cells[clampi(y, 0, height - 1) * width + clampi(x, 0, width - 1)])


func is_land(lon: float, lat: float) -> bool:
	return biome_at(lon, lat) != OCEAN


## Image des couleurs de biome (océan « débordé » par la terre voisine), agrandie `scale` fois
## avec lissage ; elle sert de texture aux polygones de terre vectoriels.
func to_image(palette: PackedColorArray, scale: int = 2) -> Image:
	var img: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	var pos: int = 0
	var source: PackedInt32Array = fill_runs if not fill_runs.is_empty() else runs
	for r in range(0, source.size(), 2):
		var color: Color = palette[source[r]] if source[r] < palette.size() else Color.MAGENTA
		var remaining: int = source[r + 1]
		while remaining > 0:
			var x: int = pos % width
			var y: int = pos / width
			var take: int = mini(remaining, width - x)
			img.fill_rect(Rect2i(x, y, take, 1), color)
			pos += take
			remaining -= take
	if scale > 1:
		# Flou léger (réduction puis agrandissement cubique) : arrondit les marches entre biomes.
		img.resize(width / 2, height / 2, Image.INTERPOLATE_BILINEAR)
		img.resize(width * scale, height * scale, Image.INTERPOLATE_CUBIC)
	return img


## Image R8 des indices de biome (océan « débordé » par la terre voisine). Un shader la lit pour
## tracer des frontières de biome nettes et arrondies à n'importe quel zoom.
func to_id_image() -> Image:
	var img: Image = Image.create(width, height, false, Image.FORMAT_R8)
	var pos: int = 0
	var source: PackedInt32Array = fill_runs if not fill_runs.is_empty() else runs
	for r in range(0, source.size(), 2):
		var color := Color(float(source[r]) / 255.0, 0.0, 0.0, 1.0)
		var remaining: int = source[r + 1]
		while remaining > 0:
			var x: int = pos % width
			var y: int = pos / width
			var take: int = mini(remaining, width - x)
			img.fill_rect(Rect2i(x, y, take, 1), color)
			pos += take
			remaining -= take
	return img


## Palette 16×1 (une couleur par indice de biome) pour le shader.
static func palette_image(palette: PackedColorArray) -> Image:
	var img: Image = Image.create(16, 1, false, Image.FORMAT_RGBA8)
	for i in 16:
		img.set_pixel(i, 0, palette[i] if i < palette.size() else Color.MAGENTA)
	return img
