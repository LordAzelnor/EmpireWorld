class_name DataLoader
extends RefCounted
## Lecture des définitions de jeu (JSON). Attention : Godot lit TOUS les nombres JSON
## comme des float ; les appelants convertissent avec int() à l'usage.


static func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Fichier de données introuvable : " + path)
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Impossible d'ouvrir : " + path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("JSON invalide (objet attendu) : " + path)
		return {}
	return parsed
