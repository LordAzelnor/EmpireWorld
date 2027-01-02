class_name Ruleset
extends RefCounted
## Règles de jeu chargées depuis les définitions (data/*.json), sans dépendance à l'arbre
## de scène : utilisable côté client, serveur headless et tests.

const DEFAULT_DIR: String = "res://empire/data/"

var rarities: Array = []
var families: Array = []
var levels: Dictionary = {}
var world: Dictionary = {}
var biomes: Array = []
var regions: Array = []
var buildings: Array = []
var products: Array = []
var employees: Dictionary = {}
var hq: Dictionary = {}
var retention: Dictionary = {}
var acceleration: Dictionary = {}
var premium_offers: Array = []
var skins: Dictionary = {}       # skins.json : décors de parcelle vendus en jetons
var sales: Dictionary = {}
var land: Dictionary = {}
var atelier: Dictionary = {}
var missions: Array = []          # missions.json : missions à récompense unique (dont l'employé offert)
var original := {}
var published: Array = []
var factors := {}
var gifts := {}
var live_effects: Array = []
var recipe_revision := 0
var work_materials := {}
var work_revision := {}
var demolition_revision := 0
var land_rules: Dictionary = {}

func scaled(value: int, field: String) -> int:
	return (value * int(factors.get(field,100)) + 50) / 100

var errors: PackedStringArray = PackedStringArray()


static func load_from_dir(dir: String = DEFAULT_DIR) -> Ruleset:
	var rs := Ruleset.new()
	rs.land = DataLoader.load_json(dir + "foncier_prix.json")
	rs.atelier = DataLoader.load_json(dir + "atelier_foncier.json")
	rs.rarities = DataLoader.load_json(dir + "rarities.json").get("rarities", [])
	rs.families = DataLoader.load_json(dir + "families.json").get("families", [])
	rs.levels = DataLoader.load_json(dir + "levels.json")
	rs.world = DataLoader.load_json(dir + "world.json")
	rs.biomes = DataLoader.load_json(dir + "biomes.json").get("biomes", [])
	rs.regions = DataLoader.load_json(dir + "regions.json").get("regions", [])
	var bdata: Dictionary = DataLoader.load_json(dir + "buildings.json")
	rs.buildings = bdata.get("buildings", [])
	rs.products = bdata.get("products", [])
	rs.employees = DataLoader.load_json(dir + "employees.json")
	rs.hq = DataLoader.load_json(dir + "hq.json")
	rs.retention = DataLoader.load_json(dir + "retention.json")
	var shop := DataLoader.load_json(dir + "boutique.json")
	rs.acceleration = shop.get("acceleration", {})
	for entry: Dictionary in shop.get("offers", []):
		if not entry.has("prices"):
			rs.premium_offers.append(entry)
			continue
		for i in entry.prices.size():
			var variant := entry.duplicate(true)
			variant.id = "%s_%d" % [entry.id, i + 1]
			variant.quantity = i + 1
			variant.featured = entry.get("featured", false) and i == 0
			variant.price = entry.prices[i]
			variant.rewards[0].qty = i + 1
			rs.premium_offers.append(variant)
	rs.skins = DataLoader.load_json(dir + "skins.json")
	rs.sales = DataLoader.load_json(dir + "sales.json")
	rs.missions = DataLoader.load_json(dir + "missions.json").get("missions", [])
	rs.errors = DataValidator.validate(rs.rarities, rs.families, rs.levels, rs.world)
	if rs.land.get("plots", []).size() != ParcelAtlas.HISTORICAL_COUNT or rs.land.get("base", {}).size() != 9 or rs.atelier.is_empty():
		rs.errors.append("Barème foncier incomplet ou introuvable")
	if rs.biomes.is_empty():
		rs.errors.append("biomes.json vide ou introuvable")
	if rs.regions.is_empty():
		rs.errors.append("regions.json vide ou introuvable")
	return rs


# --- Temps -----------------------------------------------------------------

func time_scale() -> float:
	return float(world.get("time_scale", 1.0))


func tick_game_hours() -> int:
	return int(world.get("tick_game_hours", 1))


# --- Raretés (S la plus haute, H la plus basse) -----------------------------

func rarity_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for entry in rarities:
		var r: Dictionary = entry
		ids.append(str(r.get("id", "")))
	return ids


