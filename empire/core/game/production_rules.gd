class_name ProductionRules
extends RefCounted
## Production unité par unité. Une recette décrit un lot de référence (`outputs[0].qty` unités du produit principal en
## `cycle_hours` heures de jeu, avec ses intrants et son énergie) ; une commande porte sur un NOMBRE D'UNITÉS.
## Tout est proportionnel au produit : durée d'une unité = cycle_hours / qty, intrants et énergie par unité = part du lot.
## Les intrants (et l'énergie) d'une unité sont prélevés quand elle démarre ; les arrondis sont cumulés pour qu'un lot
## complet coûte exactement ce que dit la recette (ex. 2,5 composants par téléphone → 3, 2, 3, 2…).
## Les bonus (équipe, manager, siège, niveau du bâtiment) accélèrent la production : durée d'une unité / multiplicateur.

const MAX_ORDER_UNITS: int = 100000   # plafond d'une commande en quantité (au-delà : « en continu »)


## Unités du produit principal du lot de référence (≥ 1).
static func batch_units(recipe: Dictionary) -> int:
	var outs: Array = recipe.get("outputs", [])
	if outs.is_empty():
		return 1
	return maxi(int((outs[0] as Dictionary)["qty"]), 1)


## Énergie totale (millièmes) d'un ordre de `count` unités : somme des parts arrondies des unités = (count × cycle) / lot, arrondi vers le haut.
static func order_energy_milli(cycle_milli: int, batch: int, count: int) -> int:
	if cycle_milli <= 0 or count <= 0:
		return 0
	return (count * cycle_milli + batch - 1) / maxi(batch, 1)


## Part arrondie vers le HAUT, cumulée : ce que coûte la n-ième unité (n ≥ 1) d'un total `total` par lot de `q` unités.
static func ceil_share(total: int, q: int, n: int) -> int:
	if total <= 0 or n <= 0:
		return 0
	return (n * total + q - 1) / q - ((n - 1) * total + q - 1) / q


## Part arrondie vers le BAS, cumulée : ce que rend la n-ième unité pour une sortie (sous-produits).
static func floor_share(total: int, q: int, n: int) -> int:
	if total <= 0 or n <= 0:
		return 0
	return n * total / q - (n - 1) * total / q


## Intrants cumulés pour `units` unités démarrées à partir de la n0-ième (total d'un ordre ou d'un aperçu).
static func inputs_for(recipe: Dictionary, units: int, n0: int = 0) -> Array:
	var q: int = batch_units(recipe)
	var out: Array = []
	for i in recipe.get("inputs", []):
		var total: int = ((n0 + units) * int((i as Dictionary)["qty"]) + q - 1) / q - (n0 * int((i as Dictionary)["qty"]) + q - 1) / q
		if total > 0:
			out.append({"product": str((i as Dictionary)["product"]), "qty": total})
	return out


## Travail nominal d'une unité, en millionièmes d'heure de jeu (durée à rendement 1000 ‰).
static func unit_work(recipe: Dictionary) -> int:
	return maxi(int(recipe["cycle_hours"]) * 1000000 / batch_units(recipe), 1)


## Travail accompli par une ligne en une heure de jeu, pour un multiplicateur de production en ‰.
static func hour_budget(mult_permille: int) -> int:
	return maxi(mult_permille, 1) * 1000


## Durée d'une unité en millièmes d'heure de jeu pour un multiplicateur de production en ‰ (1000 = nominal).
static func unit_milli_hours(recipe: Dictionary, mult_permille: int) -> int:
	var q: int = batch_units(recipe)
	return maxi(int(recipe["cycle_hours"]) * 1000 * 1000 / (q * maxi(mult_permille, 1)), 1)


## Durée totale (heures de jeu, arrondie au-dessus) de `units` unités.
static func hours_for(recipe: Dictionary, units: int, mult_permille: int) -> int:
	var mh: int = unit_milli_hours(recipe, mult_permille) * units
	return (mh + 999) / 1000


## Texte de durée en heures de jeu → « 1 h 12 min » (la minute de jeu est la 1/60 d'heure).
static func duration_text(milli_hours: int) -> String:
	var minutes: int = int(round(float(milli_hours) * 60.0 / 1000.0))
	if minutes < 1:
		return "moins d'1 min"
	if minutes < 60:
		return "%d min" % minutes
	var h: int = minutes / 60
	var m: int = minutes % 60
	if h >= 24:
		return "%d j %d h" % [h / 24, h % 24] if h % 24 > 0 else "%d j" % (h / 24)
	return "%d h %02d min" % [h, m] if m > 0 else "%d h" % h


