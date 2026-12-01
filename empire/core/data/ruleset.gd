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
var sales: Dictionary = {}
var missions: Array = []          # missions.json : missions à récompense unique (dont l'employé offert)
var errors: PackedStringArray = PackedStringArray()


static func load_from_dir(dir: String = DEFAULT_DIR) -> Ruleset:
	var rs := Ruleset.new()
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
	rs.sales = DataLoader.load_json(dir + "sales.json")
	rs.missions = DataLoader.load_json(dir + "missions.json").get("missions", [])
	rs.errors = DataValidator.validate(rs.rarities, rs.families, rs.levels, rs.world)
	if rs.biomes.is_empty():
		rs.errors.append("biomes.json vide ou introuvable")
	if rs.regions.is_empty():
		rs.errors.append("regions.json vide ou introuvable")
	return rs


# --- Temps -----------------------------------------------------------------

func time_scale() -> float:
	return float(world.get("time_scale", 24.0))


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
var _land_prices: Dictionary = {}


func purchase_price(rarity: String, owned: int) -> int:
	var base := parcel_price_cents(rarity)
	if acquisition_mode(rarity) != "purchase" or owned == 0:
		return base
	var rate := int(levels.land_growth_bps)
	var key := Vector3i(base, owned, rate)
	if not _land_prices.has(key):
		_land_prices[key] = land_price(base, owned, rate)
	return int(_land_prices[key])


## Base 10 000. Après N multiplications, les N premiers groupes sont la fraction.
## Seul le résultat final est arrondi. On arrête dès que le solde maximal serait dépassé.
static func land_price(base: int, owned: int, rate_bps: int) -> int:
	if rate_bps == 0 or owned == 0:
		return base
	var digits: Array[int] = []
	var whole := base
	while whole > 0:
		digits.append(whole % 10000)
		whole /= 10000
	for n in range(1, owned + 1):
		var carry := 0
		for i in digits.size():
			var value := digits[i] * (10000 + rate_bps) + carry
			digits[i] = value % 10000
			carry = value / 10000
		while carry > 0:
			digits.append(carry % 10000)
			carry /= 10000
		whole = 0
		for i in range(digits.size() - 1, n - 1, -1):
			if whole > (MAX_SAFE_CENTS - digits[i]) / 10000:
				return -1
			whole = whole * 10000 + digits[i]
	if digits.size() >= owned and digits[owned-1] >= 5000:
		whole += 1
	return whole if whole <= MAX_SAFE_CENTS else -1


func activity_level(slot: int) -> int:
	return int(levels.activity_slot_levels[slot])


func terrain_favors(parcel: Dictionary, family: String) -> bool:
	return family == parcel.get("family", "") or family == parcel.get("family2", "")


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


## Prix d'achat d'une parcelle (centimes) : prix de base × multiplicateur de rareté (D-22/D-30),
## arrondi à 10 $. Les raretés S et A ne se vendent qu'aux enchères système (le prix est alors
## l'estimation de valeur, base de la mise de départ).
func parcel_price_cents(rarity: String) -> int:
	var base: int = int(world.get("parcel_base_price_cents", 200000))
	var mult: int = int(get_rarity(rarity).get("parcel_price_mult_permille", 1000))
	return Money.div_round(Money.mul_ratio(base, mult, 1000), 1000) * 1000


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
func product_family(id: String) -> String:
	for b in buildings:
		var r: Variant = (b as Dictionary).get("recipe")
		if r == null:
			continue
		for o in (r as Dictionary)["outputs"]:
			if str((o as Dictionary)["product"]) == id:
				return str((b as Dictionary)["family"])
	return ""


func product_name(id: String) -> String:
	return str(product(id).get("name", id))


func product_depth(id: String) -> int:
	return int(product(id).get("market_depth", 2000))


func product_volatility(id: String) -> int:
	return int(product(id).get("volatility_permille", 80))


func product_price_cents(id: String) -> int:
	return int(product(id).get("base_price_cents", 0))


# --- Expérience et niveaux ------------------------------------------------------

func max_level() -> int:
	return int(levels.get("max_level", 50))


## XP nécessaire pour passer du niveau `level` au suivant : base × niveau^exposant.
func xp_to_next(level: int) -> int:
	var x: Dictionary = levels.get("xp", {})
	return int(round(float(x.get("base", 100)) * pow(float(level), float(x.get("exponent_permille", 1500)) / 1000.0)))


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
	return int(def["cost_cents"]) * _building_table("upgrade_cost_mult_permille", to_level) / 1000


