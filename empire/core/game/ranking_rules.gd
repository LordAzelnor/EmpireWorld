class_name RankingRules
extends RefCounted
## Classement et bases sociales : compare la société du joueur à des sociétés simulées (en attendant
## les vrais joueurs). Même format d'entrée pour les deux : { id, name, is_player, simulated, level,
## enterprise_value, sales_total, wealth, enterprises, parcels } — des joueurs réels pourront être
## ajoutés à `entries()` sans toucher à l'affichage.

const METRICS: Array = [
	["level", "Niveau"],
	["wealth", "Fortune"],
	["enterprise_value", "Valeur des entreprises"],
	["sales_total", "Chiffre d'affaires"],
]
const RIVALS: Array = ["Maison Lambert", "Négoce Atlas", "Agence Horizon", "Halle Centrale", "Société Delmas", "Les Frères Garnier", "Coopérative du Sud"]


## Valeur des entreprises : prix de construction + améliorations réalisées de chaque bâtiment (centimes).
static func enterprise_value(rs: Ruleset, state: GameState) -> int:
	var total: int = 0
	for b in state.buildings:
		var def: Dictionary = rs.building(str((b as Dictionary)["type"]))
		total += int(def["cost_cents"])
		for lv in range(2, int((b as Dictionary)["level"]) + 1):
			total += rs.upgrade_cost_cents(def, lv)
	return total


## Valeur du stock au prix de vente du marché (centimes) : entre dans la « Fortune ».
static func stock_value(rs: Ruleset, state: GameState, world_seed: int) -> int:
	var total: int = 0
	for p in rs.products:
		var q: int = state.stock(str((p as Dictionary)["id"]))
		if q > 0:
			total += MarketRules.sale_cents(rs, state, world_seed, str((p as Dictionary)["id"]), q)
	return total


## Profil public d'un AUTRE joueur du monde en ligne : mêmes champs que les autres entrées (id = numéro de société).
static func world_entry(rs: Ruleset, state: GameState, holding_id: int, stock_value_cents: int) -> Dictionary:
	var e: Dictionary = player_entry(rs, state, stock_value_cents)
	e["id"] = holding_id
	e["is_player"] = false
	e["simulated"] = false
	return e


static func player_entry(rs: Ruleset, state: GameState, stock_value: int) -> Dictionary:
	return {"id": 0, "name": str(state.society.get("name", "Moi")), "is_player": true, "simulated": false, "level": state.level(),
		"enterprise_value": enterprise_value(rs, state), "sales_total": int(state.society.get("sales_total", 0)),
		"wealth": state.cash() + state.auction_reserve() + stock_value, "enterprises": state.enterprises.size(), "parcels": state.owned_count()}


## Sociétés simulées : valeurs déterministes (graine du monde) qui progressent avec le temps de jeu.
static func rival_entries(world_seed: int, tick: int) -> Array:
	var out: Array = []
	for i in RIVALS.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world_seed, i, "rival"])
		var pace: float = rng.randf_range(0.5, 1.6)
		var days: float = float(tick) / 24.0
		var level: int = clampi(2 + int(days * pace / 2.0) + rng.randi_range(0, 3), 1, 50)
		var value: int = int((20000.0 + rng.randf_range(0.0, 60000.0) + days * pace * 9000.0) * 1.0)
		var sales: int = int(days * pace * rng.randf_range(4000.0, 9000.0))
		out.append({"id": i + 1, "name": RIVALS[i], "is_player": false, "simulated": true, "level": level, "enterprise_value": value,
			"sales_total": sales, "wealth": value + int(rng.randf_range(50000.0, 400000.0)) + sales / 2, "enterprises": 1 + level / 6, "parcels": mini(2 + level / 3, 20)})
	return out


## Classement trié par `metric` (décroissant), avec le rang (1 = premier).
static func ranked(entries: Array, metric: String) -> Array:
	var list: Array = entries.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a[metric]) != int(b[metric]):
			return int(a[metric]) > int(b[metric])
		return int(a["id"]) < int(b["id"]))
	for i in list.size():
		(list[i] as Dictionary)["rank"] = i + 1
	return list
