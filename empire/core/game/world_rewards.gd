class_name WorldRewards
extends RefCounted

## Le lot complet est contrôlé avant le premier tirage ou mouvement.
static func grant(a: LocalAuthority, items: Array, reference: String, reason: String="Récompense", source: String="Administration") -> Dictionary:
	var rs: Ruleset=a._rs
	var st: GameState=a.state
	var headcount:=0
	var stock:=0
	var recruits: Array=[]
	var cash:=0
	var tokens:=0
	var xp:=0
	for gift: Dictionary in items:
		var n:=int(gift.get("qty",1))
		if n<=0:
			return {"error":"invalid_count"}
		match gift.kind:
			"pack":
				if EmployeeRules.premium_weights(rs,gift.allowed).is_empty():
					return {"error":"invalid_pool"}
				headcount+=n
			"person": headcount+=1
			"named":
				if n!=1 or str(gift.get("name","")).is_empty() or gift.get("family","") not in rs.family_ids():
					return {"error":"unknown_reward"}
				headcount+=1
			"resource":
				if rs.product(gift.product).is_empty():
					return {"error":"unknown_product"}
				stock+=n
			"ducats": cash+=n
			"tokens": tokens+=n
			"xp": xp+=n
			"full","energy":
				if st.buildings.is_empty():
					return {"error":"no_building"}
			"boost": pass
			_: return {"error":"unknown_reward"}
	if headcount>0 and st.employees.size()+headcount>rs.max_employees(st.level()):
		return {"error":"employee_cap_reached"}
	if stock>StockRules.room(rs,st):
		return {"error":"warehouse_full"}
	if st.cash()+cash>9007199254740991 or st.empire_tokens+tokens>9007199254740991:
		return {"error":"amount_overflow"}
	var rng:=RandomNumberGenerator.new()
	rng.randomize()
	for gift: Dictionary in items:
		var n:=int(gift.get("qty",1))
		match gift.kind:
			"resource": StockRules.deposit(st,st.company_id(),gift.product,n)
			"energy","full":
				a._init_energy_if_built()
				var cap:=EnergyRules.total_cap_milli(rs,st)
				st.energy_pool=maxi(st.energy_pool,mini(cap,st.energy_pool+n*1000 if gift.kind=="energy" else cap))
			"boost":
				st.society.gift_boost={"percent":n}
				GameTime.schedule(st,st.society.gift_boost,"end",int(gift.hours)*GameTime.HOUR_MS)
			"pack","person","named":
				for i in n:
					var eid:=EmployeeRules.reserve_id(st.society,st.employees,st.listings)
					var e: Dictionary
					if gift.kind=="pack":
						e=EmployeeRules.premium_recruit(rs,rng,eid,EmployeeRules.premium_weights(rs,gift.allowed))
					elif gift.kind=="named":
						e=EmployeeRules.starter(rs,gift.family,eid,gift.name)
					else:
						var spec: Dictionary=gift.model
						e=EmployeeRules._build(rs,rng,eid,EmployeeRules._rarity_entry(rs,spec.rank),false,spec.family)
						e.name=spec.name
						e.portrait=spec.portrait
						e.base_wage=spec.wage
						var pair: Array=EmployeeRules.EFFECTS.data.ranks[spec.rank][int(spec.pair)]
						e.talent={"version":1,"trait":spec.trait,"job":spec.job,"trait_pct":pair[1],"job_pct":pair[0]}
					e.talent.origin=("%s|%s|%s" % [reference,GameCommand.new_id(),eid]).sha256_text()
					e.line=0
					st.employees.append(e)
					recruits.append(e.duplicate(true))
	a.record_cash(cash,reason,source,{"reference":reference})
	st.empire_tokens+=tokens
	a._gain_xp(xp)
	if not recruits.is_empty():
		a._keep_recruit_receipt(st.society,"gift:"+reference,recruits)
	return {"cash":cash,"tokens":tokens,"xp":xp,"recruits":recruits}

