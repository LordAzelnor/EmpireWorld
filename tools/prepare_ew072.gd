extends SceneTree
## Préparation facultative des calques du kit EW-072 avant rasterisation.
## Les groupes extérieurs sont les seuls à changer. Identifiants préservés.
const OFFSETS := [
	[447,517,437,553], # deux massifs au-dessous des terrains latéraux
	[47,252,41,249],  # bancs arrière
	[79,684,27,674],  # éclairage de la promenade, hors des accès avant
	[586,431,586,436] # feuillage à la limite du masque intérieur
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not DirAccess.dir_exists_absolute(args[0]) or DirAccess.dir_exists_absolute(args[1]) or DirAccess.make_dir_recursive_absolute(args[1]) != OK:
		printerr("Répertoire vectoriel du kit et dossier cible neuf requis.")
		quit(1)
		return
	var count := 0
	for file in DirAccess.get_files_at(args[0]):
		if not file.ends_with(".svg"):
			continue
		var text := FileAccess.get_file_as_string(args[0].path_join(file))
		if file != "centrale_solaire.svg":
			for a: Array in OFFSETS:
				for side in [-1,1]:
					var old := "translate(%d %d)" % [836+side*a[0], a[1]]
					var adjusted := "translate(%d %d)" % [836+side*a[2], a[3]]
					text = text.replace(old, adjusted)
		var out := FileAccess.open(args[1].path_join(file), FileAccess.WRITE)
		if out == null or not out.store_string(text):
			printerr("Échec d’écriture ", file)
			quit(1)
			return
		count += 1
	print("%d références adaptées" % count)
	quit(0 if count == 298 else 1)