func get_rarity(id: String) -> Dictionary:
	for entry in rarities:
		var r: Dictionary = entry
		if str(r.get("id", "")) == id:
			return r
	return {}


func rarity_weights() -> PackedInt32Array:
	var weights: PackedInt32Array = PackedInt32Array()
	for entry in rarities:
		var r: Dictionary = entry
		weights.append(int(r.get("proportion_permille", 0)))
	return weights


## Tire une rareté selon les proportions cibles (même échelle pour parcelles et employés).
func roll_rarity(rng: GameRng) -> String:
	var index: int = rng.pick_weighted(rarity_weights())
	if index < 0:
		return ""
	return rarity_ids()[index]


func min_level_for_rarity(id: String) -> int:
	return int(get_rarity(id).get("min_level_to_acquire", 1))


## "purchase" (prix d'achat) ou "system_auction" (enchère système : raretés S et A).
func acquisition_mode(id: String) -> String:
	return str(get_rarity(id).get("acquisition", "purchase"))


func can_acquire_rarity(level: int, id: String) -> bool:
	return level >= min_level_for_rarity(id)


## Devis dans la limite exacte du protocole JSON de la passerelle. -1 = hors capacité monétaire.
const MAX_SAFE_CENTS := 9007199254740991
func land_class(parcel: Dictionary) -> Dictionary:
	var pid := int(parcel.get("id", 0))
	var grade := str(parcel.get("rarity", "H"))
	var index := int(land.base[grade])
	if pid > 0 and pid <= land.plots.size():
		var entry: Dictionary = land.classes[int(land.plots[pid-1])]
		if entry.grade == grade:
			return entry
	return land.classes[index]


func purchase_price(parcel: Dictionary, owned: int) -> int:
	var prices: Array = land_class(parcel).prices
	if owned < 0 or owned >= prices.size():
		return -1
	var cost := scaled(int(prices[owned]),"land")
	return cost if cost <= MAX_SAFE_CENTS else -1


func site_effects(parcel: Dictionary, family: String) -> Dictionary:
	var grade := str(parcel.get("rarity", ""))
	var secondary: bool = family == str(parcel.get("family2", "")) and grade in atelier.secondary_from_grades
	if family != "" and (family == parcel.get("family") or secondary):
		return land.sector_effects.get(grade, {}).get(family, {})
	return {}


func effects_text(effects: Dictionary) -> String:
	var labels := {"speed":"Cadence", "yield":"Rendement", "saving":"Économie de matières", "retail":"Débit commercial"}
	var parts := PackedStringArray()
	for effect in effects:
		parts.append("%s +%d %%" % [labels[effect], int(effects[effect])/10])
	return " · ".join(parts)


func project_gain(parcel: Dictionary, def: Dictionary) -> float:
	var ref: Array = land.project_hourly_cents.get(str(def.id), [0,0])
	var effects := site_effects(parcel, str(def.family))
	var speed := 1.0 + (int(effects.get("speed", 0)) + int(effects.get("retail",0))) / 1000.0
	return maxf(0, speed * (ref[0]*(1.0+int(effects.get("yield",0))/1000.0) - ref[1]*(1.0-int(effects.get("saving",0))/1000.0)) - (ref[0]-ref[1]))


func works_quote(kind: String, current: int, target: int, discount: int = 0) -> Dictionary:
	var def := building(kind)
	var steps := []
	var total := 0
	for level in range(current+1, target+1):
		var amount: int
		if def.is_empty():
			amount = hq_cost_cents(kind, level)
		elif level == 1:
			amount = int(def.cost_cents)
		else:
			amount = upgrade_cost_cents(def,level) * (1000-clampi(discount,0,500))/1000
		steps.append({"level":level,"amount":amount})
		total += amount
	return {"steps":steps,"total":total}


func terrain_favors(parcel: Dictionary, family: String) -> bool:
	return not site_effects(parcel, family).is_empty()


func site_bonus_text(parcel: Dictionary, family: String) -> String:
	var effects := effects_text(site_effects(parcel, family))
	return "Rang %s · %s · %s" % [parcel.rarity, family_name(family), effects] if not effects.is_empty() else ""


func building_required_level(def: Dictionary) -> int:
	if def.id == EnergyRules.PLANT:
		return int(def.unlock_level)
	return maxi(family_unlock_level(str(def.family)), int(def.unlock_level))


