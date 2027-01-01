class_name WorldContent
extends RefCounted
const Economics := preload("res://empire/core/game/economic_content.gd")
## Projection du contenu publié. Les brouillons et les identités restent dans la passerelle.
const FIELDS := ["world", "hq", "levels", "sales", "rarities", "products", "buildings", "premium_offers", "missions", "retention"]
const FACTORS := ["duration","energy","land","upgrade","wages","xp","storage","boost"]

static func economy(rs: Ruleset) -> Dictionary:
	var data := {"buyer":rs.sales.buyer_fee_bps,"seller":rs.sales.seller_fee_bps,"capital":rs.starting_cash(),"wheat":rs.product_price_cents("wheat")}
	data.merge(Economics.economic_defaults(rs))
	for key in FACTORS:
		data[key] = 100
	return data

static func recipes(rs: Ruleset) -> Dictionary:
	var result := {}
	for b: Dictionary in rs.buildings:
		for i in rs.recipes_of(b).size():
			var r := rs.recipe_at(b,i)
			var out: String = r.outputs[0].product
			var key := str(b.id) + ":" + out
			if result.has(key):
				push_error("Variante de recette ambiguë " + key)
				return {}
			result[key] = {"building":b.id,"site":b.name,"family":b.family,"out":out,"name":rs.product_name(out),"index":i,
				"qty":ProductionRules.batch_units(r),"hours":r.cycle_hours,"inputs":r.inputs,"energy":rs.energy_cycle_cost(b.family,r)}
	return result

static func unlocks(rs: Ruleset) -> Dictionary:
	var result := {}
	for family in rs.family_ids():
		result["family:"+str(family)] = rs.family_unlock_level(family)
	for b: Dictionary in rs.buildings:
		result["building:"+str(b.id)] = b.get("unlock_level",1)
	for rarity in rs.rarity_ids():
		result["rarity:"+str(rarity)] = rs.min_level_for_rarity(rarity)
	result.manager = rs.manager_min_level()
	for n in range(2,rs.building_max_level()+1):
		result["upgrade:"+str(n)] = rs.upgrade_min_player_level(n)
	for n in range(2,rs.hq_max_level()+1):
		result["hq:"+str(n)] = rs.hq_min_player_level(n)
	var land := rs.land_rules if not rs.land_rules.is_empty() else DataLoader.load_json("res://empire/data/parcel_development.json")
	for i in land.activity_levels.size():
		result["site:"+str(i+1)] = land.activity_levels[i]
	for kind in land.service_levels:
		result["service:"+str(kind)] = land.service_levels[kind]
	for group in ["lines","staff_slots"]:
		var table: Array = rs.levels.building[group]
		for n in range(1,int(table.back())+1):
			for i in range(1,table.size()):
				if int(table[i])>=n:
					result[group+":"+str(n)] = i
					break
	return result

## Les lignes utilisées restent attachées au bâtiment après relèvement d’un seuil.
## Les autres lignes sont dérivées des règles, y compris au chargement du monde.
static func reconcile_lines(rs: Ruleset, state: GameState) -> void:
	for b: Dictionary in state.buildings:
		var def := rs.building(str(b.type))
		if rs.is_sales(def):
			continue
		var target := rs.lines_for(def, int(b.level))
		while b.lines.size() < target:
			b.lines.append({"queue": [], "acc": 0, "running": false, "e_paid": 0, "cyc": 0})
		while b.lines.size() > target:
			var li: int = b.lines.size() - 1
			if not b.lines[li].queue.is_empty() or state.employees.any(func(e): return int(e.assigned)==int(b.id) and int(e.get("line",0))==li):
				break
			b.lines.pop_back()


static func whole(value: Variant, limit := 100000, minimum := 1) -> bool:
	return (value is int or value is float) and value >= minimum and value <= limit and value == floor(value)

