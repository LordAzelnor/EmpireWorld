extends RefCounted
## Adaptateur de présentation EW-065. Aucune valeur issue du kit ne repart dans le modèle.
const ROOT := "res://empire/atlas/parcel/"
const BOARD := Rect2(0, 0, 1672, 941)
const BIOMES := {"rainforest":"tropical", "semiarid":"semi_arid"}
const ACTIVITIES := ["activity_1", "activity_2", "activity_3"]
const SERVICES := ["management", "warehouse", "logistics"]
const CACHE_LIMIT := 20
static var _loaded := false
static var _climates := {}
static var _levels := {}
static var slots := {}
static var order := []
static var _textures := {}
static var _warnings := {}
static var _skins := {}
const DECOR_NAMES := ["Terrain naturel","Lisières","Massifs","Bancs","Lampadaires","Jardin central","Promenade","Jardins latéraux","Belvédère","Statue du domaine"]
static var _decor := {}
static var _decor_textures := {}
const DECOR_LIMIT := 3


## Un seul calque complet au-dessus du sol. Le niveau du terrain est
## indépendant de l'illustration de chacun des six bâtiments.
static func decor_key(biome: String, id: String, level: int) -> String:
	if _decor.is_empty():
		_decor = DataLoader.load_json("res://empire/data/parcel_decor.json")
	var row: Array = _decor.get(BIOMES.get(biome, biome), {}).get("original" if id == "" else id, [])
	if level < 1 or level > row.size():
		missing("decor/%s/%s/%d" % [biome, id, level])
		return ""
	return str(row[level-1]) if row[level-1] != null else ""


static func decor(biome: String, id: String, level: int) -> Texture2D:
	var key := decor_key(biome, id, level)
	if key == "":
		return null
	var path := ROOT + "decor/" + key + ".png"
	var image: Texture2D = _decor_textures.get(key)
	if image != null:
		_decor_textures.erase(key)
	elif ResourceLoader.exists(path):
		image = load(path) as Texture2D
	if image == null:
		missing(path)
		return null
	if _decor_textures.size() >= DECOR_LIMIT:
		_decor_textures.erase(_decor_textures.keys()[0])
	_decor_textures[key] = image
	return image


static func missing(key: String) -> void:
	if OS.is_debug_build() and not _warnings.has(key):
		_warnings[key] = true
		push_warning("Parcelle EW-065 · ressource absente · " + key)


static func prepare() -> void:
	if _loaded:
		return
	_loaded = true
	var path := ROOT + "manifest.json"
	if not FileAccess.file_exists(path):
		missing(path)
		return
	var manifest := DataLoader.load_json(path)
	for climate: Dictionary in manifest.get("climates", []):
		_climates[climate.key] = climate
	for building: Dictionary in manifest.get("buildings", []):
		var levels := {}
		for entry: Dictionary in building.levels:
			levels[int(entry.level)] = entry
		_levels[building.id] = levels
	for slot: Dictionary in manifest.get("slots", []):
		slots[slot.key] = slot
	order = manifest.get("draw_order", [])


static func texture(relative: String, folder := ROOT) -> Texture2D:
	if relative.is_empty():
		return null
	var path := folder + relative
	var tex: Texture2D = _textures.get(path)
	if tex != null:
		_textures.erase(path)
	elif ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		missing(path)
		return null
	if _textures.size() >= CACHE_LIMIT:
		_textures.erase(_textures.keys()[0])
	_textures[path] = tex
	return tex


## Chemin de l'image d'un bâtiment, "" s'il est inconnu. Seule la carte du continent la charge elle-même.
static func picture_path(kind: String, level: int) -> String:
	prepare()
	var record: Dictionary = _levels.get(kind, {}).get(level, {})
	return ROOT + str(record.texture) if record.has("texture") else ""


static func terrain(biome: String) -> Dictionary:
	prepare()
	var climate: Dictionary = _climates.get(BIOMES.get(biome, biome), {})
	if not climate.is_empty() and slots.size() == 6 and order.size() == 6:
		var soil := texture(climate.texture)
		var roads := texture(climate.roads)
		var silhouette := texture("silhouettes/%s.png" % climate.key)
		if soil != null and roads != null and silhouette != null:
			return {"soil":soil, "roads":roads, "silhouette":silhouette}
	missing("terrain/" + biome)
	return {}