func is_activity_building(def: Dictionary) -> bool:
	return def.get("id") == EnergyRules.PLANT or def.get("recipe") != null or is_sales(def)


## Les bâtiments de gestion ont leur propre catalogue et leurs propres emplacements.
func parcel_catalogue(parcel: Dictionary, level: int) -> Dictionary:
	var primary := []
	var secondary := []
	var others := []
	for def: Dictionary in buildings:
		if not is_activity_building(def):
			continue
		if def.id == EnergyRules.PLANT:
			others.append(def)
		elif def.family == parcel.family:
			primary.append(def)
		elif def.family == parcel.get("family2", ""):
			secondary.append(def)
		else:
			others.append(def)
	var adapted := primary + secondary
	var recommended := {}
	for def: Dictionary in adapted:
		var required := building_required_level(def)
		if required <= level:
			recommended = def
			break
		if recommended.is_empty() or required < building_required_level(recommended):
			recommended = def
	return {"adapted": adapted, "others": others, "recommended": recommended}


# --- Familles et monde ---------------------------------------------------------

func family_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for entry in families:
		var f: Dictionary = entry
		ids.append(str(f.get("id", "")))
	return ids


## Poids de tirage du type de parcelle (‰), dans l'ordre de family_ids().
func family_weights() -> PackedInt32Array:
	var weights: PackedInt32Array = PackedInt32Array()
	for entry in families:
		var f: Dictionary = entry
		weights.append(int(f.get("parcel_weight_permille", 0)))
	return weights


## Nombre minimal de parcelles pour un nombre de joueurs attendu (D-35).
func parcels_needed(players: int) -> int:
	return players * int(world.get("min_parcels_per_player", 40))


func family_name(id: String) -> String:
	for entry in families:
		var f: Dictionary = entry
		if str(f.get("id", "")) == id:
			return str(f.get("name", id))
	return id


# --- Biomes et régions (monde réel) -----------------------------------------

func biome_name(index: int) -> String:
	if index < 0 or index >= biomes.size():
		return "?"
	return str((biomes[index] as Dictionary).get("name", "?"))


func biome_palette() -> PackedColorArray:
	var colors: PackedColorArray = PackedColorArray()
	for entry in biomes:
		var b: Dictionary = entry
		colors.append(Color(str(b.get("color", "#ff00ff"))))
	return colors


## Poids de tirage du type de parcelle sur un biome : poids de base de la famille × multiplicateur du biome.
func family_weights_for_biome(index: int) -> PackedInt32Array:
	var base: PackedInt32Array = family_weights()
	var ids: PackedStringArray = family_ids()
	var result: PackedInt32Array = PackedInt32Array()
	var mult: Dictionary = {}
	if index >= 0 and index < biomes.size():
		mult = (biomes[index] as Dictionary).get("family_mult_permille", {})
	for i in ids.size():
		var m: int = int(mult.get(ids[i], 1000))
		result.append(base[i] * m / 1000)
	return result


## Densité de parcelles d'un biome (‰) : les zones habitables reçoivent plus de parcelles.
func biome_density(index: int) -> int:
	if index < 0 or index >= biomes.size():
		return 0
	return int((biomes[index] as Dictionary).get("parcel_density_permille", 0))


# --- Économie de départ et prix ----------------------------------------------

func starting_cash() -> int:
	return int(world.get("starting_cash_cents", 1000000))


func enterprise_label(family_id: String) -> String:
	for entry in families:
		var f: Dictionary = entry
		if str(f.get("id", "")) == family_id:
			return str(f.get("enterprise_label", "Entreprise"))
	return "Entreprise"


func minimum_bid(parcel: Dictionary, current: int) -> int:
	if current == 0:
		return parcel_price_cents(str(parcel.rarity))
	var region := str(parcel.get("region", -1))
	var floor_cents := int(atelier.regional_bid_min_cents.get(region, atelier.bid_min_cents))
	return current + maxi(floor_cents, Money.mul_percent(current, int(atelier.bid_increment_bps)))


## Réserve de l’enchère et valeur de cession du terrain nu, en centimes.
func skin(id: String) -> Dictionary:
	for entry: Dictionary in skins.get("skins", []):
		if entry.id == id:
			return entry
	return {}


func parcel_price_cents(rarity: String) -> int:
	return scaled(int(land.classes[int(land.base[rarity])].prices[0]),"land")


