class_name ParcelArtCatalog
extends RefCounted

const ROOT := "res://empire/atlas/produits_decors/"
static var _entries := {}
static var _textures := {}


static func _entry(id: String) -> Dictionary:
	if _entries.is_empty():
		var catalog := DataLoader.load_json(ROOT + "catalogue.json")
		for group in ["produits", "decorations"]:
			for entry: Dictionary in catalog[group]:
				_entries[entry.id] = entry
	return _entries.get(id, {})


static func texture(id: String) -> Texture2D:
	if not _textures.has(id):
		var entry := _entry(id)
		if entry.is_empty():
			return null
		_textures[id] = load(ROOT + str(entry.fichier))
	return _textures[id]


static func product_name(id: String) -> String:
	return str(_entry(id).get("name", id))


static func anchor(id: String) -> Vector2:
	var point: Array = _entry(id).ancrage_viewBox_96
	return Vector2(point[0], point[1]) / 96.0
