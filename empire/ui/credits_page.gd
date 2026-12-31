extends RefCounted
## Page « Crédits et licences » des Paramètres : les sources à gauche, le texte choisi à droite.
## Les licences viennent des fichiers livrés avec les polices et du moteur lui-même ; elles s'affichent une par une, car tout
## poser d'un coup (85 000 caractères) bloquerait l'image sur téléphone.

const CC_BY := "https://creativecommons.org/licenses/by/4.0/deed.fr"
const CC0 := "https://creativecommons.org/publicdomain/zero/1.0/deed.fr"
const DEJAVU := "res://empire/fonts/LICENSE-DejaVu.txt"
const WRAPPED := 55                # au-delà, un retour à la ligne vient de la largeur du fichier et non du texte

const MIT_NOTICES := """Le plugin Notification Scheduler affiche les notifications de l’application Android.

MIT License

Copyright (c) 2025 Godot Mobile Plugins (https://github.com/godot-mobile-plugins)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""
const SECTIONS := [
	["Données du monde", [
		{"id": "geonames", "icon": "pin", "title": "GeoNames", "detail": "Noms des lieux, CC BY 4.0",
			"text": "Les noms des parcelles sont adaptés de GeoNames, sous licence Creative Commons Attribution 4.0 International (CC BY 4.0). Ils ont été modifiés : le jeu retient une localité proche de la parcelle et y ajoute le type de terrain.",
			"links": [["Site de GeoNames", "https://www.geonames.org/"], ["Licence CC BY 4.0", CC_BY]]},
		{"id": "natural_earth", "icon": "globe", "title": "Natural Earth", "detail": "Côtes, fleuves et pays, domaine public",
			"text": "Les côtes, les lacs, les fleuves, les pays, leurs régions et les reliefs de la carte viennent de Natural Earth, une base de données cartographiques du domaine public.",
			"links": [["Site de Natural Earth", "https://www.naturalearthdata.com/"]]},
	]],
	["Images", [
		{"id": "avatars", "icon": "people", "title": "Avatars de profil", "detail": "100 avatars, CC0 1.0",
			"text": "Collection « Empire World, 100 avatars de profil », sous licence CC0 1.0 Universel : usage, modification et redistribution libres.",
			"links": [["Licence CC0 1.0", CC0]]},
	]],
	["Sons et musique", [
		{"id": "sounds", "icon": "sound", "title": "Kenney", "detail": "Effets sonores, CC0 1.0",
			"text": "Les effets sonores viennent de trois collections de Kenney, sous licence CC0 1.0 Universel : Interface Sounds, RPG Audio et Music Jingles. Aigus adoucis et volume égalisé. Licences vérifiées le 31 décembre 2026.",
			"links": [["Interface Sounds", "https://kenney.nl/assets/interface-sounds"], ["RPG Audio", "https://kenney.nl/assets/rpg-audio"], ["Music Jingles", "https://kenney.nl/assets/music-jingles"], ["Licence CC0 1.0", CC0]]},
		{"id": "music", "icon": "music", "title": "Musique", "detail": "Trois morceaux, CC0 1.0",
			"text": "« Exploration » de johnclark, « Beautiful Forest » de nene et « Town Theme RPG » de cynicmusic, publiés sur OpenGameArt sous licence CC0 1.0 Universel. Volume égalisé, entrées et sorties en fondu. Licences vérifiées le 31 décembre 2026.",
			"links": [["Exploration", "https://opengameart.org/content/exploration-0"], ["Beautiful Forest", "https://opengameart.org/content/beautiful-forest-orchestra"], ["Town Theme RPG", "https://opengameart.org/content/town-theme-rpg"], ["Licence CC0 1.0", CC0]]},
	]],
	["Polices", [
		{"id": "poppins", "icon": "book", "title": "Poppins", "detail": "SIL Open Font License 1.1", "file": "res://empire/fonts/OFL-Poppins.txt"},
		{"id": "playfair", "icon": "book", "title": "Playfair Display", "detail": "SIL Open Font License 1.1", "file": "res://empire/fonts/OFL-PlayfairDisplay.txt"},
		{"id": "dejavu", "icon": "book", "title": "DejaVu Sans et DejaVu Serif", "detail": "Licence Bitstream Vera", "file": DEJAVU},
	]],
	["Moteur de jeu", [
		{"id": "godot", "icon": "gear", "title": "Godot Engine", "detail": "Licence MIT",
			"links": [["Site de Godot", "https://godotengine.org/license/"]]},
		{"id": "components", "icon": "gear", "title": "Composants tiers"},
		{"id": "notices", "icon": "bell", "title": "Notification Scheduler", "detail": "Notifications Android, licence MIT", "text": MIT_NOTICES,
			"links": [["Site du plugin", "https://github.com/godot-mobile-plugins/godot-notification-scheduler"]]},
	]],
]

var rows := {}                     # source → ligne
var chosen := "geonames"
var _w: NightWindow


func _init(window: NightWindow) -> void:
	_w = window


func draw() -> void:
	rows.clear()
	for section: Array in SECTIONS:
		_section(section[0], section[1])
	var texts := []
	for id: String in Engine.get_license_info():
		texts.append({"id": "license:" + id, "icon": "", "title": id, "detail": ""})
	_section("Licences des composants", texts)
	choose(chosen)


func _section(caption: String, entries: Array) -> void:
	var k := _w.k
	if not rows.is_empty():
		_w.left.add_child(NightKit.gap(NightKit.px(16.0, 8.0) * k))
	_w.left.add_child(NightKit.heading(k, caption))
	var list := NightKit.Rows.new(k)
	_w.left.add_child(list)
	for entry: Dictionary in entries:
		var medal: Control = null if entry.icon == "" else NightKit.disc(k, entry.icon, NightKit.px(40.0, 34.0) * k)
		var detail: String = entry.get("detail", "%d logiciels libres" % Engine.get_copyright_info().size())
		var row := NightKit.Row.new(k, medal, entry.title, detail, false)
		row.name = "Credit_" + str(entry.id).validate_node_name()
		if medal == null:
			row.custom_minimum_size.y = 44.0 * k
		row.pressed.connect(choose.bind(entry.id))
		list.add_child(row)
		rows[entry.id] = row


## Affiche une source à droite, sans refaire la liste.
func choose(id: String) -> void:
	chosen = id
	for key: String in rows:
		if rows[key].picked != (key == id):
			rows[key].pick(key == id)
	NightWindow.clear_box(_w.side)
	_w.scroll_to_top(true)
	var k := _w.k
	var entry := _entry(id)
	_w.side.add_child(NightKit.paragraph(str(entry.title), NightKit.px(22.0, 17.0) * k, UiNight.TEXT, UiNight.PLAYFAIR))
	_w.side.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	for link: Array in entry.get("links", []):
		var button := NightKit.small_button(k, link[0], "right", OS.shell_open.bind(link[1]))
		button.tooltip_text = link[1]
		button.set_meta("url", link[1])
		_w.side.add_child(button)
		_w.side.add_child(NightKit.gap(NightKit.px(8.0, 6.0) * k))
	var words := NightKit.paragraph(text_of(id), NightKit.px(14.0, 12.0) * k)
	words.name = "CreditText"
	_w.side.add_child(words)


static func _entry(id: String) -> Dictionary:
	for section: Array in SECTIONS:
		for entry: Dictionary in section[1]:
			if entry.id == id:
				return entry
	return {"title": id.trim_prefix("license:")}


static func text_of(id: String) -> String:
	var entry := _entry(id)
	if id.begins_with("license:"):
		return flow(str(Engine.get_license_info()[id.trim_prefix("license:")]))
	if id == "godot":
		return "Ce jeu est fait avec Godot Engine, distribué sous la licence MIT :\n\n" + flow(Engine.get_license_text())
	if id == "components":
		var parts := PackedStringArray()
		for component: Dictionary in Engine.get_copyright_info():
			for part: Dictionary in component.parts:
				parts.append("%s\n© %s\nLicence : %s" % [component.name, "\n© ".join(PackedStringArray(part.copyright)), part.license])
		return "\n\n".join(parts)
	if entry.has("file"):
		var text := FileAccess.get_file_as_string(entry.file)
		if entry.file == DEJAVU:   # fichier au format Debian : garder la licence de la police, sans celle de l'empaquetage
			text = text.get_slice("\nFiles: debian/*", 0).replace("\n .\n", "\n\n")
		return flow(text)
	return entry.text


## Rend aux paragraphes leur largeur : les licences sont coupées à 70 caractères, l'écran ne l'est pas.
static func flow(text: String) -> String:
	var out := ""
	var before := ""
	for line: String in text.replace("\r", "").strip_edges().split("\n"):
		var now := line.strip_edges()
		if now.begins_with("-----"):      # trait de séparation du fichier, plus large que la colonne
			now = ""
		if now.is_empty() and before.is_empty():
			continue
		var joined := before.length() >= WRAPPED and not now.is_empty()
		out += (" " if joined else "\n") + now
		before = now
	return out.strip_edges()