## Bâtiments d'une famille : [{id, name, family, unlock_level, cost_cents, recipe (ou null)}].
func buildings_for(family_id: String) -> Array:
	var result: Array = []
	for b in buildings:
		if str((b as Dictionary)["family"]) == family_id:
			result.append(b)
	return result


func building(id: String) -> Dictionary:
	for b in buildings:
		if str((b as Dictionary)["id"]) == id:
			return b
	return {}


func product(id: String) -> Dictionary:
	for p in products:
		if str((p as Dictionary)["id"]) == id:
			return p
	return {}


## Catégorie (famille) d'un produit : celle du bâtiment qui le fabrique.
func product_family(id: String, include_variants: bool = false) -> String:
	for building_def: Dictionary in buildings:
		var recipes: Array = recipes_of(building_def) if include_variants else [building_def.get("recipe")]
		for recipe in recipes:
			if recipe != null:
				for output: Dictionary in recipe.outputs:
					if str(output.product) == id:
						return str(building_def.family)
	return ""


func product_name(id: String) -> String:
	return str(product(id).get("name", id))


func product_depth(id: String) -> int:
	if id == "energy":
		return int(levels.energy.solar_market.market_depth)
	return int(product(id).get("market_depth", 2000))


func product_volatility(id: String) -> int:
	if id == "energy":
		return int(levels.energy.solar_market.volatility_permille)
	return int(product(id).get("volatility_permille", 80))


func product_price_cents(id: String) -> int:
	if id == "energy":
		return int(levels.energy.solar_market.base_price_cents)
	return int(product(id).get("base_price_cents", 0))


# --- Expérience et niveaux ------------------------------------------------------

func max_level() -> int:
	return int(levels.get("max_level", 50))


## XP nécessaire pour passer du niveau `level` au suivant : base × niveau^exposant.
func xp_to_next(level: int) -> int:
	var x: Dictionary = levels.get("xp", {})
	return scaled(int(round(float(x.get("base", 100)) * pow(float(level), float(x.get("exponent_permille", 1500)) / 1000.0))),"xp")


## Améliorations de bâtiment (niveaux 1..max) : coût, bonus de production, niveau de société requis.
func building_max_level() -> int:
	return int((levels.get("building", {}) as Dictionary).get("max_level", 3))


func _building_table(key: String, level: int) -> int:
	var t: Array = (levels.get("building", {}) as Dictionary).get(key, [])
	return int(t[clampi(level, 0, t.size() - 1)]) if not t.is_empty() else 0


## Multiplicateur de production (‰) d'un bâtiment de niveau `level`.
func building_output_permille(level: int) -> int:
	return _building_table("output_bonus_permille", level)


## Coût (centimes) pour passer un bâtiment au niveau `to_level`.
func upgrade_cost_cents(def: Dictionary, to_level: int) -> int:
	return scaled(int(def["cost_cents"]) * _building_table("upgrade_cost_mult_permille", to_level) / 1000,"upgrade")


## Durée (heures de jeu) des travaux pour passer au niveau `to_level`.
## EW-066. Les prix et l’énergie ne dépendent pas de cette durée.
## Une construction de production était instantanée avant toute publication.
func work_minutes(kind: String, target: int) -> int:
	var overrides: Dictionary = world.get("work_minutes", {}).get(kind, {})
	if overrides.has(str(target)):
		return maxi(0, int(overrides[str(target)]))
	if kind == "plot":
		return GameState.Land.hours(target) * 60
	if not hq_kind(kind).is_empty():
		return hq_hours(target) * 60
	return 0 if target == 1 else upgrade_hours(target) * 60


func training_minutes() -> int:
	return maxi(1, int(world.get("training_minutes", EmployeeRules.training_hours(self) * 60)))


## Les investissements enregistrés restent indépendants des tarifs en vigueur.
func demolition_percent() -> int:
	return clampi(int(world.get("demolition_percent", 50)), 0, 100)


## Employés du monde, par compagnie fondée. Au-delà, le bureau de recrutement ne crée plus personne.
func staff_per_company() -> int:
	return maxi(1, int(world.get("staff_per_company", 20)))


func listing_hours() -> int:
	return maxi(1, int(world.get("listing_hours", ListingRules.LISTING_HOURS)))


func upgrade_hours(to_level: int) -> int:
	return _building_table("upgrade_hours", to_level)


