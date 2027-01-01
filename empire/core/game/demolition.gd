extends RefCounted
## Devis pur commun au client et à l'autorité. Seuls les objets modifiés
## sont copiés. L'autorité conserve cette projection jusqu'à l'écriture.
const Investment := preload("res://empire/core/game/investment.gd")
const REASON := "Remboursement de démolition"


static func _blocked(code: String, message: String) -> Dictionary:
	return {"reason":code, "message":message}


static func _idle(task: Dictionary) -> Dictionary:
	if int(task.get("upgrade_to", 0)) > 0 or int(task.get("level", 0)) < 1:
		return _blocked("upgrading", "Chantier en cours. Attends la fin des travaux sur ce bâtiment.")
	for line: Dictionary in task.get("lines", []):
		if not line.get("sale", {}).is_empty():
			return _blocked("sale_active", "Rayon approvisionné. Termine ou annule la vente dans Stock et vente.")
		if line.get("running", false) or not line.get("queue", []).is_empty():
			return _blocked("production_active", "Production en cours ou en attente. Termine ou retire les ordres dans Production.")
		if not line.get("taken", []).is_empty() or int(line.get("e_paid", 0)) > 0 or int(line.get("acc", 0)) > 0:
			return _blocked("resources_reserved", "Ressources réservées. Libère la ligne dans Production avant de démolir.")
	if task.get("running", false) and task.get("lines", []).is_empty():
		return _blocked("production_active", "Termine la production sur ce bâtiment avant de démolir.")
	return {}


## Un retour de vente, d'annonce ou d'intrants peut être exigé à tout moment.
## Les provenances de stock et les quantités mises en vente décrivent les
## mêmes unités : ne pas les additionner deux fois.
static func reserved(st: GameState) -> int:
	var count := 0
	for offer: Dictionary in st.listings:
		if offer.seller == "player" and offer.kind == "product":
			count += maxi(int(offer.qty), StockRules.src_total(offer.get("src", [])))
	for building: Dictionary in st.buildings:
		for line: Dictionary in building.lines:
			var sale: Dictionary = line.get("sale", {})
			count += maxi(int(sale.get("left", 0)), StockRules.src_total(sale.get("src", [])))
			count += StockRules.src_total(line.get("taken", []))
	return count


static func _contract(rs: Ruleset, st: GameState, after: GameState, cap: int, energy: int) -> Dictionary:
	for deal: Dictionary in st.society.get("deals", []):
		if deal.status != "active":
			continue
		var units := int(deal.qty)
		var issue := ""
		if deal.role == "seller":
			var src := StockRules.sources(st, deal.product, units, st.company_id())
			var before := EnergyRules.sale_cost(rs, st, src, units)
			var cost := EnergyRules.sale_cost(rs, after, src, units)
			var now := EnergyRules.now_milli(rs, st)
			if (cost > energy and before <= EnergyRules.total_cap_milli(rs, st)) or (cost > now and before <= now):
				issue = "énergie insuffisante"
		elif units <= StockRules.room(rs, st) and units > cap - StockRules.used(st):
			issue = "stockage insuffisant"
		if issue != "":
			return _blocked("contract_blocked", "Contrat n° %d · %s. Prévois la capacité nécessaire ou termine ce contrat." % [int(deal.id), issue])
	return {}


static func _project(st: GameState, after: GameState, pid: int, kind: String, service: bool, task: Dictionary) -> Array:
	after.society = st.society.duplicate(true)
	after.owners = st.owners
	after.stocks = st.stocks
	after.plot_stocks = st.plot_stocks
	after.enterprises = st.enterprises
	after.tick = st.tick
	after.energy_pool = st.energy_pool
	after.energy_ready = st.energy_ready
	after.parcel_development = st.parcel_development.duplicate()
	var plot := st.plot_state(pid).duplicate(true)
	after.parcel_development[str(pid)] = plot
	plot.get_or_add("replacements", {})[("s" if service else "b") + str(int(task.slot))] = true
	after.buildings = st.buildings.duplicate()
	after.employees = st.employees.duplicate(true)
	var released := []
	if service:
		plot.services.erase(kind)
	else:
		after.buildings.erase(task)
		for person: Dictionary in after.employees:
			var changed := false
			for ref: Dictionary in [person, person.get("training", {})]:
				if int(ref.get("assigned", 0)) == int(task.id):
					ref.assigned = 0
					ref.line = 0
					changed = true
			if changed:
				released.append([int(person.id), str(person.name)])
		# L'XP fractionnaire déjà gagnée survit au retrait de la ligne.
		for line: Dictionary in task.lines:
			after.society.cycle_credit = int(after.society.get("cycle_credit", 0)) + int(line.get("cyc", 0))
	Investment.progress(after.society, pid, kind if service else str(int(task.slot)), int(task.level))
	after.society.plot_epoch = maxi(int(after.society.get("plot_epoch", 0)), int(plot.get("epoch", 0))) + 1
	plot.epoch = after.society.plot_epoch
	return released


static func _energy(milli: int) -> String:
	return String.num(milli / 1000.0, 3).replace(".", ",")


