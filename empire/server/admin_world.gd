extends RefCounted
const Economics := preload("res://empire/core/game/economic_content.gd")
## Commandes de service séparées du protocole joueur. Le jeton reste provisoire jusqu'au commit PostgreSQL.
static func baseline(rs: Ruleset) -> Dictionary:
	return {"works":Economics.work_catalog(rs),"production":WorldContent.recipes(rs),"economy":WorldContent.economy(rs),"economy_ranges":Economics.economic_ranges(rs),"unlocks":WorldContent.unlocks(rs),
		"families":rs.families,"products":rs.products,"buildings":rs.buildings,"shop":rs.premium_offers,"skins":rs.skins.skins,
		"missions":rs.missions,"retention":rs.retention,"traits":EmployeeRules.EFFECTS.data,"employees":rs.employees,
		"levels":rs.levels,"plot_max_level":int(GameState.Land.rules.max_level),"hq":rs.hq,"rarities":rs.rarities}

static func staff(host: WorldHost) -> Dictionary:
	var employees := []
	var teams := host.holding_ids().map(func(hid: int) -> Array: return [host.holding_name(hid), host.engines[hid].state.employees])
	teams.append(["Bureau de recrutement", host.free_staff.values()])
	for team: Array in teams:
		for person: Dictionary in team[1]:
			var employee := EmployeeRules.with_profile(person.duplicate(true))
			var talent: Dictionary = employee.talent
			talent.erase("origin")
			employees.append({"company": team[0], "name": employee.name,
				"family": employee.spec, "rank": employee.rarity, "talent": talent,
				"portrait": EmployeeRules.portrait_index(host.rs, employee),
				"wage": EmployeeRules.wage_cents_per_day(host.rs, employee),
				"level": int(employee.get("train_level", 1)), "role": employee.get("role", "worker")})
	return {"ok": true, "employees": employees}


static func validate(rs: Ruleset, entry: Dictionary) -> String:
	var data: Dictionary=entry.value
	match entry.category:
		"production":
			if str(entry.item).begins_with("work:"):
				return Economics.work_check(rs,entry.item,data)
			return WorldContent.check_recipe(rs,entry.item,data)
		"unlocks": return WorldContent.check_unlocks(rs,data)
		"economy":
			if data.size()!=WorldContent.economy(rs).size():
				return "Réglages incomplets."
			for key in WorldContent.FACTORS:
				if not WorldContent.whole(data.get(key),500,10):
					return "Coefficient invalide · "+key
			for key in ["buyer","seller","capital","wheat"]:
				var fee: bool=key in ["buyer","seller"]
				if not WorldContent.whole(data.get(key),10000 if fee else 1000000000,0 if fee or key=="capital" else 1):
					return "Montant invalide · "+str(key)
			return Economics.validate_economy(rs,data)
		"shop":
			if data.currency=="tokens":
				for item in data.rewards:
					if item.type=="recruit" and EmployeeRules.premium_weights(rs,item.allowed).is_empty():
						return "Aucun recrutement possible."
		"staff":
			var cfg: Dictionary=EmployeeRules.EFFECTS.data
			if not cfg.ranks.has(data.rank) or not cfg.traits.has(data.trait) or data.job not in cfg.jobs or data.family not in rs.family_ids():
				return "Spécialité ou talent inconnu."
			if data.family=="commerce" and data.job!="cadence":
				return "Le commerce requiert un bonus de cadence."
			if not WorldContent.whole(data.pair,cfg.ranks[data.rank].size()-1,0):
				return "Répartition inconnue."
		"daily","rewards","missions","grant":
			for item: Dictionary in data.get("items",[]):
				if item.kind=="pack" and EmployeeRules.premium_weights(rs,item.allowed).is_empty():
					return "Aucun recrutement possible."
				if item.kind=="person":
					var issue:=validate(rs,{"category":"staff","value":item.model})
					if not issue.is_empty():
						return issue
				if item.kind=="resource" and rs.product(item.product).is_empty():
					return "Produit inconnu."
		"rename":
			var name:=str(data.get("name","")).strip_edges()
			if name.length()<2 or name.length()>24:
				return "Nom de 2 à 24 caractères attendu."
		"events","news","config","moderation","market","adjust","purchase","revoke","sales","legal": pass
		_: return "Action inconnue."
	return ""