## Calques d'un skin de parcelle : ciel, sol (chemins compris) et teinte des bâtiments. {} : garder le décor d'origine,
## parce que le skin est inconnu, incomplet ou n'existe pas pour ce climat.
static func skin(id: String, biome: String) -> Dictionary:
	if id.is_empty():
		return {}
	if _skins.is_empty():
		_skins = DataLoader.load_json("res://empire/data/skins.json")
	if BIOMES.get(biome, biome) not in _skins.get("climates", []):
		return {}
	for entry: Dictionary in _skins.skins:
		if entry.id == id:
			var out := {"tint": Color(entry.tint[0], entry.tint[1], entry.tint[2])}
			for layer: String in ["ciel", "sol"]:
				out[layer] = texture("%s/%s.webp" % [id, layer], "res://empire/atlas/skins/")
			return {} if null in out.values() else out
	missing("skin/" + id)
	return {}


## Vignette de la liste des parcelles, sur les mêmes calques que le bourg.
## Le huitième de la taille de référence suffit. Aucune scène supplémentaire
## ni rétention des grands calques par les lignes de la liste.
const THUMB_SIZE := Vector2i(209,117)
const THUMB_LIMIT := 36
static var _thumbs := {}


static func _miniature(tex: Texture2D) -> Image:
	var source := tex.get_image()
	if source == null:
		return null
	if source.get_mipmap_count() >= 4 and not source.is_compressed() and source.get_size() == Vector2i(BOARD.size):
		var pixels := source.get_data().slice(source.get_mipmap_offset(3), source.get_mipmap_offset(4))
		source = Image.create_from_data(THUMB_SIZE.x, THUMB_SIZE.y, false, source.get_format(), pixels)
	else:
		if source.is_compressed() and source.decompress() != OK:
			return null
		source.resize(THUMB_SIZE.x,THUMB_SIZE.y,Image.INTERPOLATE_TRILINEAR)
	source.convert(Image.FORMAT_RGBA8)
	return source


static func thumbnail(biome: String, look: String, level: int) -> Texture2D:
	var key := "%s/%s/%d" % [biome,look,level]
	if _thumbs.has(key):
		return _thumbs[key]
	var style := skin(look,biome)
	var layers: Array = []
	if style.is_empty():
		var land := terrain(biome)
		if land.is_empty():
			return null
		layers = [land.soil,land.roads]
	else:
		layers = [style.ciel,style.sol]
	var park := decor(biome,"" if style.is_empty() else look, maxi(level,1))
	if park != null:
		layers.append(park)
	var image := Image.create_empty(THUMB_SIZE.x, THUMB_SIZE.y, false, Image.FORMAT_RGBA8)
	for layer: Texture2D in layers:
		var small := _miniature(layer)
		if small == null:
			return null
		image.blend_rect(small,Rect2i(Vector2i.ZERO,THUMB_SIZE),Vector2i.ZERO)
	if _thumbs.size() >= THUMB_LIMIT:
		_thumbs.erase(_thumbs.keys()[0])
	var preview := ImageTexture.create_from_image(image)
	_thumbs[key] = preview
	return preview


static func center(key: String) -> Vector2:
	var s: Dictionary = slots[key]
	return Vector2(s.x, s.y)


static func sprite(kind: String, level: int, key: String) -> Dictionary:
	var record: Dictionary = _levels.get(kind, {}).get(level, {})
	var slot: Dictionary = slots.get(key, {})
	var geometry: Dictionary = record.get("by_size", {}).get(slot.get("size", ""), {})
	if not geometry.is_empty():
		var tex := texture(record.texture)
		if tex != null:
			var size := Vector2(geometry.width, geometry.height)
			var bottom := center(key) + Vector2(0, geometry.anchor_dy)
			return {"tex":tex, "rect":Rect2(bottom - Vector2(size.x * 0.5, size.y), size)}
	missing("%s/%s/%d" % [key, kind, level])
	return {}


## Un service construit dans un autre ordre garde son emplacement logique
## (commande hq:slot) mais utilise la position du service nommé dans le dessin.
static func service_keys(pads: Array) -> Array:
	var result := []
	var remaining := SERVICES.duplicate()
	for pad: Dictionary in pads:
		var kind := str(pad.get("kind", ""))
		if kind in remaining:
			result.append(kind)
			remaining.erase(kind)
		else:
			result.append("")
	for i in result.size():
		if result[i] == "":
			result[i] = SERVICES[i] if SERVICES[i] in remaining else remaining.front()
			remaining.erase(result[i])
	return result
