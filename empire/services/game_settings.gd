extends Node
## Paramètres du jeu (autoload « GameSettings »), enregistrés dans user://settings.cfg.
## Pour ajouter un paramètre : l'ajouter à DEFAULTS (et, si besoin, à SCHEMA pour l'afficher dans l'écran Paramètres).

signal changed(key: String)

const PATH: String = "user://settings.cfg"

## Valeurs par défaut. ui_scale 0 = automatique (plus grand sur téléphone).
const DEFAULTS: Dictionary = {
	"ui_scale": 0.0,
	"sound": true,
	"music": true,
	"reduced_motion": false,
	"notifications": true,
	"notices_asked": false,           # l'autorisation d'Android n'est demandée d'elle-même qu'une fois
	"game_speed": 1,
	"language": "fr",
	"show_tutorial": true,
	"tutorial_step": 0,
}

## Paramètres affichés dans l'écran Paramètres : [clé, libellé, type, options/null].
const SCHEMA: Array = [
	["ui_scale", "Taille de l'interface", "choice", [[0.0, "Auto"], [1.0, "Normale"], [0.85, "Réduite"]]],
	["reduced_motion", "Réduire les animations", "bool", null],
	["show_tutorial", "Aide de jeu", "bool", null],
	["music", "Musique", "bool", null],
	["sound", "Effets sonores", "bool", null],
	["notifications", "Notifications", "bool", null],
	# « language » reste enregistré, mais n'est pas proposé tant que le jeu n'existe qu'en français.
]

var values: Dictionary = {}


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	values = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for k in DEFAULTS:
			values[k] = cfg.get_value("settings", k, DEFAULTS[k])
		# L’APK de test peut utiliser le même monde solo que --solo sur ordinateur.
		if OS.is_debug_build() and cfg.has_section_key("settings", "server_url"):
			values.server_url = cfg.get_value("settings", "server_url", "")


func get_value(key: String) -> Variant:
	return values.get(key, DEFAULTS.get(key))


func set_value(key: String, v: Variant) -> void:
	values[key] = v
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	cfg.save(PATH)
	changed.emit(key)


## Facteur d'échelle de l'interface : réglage manuel, sinon plus grand sur appareil tactile.
func effective_ui_scale() -> float:
	var s: float = float(get_value("ui_scale"))
	if s > 0.0:
		return s
	# La scène est conçue en 1920×1080 et s'adapte déjà à l'écran (mode expand) : pas de zoom auto.
	return 1.0


func apply_ui_scale(window: Window) -> void:
	UiTheme.desktop_preference = float(get_value("ui_scale"))
	window.content_scale_factor = effective_ui_scale()