## Contenu d’une offre payée en euros, livré après vérification du paiement par la passerelle.
## L’employé nommé suit la règle du premier employé de la compagnie : même rang, même compétence.
static func purchase(a: LocalAuthority, offer: Dictionary, reference: String) -> Dictionary:
	var items: Array=[]
	for reward: Dictionary in offer.rewards:
		var n:=int(reward.get("qty",1))
		match reward.type:
			"tokens": items.append({"kind":"tokens","qty":n})
			"ducats": items.append({"kind":"ducats","qty":n*Money.CENTS_PER_UNIT})
			"recruit": items.append({"kind":"pack","qty":n,"allowed":reward.get("allowed",[])})
			"employee": items.append({"kind":"named","qty":n,"family":str(reward.get("family","")),"name":str(reward.get("name",""))})
			_: return {"error":"unknown_reward"}
	if items.is_empty():
		return {"error":"unknown_reward"}
	return grant(a,items,reference,"Achat en boutique",str(offer.get("name","")))


## Figer les règles du jour dès le pointage. Le bonus de niveau n’est
## appliqué qu’à la lecture du lot et ne modifie jamais la version conservée.
static func daily(rs: Ruleset, day: String, index: int) -> Dictionary:
	var config: Dictionary = rs.gifts.get(index,{})
	var lot := {"day":day,"index":index,"version":int(config.get("version",0)),
		"bonus":int(rs.retention.get("cash_level_bonus_permille",0))}
	if not config.is_empty():
		lot.items=config.items.duplicate(true)
	else:
		lot.base=rs.daily_cash_cents(index-1,1)
		lot.xp=rs.daily_xp(index-1)
		lot.full=rs.daily_refills_energy(index)
	return lot


static func daily_items(lot: Dictionary, level: int, rs: Ruleset) -> Array:
	var items: Array=lot.items.duplicate(true)
	for item: Dictionary in items:
		if item.kind=="ducats":
			item.qty=rs.daily_amount(int(item.qty),level,int(lot.get("bonus",rs.retention.get("cash_level_bonus_permille",0))))
	return items


static func summary(rs: Ruleset, items: Array) -> String:
	var parts := PackedStringArray()
	for gift: Dictionary in items:
		var n := int(gift.get("qty",1))
		match gift.kind:
			"ducats": parts.append(Money.amount(n))
			"tokens": parts.append("%d jetons" % n)
			"xp": parts.append("+%d XP" % n)
			"energy": parts.append("+%d énergie" % n)
			"full": parts.append("Énergie pleine")
			"boost": parts.append("+%d %% pendant %d h" % [n,int(gift.hours)])
			"resource": parts.append("%d × %s" % [n,rs.product_name(gift.product)])
			"person": parts.append("%s · rang %s" % [gift.model.name,gift.model.rank])
			"pack": parts.append("Pack ×%d · %s" % [n,"/".join(gift.allowed)])
	return " · ".join(parts)


## Une nouvelle publication n’altère ni les objectifs commencés ni les gains
## déjà acquis au terme d’une occurrence quotidienne ou hebdomadaire.
static func missions(rs: Ruleset, st: GameState) -> Array:
	var list := []
	var ledger: Dictionary=st.society.get("mission_progress",{})
	for current: Dictionary in rs.missions:
		list.append(ledger.get(current.id,{}).get("mission",current))
	for id in ledger:
		var m: Dictionary=ledger[id].mission
		if rs.mission(id).is_empty() and not id in st.society.get("missions_done",[]) and ready(m,st):
			list.append(m)
	return list


static func progress(rs: Ruleset, st: GameState, objective: String, units: int, product: String="") -> void:
	if not st.has_society():
		return
	for mission: Dictionary in rs.missions:
		if not mission.has("objective") or mission.id in st.society.get("missions_done",[]):
			continue
		var ledger: Dictionary=st.society.get("mission_progress",{})
		var started: Dictionary=ledger.get(mission.id,{"mission":mission.duplicate(true),"count":0})
		var version: Dictionary=started.mission
		if int(version.get("level",1))>st.level() or version.objective!=objective or (not str(version.get("product","")).is_empty() and product!=version.product):
			continue
		started.count=mini(int(version.qty),int(started.count)+units)
		ledger[mission.id]=started
		st.society.mission_progress=ledger

static func ready(m: Dictionary, st: GameState) -> bool:
	if not m.has("objective"):
		return TutorialRules.is_done(str(m.get("condition","")),st,{},-1)
	var data: Dictionary=st.society.get("mission_progress",{}).get(m.id,{})
	return int(data.get("count",0))>=int(data.get("mission",m).qty)