const INDIVIDUAL := ["adjust","market","grant","purchase","revoke","rename"]

static func preview(host: WorldHost, req: Dictionary) -> Dictionary:
	var entry: Dictionary=req.entry
	var error:=validate(host.rs,entry)
	if not error.is_empty():
		return {"ok":false,"error":error}
	var result: Dictionary={"ok":true}
	var params: Dictionary=req.get("params",{})
	if entry.category in ["production","economy","unlocks"]:
		var candidate:=Ruleset.load_from_dir()
		WorldContent.apply(candidate,req.records)
		var check:=WorldContent.dependencies(candidate)
		if check.has("error"):
			return {"ok":false,"error":check.error}
		result.warnings=check.warnings+Economics.energy_warnings(host.rs,candidate)
		if entry.category=="production":
			if str(entry.item).begins_with("work:"):
				result.before=Economics.work_quote(host.rs,entry.item,host.tick,host.seed_value)
				result.after=Economics.work_quote(candidate,entry.item,host.tick,host.seed_value)
				for quote: Dictionary in [result.before,result.after]:
					if quote.has("error"):
						return {"ok":false,"error":quote.error}
				return result
			var current: Dictionary=WorldContent.recipes(host.rs)[entry.item]
			var state: GameState
			if req.has("holding_id"):
				if not host.engines.has(int(req.holding_id)):
					return {"ok":false,"error":"Entreprise inconnue."}
				state=host.engines[int(req.holding_id)].state
			for k in ["units","previous"]:
				if params.has(k) and not WorldContent.whole(params[k],ProductionRules.MAX_ORDER_UNITS,0 if k=="previous" else 1):
					return {"ok":false,"error":"Quantité de simulation invalide."}
			var market: GameState
			if params.get("current",false):
				market = state if state != null else GameState.new()
				if state == null:
					market.tick = host.tick
			result.before=WorldContent.simulation(host.rs,entry.item,params,host.tick_milliseconds,state,market,host.seed_value)
			result.after=WorldContent.simulation(candidate,entry.item,params,host.tick_milliseconds,state,market,host.seed_value)
			result.batch_before=WorldContent.simulation(host.rs,entry.item,{},host.tick_milliseconds,null,market,host.seed_value)
			result.batch_after=WorldContent.simulation(candidate,entry.item,{},host.tick_milliseconds,null,market,host.seed_value)
			for sim: Dictionary in [result.before,result.after,result.batch_before,result.batch_after]:
				if sim.has("error"):
					return {"ok":false,"error":sim.error}
			if result.batch_after.capped:
				result.warnings.append("Durée effective allongée par le plafond de %d unités par heure." % ProductionRules.MAX_UNITS_PER_TICK)
			if int(result.after.margin)<0:
				result.warnings.append("Marge matière négative pour cette quantité.")
			if not current.inputs.is_empty() and entry.value.inputs.is_empty():
				result.warnings.append("Cette recette produira sans matière première.")
			result.downstream=[]
			for r in WorldContent.recipes(candidate).values():
				if r.inputs.any(func(i): return i.product==current.out):
					result.downstream.append(r.name)
		if entry.category=="economy":
			if host.rs.demolition_percent() != candidate.demolition_percent():
				result.warnings.append("Les devis de démolition déjà ouverts devront être recalculés et confirmés.")
			result.downstream=Economics.price_impacts(host.rs,candidate)
			result.energy_before=Economics.energy_sample(host.rs)
			result.energy_after=Economics.energy_sample(candidate)
			if params.has("recipe"):
				if not WorldContent.recipes(host.rs).has(params.recipe):
					return {"ok":false,"error":"Recette inconnue."}
				result.batch_before=WorldContent.simulation(host.rs,params.recipe,{},host.tick_milliseconds)
				result.batch_after=WorldContent.simulation(candidate,params.recipe,{},host.tick_milliseconds)
				for sim: Dictionary in [result.batch_before,result.batch_after]:
					if sim.has("error"):
						return {"ok":false,"error":sim.error}
			var gross:=int(params.get("gross",100000))
			result.before=TradeRules.settlement(host.rs,gross)
			result.after=TradeRules.settlement(candidate,gross)
			if params.has("wheat"):
				result.before=TradeRules.settlement(host.rs,int(params.wheat)*host.rs.product_price_cents("wheat"))
				result.after=TradeRules.settlement(candidate,int(params.wheat)*candidate.product_price_cents("wheat"))
			for pair in [[host.rs,result.before],[candidate,result.after]]:
				var rs: Ruleset=pair[0]
				var gross_cents:=int(pair[1].gross)
				var rate:=int(rs.levels.xp.get("sale_xp",1))
				var unit:=int(rs.levels.xp.cents_per_xp_sold)
				var split:=int(params.get("parts",10))
				var earned:=0
				var simulation := {}
				if gross_cents/unit>(9007199254740991-rate)/rate:
					return {"ok":false,"error":"Aperçu XP hors limites."}
				for i in split:
					var tranche:=gross_cents/split+int(i<gross_cents%split)
					earned+=rs.xp_for_sale(tranche,simulation)
				pair[1].sale_xp=rs.xp_for_sale(gross_cents)
				pair[1].split_xp=earned
				pair[1].fraction=(gross_cents%unit)*rate%unit
				pair[1].denominator=unit
	if entry.category in INDIVIDUAL:
		var a: LocalAuthority=host.engines.get(int(req.get("holding_id",0)))
		if a==null or not a.state.has_society():
			return {"ok":false,"error":"Société introuvable."}
		if entry.category=="adjust":
			var v: Dictionary=entry.value
			if v.currency not in ["ducats","tokens","energy"] or v.direction not in ["credit","debit"] or not WorldContent.whole(v.amount,1000000000000):
				return {"ok":false,"error":"Mouvement invalide."}
			result.before=a.state.cash() if v.currency=="ducats" else (EnergyRules.now_milli(host.rs,a.state) if v.currency=="energy" else a.state.empire_tokens)
			result.after=int(result.before)+int(v.amount)*(1 if v.direction=="credit" else -1)
			if v.currency=="energy":
				# La réserve garde son plafond : au-delà, l'énergie ajoutée serait perdue.
				var cap:=EnergyRules.total_cap_milli(host.rs,a.state)
				if v.direction=="credit" and result.after>cap:
					return {"ok":false,"error":"Réserve limitée à %s points : ajoutez %s points au plus." % [_points(cap),_points(maxi(cap-int(result.before),0))] if cap>0 else "Ce joueur n’a encore aucun bâtiment, donc aucune réserve d’énergie."}
			if result.after<0 or result.after>9007199254740991:
				return {"ok":false,"error":"Solde insuffisant ou plafond atteint."}
		if entry.category=="market":
			var listing:=a.state.listing(int(entry.value.listing))
			if listing.is_empty() or listing.seller!="player":
				return {"ok":false,"error":"Annonce indisponible."}
			result.before=listing
	return result

