class_name EnergyRules
extends RefCounted
## Énergie par parcelle (fonctions pures, partagées par l'autorité et l'interface).
## Chaque cycle de production consomme de l'énergie ; chaque vente aussi (sur les parcelles de l'entreprise).
## La recharge est automatique : besoin des lignes × couverture, la couverture grandissant avec la
## longévité de la partie et la rétention (jours de connexion consécutifs), plus le bonus du pôle logistique.


## Couverture (‰ du besoin) rechargée chaque heure pour une entreprise.
static func coverage(rs: Ruleset, state: GameState, enterprise_id: int) -> int:
	var log_pm: int = rs.hq_bonus("logistics", "energy_regen_permille_per_level", state.hq_level(enterprise_id, "logistics"))
	return rs.energy_coverage_permille(state.tick / 24, int(state.society.get("streak", 0)), log_pm)


## Énergie rechargée par heure (millièmes) pour un bâtiment.
static func regen_milli(rs: Ruleset, state: GameState, b: Dictionary) -> int:
	var family: String = str(rs.building(str(b["type"]))["family"])
	return rs.energy_need_milli(family, int(b["level"])) * coverage(rs, state, int(b["enterprise_id"])) / 1000


static func cap_milli(rs: Ruleset, b: Dictionary) -> int:
	return rs.energy_cap(int(b["level"])) * 1000


## Énergie actuelle (millièmes) ; une parcelle jamais initialisée est considérée pleine.
static func now_milli(rs: Ruleset, state: GameState, b: Dictionary) -> int:
	return int(state.energy.get(int(b["parcel_id"]), cap_milli(rs, b)))


## Texte court « 85/140 · +3,5/h » pour l'interface.
static func text(rs: Ruleset, state: GameState, b: Dictionary) -> String:
	var regen: float = float(regen_milli(rs, state, b)) / 1000.0
	return "%d/%d · +%s/h" % [now_milli(rs, state, b) / 1000, cap_milli(rs, b) / 1000, ("%.1f" % regen).replace(".", ",")]