## Durée réelle (secondes) d'une durée de jeu : 1 heure de jeu = tick_real_seconds().
static func real_seconds(milli_hours: int, tick_real_seconds: float) -> float:
	return float(milli_hours) / 1000.0 * tick_real_seconds


static func real_text(seconds: float) -> String:
	if seconds < 90.0:
		return "%d s" % int(round(seconds))
	if seconds < 5400.0:
		return "%d min" % int(round(seconds / 60.0))
	return "%.1f h" % (seconds / 3600.0)


# --- Multiplicateurs (partagés par l'autorité et l'interface : même calcul, aucun écart d'affichage) ---------------

## Multiplicateur de production d'une ligne en ‰ (1000 = nominal) : rendement de l'équipe, manager et siège (production), niveau du bâtiment.
## 0 sans employé sur la ligne (production en pause).
static func line_mult_permille(rs: Ruleset, st: GameState, b: Dictionary, li: int) -> int:
	var team: Array = st.team_of_line(int(b["id"]), li)
	if team.is_empty():
		return 0
	var eid: int = int(b["enterprise_id"])
	var y: int = EmployeeRules.team_yield_permille(rs, team, str(rs.building(str(b["type"]))["family"]))
	y = y * (1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "production") + rs.hq_bonus("management", "production_permille_per_level", st.hq_level(eid, "management"))) / 1000
	y = y * site_multiplier(rs, b) / 1000
	return maxi(y * rs.building_output_permille(int(b["level"])) / 1000, 1)


## Lot équivalent entier. La durée et les coûts restent proportionnels, même pour une recette d'une seule voiture.
static func recipe_at(rs: Ruleset, b: Dictionary, index: int) -> Dictionary:
	var raw := rs.recipe_at(rs.building(str(b.type)), index)
	var effects: Dictionary = b.get("effects", {})
	var yield_pm := 1000 + int(effects.get("yield",0))
	var material_pm := 1000 - int(effects.get("saving",0))
	if raw.is_empty() or (yield_pm == 1000 and material_pm == 1000):
		return raw
	var scale := 1
	for group: String in ["inputs","outputs"]:
		var factor := material_pm if group == "inputs" else yield_pm
		for item: Dictionary in raw[group]:
			var denominator := 1000 / _gcd(1000,int(item.qty)*factor)
			scale = scale * denominator / _gcd(scale,denominator)
	var recipe := raw.duplicate(true)
	recipe.cycle_hours = int(raw.cycle_hours)*scale
	recipe.reference_cycles = scale
	for group: String in ["inputs","outputs"]:
		var factor := material_pm if group == "inputs" else yield_pm
		for item: Dictionary in recipe[group]:
			item.qty = int(item.qty)*scale*factor/1000
	return recipe


static func _gcd(a: int, b: int) -> int:
	while b != 0:
		var rest := a % b
		a = b
		b = rest
	return a


static func site_multiplier(rs: Ruleset, b: Dictionary) -> int:
	return 1000 + (int(b.get("effects", {}).get("speed", 0)))


static func shelf_quality(rs: Ruleset, st: GameState, b: Dictionary) -> int:
	return sales_quality(rs, st, int(b.enterprise_id)) * (1000 + int(b.get("effects", {}).get("retail", 0))) / 1000


## Qualité de vente d'une entreprise en ‰ : manager de vente et bureau d'entreprise. Accélère l'écoulement (rayons et annonces).
static func sales_quality(rs: Ruleset, st: GameState, eid: int) -> int:
	return 1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "sales") + rs.hq_bonus("management", "production_permille_per_level", st.hq_level(eid, "management"))


## Bonus de revenu des ventes en ‰ : manager de vente puis niveau de société.
static func sales_revenue_permille(rs: Ruleset, st: GameState, eid: int) -> int:
	return (1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "sales")) * (1000 + rs.sales_bonus_permille(st.level())) / 1000


## Avancement (0..1000) de l'unité en cours d'une ligne de production.
static func unit_progress_permille(rs: Ruleset, b: Dictionary, li: int) -> int:
	var line: Dictionary = (b["lines"] as Array)[li]
	if (line["queue"] as Array).is_empty() or not bool(line["running"]):
		return 0
	var recipe: Dictionary = recipe_at(rs,b, int(((line["queue"] as Array)[0] as Dictionary)["recipe"]))
	return clampi(int(line.get("acc", 0)) * 1000 / unit_work(recipe), 0, 1000)


## Unités du produit principal fabriquées par heure de jeu, en millièmes, pour un multiplicateur donné.
static func units_per_hour_milli(recipe: Dictionary, mult_permille: int) -> int:
	return hour_budget(mult_permille) * 1000 / unit_work(recipe)
