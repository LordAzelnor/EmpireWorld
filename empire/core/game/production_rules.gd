class_name ProductionRules
extends RefCounted
## Production unité par unité. Une recette décrit un lot de référence (`outputs[0].qty` unités du produit principal en
## `cycle_hours` heures de jeu, avec ses intrants et son énergie) ; une commande porte sur un NOMBRE D'UNITÉS.
## Tout est proportionnel au produit : durée d'une unité = cycle_hours / qty, intrants et énergie par unité = part du lot.
## Les intrants (et l'énergie) d'une unité sont prélevés quand elle démarre ; les arrondis sont cumulés pour qu'un lot
## complet coûte exactement ce que dit la recette (ex. 2,5 composants par téléphone → 3, 2, 3, 2…).
## Les bonus (équipe, manager, siège, niveau du bâtiment) accélèrent la production : durée d'une unité / multiplicateur.

const MAX_UNITS_PER_TICK: int = 600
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


## La recette a déjà reçu les effets de spécialité dans recipe_at.
static func material_margin(recipe: Dictionary, units: int, prices: Dictionary) -> Dictionary:
	if recipe.is_empty() or units <= 0:
		return {}
	var detail := []
	var value := 0
	var cost := 0
	for group in ["outputs","inputs"]:
		var outgoing: bool = group == "outputs"
		var entries: Array = recipe.outputs if outgoing else inputs_for(recipe, units)
		for item: Dictionary in entries:
			var qty := int(item.qty) * units / batch_units(recipe) if outgoing else int(item.qty)
			if qty <= 0:
				continue
			var rate := int(prices.get(item.product, 0))
			if rate <= 0:
				return {}
			var subtotal := qty * rate
			if outgoing:
				value += subtotal
			else:
				cost += subtotal
			detail.append({"product":item.product,"qty":qty,"rate":rate,"amount":subtotal,"output":outgoing})
	return {"value":value,"cost":cost,"margin":value-cost,"detail":detail}


## Travail nominal d'une unité, en millionièmes d'heure de jeu (durée à rendement 1000 ‰).
static func unit_work(recipe: Dictionary) -> int:
	return maxi(cycle_minutes(recipe) * 10000 * int(recipe.get("duration_pct",100)) / (60 * batch_units(recipe)), 1)


static func cycle_ms(recipe: Dictionary) -> int:
	return cycle_minutes(recipe) * GameTime.MINUTE_MS * int(recipe.get("duration_pct",100)) / 100


static func cycle_minutes(recipe: Dictionary) -> int:
	return maxi(1, int(recipe.get("cycle_minutes", int(recipe["cycle_hours"]) * 60)))


## Le tiers de micro-heure représente exactement une minute (50 000), y
## compris les coefficients en pourcentage. Le champ historique acc est
## conservé en micro-heures, avec au plus deux tiers en complément.
static func work_for(recipe: Dictionary, units: int, made := 0) -> int:
	var scale := cycle_minutes(recipe) * 500 * int(recipe.get("duration_pct", 100))
	var denominator := batch_units(recipe)
	return maxi(units, (made + units) * scale / denominator - made * scale / denominator)


static func progress(line: Dictionary) -> int:
	return int(line.get("acc", 0)) * 3 + int(line.get("work_sub", 0))


static func effective_budget(recipe: Dictionary, mult: int) -> int:
	return mini(hour_budget(mult) * 3, work_for(recipe, MAX_UNITS_PER_TICK))


## Travail accompli par une ligne en une heure de jeu, pour un multiplicateur de production en ‰.
static func hour_budget(mult_permille: int) -> int:
	return maxi(mult_permille, 1) * 1000


## Durée d'une unité en millièmes d'heure de jeu pour un multiplicateur de production en ‰ (1000 = nominal).
static func unit_milli_hours(recipe: Dictionary, mult_permille: int) -> int:
	return duration_milli_hours(recipe, 1, mult_permille)


## Cumul du travail avant arrondi. Le garde-fou de la simulation est partagé
## avec le lancement et l’aperçu joueur, y compris pour de très grands lots.
static func duration_milli_hours(recipe: Dictionary, units: int, mult_permille: int) -> int:
	var speed := effective_budget(recipe, mult_permille)
	return maxi(1, (work_for(recipe, units) * 1000 + speed / 2) / speed) if units > 0 else 0


static func max_units_for_time(recipe: Dictionary, mult_permille: int, max_hours: int) -> int:
	var speed := effective_budget(recipe, mult_permille)
	var lower := 0
	var upper := mini(MAX_ORDER_UNITS, max_hours * MAX_UNITS_PER_TICK)
	while lower < upper:
		var mid := (lower + upper + 1) / 2
		if work_for(recipe, mid) <= speed * max_hours:
			lower = mid
		else:
			upper = mid - 1
	return lower


## Durée totale (heures de jeu, arrondie au-dessus) de `units` unités.
static func hours_for(recipe: Dictionary, units: int, mult_permille: int) -> int:
	var mh := duration_milli_hours(recipe, units, mult_permille)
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
	return team_mult_permille(rs, st, b, st.team_of_line(int(b["id"]), li))