static func check_unlocks(rs: Ruleset, data: Dictionary) -> String:
	var keys := unlocks(rs)
	if data.size()!=keys.size():
		return "Liste de seuils incomplète."
	for key: String in keys:
		var pair := key.split(":")
		var group := pair[0]
		var limit := rs.max_level()
		if group in ["site","service"]:
			limit = int(GameState.Land.rules.max_level)
		elif group in ["lines","staff_slots"]:
			limit = rs.building_max_level()
		if not whole(data.get(key),limit):
			return "Seuil invalide · "+key
		if group in ["upgrade","hq","site","lines","staff_slots"]:
			var n := int(pair[1])
			if int(data[key]) < int(data.get(group+":"+str(n-1),1)):
				return "Paliers dans le désordre · "+key
	var last := 1
	for rank in ["H","G","F","E","D","C","B","A","S"]:
		if int(data["rarity:"+rank]) < last:
			return "Paliers dans le désordre · rang "+rank
		last = int(data["rarity:"+rank])
	if data["site:1"]!=1 or data["lines:1"]!=1 or data["staff_slots:1"]!=1 or data["rarity:H"]!=1:
		return "Conservez les premiers emplacements et le rang H au niveau 1."
	return ""

static func check_recipe(rs: Ruleset, key: String, data: Dictionary) -> String:
	if not recipes(rs).has(key) or not whole(data.get("hours"),1000) or not whole(data.get("energy_hours",1),1000) or not whole(data.get("minutes",1),60000) or not whole(data.get("qty")) or not data.get("inputs") is Array:
		return "Recette inconnue ou valeurs hors limites."
	var seen := {}
	for item in data.inputs:
		if not item is Dictionary or not item.get("product") is String or rs.product(item.product).is_empty() or not whole(item.get("qty")):
			return "Matière inconnue ou quantité invalide."
		if seen.has(item.product) or item.product==key.get_slice(":",1):
			return "Doublon ou autoconsommation · "+str(item.product)
		seen[item.product]=true
	return ""

## Le graphe comprend toutes les variantes. Seule la fermeture des produits
## accessibles détermine si une boucle est bloquante ou simplement à signaler.
static func _cycle(rs: Ruleset, graph: Dictionary, product: String, path: Array, seen: Dictionary) -> String:
	if product in path:
		var cycle := PackedStringArray()
		for p in path.slice(path.find(product)) + [product]:
			cycle.append(rs.product_name(p))
		return " → ".join(cycle)
	if seen.has(product):
		return ""
	seen[product]=true
	path.append(product)
	for next in graph.get(product,[]):
		var blocked := _cycle(rs,graph,next,path,seen)
		if blocked != "":
			return blocked
	path.pop_back()
	return ""


static func dependencies(rs: Ruleset) -> Dictionary:
	var all := recipes(rs)
	var made := {}
	var first := false
	var graph := {}
	for r: Dictionary in all.values():
		var b := rs.building(r.building)
		if r.inputs.is_empty() and rs.building_required_level(b)<=1:
			var raw := rs.recipe_at(b,r.index)
			if rs.parcel_price_cents("H")+int(b.cost_cents)<=rs.starting_cash() and ProductionRules.max_units_for_time(raw,1000,rs.max_order_hours())>0:
				first = true
		if not graph.has(r.out):
			graph[r.out]=[]
		for input: Dictionary in r.inputs + rs.work_materials.get(r.building+":1",[]):
			graph[r.out].append(input.product)
	var changed := true
	while changed:
		changed = false
		for r: Dictionary in all.values():
			if made.has(r.out) or not r.inputs.all(func(input): return made.has(input.product)):
				continue
			made[r.out]=true
			changed=true
	var blocked := {}
	for product in rs.products:
		if not made.has(product.id):
			blocked[product.id]=graph.get(product.id,[]).filter(func(p): return not made.has(p))
	if not blocked.is_empty():
		var names := PackedStringArray()
		for product in blocked:
			var loop := _cycle(rs,blocked,product,[],{})
			if not loop.is_empty():
				return {"error":"Filière inaccessible · "+loop}
			names.append(rs.product_name(product))
		return {"error":"Filière inaccessible · "+" → ".join(names)}
	if not first:
		return {"error":"Aucune production autonome accessible au niveau 1 avec le capital initial."}
	var access := Economics.check_access(rs,all)
	if access.has("error"):
		return access
	var warnings: Array = access.warnings
	var seen := {}
	for product in graph:
		var loop := _cycle(rs,graph,product,[],seen)
		if not loop.is_empty():
			warnings.append("Boucle productible grâce à une autre source · "+loop)
	return {"warnings":warnings}