## Recettes d'un bâtiment (la première est celle par défaut).
func recipes_of(def: Dictionary) -> Array:
	var r: Variant = def.get("recipes")
	if r is Array and not (r as Array).is_empty():
		return r
	return [def["recipe"]] if def.get("recipe") != null else []


## Nombre de lignes de production d'un bâtiment de niveau `level`.
func building_lines(level: int) -> int:
	return maxi(_building_table("lines", level), 1)


## Nombre de postes d'employés d'un bâtiment de niveau `level` (répartis librement sur ses lignes).
func staff_slots(level: int) -> int:
	return maxi(_building_table("staff_slots", level), 1)


## Recette n° `idx` d'un type de bâtiment.
func recipe_at(def: Dictionary, idx: int) -> Dictionary:
	var list: Array = recipes_of(def)
	return list[clampi(idx, 0, list.size() - 1)]


## Recette en cours sur la ligne 0 d'un bâtiment (ou la recette par défaut) : sert aux aperçus.
func recipe_for(b: Dictionary) -> Dictionary:
	var lines: Array = b.get("lines", [])
	if not lines.is_empty():
		var q: Array = (lines[0] as Dictionary)["queue"]
		if not q.is_empty():
			return ProductionRules.recipe_at(self, b, int((q[0] as Dictionary)["recipe"]))
	return ProductionRules.recipe_at(self, b, 0)


func upgrade_min_player_level(to_level: int) -> int:
	return _building_table("min_player_level", to_level)


func xp_gain(kind: String) -> int:
	return int((levels.get("xp", {}) as Dictionary).get("gain_" + kind, 0))


## XP gagnée pour un montant vendu (centimes).
func xp_for_sale(revenue_cents: int, society: Dictionary = {}) -> int:
	var rate: Dictionary = levels.get("xp", {})
	return preload("res://empire/core/game/sale_experience.gd").credit(society, revenue_cents,
		int(rate.get("sale_xp", 1)), maxi(1, int(rate.get("cents_per_xp_sold", 1000))))


## Textes des déblocages obtenus en atteignant `level`.
func unlocks_at(level: int) -> PackedStringArray:
	var result := PackedStringArray()
	for b in buildings:
		if building_required_level(b) == level and level > 1:
			result.append("Bâtiment : %s%s" % [str((b as Dictionary)["name"]), "" if is_activity_building(b) else " (bientôt)"])
	for r in rarities:
		if int((r as Dictionary).get("min_level_to_acquire", 1)) == level and level > 1:
			result.append("Parcelles de rareté %s" % str((r as Dictionary)["id"]))
	for f in family_ids():
		if family_unlock_level(str(f)) == level and level > 1:
			result.append("Catégorie : %s" % family_name(str(f)))
	for lv in range(2, building_max_level() + 1):
		if upgrade_min_player_level(lv) == level and level > 1:
			result.append("Améliorations de bâtiment : niveau %d" % lv)
		if hq_min_player_level(lv) == level and level > 1:
			result.append("Services de parcelle · niveau %d" % lv)
	if level > 1:
		result.append("Ventes +%.1f %% au total" % (float(sales_bonus_permille(level)) / 10.0))
		if level == manager_min_level():
			result.append("Managers : embauche débloquée")
	return result


## Bonus de vente (‰) lié au niveau de la société.
func sales_bonus_permille(level: int) -> int:
	return (level - 1) * int((levels.get("player", {}) as Dictionary).get("sales_bonus_permille_per_level", 0))


## Niveau de société requis pour embaucher un manager.
func manager_min_level() -> int:
	return int((levels.get("player", {}) as Dictionary).get("manager_min_level", 1))


## Nombre maximal d'employés pour un niveau de société.
func max_employees(level: int) -> int:
	return 2 + 2 * level


# --- Catégories débloquées par niveau ------------------------------------------------

func family_unlock_level(family: String) -> int:
	return int((levels.get("family_unlock_level", {}) as Dictionary).get(family, 1))


func family_unlocked(level: int, family: String) -> bool:
	return family != "" and level >= family_unlock_level(family)


# --- Énergie par parcelle ----------------------------------------------------------------

func _energy(key: String) -> int:
	return int((levels.get("energy", {}) as Dictionary).get(key, 0))


func _energy_family_mult(family: String) -> int:
	return int(((levels.get("energy", {}) as Dictionary).get("family_mult_permille", {}) as Dictionary).get(family, 1000))


