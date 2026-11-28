extends Node
## Autoload : temps de jeu pour l'AFFICHAGE. Le client ne simule rien : le tick
## autoritaire vient de l'autorité (serveur). En prototype local, l'époque du monde est
## le lancement du jeu (la persistance viendra en phase 1).

signal tick_changed(tick: int)

var time_scale: float = 24.0
var tick_game_hours: int = 1
var world_epoch_unix: float = 0.0
var tick: int = 0

var _accumulator: float = 0.0


func _ready() -> void:
	time_scale = DataRegistry.ruleset.time_scale()
	tick_game_hours = DataRegistry.ruleset.tick_game_hours()
	world_epoch_unix = Time.get_unix_time_from_system()


func _process(delta: float) -> void:
	_accumulator += delta
	if _accumulator < 0.5:
		return
	_accumulator = 0.0
	var now_tick: int = GameTime.game_tick_at(Time.get_unix_time_from_system(), world_epoch_unix, time_scale, tick_game_hours)
	if now_tick != tick:
		tick = now_tick
		tick_changed.emit(tick)


func tick_real_seconds() -> float:
	return GameTime.tick_real_seconds(time_scale, tick_game_hours)
