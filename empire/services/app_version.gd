class_name AppVersion
extends RefCounted
## Numéro de version affiché en bas à droite du jeu. « version » = res://empire/data/version.json (à incrémenter à la main à chaque jalon) ;
## « build » = identifiant du commit, écrit dans res://empire/data/build.json (ignoré par git) par tools/stamp-build.sh|ps1 AVANT chaque export.
## Sans ce fichier (lancement depuis l'éditeur), le build s'affiche « dev ».

static var _cache: Dictionary = {}


static func _load() -> Dictionary:
	if _cache.is_empty():
		var out: Dictionary = {"version": "0.0.0", "build": "dev"}
		for f in ["version", "build"]:
			var path: String = "res://empire/data/%s.json" % f
			if FileAccess.file_exists(path):
				var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if typeof(parsed) == TYPE_DICTIONARY:
					for k in (parsed as Dictionary):
						out[str(k)] = str((parsed as Dictionary)[k])
		_cache = out
	return _cache


static func version() -> String:
	return str(_load()["version"])


static func build() -> String:
	return str(_load()["build"])


## Texte du coin du jeu : « v0.1.0 (abc1234) » en solo ; en ligne : « v0.1.0 (abc1234) · serveur v0.1.0 (def5678) ».
static func label(server_version: String = "", server_build: String = "") -> String:
	var t: String = "v%s (%s)" % [version(), build()]
	if server_version != "" or server_build != "":
		t += " · serveur v%s (%s)" % [server_version if server_version != "" else "?", server_build if server_build != "" else "?"]
	return t