## Énergie consommée par un cycle de production (unités entières).
func energy_cycle_cost(family: String, recipe: Dictionary) -> int:
	var cycles := int(recipe.get("reference_cycles", 1))
	var hours := int(recipe.cycle_hours) / cycles
	var nominal := hours * _energy("per_cycle_hour") * _energy_family_mult(family) / 1000
	return cycles * maxi(1, roundi(nominal * int(recipe.get("energy_pct",100)) / 100.0))


## Capacité d'énergie d'une parcelle selon le niveau de son bâtiment (unités entières).
func energy_cap(building_level: int) -> int:
	return _energy("cap_base") + _energy("cap_per_level") * maxi(building_level - 1, 0)


## Base de recharge horaire d’une ligne, indépendante du coût d’un cycle.
func energy_regen_base_milli() -> int:
	var e: Dictionary = levels.get("energy", {})
	return int(e.get("regen_milli_per_line_hour", _energy("per_cycle_hour") * 1000))


## Recharge de référence par heure pour les lignes d'un bâtiment (avant couverture), en millièmes d'unité.
func energy_need_milli(family: String, building_level: int) -> int:
	return building_lines(building_level) * energy_regen_base_milli() * _energy_family_mult(family) / 1000


## Couverture (‰ du besoin) rechargée chaque heure : base + longévité du jeu + rétention du joueur (+ bonus logistique).
func energy_coverage_permille(game_days: int, streak_days: int, logistics_permille: int = 0) -> int:
	var lon: int = mini(game_days * _energy("longevity_permille_per_day"), _energy("longevity_max_permille"))
	var ret: int = mini(streak_days * _energy("retention_permille_per_day"), _energy("retention_max_permille"))
	return _energy("base_coverage_permille") + lon + ret + logistics_permille


## Recharge horaire d'un bâtiment (millièmes) pour une part versée en dix-millièmes, à la vitesse générale réglée dans l'administration.
func energy_recharge_milli(family: String, building_level: int, share_bps: int) -> int:
	return energy_need_milli(family, building_level) * share_bps / 10000 * _energy("regen_speed_permille") / 1000


## Unités vendues ou livrées par point d'énergie ; 0 = les ventes ne coûtent pas d'énergie.
func energy_sale_units_per_energy() -> int:
	return maxi(_energy("sale_units_per_energy"), 0)


# --- Bâtiments d'entreprise (gestion, entrepôt, logistique) -----------------------------

func hq_kinds() -> Array:
	return hq.get("kinds", [])


func hq_kind(id: String) -> Dictionary:
	for k in hq_kinds():
		if str((k as Dictionary)["id"]) == id:
			return k
	return {}


func hq_max_level() -> int:
	return int(hq.get("max_level", 10))


func _hq_table(key: String, level: int) -> int:
	var t: Array = hq.get(key, [])
	return int(t[clampi(level, 0, t.size() - 1)]) if not t.is_empty() else 0


func hq_cost_cents(kind: String, to_level: int) -> int:
	return scaled(int(hq_kind(kind).get("base_cost_cents", 0)) * _hq_table("cost_mult_permille", to_level) / 1000,"upgrade")


func hq_hours(to_level: int) -> int:
	return _hq_table("hours", to_level)


func hq_min_player_level(to_level: int) -> int:
	return _hq_table("min_player_level", to_level)


## Bonus total (‰ ou unités) d'un bâtiment d'entreprise de niveau `level` pour la clé `key` du JSON.
func hq_bonus(kind: String, key: String, level: int) -> int:
	return int(hq_kind(kind).get(key, 0)) * level


func warehouse_capacity(level: int) -> int:
	return int(hq.get("warehouse_base_capacity", 1000)) + scaled(hq_bonus("warehouse", "capacity_per_level", level),"storage")


# --- Rétention : récompense quotidienne, commandes de PNJ, progression hors ligne -----------------

func daily_cash_cents(day_index: int, player_level: int) -> int:
	var t: Array = retention.get("daily_cash_cents", [50000])
	var base: int = int(t[clampi(day_index, 0, t.size() - 1)])
	return daily_amount(base,player_level,int(retention.get("cash_level_bonus_permille",0)))


func daily_amount(base: int, player_level: int, bonus: int) -> int:
	return base * (1000 + bonus * maxi(player_level - 1, 0) / 10) / 1000