static func _effects(rs: Ruleset, st: GameState, after: GameState, pid: int, task: Dictionary, service: bool) -> Array:
	var effects := []
	if not service:
		effects.append("Lignes retirées · %d" % task.lines.size())
	for bonus in [["management","production_permille_per_level","Production locale"], ["logistics","sale_energy_cut_permille_per_level","Remise énergie des ventes"], ["logistics","energy_regen_permille_per_level","Bonus de recharge local"]]:
		var old := st.plot_bonus(rs, pid, bonus[0], bonus[1])
		var value := after.plot_bonus(rs, pid, bonus[0], bonus[1])
		if old != value:
			effects.append("%s · %s %% → %s %%" % [bonus[2], String.num(old / 100.0, 2).replace(".", ","), String.num(value / 100.0, 2).replace(".", ",")])
	effects.append("Stockage · %d → %d" % [StockRules.capacity(rs, st), StockRules.capacity(rs, after)])
	effects.append("Plafond d’énergie · %s → %s" % [_energy(EnergyRules.total_cap_milli(rs, st)), _energy(EnergyRules.total_cap_milli(rs, after))])
	effects.append("Recharge/h · %s → %s" % [_energy(EnergyRules.total_regen_milli(rs, st)), _energy(EnergyRules.total_regen_milli(rs, after))])
	return effects


static func quote(rs: Ruleset, st: GameState, pid: int, slot: int, service: bool, after: GameState = null) -> Dictionary:
	if not st.has_society() or st.company_id() <= 0 or int(st.owners.get(pid, -1)) != st.company_id():
		return _blocked("parcel_not_owned", "Cette parcelle n’appartient pas à ton entreprise.")
	if st.for_sale(pid) or st.sale_on(pid) != "" or st.society.get("land_bids", {}).has(str(pid)):
		return _blocked("parcel_for_sale", "Parcelle aux enchères. Retire l’annonce ou attends la fin de la vente.")
	if slot < 0 or slot >= (GameState.HQ_SLOTS if service else GameState.ACTIVITY_SLOTS):
		return _blocked("bad_spot", "Emplacement invalide. Rouvre la parcelle.")
	var kind := st.hq_at(pid, slot) if service else str(st.building_on(pid, slot).get("type", ""))
	var task := st.service(pid, kind) if service else st.building_on(pid, slot)
	var def := rs.hq_kind(kind) if service else rs.building(kind)
	if task.is_empty() or def.is_empty() or (not service and (not rs.is_activity_building(def) or int(task.enterprise_id) != st.company_id())):
		return _blocked("no_building", "Aucun bâtiment démolissable à cet emplacement. Rouvre la parcelle.")
	var idle := _idle(task)
	if not idle.is_empty():
		return idle
	if not task.has("investment"):
		# État issu d'un import en mémoire, non encore passé par le décodeur.
		return quote(rs, GameState.from_dict(st.to_dict()), pid, slot, service, after)
	if after == null:
		after = GameState.new()
	var released := _project(st, after, pid, kind, service, task)
	var cap := StockRules.capacity(rs, after)
	if cap < StockRules.capacity(rs, st):
		var returns := reserved(st)
		var excess := StockRules.used(st) + returns - cap
		if excess > 0:
			return _blocked("warehouse_full", "Écoule %d unité(s) en trop avant de démolir. Capacité future %d, dont %d place(s) réservées aux retours." % [excess, cap, returns])
	var energy := EnergyRules.total_cap_milli(rs, after)
	var balance := EnergyRules.now_milli(rs, st)
	# Seuls les Ducats sont remboursés. N'écrêter le solde que si cette
	# démolition réduit le plafond. Un service indépendant ne retire rien.
	after.energy_pool = mini(balance, energy) if energy < EnergyRules.total_cap_milli(rs, st) else balance
	after.energy_ready = st.energy_ready or not st.buildings.is_empty()
	var contract := _contract(rs, st, after, cap, energy)
	if not contract.is_empty():
		return contract
	var q := Investment.totals(task)
	var rate := rs.demolition_percent()
	var refund := (int(q.construction) + int(q.upgrades)) * rate / 100
	if refund < 0 or st.cash() > Ruleset.MAX_SAFE_CENTS - refund:
		return _blocked("cash_limit", "Le remboursement dépasserait le plafond de trésorerie. Réduis ton solde.")
	q.merge({"parcel_id":pid, "slot":slot, "service":service, "kind":kind, "name":str(def.name),
		"instance":str(task.investment.instance), "level":int(task.level), "epoch":int(st.plot_state(pid).get("epoch", 0)),
		"revision":rs.demolition_revision, "percent":rate, "refund":refund, "balance":st.cash()+refund,
		"employees":released.map(func(row): return row[1]), "effects":_effects(rs, st, after, pid, task, service),
		"reason":"", "message":""})
	# Toute variation de la perte annoncée impose une nouvelle confirmation.
	# Conserver l'empreinte des devis sans perte des clients EW-071.
	if balance > after.energy_pool:
		q.energy_lost_milli = balance - after.energy_pool
	q.stamp = JSON.stringify([q, released, st.plot_level(pid)], "", true).sha256_text()
	return q


static func confirmation(q: Dictionary) -> Dictionary:
	if q.get("reason", "invalid") != "":
		return {}
	return {"parcel_id":q.parcel_id, "slot":q.slot, "service":q.service, "instance":q.instance,
		"level":q.level, "epoch":q.epoch, "stamp":q.stamp, "confirmed":true}
