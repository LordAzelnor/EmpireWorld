extends RefCounted
## Adaptateur EW-066. Les prix et les cadences sont projetés dans les règles existantes.
## Seul le contenu publié est distribué. Les objets de simulation restent temporaires.

const LIMITS := {
	"sale_xp":1000000, "cents_per_xp_sold":1000000000, "interval_hours":8760,
	"weekly_hours":8760, "max_order_hours":8760, "listing_hours":8760,
	"training_minutes":525600, "offline_cap_real_hours":8760, "staff_per_company":1000
}
## Réglage publié → [champ de levels.energy, minimum, maximum]. Les parts et les filières sont en millièmes.
const ENERGY := {
	"energy_cap":["cap_base",1,1000000], "energy_cap_level":["cap_per_level",0,1000000],
	"energy_speed":["regen_speed_permille",0,10000],
	"energy_regen":["regen_milli_per_line_hour",0,1000000000], "energy_coverage":["base_coverage_permille",0,10000],
	"energy_age_day":["longevity_permille_per_day",0,10000], "energy_age_max":["longevity_max_permille",0,10000],
	"energy_streak_day":["retention_permille_per_day",0,10000], "energy_streak_max":["retention_max_permille",0,10000],
	"energy_hour":["per_cycle_hour",1,100000], "energy_sale_units":["sale_units_per_energy",0,1000000]
}
const FAMILY_RANGE := [100,10000]


static func economic_defaults(rs: Ruleset) -> Dictionary:
	var values := {
		"sale_xp":rs.levels.xp.get("sale_xp",1),
		"cents_per_xp_sold":rs.levels.xp.get("cents_per_xp_sold",1000),
		"max_active":rs.deal_param("max_active"),
		"max_proposals":rs.deal_param("max_proposals"),
		"interval_hours":rs.sales.deals.interval_hours,
		"weekly_hours":rs.sales.deals.weekly_hours,
		"max_order_hours":rs.sales.max_order_hours,
		"listing_hours":rs.listing_hours(),
		"training_minutes":rs.training_minutes(),
		"staff_per_company":rs.staff_per_company(),
		"demolition_percent":rs.demolition_percent(),
		"offline_cap_real_hours":rs.retention.offline_cap_real_hours
	}
	for key: String in ENERGY:
		values[key] = int(rs.levels.energy[ENERGY[key][0]])
	for id: String in rs.family_ids():
		values["energy:"+id] = int(rs.levels.energy.family_mult_permille.get(id,1000))
	for p: Dictionary in rs.products:
		if p.id != "wheat": # La clé historique wheat reste l'unique prix du blé.
			values["price:"+p.id] = p.base_price_cents
	for b: Dictionary in rs.buildings:
		values["cost:"+b.id] = b.cost_cents
	return values


## Bornes d'un réglage : [minimum, maximum]. La passerelle et la console lisent les mêmes.
static func economic_range(key: String) -> Array:
	if key in ["max_active","max_proposals"]:
		return [0,100000]
	if key == "demolition_percent":
		return [0,100]
	if ENERGY.has(key):
		return ENERGY[key].slice(1)
	if key.begins_with("energy:"):
		return FAMILY_RANGE
	return [1,int(LIMITS.get(key,1000000000))]


static func economic_ranges(rs: Ruleset) -> Dictionary:
	var ranges := {}
	for key: String in economic_defaults(rs):
		ranges[key] = economic_range(key)
	return ranges


static func apply_economy(rs: Ruleset, data: Dictionary, version: int) -> void:
	for key in ["sale_xp","cents_per_xp_sold"]:
		if data.has(key):
			rs.levels.xp[key] = int(data[key])
	for key in ["weekly_hours","interval_hours","max_active","max_proposals"]:
		if data.has(key):
			rs.sales.deals[key] = int(data[key])
	# Même un aller-retour à l'ancien taux invalide un devis encore ouvert.
	if data.has("demolition_percent"):
		rs.demolition_revision = version
	for key in ["training_minutes","listing_hours","staff_per_company","demolition_percent"]:
		if data.has(key):
			rs.world[key] = int(data[key])
	if data.has("max_order_hours"):
		rs.sales.max_order_hours = int(data.max_order_hours)
	if data.has("offline_cap_real_hours"):
		rs.retention.offline_cap_real_hours = int(data.offline_cap_real_hours)
	for key: String in ENERGY:
		if data.has(key):
			rs.levels.energy[ENERGY[key][0]] = int(data[key])
	for id: String in rs.family_ids():
		if data.has("energy:"+id):
			rs.levels.energy.family_mult_permille[id] = int(data["energy:"+id])
	for p: Dictionary in rs.products:
		p.base_price_cents = int(data.get("price:"+p.id,p.base_price_cents))
	for b: Dictionary in rs.buildings:
		var price := int(data.get("cost:"+b.id,b.cost_cents))
		if price != int(b.cost_cents):
			# Les anciennes commandes sans devis ne doivent pas régler un tarif personnalisé.
			# Une règle de chantier propre reste prioritaire quel que soit l’ordre des publications.
			for target in range(1,rs.building_max_level()+1):
				var code := "%s:%d" % [b.id,target]
				if not rs.work_revision.has(code):
					rs.work_revision[code] = version
		b.cost_cents = price