static func apply(rs: Ruleset, records: Array, sync_land := false) -> void:
	if rs.original.is_empty():
		for field in FIELDS:
			rs.original[field] = rs.get(field)
	for field in FIELDS:
		rs.set(field,rs.original[field].duplicate(true))
	rs.published = records
	rs.factors = {}
	rs.gifts = {}
	rs.live_effects = []
	rs.recipe_revision = 0
	rs.work_materials = {}
	rs.work_revision = {}
	rs.demolition_revision = 0
	var land := DataLoader.load_json("res://empire/data/parcel_development.json")
	for entry: Dictionary in records:
		var v: Dictionary = entry.value
		var key: String = entry.item
		match entry.category:
			"works":
				Economics.apply_work(rs,entry)
			"production":
				if key.begins_with("work:"):
					Economics.apply_work(rs,entry)
					continue
				var b := rs.building(key.get_slice(":",0))
				for r: Dictionary in rs.recipes_of(b):
					if r.outputs[0].product==key.get_slice(":",1):
						r.inputs=v.inputs.duplicate(true)
						r.outputs[0].qty=int(v.qty)
						r.cycle_hours=int(v.get("energy_hours",v.hours))
						if v.has("minutes") or v.has("energy_hours"):
							r.cycle_minutes=int(v.get("minutes",int(v.hours)*60))
						r.version=int(entry.version)
				b.recipe=rs.recipes_of(b)[0]
				rs.recipe_revision += int(entry.version)
			"economy":
				rs.sales.buyer_fee_bps=int(v.buyer)
				rs.sales.seller_fee_bps=int(v.seller)
				rs.world.starting_cash_cents=int(v.capital)
				rs.product("wheat").base_price_cents=int(v.wheat)
				Economics.apply_economy(rs,v,int(entry.version))
				rs.factors=v
				rs.recipe_revision += int(entry.version)
			"unlocks":
				for code: String in v:
					var item := code.get_slice(":",1)
					var level := int(v[code])
					match code.get_slice(":",0):
						"family": rs.levels.family_unlock_level[item]=level
						"building": rs.building(item).unlock_level=level
						"rarity": rs.get_rarity(item).min_level_to_acquire=level
						"manager": rs.levels.player.manager_min_level=level
						"upgrade": rs.levels.building.min_player_level[int(item)]=level
						"hq": rs.hq.min_player_level[int(item)]=level
						"site": land.activity_levels[int(item)-1]=level
						"service": land.service_levels[item]=level
				for group in ["lines","staff_slots"]:
					for i in range(1,rs.building_max_level()+1):
						var count := 0
						for code: String in v:
							if code.begins_with(group+":") and int(v[code])<=i:
								count+=1
						rs.levels.building[group][i]=count
			"shop","missions":
				var list := rs.premium_offers if entry.category=="shop" else rs.missions
				var offset := list.find_custom(func(x): return x.id==key)
				if offset>=0:
					list.remove_at(offset)
				if v.get("active",true):
					list.insert(offset if offset>=0 else list.size(),v)
			"daily":
				rs.gifts[int(key)]=v.merged({"version":int(entry.version)},true)
				var i := int(key)-1
				rs.retention.daily_cash_cents[i]=0
				rs.retention.daily_xp[i]=0
				rs.retention.energy_refill_days.erase(i+1)
				for item in v.items:
					match item.kind:
						"ducats": rs.retention.daily_cash_cents[i]=int(item.qty)
						"xp": rs.retention.daily_xp[i]=int(item.qty)
						"full": rs.retention.energy_refill_days.append(i+1)
			"events":
				if v.get("active",true):
					rs.live_effects.append(v)
	land.price_factor_cents = rs.scaled(int(land.price_factor_cents),"upgrade")
	rs.land_rules = land
	if sync_land:
		GameState.Land.rules=land
	for b: Dictionary in rs.buildings:
		for r: Dictionary in rs.recipes_of(b):
			if not rs.factors.is_empty():
				r.duration_pct = int(rs.factors.duration)
				r.energy_pct = int(rs.factors.energy)

