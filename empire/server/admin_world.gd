extends RefCounted
## Commandes de service séparées du protocole joueur. Le jeton reste provisoire jusqu'au commit PostgreSQL.
static func baseline(rs: Ruleset) -> Dictionary:
	return {"production":WorldContent.recipes(rs),"economy":WorldContent.economy(rs),"unlocks":WorldContent.unlocks(rs),
		"families":rs.families,"products":rs.products,"buildings":rs.buildings,"shop":rs.premium_offers,
		"missions":rs.missions,"retention":rs.retention,"traits":EmployeeRules.EFFECTS.data,"employees":rs.employees,
		"levels":rs.levels,"hq":rs.hq,"rarities":rs.rarities}

static func staff(host: WorldHost) -> Dictionary:
	var employees := []
	for hid in host.holding_ids():
		var state: GameState = host.engines[hid].state
		for person: Dictionary in state.employees:
			var employee := EmployeeRules.with_profile(person.duplicate(true))
			var talent: Dictionary = employee.talent
			talent.erase("origin")
			employees.append({"company": host.holding_name(hid), "name": employee.name,
				"family": employee.spec, "rank": employee.rarity, "talent": talent,
				"portrait": EmployeeRules.portrait_index(host.rs, employee),
				"wage": EmployeeRules.wage_cents_per_day(host.rs, employee),
				"level": int(employee.get("train_level", 1)), "role": employee.get("role", "worker")})
	return {"ok": true, "employees": employees}


static func validate(rs: Ruleset, entry: Dictionary) -> String:
	var data: Dictionary=entry.value
	match entry.category:
		"production": return WorldContent.check_recipe(rs,entry.item,data)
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
		"events","news","config","moderation","market","adjust": pass
		_: return "Action inconnue."
	return ""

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
		result.warnings=check.warnings
		if entry.category=="production":
			var current: Dictionary=WorldContent.recipes(host.rs)[entry.item]
			var state: GameState
			if req.has("holding_id"):
				if not host.engines.has(int(req.holding_id)):
					return {"ok":false,"error":"Entreprise inconnue."}
				state=host.engines[int(req.holding_id)].state
			for k in ["units","previous"]:
				if params.has(k) and not WorldContent.whole(params[k],ProductionRules.MAX_ORDER_UNITS,0 if k=="previous" else 1):
					return {"ok":false,"error":"Quantité de simulation invalide."}
			result.before=WorldContent.simulation(host.rs,entry.item,params,host.tick_milliseconds,state)
			result.after=WorldContent.simulation(candidate,entry.item,params,host.tick_milliseconds,state)
			for sim: Dictionary in [result.before,result.after]:
				if sim.has("error"):
					return {"ok":false,"error":sim.error}
			if int(result.after.margin)<0:
				result.warnings.append("Marge matière négative pour cette quantité.")
			if not current.inputs.is_empty() and entry.value.inputs.is_empty():
				result.warnings.append("Cette recette produira sans matière première.")
			result.downstream=[]
			for r in WorldContent.recipes(candidate).values():
				if r.inputs.any(func(i): return i.product==current.out):
					result.downstream.append(r.name)
		if entry.category=="economy":
			var gross:=int(params.get("gross",100000))
			result.before=TradeRules.settlement(host.rs,gross)
			result.after=TradeRules.settlement(candidate,gross)
			if params.has("wheat"):
				result.before=TradeRules.settlement(host.rs,int(params.wheat)*host.rs.product_price_cents("wheat"))
				result.after=TradeRules.settlement(candidate,int(params.wheat)*candidate.product_price_cents("wheat"))
	if entry.category in ["adjust","market","grant"]:
		var a: LocalAuthority=host.engines.get(int(req.get("holding_id",0)))
		if a==null or not a.state.has_society():
			return {"ok":false,"error":"Société introuvable."}
		if entry.category=="adjust":
			var v: Dictionary=entry.value
			if v.currency not in ["ducats","tokens"] or v.direction not in ["credit","debit"] or not WorldContent.whole(v.amount,1000000000000):
				return {"ok":false,"error":"Mouvement invalide."}
			result.before=a.state.cash() if v.currency=="ducats" else a.state.empire_tokens
			result.after=int(result.before)+int(v.amount)*(1 if v.direction=="credit" else -1)
			if result.after<0 or result.after>9007199254740991:
				return {"ok":false,"error":"Solde insuffisant ou plafond atteint."}
		if entry.category=="market":
			var listing:=a.state.listing(int(entry.value.listing))
			if listing.is_empty() or listing.seller!="player":
				return {"ok":false,"error":"Annonce indisponible."}
			result.before=listing
	return result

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
	var individual: bool=entry.category in ["adjust","market","grant"]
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
