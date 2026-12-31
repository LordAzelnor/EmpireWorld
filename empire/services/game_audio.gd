class_name GameAudio
extends Node
## Sons et musique du jeu. Un seul lecteur, posé sous la racine : la musique continue quand la scène est relancée.
## Tout est doux : volumes bas, sons courts, et une rafale d'événements ne donne qu'un son.
## Pour changer un son ou un morceau : remplacer le fichier dans empire/audio en gardant son nom (voir empire/audio/LISEZMOI.md).

signal played(sound: String)      # ce qui a été joué, même quand l'appareil n'a pas de sortie audio (tests)

const SOUND_DB := -8.0
const MUSIC_DB := -12.0
const SILENCE := 4.0              # secondes entre deux morceaux
const VOICES := 4                 # sons simultanés au plus
## Durée minimale entre deux fois le même son, en millisecondes.
const GAPS := {"appui": 70, "fenetre": 250}
const EVENT_GAP := 1500
const SOUNDS := {
	"appui": preload("res://empire/audio/sons/appui.ogg"),
	"fenetre": preload("res://empire/audio/sons/fenetre.ogg"),
	"achat": preload("res://empire/audio/sons/achat.ogg"),
	"vente": preload("res://empire/audio/sons/vente.ogg"),
	"fin": preload("res://empire/audio/sons/fin.ogg"),
	"message": preload("res://empire/audio/sons/message.ogg"),
	"niveau": preload("res://empire/audio/sons/niveau.ogg"),
	"recrutement": preload("res://empire/audio/sons/recrutement.ogg"),
	"recompense": preload("res://empire/audio/sons/recompense.ogg"),
}
const MUSIC := ["res://empire/audio/musique/exploration.ogg", "res://empire/audio/musique/foret.ogg", "res://empire/audio/musique/ville.ogg"]
const EVENTS := {
	"ParcelAcquired": "achat", "BuildingBuilt": "achat", "UpgradeStarted": "achat", "HqUpgradeStarted": "achat", "ParcelUpgraded": "achat",
	"MaterialsBought": "achat", "ListingBought": "achat", "TrainingStarted": "achat", "TaskAccelerated": "achat", "PremiumOfferBought": "achat",
	"SaleDone": "vente", "ListingSold": "vente", "FirstSaleReceived": "vente", "ParcelCeded": "vente",
	"ProductionOrderDone": "fin", "BuildingUpgraded": "fin", "HqUpgraded": "fin", "TrainingDone": "fin",
	"LevelUp": "niveau", "MissionClaimed": "recompense", "DailyClaimed": "recompense",
}
const MOMENTS := ["niveau", "recrutement", "recompense"]

var away := false                 # le jeu est en arrière-plan
var track := -1                   # morceau en cours
var _begun := false               # la musique attend la fin du chargement
static var _one: GameAudio
var _settings: Node
var _mute := false                # aucune sortie audio : serveur, tests
var _voices: Array[AudioStreamPlayer] = []
var _music := AudioStreamPlayer.new()
var _rest := Timer.new()
var _last := {}                   # son → instant du dernier départ
var _last_event := -EVENT_GAP
var _page: JavaScriptObject       # le navigateur garde la fonction tant qu'elle est référencée ici