static func validate_economy(rs: Ruleset, data: Dictionary) -> String:
	var keys := economic_defaults(rs)
	for key: String in keys:
		var range := economic_range(key)
		if not WorldContent.whole(data.get(key),int(range[1]),int(range[0])):
			return "Réglage économique absent ou invalide · "+key
	return ""


static func work_catalog(rs: Ruleset) -> Dictionary:
	var catalog := {}
	for b: Dictionary in rs.buildings + rs.hq.kinds + [{"id":"plot","name":"Parcelle"}]:
		var limit := rs.hq_max_level() if b.has("base_cost_cents") else rs.building_max_level()
		if b.id == EnergyRules.PLANT:
			limit = 1
		elif b.id == "plot":
			limit = int(GameState.Land.rules.max_level)
		for target in range(2 if b.id=="plot" else 1,limit+1):
			catalog["work:%s:%d" % [b.id,target]] = {
				"minutes":rs.work_minutes(b.id,target),"materials":[],"name":b.name,"type":b.id,"target":target
			}
	return catalog


static func work_check(rs: Ruleset, key: String, data: Dictionary) -> String:
	if not work_catalog(rs).has(key):
		return "Type de travaux ou niveau cible inconnu."
	var id := key.get_slice(":",1)
	var def := rs.building(id)
	var creation := key.ends_with(":1") and not def.is_empty()
	if not WorldContent.whole(data.get("minutes"),525600,0 if creation else 1):
		return "Durée du chantier invalide."
	if not data.get("materials") is Array:
		return "Liste de matériaux manquante."
	if id=="plot" and not data.materials.is_empty():
		return "Seule la durée d’amélioration du terrain est réglable ici."
	var seen := {}
	for item in data.materials:
		if not item is Dictionary or not item.get("product") is String or rs.product(item.product).is_empty() or not WorldContent.whole(item.get("qty")):
			return "Matériau inconnu ou quantité invalide."
		if seen.has(item.product):
			return "Matériau en double · "+rs.product_name(item.product)
		seen[item.product] = true
	return ""


static func apply_work(rs: Ruleset, entry: Dictionary) -> void:
	var type := str(entry.item).get_slice(":",1)
	var target := str(entry.item).get_slice(":",2)
	var code := type+":"+target
	rs.work_revision[code] = int(entry.version)
	rs.work_materials[code] = entry.value.materials.duplicate(true)
	if not rs.world.has("work_minutes"):
		rs.world.work_minutes = {}
	if not rs.world.work_minutes.has(type):
		rs.world.work_minutes[type] = {}
	rs.world.work_minutes[type][target] = int(entry.value.minutes)


static func work_quote(rs: Ruleset, key: String, clock: int, seed_value: int) -> Dictionary:
	var type := key.get_slice(":",1)
	var target := int(key.get_slice(":",2))
	var def := rs.building(type)
	var cents: int
	if type=="plot":
		cents = GameState.Land.cost(target,rs.land_rules)
	elif def.is_empty():
		cents = rs.hq_cost_cents(type,target)
	else:
		cents = int(def.cost_cents) if target==1 else rs.upgrade_cost_cents(def,target)
	var result := {"minutes":rs.work_minutes(type,target),"fixed":cents,"stock":0,"total":cents,"materials":[]}
	var market := GameState.new()
	market.tick = clock
	for m: Dictionary in rs.work_materials.get(key.trim_prefix("work:"),[]):
		var price := MarketRules.price_cents(rs,market,seed_value,m.product)
		if int(m.qty)>(Ruleset.MAX_SAFE_CENTS-int(result.total))/price:
			return {"error":"Coût des matériaux hors limites."}
		result.materials.append({"name":rs.product_name(m.product),"product":m.product,"qty":m.qty,"unit":price})
		result.stock += price*int(m.qty)
		result.total += price*int(m.qty)
	return result