## Durée (heures de jeu) des travaux pour passer au niveau `to_level`.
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
	var def: Dictionary = building(str(b["type"]))
	var lines: Array = b.get("lines", [])
	if not lines.is_empty():
		var q: Array = (lines[0] as Dictionary)["queue"]
		if not q.is_empty():
			return recipe_at(def, int((q[0] as Dictionary)["recipe"]))
	return recipe_at(def, 0)


func upgrade_min_player_level(to_level: int) -> int:
	return _building_table("min_player_level", to_level)


func xp_gain(kind: String) -> int:
	return int((levels.get("xp", {}) as Dictionary).get("gain_" + kind, 0))


## XP gagnée pour un montant vendu (centimes).
func xp_for_sale(revenue_cents: int) -> int:
	var per: int = int((levels.get("xp", {}) as Dictionary).get("cents_per_xp_sold", 1000))
	return revenue_cents / maxi(per, 1)


## Textes des déblocages obtenus en atteignant `level`.
func unlocks_at(level: int) -> PackedStringArray:
	var result := PackedStringArray()
	for slot in range(1, GameState.ACTIVITY_SLOTS):
		if level == activity_level(slot):
			result.append("Emplacement d’activité %d par parcelle" % (slot + 1))
	for b in buildings:
		if int((b as Dictionary)["unlock_level"]) == level and level > 1:
			result.append("Bâtiment : %s%s" % [str((b as Dictionary)["name"]), "" if (b as Dictionary)["recipe"] != null or is_sales(b) else " (bientôt)"])
	for r in rarities:
		if int((r as Dictionary).get("min_level_to_acquire", 1)) == level and level > 1:
			result.append("Parcelles de rareté %s" % str((r as Dictionary)["id"]))
	for f in family_ids():
		if family_unlock_level(str(f)) == level and level > 1:
			result.append("Catégorie : %s" % family_name(str(f)))
	for lv in range(2, building_max_level() + 1):
		if upgrade_min_player_level(lv) == level and level > 1:
			result.append("Améliorations de bâtiment : niveau %d" % lv)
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
	return maxi(1, int(recipe["cycle_hours"]) * _energy("per_cycle_hour") * _energy_family_mult(family) / 1000)


## Capacité d'énergie d'une parcelle selon le niveau de son bâtiment (unités entières).
func energy_cap(building_level: int) -> int:
	return _energy("cap_base") + _energy("cap_per_level") * maxi(building_level - 1, 0)


## Base de recharge horaire d'une ligne (millièmes d'unité), indépendante du coût d'un cycle : le coût a été doublé alors que la recharge a été divisée par deux.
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


func energy_sale_units_per_energy() -> int:
	return maxi(_energy("sale_units_per_energy"), 1)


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
	return int(hq_kind(kind).get("base_cost_cents", 0)) * _hq_table("cost_mult_permille", to_level) / 1000


func hq_hours(to_level: int) -> int:
	return _hq_table("hours", to_level)


func hq_min_player_level(to_level: int) -> int:
	return _hq_table("min_player_level", to_level)


## Bonus total (‰ ou unités) d'un bâtiment d'entreprise de niveau `level` pour la clé `key` du JSON.
func hq_bonus(kind: String, key: String, level: int) -> int:
	return int(hq_kind(kind).get(key, 0)) * level


func warehouse_capacity(level: int) -> int:
	return int(hq.get("warehouse_base_capacity", 1000)) + hq_bonus("warehouse", "capacity_per_level", level)


# --- Rétention : récompense quotidienne, commandes de PNJ, progression hors ligne -----------------

func daily_cash_cents(day_index: int, player_level: int) -> int:
	var t: Array = retention.get("daily_cash_cents", [50000])
	var base: int = int(t[clampi(day_index, 0, t.size() - 1)])
	return base * (1000 + int(retention.get("cash_level_bonus_permille", 0)) * maxi(player_level - 1, 0) / 10) / 1000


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
	if is_sales(def):
		return 1 + (level - 1) / maxi(int((def["sales"] as Dictionary).get("lines_every", 1)), 1)
	return building_lines(level)


func sales_storage(def: Dictionary, level: int) -> int:
	return int((def["sales"] as Dictionary).get("storage_per_level", 0)) * level


func sales_tolerance_permille(def: Dictionary) -> int:
	return maxi(int((def["sales"] as Dictionary).get("tolerance_permille", 1000)), 1)


func deal_param(key: String) -> int:
	return int((sales.get("deals", {}) as Dictionary).get(key, 0))


# --- Missions ------------------------------------------------------------------------------------------------------

func mission(id: String) -> Dictionary:
	for m in missions:
		if str((m as Dictionary).get("id", "")) == id:
			return m
	return {}