func daily_xp(day_index: int) -> int:
	var t: Array = retention.get("daily_xp", [10])
	return int(t[clampi(day_index, 0, t.size() - 1)])


func daily_days() -> int:
	return (retention.get("daily_cash_cents", []) as Array).size()


func daily_refills_energy(day: int) -> bool:
	for d in (retention.get("energy_refill_days", []) as Array):
		if int(d) == day:   # le JSON donne des flottants : comparer en entiers
			return true
	return false


func offline_cap_hours() -> float:
	return float(retention.get("offline_cap_real_hours", 12))


func offline_min_game_hours() -> int:
	return int(retention.get("offline_min_game_hours", 2))


# --- Ventes aux PNJ et contrats entre joueurs -------------------------------------------------

## Un bâtiment de vente (famille Commerce) ne produit rien : chacune de ses lignes est un emplacement de vente.
func is_sales(def: Dictionary) -> bool:
	return def.get("sales") is Dictionary


## Durée maximale (heures de jeu) d'une production ou d'une vente lancée par le joueur (`sales.json`, `max_order_hours`).
func max_order_hours() -> int:
	return maxi(int(sales.get("max_order_hours", 24)), 1)


## Vitesse d'écoulement (‰) selon l'écart du prix au cours (ratio en ‰) ; 0 = plus personne n'achète.
func sales_speed_permille(ratio_permille: int) -> int:
	for step in sales.get("price_speed_permille", []):
		if ratio_permille <= int((step as Array)[0]):
			return int((step as Array)[1])
	return 0


## Vitesse de vente (‰ du niveau 1) d'un bâtiment de vente de niveau `level` : courbe paramétrable (`sales.json`).
func sales_level_curve_permille(level: int) -> int:
	var c: Array = sales.get("level_curve_permille", [1000])
	return int(c[clampi(level - 1, 0, c.size() - 1)])


## Vitesse de vente de base d'un produit (millièmes d'unité par heure et par emplacement, niveau 1).
func product_sale_speed_milli(product_id: String) -> int:
	return int(product(product_id).get("sale_speed_milli", 0))


## Débit nominal d'écoulement d'une annonce de marché (millièmes d'unité par heure de jeu) : la vitesse de vente du produit si elle existe,
## sinon son débit de fabrication (meilleure recette, quantité / cycle) — un produit se vend au rythme où on sait le produire.
func market_flow_milli(product_id: String) -> int:
	var sp: int = product_sale_speed_milli(product_id)
	if sp > 0:
		return sp
	var best: int = 0
	for b in buildings:
		for rec in recipes_of(b as Dictionary):
			for o in (rec as Dictionary)["outputs"]:
				if str((o as Dictionary)["product"]) == product_id:
					best = maxi(best, int((o as Dictionary)["qty"]) * 1000 / maxi(int((rec as Dictionary)["cycle_hours"]), 1))
	return maxi(best, 1000)


func product_sellable_pnj(product_id: String) -> bool:
	return bool(product(product_id).get("sellable_pnj", false))


## Ce bâtiment de vente peut-il vendre ce produit aux PNJ ?
func building_sells(def: Dictionary, product_id: String) -> bool:
	return is_sales(def) and product_sellable_pnj(product_id) and (product(product_id).get("sold_by", []) as Array).has(str(def["id"]))


## Nombre d'emplacements (références) : table commune pour la production, spécifique pour la vente.
func lines_for(def: Dictionary, level: int) -> int:
	if def.get("id") == EnergyRules.PLANT:
		return 0
	if is_sales(def):
		return 1 + (level - 1) / maxi(int((def["sales"] as Dictionary).get("lines_every", 1)), 1)
	return building_lines(level)


func sales_storage(def: Dictionary, level: int) -> int:
	return int((def["sales"] as Dictionary).get("storage_per_level", 0)) * level


func sales_tolerance_permille(def: Dictionary) -> int:
	return maxi(int((def["sales"] as Dictionary).get("tolerance_permille", 1000)), 1)


const DEAL_LIMITS := {"max_active":5, "max_proposals":2}


func deal_param(key: String) -> int:
	return int((sales.get("deals", {}) as Dictionary).get(key, DEAL_LIMITS.get(key, 0)))


# --- Missions ------------------------------------------------------------------------------------------------------

func mission(id: String) -> Dictionary:
	for m in missions:
		if str((m as Dictionary).get("id", "")) == id:
			return m
	return {}