## Énergie en points, sans décimales inutiles.
static func _points(milli: int) -> String:
	return str(milli/1000.0).trim_suffix(".0").replace(".",",")


static func snapshot_orders(a: LocalAuthority) -> bool:
	var changed:=false
	for b: Dictionary in a.state.buildings:
		for line: Dictionary in b.lines:
			for order: Dictionary in line.queue:
				if not order.has("recipe_snapshot"):
					order.recipe_snapshot=a._rs.recipe_at(a._rs.building(str(b.type)),int(order.recipe)).duplicate(true)
					order.recipe_revision=a._rs.recipe_revision
					changed=true
	return changed

static func apply(host: WorldHost, req: Dictionary) -> Dictionary:
	if not host._open.is_empty():
		return {"ok":false,"error":"Transaction en cours."}
	var entry: Dictionary=req.entry
	var result:=preview(host,req)
	if not result.ok:
		return result
	var hid:=int(req.get("holding_id",0))
	var individual: bool=entry.category in INDIVIDUAL
	var touched: Array=[hid] if individual else (host.engines.keys() if entry.category in ["production","economy"] else [])
	var token:=host._begin(touched)
	var rows: Dictionary={}
	var events: Array=[]
	if individual:
		var a: LocalAuthority=host.engines[hid]
		var data: Dictionary=entry.value
		var issue:=""
		match entry.category:
			"adjust":
				if int(data.expected)!=int(result.before):
					issue="Le solde a changé. Vérifiez à nouveau."
				elif data.currency=="ducats":
					a.record_cash(int(result.after)-int(result.before),"Ajustement administratif","Administration",{"reference":req.reference})
				elif data.currency=="energy":
					a.state.energy_pool=int(result.after)
					a.state.solar_pool=mini(a.state.solar_pool,a.state.energy_pool)
					a.state.energy_ready=true
				else:
					a.state.empire_tokens=int(result.after)
			"market":
				var cancelled:=a._cancel_listing({"listing_id":data.listing})
				if not cancelled.accepted:
					issue=cancelled.reason_code
				else:
					events.append({"holding_id":0,"type":"PublicListingRemoved","payload":{"listing_id":TradeRules.view_id(hid,int(data.listing)),"holding_id":hid},"tick":host.tick})
			"grant":
				var receipt:=WorldRewards.grant(a,data.items,req.reference)
				issue=receipt.get("error","")
				result.receipt=receipt
			"purchase":
				var delivered:=WorldRewards.purchase(a,data.offer,req.reference)
				issue=delivered.get("error","")
				result.receipt=delivered
				if issue.is_empty():
					events.append({"type":"PurchaseCredited","holding_id":hid,"tick":host.tick,"payload":{"purchase":req.reference,"offer_id":data.offer.id,"name":data.offer.name,"tokens":delivered.tokens,"cash":delivered.cash,"recruits":delivered.recruits}})
			"revoke":
				if int(data.tokens)<=0 or a.state.empire_tokens<int(data.tokens):
					issue="Solde insuffisant ou plafond atteint."
				else:
					a.state.empire_tokens-=int(data.tokens)
			"rename":
				var name:=str(data.name).strip_edges()
				a.state.society.name=name
				a.state.enterprise(a.state.company_id()).name=name
				events.append({"type":"SocietyRenamed","holding_id":hid,"tick":host.tick,"payload":{"name":name}})
		if not issue.is_empty():
			host.revert(token)
			return {"ok":false,"error":issue}
		rows[str(hid)]=HoldingCodec.to_rows(hid,a.state)
		events.append({"type":"AdministrationChanged","holding_id":hid,"tick":host.tick,"payload":{"category":entry.category,"reference":req.reference}})
	else:
		for id in touched:
			var a: LocalAuthority=host.engines[id]
			if snapshot_orders(a):
				rows[str(id)]=HoldingCodec.to_rows(id,a.state)
		if req.has("records"):
			host._open.records=req.records
			events.append({"type":"RulesPublished","tick":host.tick,"payload":{"category":entry.category,"version":entry.version}})
	return {"ok":true,"token":token,"rows":rows,"tick":host.tick,"events":events,"deadlines":host._deadlines_of(rows.keys()),"result":result}
