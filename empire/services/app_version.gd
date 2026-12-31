class_name AppVersion
extends RefCounted
## Numéro de version affiché dans Paramètres → Général : « v<majeur>.<mineur>.<n> » où n = NOMBRE DE COMMITS du dépôt, donc il monte tout seul
## à chaque mise à jour (aucun fichier à éditer). « majeur.mineur » vient de res://empire/data/version.json (à changer seulement pour un jalon).
## « build » = identifiant court du commit et « count » = nombre de commits, écrits dans res://empire/data/build.json (ignoré par git) par
## tools/stamp-build.sh|ps1 AVANT chaque export (le staging le fait tout seul). Dans l’éditeur, Git sert de repli si le compteur est absent.
## Sans rien de tout cela : « v<majeur>.<mineur>.0 (dev) ».

static var _cache: Dictionary = {}


static func _load() -> Dictionary:
	if _cache.is_empty():
		var out: Dictionary = {"version": "0.0", "build": "dev", "count": ""}
		for f in ["version", "build"]:
			var path: String = "res://empire/data/%s.json" % f
			if FileAccess.file_exists(path):
				var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
				if typeof(parsed) == TYPE_DICTIONARY:
					for k in (parsed as Dictionary):
						out[str(k)] = str((parsed as Dictionary)[k])
		if str(out["count"]) == "" and OS.has_feature("editor"):
			_read_git(out)
		_cache = out
	return _cache


## Éditeur : lit le nombre de commits et le commit courant (sans effet si git est absent).
static func _read_git(out: Dictionary) -> void:
	var dir: String = ProjectSettings.globalize_path("res://")
	var o: Array = []
	if OS.execute("git", ["-C", dir, "rev-list", "--count", "HEAD"], o) == 0 and not o.is_empty() and str(o[0]).strip_edges().is_valid_int():
		out["count"] = str(o[0]).strip_edges()
		o = []
		if OS.execute("git", ["-C", dir, "rev-parse", "--short", "HEAD"], o) == 0 and not o.is_empty():
			out["build"] = "dev " + str(o[0]).strip_edges()


## « majeur.mineur » d'une chaîne de version (« 0.1.0 » ou « 0.1 » donnent « 0.1 »).
static func major_minor(v: String) -> String:
	var p: PackedStringArray = v.split(".")
	return "%s.%s" % [p[0], p[1] if p.size() > 1 else "0"]


static func version() -> String:
	var d: Dictionary = _load()
	return "%s.%s" % [major_minor(str(d["version"])), str(d["count"]) if str(d["count"]) != "" else "0"]


## Nombre de commits de cette version, comparé par le serveur à la version minimale. « 0 » si l'export ne l'a pas noté.
static func number() -> String:
	var n := str(_load()["count"])
	return n if n.is_valid_int() else "0"


static func build() -> String:
	return str(_load()["build"])


## Texte de version dans Général : « v0.1.42 (abc1234) » en solo ; en ligne : « v0.1.42 (abc1234) · serveur v0.1.42 (def5678) ».
static func label(server_version: String = "", server_build: String = "") -> String:
	var d := _load()
	var client_version := version()
	var client_build := build()
	# Certains exports Web ne fournissent que le commit. Le compteur est commun
	# uniquement pour la même révision, sans modifier la version locale en cache.
	if d["count"] == "" and client_build == server_build and client_build.length() >= 7 and client_build.is_valid_hex_number():
		var prefix := major_minor(str(d["version"])) + "."
		if server_version.begins_with(prefix) and server_version.trim_prefix(prefix).is_valid_int():
			client_version = server_version
	var t: String = "v%s (%s)" % [client_version, client_build]
	if server_version != "" or server_build != "":
		t += " · serveur v%s (%s)" % [server_version if server_version != "" else "?", server_build if server_build != "" else "?"]
	return t