static func simulation(rs: Ruleset, key: String, request: Dictionary, tick_ms: int, state: GameState = null, market: GameState = null, seed_value := 0) -> Dictionary:
	var desc: Dictionary=recipes(rs)[key]
	var site: Dictionary={"type":desc.building}
	var mult:=1000
	if state!=null:
		site=state.building_by_id(int(request.get("building_id",0)))
		if site.get("type")!=desc.building:
			return {"error":"Bâtiment incompatible."}
		var line := int(request.get("line",0))
		if line < 0 or line >= site.lines.size():
			return {"error":"Ligne indisponible."}
		mult=ProductionRules.line_mult_permille(rs,state,site,line)
		if mult <= 0:
			return {"error":"Aucun employé actif sur cette ligne."}
	var recipe:=ProductionRules.recipe_at(rs,site,int(desc.index))
	var cycle:=rs.energy_cycle_cost(desc.family,recipe)*1000
	if state!=null:
		cycle=ProductionRules.crew_cycle_energy(rs,state,site,recipe,state.team_of_line(int(site.id),int(request.get("line",0))))
	var n:=int(request.get("units",desc.qty))
	var previous:=int(request.get("previous",0))
	var amount:=ProductionRules.batch_units(recipe)
	var inputs:=ProductionRules.inputs_for(recipe,n,previous)
	var cost:=0
	var value:=0
	var available: Dictionary=request.get("stock",{})
	for item: Dictionary in inputs:
		item.missing=maxi(0,int(item.qty)-int(available.get(item.product,0)))
		var price := rs.product_price_cents(item.product) if market==null else MarketRules.price_cents(rs,market,seed_value,item.product)
		if price>0 and int(item.qty)>(Ruleset.MAX_SAFE_CENTS-cost)/price:
			return {"error":"Coût des intrants hors limites."}
		cost+=int(item.qty)*price
	for item: Dictionary in recipe.outputs:
		var count:=((n+previous)*int(item.qty))/amount-(previous*int(item.qty))/amount
		var price := rs.product_price_cents(item.product) if market==null else MarketRules.price_cents(rs,market,seed_value,item.product)
		if price>0 and count>(Ruleset.MAX_SAFE_CENTS-value)/price:
			return {"error":"Valeur des sorties hors limites."}
		value+=count*price
	var ms := ProductionRules.duration_milli_hours(recipe, n, mult)
	var work := ProductionRules.work_for(recipe,n,previous)
	var budget := ProductionRules.effective_budget(recipe,mult)
	var seconds := work * (tick_ms/1000.0) / budget
	return {"inputs":inputs,"cost":cost,"value":value,"margin":value-cost,"duration":ms,"building":rs.building(desc.building).cost_cents,
		"seconds":seconds,"cycle":cycle,"capped":budget<ProductionRules.hour_budget(mult)*3,
		"energy":ProductionRules.order_energy_milli(cycle,amount,n+previous)-ProductionRules.order_energy_milli(cycle,amount,previous)}