static func team_mult_permille(rs: Ruleset, st: GameState, b: Dictionary, team: Array, office_level := -1) -> int:
	if team.is_empty():
		return 0
	var eid: int = int(b["enterprise_id"])
	var y: int = EmployeeRules.team_yield_permille(rs, team, str(rs.building(str(b["type"]))["family"]))
	var plot := int(b.parcel_id)
	var office := st.service_level(plot, "management") if office_level < 0 else office_level
	var local := GameState.Land.bonus(rs, st.plot_level(plot), "management", "production_permille_per_level", office)
	y = y * ((1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "production")) * 10 + local) / 10000
	y = y * GameState.Land.factor(st.plot_level(int(b.parcel_id))) / 10000
	var manager := st.manager_of(eid)
	if not manager.is_empty():
		y = y * (100 + EmployeeRules.percent(manager, str(rs.building(str(b.type)).family), "cadence")) / 100
	y = y * site_multiplier(rs, b) / 1000
	var boost: Dictionary=st.society.get("gift_boost",{})
	if not GameTime.due(st, boost, "end"):
		y=y*(100+int(boost.percent))/100
	for effect: Dictionary in rs.live_effects:
		if effect.family in ["all",rs.building(str(b.type)).family]:
			y=y*(100+int(effect.percent))/100
	return maxi(y * rs.building_output_permille(int(b["level"])) / 1000, 1)


static func crew_cycle_energy(rs: Ruleset, st: GameState, b: Dictionary, recipe: Dictionary, team: Array) -> int:
	var family := str(rs.building(str(b.type)).family)
	var staff := team.duplicate()
	var manager := st.manager_of(int(b.enterprise_id))
	if not manager.is_empty():
		staff.append(manager)
	return rs.energy_cycle_cost(family, recipe) * EmployeeRules.crew_energy_permille(rs, staff, family)


## Les postes sont partagés entre toutes les lignes de ce seul bâtiment.
static func draft_team(rs: Ruleset, st: GameState, b: Dictionary, li: int, ids: Array) -> Dictionary:
	if ids.is_empty():
		return {"error": "no_staff"}
	var occupied := 0
	for person: Dictionary in st.employees:
		if int(person.assigned) == int(b.id) and int(person.get("line", 0)) != li:
			occupied += 1
	if occupied + ids.size() > rs.staff_slots(int(b.level)) and not ids.all(func(id): return st.team_of_line(int(b.id), li).any(func(e): return e.id == id)):
		return {"error": "team_full"}
	var team: Array = []
	var seen := {}
	for id in ids:
		if typeof(id) != TYPE_INT and (typeof(id) != TYPE_FLOAT or id != floor(id)):
			return {"error": "unknown_employee"}
		var e := st.employee(int(id))
		if e.is_empty() or seen.has(int(id)):
			return {"error": "unknown_employee"}
		if EmployeeRules.is_manager(e) or EmployeeRules.is_training(e) or bool(e.suspended):
			return {"error": "employee_unavailable"}
		if int(e.assigned) != 0 and (int(e.assigned) != int(b.id) or int(e.get("line", 0)) != li):
			return {"error": "employee_busy"}
		seen[int(id)] = true
		team.append(e)
	return {"team": team}


## Lot équivalent entier. La durée et les coûts restent proportionnels, même pour une recette d'une seule voiture.
static func recipe_at(rs: Ruleset, b: Dictionary, index: int) -> Dictionary:
	return adjusted(rs.recipe_at(rs.building(str(b.type)), index), b)


static func order_recipe(rs: Ruleset, b: Dictionary, order: Dictionary) -> Dictionary:
	if order.has("recipe_snapshot"):
		return adjusted(order.recipe_snapshot,b)
	return recipe_at(rs,b,int(order.recipe))


static func adjusted(raw: Dictionary, b: Dictionary) -> Dictionary:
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
	if raw.has("cycle_minutes"):
		recipe.cycle_minutes = int(raw.cycle_minutes)*scale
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


static func shelf_quality(rs: Ruleset, st: GameState, b: Dictionary, li := 0) -> int:
	var bonuses: Array[int] = []
	var staff := st.team_of_line(int(b.id), li)
	var manager := st.manager_of(int(b.enterprise_id))
	if not manager.is_empty():
		staff.append(manager)
	for e: Dictionary in staff:
		bonuses.append(EmployeeRules.percent(e, "commerce", "cadence") * 10)
	bonuses.sort()
	bonuses.reverse()
	var crew_rate := 1000
	for i in bonuses.size():
		crew_rate += bonuses[i] * (1000 if i == 0 else int(rs.employees.second_worker_weight_permille)) / 1000
	return crew_rate * sales_quality(rs, st, int(b.enterprise_id)) / 1000 * (1000 + int(b.get("effects", {}).get("retail", 0))) / 1000 * GameState.Land.factor(st.plot_level(int(b.parcel_id))) / 10000


## Qualité de vente d'une entreprise en ‰ : manager de vente et bureau d'entreprise. Accélère l'écoulement (rayons et annonces).
static func sales_quality(rs: Ruleset, st: GameState, eid: int) -> int:
	return 1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "sales")


## Bonus de revenu des ventes en ‰ : manager de vente puis niveau de société.
static func sales_revenue_permille(rs: Ruleset, st: GameState, eid: int) -> int:
	return (1000 + EmployeeRules.manager_bonus_permille(rs, st.manager_of(eid), "sales")) * (1000 + rs.sales_bonus_permille(st.level())) / 1000


## Avancement (0..1000) de l'unité en cours d'une ligne de production.
static func unit_progress_permille(rs: Ruleset, b: Dictionary, li: int) -> int:
	var line: Dictionary = (b["lines"] as Array)[li]
	if (line["queue"] as Array).is_empty() or not bool(line["running"]):
		return 0
	var recipe: Dictionary = order_recipe(rs,b,line.queue[0])
	return clampi(progress(line) * 1000 / work_for(recipe, 1, int(line.queue[0].get("made", 0))), 0, 1000)


## Unités du produit principal fabriquées par heure de jeu, en millièmes, pour un multiplicateur donné.
static func units_per_hour_milli(recipe: Dictionary, mult_permille: int) -> int:
	return mini(MAX_UNITS_PER_TICK * 1000, hour_budget(mult_permille) * 1000 / unit_work(recipe))
