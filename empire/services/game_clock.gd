extends Node
## Autoload : temps de jeu pour l'AFFICHAGE. Le client ne simule rien : le tick
## autoritaire vient de l'autorité (serveur). En solo, l'époque du monde est le lancement du jeu ;
## en ligne, l'autorité distante cale l'horloge sur celle du serveur (époque, durée d'un tick, décalage mesuré).

signal tick_changed(tick: int)

var time_scale: float = 24.0
var tick_game_hours: int = 1
var world_epoch_unix: float = 0.0
var tick: int = 0

var server_clock: bool = false
var _server_tick_seconds: float = 0.0
var _server_offset: float = 0.0
var _accumulator: float = 0.0


func _ready() -> void:
	time_scale = DataRegistry.ruleset.time_scale()
	tick_game_hours = DataRegistry.ruleset.tick_game_hours()
	world_epoch_unix = Time.get_unix_time_from_system()


## Monde en ligne : l'heure de jeu est celle du serveur (le téléphone peut avoir une horloge fausse ou coupée).
func use_server_clock(epoch_unix: float, tick_seconds: float, offset_seconds: float) -> void:
	server_clock = true
	world_epoch_unix = epoch_unix
	_server_tick_seconds = tick_seconds
	_server_offset = offset_seconds


func use_local_clock() -> void:
	server_clock = false
	_server_tick_seconds = 0.0
	_server_offset = 0.0
	world_epoch_unix = Time.get_unix_time_from_system()


func _process(delta: float) -> void:
	_accumulator += delta
	if _accumulator < 0.5:
		return
	_accumulator = 0.0
	var now_tick: int
	if server_clock and _server_tick_seconds > 0.0:
		now_tick = int(floor((Time.get_unix_time_from_system() + _server_offset - world_epoch_unix) / _server_tick_seconds))
	else:
		now_tick = GameTime.game_tick_at(Time.get_unix_time_from_system(), world_epoch_unix, time_scale, tick_game_hours)
	if now_tick != tick:
		tick = now_tick
		tick_changed.emit(tick)


func tick_phase_ms(state_tick: int = -1) -> int:
	var seconds := tick_real_seconds()
	var now := Time.get_unix_time_from_system() + (_server_offset if server_clock else 0.0)
	var last_tick := state_tick if server_clock and state_tick >= 0 else tick
	return maxi(0, floori((now - world_epoch_unix - last_tick * seconds) * 1000.0)) if seconds > 0 else 0


func tick_real_seconds() -> float:
	if server_clock and _server_tick_seconds > 0.0:
		return _server_tick_seconds
	return GameTime.tick_real_seconds(time_scale, tick_game_hours)
