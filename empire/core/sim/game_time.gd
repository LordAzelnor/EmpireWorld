class_name GameTime
extends RefCounted
## Conversion temps réel <-> temps de jeu (D-02).
## Toutes les règles du jeu sont exprimées en HEURES DE JEU ; seule `time_scale` relie
## ces heures au temps réel. Changer l'échelle ne casse donc aucune formule.
##
## time_scale = nombre de secondes de jeu écoulées par seconde réelle.
## Horloge normale à échelle 1. Un tick reste un repère de calendrier.
const HOUR_MS := 3600000
const MINUTE_MS := 60000


static func elapsed(st: GameState) -> int:
	return st.tick * HOUR_MS + st.phase_ms


static func deadline(data: Dictionary, field: String) -> int:
	var legacy := int(data.get(field, 0))
	var precise := int(data.get(field + "_ms", legacy * HOUR_MS))
	# Les écritures antérieures ne modifiaient que le champ en heures.
	return precise if (precise + HOUR_MS - 1) / HOUR_MS == legacy else legacy * HOUR_MS


static func remaining(st: GameState, data: Dictionary, field: String) -> String:
	return duration(deadline(data, field) - elapsed(st))


static func due(st: GameState, data: Dictionary, field: String) -> bool:
	return deadline(data, field) <= elapsed(st)


static func schedule(st: GameState, data: Dictionary, field: String, duration: int) -> void:
	var stamp := elapsed(st) + duration
	data[field + "_ms"] = stamp
	data[field] = (stamp + HOUR_MS - 1) / HOUR_MS


static func work_left(task: Dictionary) -> int:
	return int(task.get("work_left_ms", int(task.get("upgrade_left", 0)) * HOUR_MS))


static func begin_work(task: Dictionary, minutes: int) -> void:
	task.work_total_ms = minutes * MINUTE_MS
	task.work_left_ms = task.work_total_ms
	task.upgrade_left = (minutes + 59) / 60


static func spend_work(task: Dictionary, duration_ms: int) -> bool:
	task.work_left_ms = maxi(0, work_left(task) - duration_ms)
	task.upgrade_left = (int(task.work_left_ms) + HOUR_MS - 1) / HOUR_MS
	return task.work_left_ms == 0


static func work_ratio(task: Dictionary, nominal_minutes: int) -> float:
	var total := maxi(1, int(task.get("work_total_ms", nominal_minutes * MINUTE_MS)))
	return clampf(1.0 - float(work_left(task)) / total, 0.0, 1.0)


static func duration(ms: int) -> String:
	var minutes := (maxi(ms, 0) + MINUTE_MS - 1) / MINUTE_MS
	if minutes == 0:
		return "Immédiat"
	if minutes < 60:
		return "%d min" % minutes
	if minutes % 1440 == 0:
		return "%d j" % (minutes / 1440)
	return "%d h" % (minutes / 60) if minutes % 60 == 0 else "%d h %02d min" % [minutes / 60, minutes % 60]


const SECONDS_PER_GAME_HOUR: float = 3600.0
const HOURS_PER_DAY: int = 24
const DAYS_PER_SEASON: int = 91
const DAYS_PER_YEAR: int = 365


## Durée réelle d'un tick, en secondes.
static func tick_real_seconds(time_scale: float, tick_game_hours: int = 1) -> float:
	return SECONDS_PER_GAME_HOUR * tick_game_hours / time_scale


## Numéro de tick à un instant réel donné (secondes Unix), depuis l'époque du monde.
static func game_tick_at(real_unix: float, epoch_unix: float, time_scale: float, tick_game_hours: int = 1) -> int:
	var game_hours: float = (real_unix - epoch_unix) * time_scale / SECONDS_PER_GAME_HOUR
	return maxi(0, floori(game_hours / tick_game_hours))


## Instant réel (secondes Unix) du début d'un tick.
static func real_unix_of_tick(tick: int, epoch_unix: float, time_scale: float, tick_game_hours: int = 1) -> float:
	return epoch_unix + float(tick * tick_game_hours) * SECONDS_PER_GAME_HOUR / time_scale


## Date de jeu d'un tick : année, jour de l'année, heure, saison (0 à 3).
@warning_ignore("integer_division")
static func describe(tick: int, tick_game_hours: int = 1) -> Dictionary:
	var hours: int = tick * tick_game_hours
	var days: int = hours / HOURS_PER_DAY
	var year: int = days / DAYS_PER_YEAR
	var day_of_year: int = days % DAYS_PER_YEAR
	return {
		"year": year,
		"day_of_year": day_of_year,
		"hour": hours % HOURS_PER_DAY,
		"season": mini(day_of_year / DAYS_PER_SEASON, 3),
	}
