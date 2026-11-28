class_name GameTime
extends RefCounted
## Conversion temps réel <-> temps de jeu (D-02).
## Toutes les règles du jeu sont exprimées en HEURES DE JEU ; seule `time_scale` relie
## ces heures au temps réel. Changer l'échelle ne casse donc aucune formule.
##
## time_scale = nombre de secondes de jeu écoulées par seconde réelle.
## 24 -> 1 heure réelle = 1 jour de jeu ; 1 tick (1 h de jeu) = 150 s réelles.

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
