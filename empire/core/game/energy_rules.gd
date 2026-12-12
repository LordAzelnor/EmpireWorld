class_name EnergyRules
extends RefCounted
## Énergie commune au joueur (fonctions pures, partagées par l'autorité et l'interface).
## Une seule réserve (`state.energy_pool`, millièmes) alimente toutes les entreprises : son plafond et sa régénération
## horaire sont la somme des contributions des bâtiments, chacune avec les bonus de son entreprise.
## Chaque cycle de production et chaque livraison de contrat consomme de l'énergie ; la recharge est automatique :
## besoin des lignes × couverture, la couverture grandissant avec la longévité de la partie et la rétention
## (jours de connexion consécutifs), plus le bonus du pôle logistique de l'entreprise.


## Couverture (‰ du besoin) rechargée chaque heure pour une entreprise.
static func coverage(rs: Ruleset, state: GameState, enterprise_id: int) -> int:
	return rs.energy_coverage_permille(state.tick / 24, int(state.society.get("streak", 0)), 0)


static func sale_cost(rs: Ruleset, state: GameState, src: Array, qty: int) -> int:
	var weighted := qty * 10000
	for row: Dictionary in src:
		var cut := mini(6000, state.plot_bonus(rs, int(row.get("parcel", 0)), "logistics", "sale_energy_cut_permille_per_level"))
		weighted -= int(row.qty) * cut
	var divisor := 10 * rs.energy_sale_units_per_energy()
	return (weighted + divisor - 1) / divisor


## Contribution d'un bâtiment à la régénération horaire (millièmes).
static func regen_milli(rs: Ruleset, state: GameState, b: Dictionary) -> int:
	var family: String = str(rs.building(str(b["type"]))["family"])
	var local := state.plot_bonus(rs, int(b.parcel_id), "logistics", "energy_regen_permille_per_level")
	return rs.energy_need_milli(family, int(b["level"])) * (coverage(rs, state, int(b.enterprise_id)) * 10 + local) / 10000


## Contribution d'un bâtiment au plafond (millièmes).
static func cap_milli(rs: Ruleset, b: Dictionary) -> int:
	return rs.energy_cap(int(b["level"])) * 1000


## Plafond commun (millièmes) : somme des bâtiments du joueur.
static func total_cap_milli(rs: Ruleset, state: GameState) -> int:
	var n: int = 0
	for b in state.buildings:
		n += cap_milli(rs, b)
	return n


## Régénération horaire commune (millièmes).
static func total_regen_milli(rs: Ruleset, state: GameState) -> int:
	var n: int = 0
	for b in state.buildings:
		n += regen_milli(rs, state, b)
	return n


## Solde commun (millièmes). Une réserve jamais initialisée est considérée pleine.
static func now_milli(rs: Ruleset, state: GameState) -> int:
	return state.energy_pool if state.energy_ready else total_cap_milli(rs, state)


## Texte court « 85/140 · +3,5/h » pour l'interface.
static func text(rs: Ruleset, state: GameState) -> String:
	var regen: float = float(total_regen_milli(rs, state)) / 1000.0
	return "%d/%d · +%s/h" % [now_milli(rs, state) / 1000, total_cap_milli(rs, state) / 1000, ("%.1f" % regen).replace(".", ",")]


## Migration d'une ancienne sauvegarde : somme des soldes valides des parcelles (bâties), bornée par la somme des plafonds.
static func migrate_pool(rs: Ruleset, state: GameState) -> void:
	if state.energy_ready or state.buildings.is_empty():
		state.legacy_energy.clear()
		return
	var sum: int = 0
	for b in state.buildings:
		var pid: int = int((b as Dictionary)["parcel_id"])
		sum += int(state.legacy_energy.get(pid, cap_milli(rs, b)))   # parcelle jamais initialisée : pleine
	state.energy_pool = mini(sum, total_cap_milli(rs, state))
	state.energy_ready = true
	state.legacy_energy.clear()