## Le lecteur du jeu, créé au premier appel.
static func of(tree: SceneTree) -> GameAudio:
	if not is_instance_valid(_one):
		_one = GameAudio.new()
		_one.name = "GameAudio"
		tree.root.add_child.call_deferred(_one)
	return _one


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_mute = AudioServer.get_driver_name() == "Dummy"
	_settings = get_node("/root/GameSettings")
	_settings.changed.connect(_on_setting)
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.volume_db = SOUND_DB
		add_child(voice)
		_voices.append(voice)
	_music.volume_db = MUSIC_DB
	# Sur le web, un « échantillon » serait décodé d'un coup : 30 Mo et un arrêt de l'image à chaque morceau.
	_music.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	_music.finished.connect(_rest.start)
	add_child(_music)
	_rest.one_shot = true
	_rest.wait_time = SILENCE
	_rest.timeout.connect(_next)
	add_child(_rest)
	get_node("/root/EventBus").any_event.connect(func(event: GameEvent) -> void: on_event(event.type, event.payload))
	get_tree().node_added.connect(_watch)
	_watch_all(get_tree().root)
	if OS.has_feature("web"):
		_page = JavaScriptBridge.create_callback(func(_args: Array) -> void: _set_away(bool(JavaScriptBridge.eval("document.hidden"))))
		JavaScriptBridge.get_interface("document").addEventListener("visibilitychange", _page)
	if _begun:
		_sync_music()


func _exit_tree() -> void:
	_music.stop()
	for voice in _voices:
		voice.stop()


## Sur le web, la perte du focus ne dit pas que l'onglet est caché (un champ de saisie la provoque) : la page le dit elle-même.
func _notification(what: int) -> void:
	if OS.has_feature("web"):
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED: _set_away(true)
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED: _set_away(false)


# --- Sons ----------------------------------------------------------------------------------------------------------------------

func play(sound: String) -> void:
	if away or not is_inside_tree() or not bool(_settings.get_value("sound")):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(sound, -EVENT_GAP)) < int(GAPS.get(sound, EVENT_GAP)):
		return
	if not GAPS.has(sound):
		# Une nouvelle arrive avec son événement : le son de l'événement suffit. Un grand moment, lui, passe toujours.
		if now - _last_event < EVENT_GAP and not MOMENTS.has(sound):
			return
		_last_event = now
	_last[sound] = now
	played.emit(sound)
	if _mute:
		return
	for voice in _voices:
		if not voice.playing:
			voice.stream = SOUNDS[sound]
			voice.play()
			return


func on_event(type: String, payload: Dictionary) -> void:
	if EVENTS.has(type) and not bool(payload.get("quiet", false)):
		play(EVENTS[type])


func _watch_all(node: Node) -> void:
	_watch(node)
	for child in node.get_children(true):
		_watch_all(child)


## Tout bouton du jeu donne le même petit son ; une fenêtre ouverte autrement (carte, notification) a le sien.
func _watch(node: Node) -> void:
	if node is BaseButton:
		if not node.pressed.is_connected(_on_button):
			node.pressed.connect(_on_button)
	elif node is NightWindow or node is NightDialog:
		_on_window()


func _on_button() -> void:
	play("appui")


func _on_window() -> void:
	if Time.get_ticks_msec() - int(_last.get("appui", -EVENT_GAP)) > int(GAPS.fenetre):
		play("fenetre")


# --- Musique -------------------------------------------------------------------------------------------------------------------

## À appeler une fois l'écran de chargement fermé : la musique ne doit pas hacher pendant que le monde se prépare.
func start_music() -> void:
	if _begun:
		return
	_begun = true
	if is_inside_tree():
		_sync_music()


func music_on() -> bool:
	return _begun and bool(_settings.get_value("music"))


func _on_setting(key: String) -> void:
	if key == "music":
		_sync_music()
	elif key == "sound" and not bool(_settings.get_value("sound")):
		for voice in _voices:
			voice.stop()


func _set_away(on: bool) -> void:
	away = on
	_music.stream_paused = on
	_rest.paused = on
	if on:
		for voice in _voices:
			voice.stop()


func _sync_music() -> void:
	if not music_on():
		_rest.stop()
		_music.stop()
		track = -1
	elif track < 0:
		_next()


## Le morceau suivant, dans l'ordre, sans fin. Un fichier absent ou illisible est sauté.
func _next() -> void:
	if not music_on():
		return
	track = (track + 1) % MUSIC.size()
	if _mute:
		return
	_music.stream = load(MUSIC[track])
	if _music.stream == null:
		_rest.start()
		return
	_music.play()
	_music.stream_paused = away