## Niveau société minimal auquel chaque produit peut être obtenu sans marché.
## La construction du bâtiment producteur est un prérequis, ses améliorations non.
static func reachable_levels(rs: Ruleset, all: Dictionary) -> Dictionary:
	var access := {}
	var changed := true
	while changed:
		changed = false
		for r: Dictionary in all.values():
			var needed := rs.building_required_level(rs.building(r.building))
			for part: Dictionary in r.inputs + rs.work_materials.get(r.building+":1",[]):
				needed = maxi(needed,int(access.get(part.product,rs.max_level()+1)))
			if needed < int(access.get(r.out,rs.max_level()+1)):
				access[r.out] = needed
				changed = true
	return access


static func check_access(rs: Ruleset, all: Dictionary) -> Dictionary:
	var levels := reachable_levels(rs,all)
	var warnings := []
	for code: String in rs.work_materials:
		var id := code.get_slice(":",0)
		var target := int(code.get_slice(":",1))
		var b := rs.building(id)
		var required := rs.hq_min_player_level(target) if b.is_empty() else maxi(rs.building_required_level(b),rs.upgrade_min_player_level(target))
		if target==1 and not b.is_empty() and required==1 and not rs.work_materials[code].is_empty():
			return {"error":"Conservez les premiers bâtiments accessibles en Ducats seuls · "+str(b.name)}
		for m: Dictionary in rs.work_materials[code]:
			if not levels.has(m.product):
				return {"error":"Dépendance circulaire ou matériau inaccessible · "+rs.product_name(m.product)}
			if int(levels[m.product])>required:
				warnings.append("%s · %s est productible au niveau société %d, après le niveau %d. Achat au marché nécessaire avant ce seuil." % [code,rs.product_name(m.product),levels[m.product],required])
	return {"warnings":warnings}


## Produits dont une seule unité demande plus d'énergie que la réserve d'un bâtiment neuf.
static func _beyond_reserve(rs: Ruleset) -> Array:
	var names := []
	for b: Dictionary in rs.buildings:
		for r: Dictionary in rs.recipes_of(b):
			var name := rs.product_name(r.outputs[0].product)
			if name not in names and ProductionRules.order_energy_milli(rs.energy_cycle_cost(b.family,r)*1000,ProductionRules.batch_units(r),1) > rs.energy_cap(1)*1000:
				names.append(name)
	return names


## Ce qu'une publication rendrait plus difficile : produits hors de portée d'un seul bâtiment neuf, recharge coupée.
static func energy_warnings(before: Ruleset, after: Ruleset) -> Array:
	var warnings := []
	var known := _beyond_reserve(before)
	var names := _beyond_reserve(after).filter(func(name): return name not in known)
	if not names.is_empty():
		warnings.append("Énergie · une seule unité dépasserait la réserve d'un bâtiment de niveau 1 (%d points) : %s." % [after.energy_cap(1),", ".join(names.slice(0,6)) + (" et %d autres" % (names.size()-6) if names.size()>6 else "")])
	if energy_sample(after).regen==0:
		warnings.append("Énergie · la réserve d'un nouveau joueur ne se rechargerait plus toute seule.")
	return warnings


## Repères d'énergie calculés avec les règles du jeu, en millièmes. Le bâtiment agricole n'a ni équipe ni bonus.
static func energy_sample(rs: Ruleset) -> Dictionary:
	var wheat: Dictionary = WorldContent.recipes(rs)["field_wheat:wheat"]
	return {"small":rs.energy_cap(1)*1000,"large":rs.energy_cap(rs.building_max_level())*1000,"levels":rs.building_max_level(),
		"regen":rs.energy_recharge_milli("agriculture",1,rs.energy_coverage_permille(0,0)*10),
		"lot":int(wheat.energy)*1000,"lot_qty":wheat.qty,"sale":EnergyRules.tariff_cost({"units":rs.energy_sale_units_per_energy(),"steps":[]},100)}


static func price_impacts(before: Ruleset, after: Ruleset) -> Array:
	var impacted := []
	for b: Dictionary in before.buildings:
		for r: Dictionary in before.recipes_of(b):
			for p: Dictionary in r.inputs + r.outputs:
				if before.product_price_cents(p.product)!=after.product_price_cents(p.product):
					impacted.append(str(b.name)+" · "+before.product_name(r.outputs[0].product))
					break
	return impacted
