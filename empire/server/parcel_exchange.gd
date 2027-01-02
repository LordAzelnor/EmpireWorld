extends RefCounted
## Uniquement sous le jeton transactionnel de WorldHost. Une vente ouverte
## appartient au détenteur du titre, la réserve au premier enchérisseur.
const Rules = preload("res://empire/core/game/parcel_auction.gd")
const COMMANDS := ["PublishParcelSale", "WithdrawParcelSale", "BidParcelSale"]


static func current(host: WorldHost, pid: int) -> Dictionary:
	var owner := int(host.owners_all.get(pid, {}).get("holding",0))
	if not host.engines.has(owner):
		return {}
	return host.engines[owner].state.society.get("parcel_sales", {}).get(str(pid), {})


static func view(host: WorldHost, hid: int) -> Dictionary:
	var sales := {}
	var st: GameState = host.engines[hid].state
	var offers: Dictionary = st.society.get("parcel_offers", {})
	for owner: int in host.engines:
		var soc: Dictionary = host.engines[owner].state.society
		for sale: Dictionary in soc.get("parcel_sales", {}).values():
			sales[sale.id] = public_sale(sale, hid, offers)
		for sale: Dictionary in soc.get("sale_history", {}).values():
			if owner == hid or offers.has(sale.id):
				sales[sale.id] = public_sale(sale, hid, offers)
	return sales


static func public_sale(sale: Dictionary, hid: int, offers: Dictionary) -> Dictionary:
	var data := sale.duplicate(true)
	data.mine = int(sale.seller) == hid
	data.lead = int(sale.leader) == hid
	data.seen = offers.has(sale.id)
	data.erase("leader")
	data.erase("epoch")
	return data


static func execute(host: WorldHost, hid: int, type: String, p: Dictionary, now: int) -> CommandResult:
	var a: LocalAuthority = host.engines[hid]
	var pid := int(p.get("parcel_id",0))
	if not a.state.has_society() or not a._parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	var active := current(host, pid)
	if type == "PublishParcelSale":
		if not active.is_empty() or int(host.owners_all.get(pid,{}).get("holding",0)) != hid:
			return CommandResult.rejected("parcel_for_sale", "Titre indisponible.")
		return publish(host, hid, a, pid, p, now)
	if active.is_empty() or active.id != p.get("sale_id") or now >= int(active.end_ms):
		return CommandResult.rejected("auction_closed", "Cette enchère est clôturée.")
	if int(active.version) != int(p.get("version",-1)):
		return CommandResult.rejected("bid_changed", "L’offre a changé. Vérifie le nouveau devis.")
	if type == "WithdrawParcelSale":
		if hid != int(active.seller) or int(active.count) > 0:
			return CommandResult.rejected("withdraw_locked", "Retrait impossible après une offre.")
		close(host, a, active, "withdrawn", "Annonce retirée.")
		return CommandResult.ok()
	return bid(host, hid, a, active, p, now)


static func publish(host: WorldHost, hid: int, a: LocalAuthority, pid: int, p: Dictionary, now: int) -> CommandResult:
	var st := a.state
	var preview := Rules.preview(host.rs, st, pid)
	if preview.reason != "":
		return CommandResult.rejected("lot_blocked", preview.reason)
	if p.get("quote") != preview.quote or p.get("confirmed") != true:
		return CommandResult.rejected("quote_changed", "Le lot ou les affectations ont changé. Vérifie la vente.")
	var price := int(p.get("price_cents",0))
	if price <= 0 or price > Rules.MAX_CENTS or price != p.get("price_cents"):
		return CommandResult.rejected("bad_price")
	var end := now + int(host.rs.atelier.bid_hours) * 3600000
	var seq := int(st.society.get("sale_seq",0)) + 1
	var sale := {"id":"%d-%d" % [hid,seq], "seller":hid, "seller_name":host.holding_name(hid),
		"pid":pid, "lot":preview.lot, "epoch":int(st.plot_state(pid).get("epoch",0)), "version":1,
		"start":price, "bid":0, "count":0, "leader":0, "status":"open", "end_ms":end, "original_end":end}
	for e: Dictionary in Rules.staff(st, pid):
		for ref: Dictionary in [e, e.get("training",{})]:
			if int(st.building_by_id(int(ref.get("assigned",0))).get("parcel_id",-1)) == pid:
				ref.assigned = 0
				ref.line = 0
	st.society.sale_seq = seq
	st.society.get_or_add("parcel_sales", {})[str(pid)] = sale
	changed(host, sale)
	return CommandResult.ok([GameEvent.make("ParcelSalePublished", {"id":sale.id},host.tick)])


static func reserved(a: LocalAuthority, sale: Dictionary) -> bool:
	var hold: Dictionary = a.state.society.get("parcel_escrows",{}).get(sale.id,{})
	return not hold.is_empty() and int(hold.version) == int(sale.version) and int(hold.bid) == int(sale.bid) \
		and int(hold.total) == int(sale.bid) and not hold.has("duty") and not hold.has("rank")


static func refund(a: LocalAuthority, sale: Dictionary, message: String) -> void:
	var hold: Dictionary = a.state.society.parcel_escrows[sale.id]
	a.state.society.parcel_escrows.erase(sale.id)
	a.record_cash(int(hold.total), "Remboursement d’enchère", "Parcelle n° %d" % sale.pid, {"sale_id":sale.id})
	notice(a, sale, message, "%s ducats remboursés." % Money.amount(int(hold.total)))


static func bid(host: WorldHost, hid: int, a: LocalAuthority, sale: Dictionary, p: Dictionary, now: int) -> CommandResult:
	if hid in [int(sale.seller),int(sale.leader)]:
		return CommandResult.rejected("bid_forbidden", "Ta propre vente ou offre déjà en tête.")
	var pid := int(sale.pid)
	var seller: LocalAuthority = host.engines[int(sale.seller)]
	if not intact(seller.state, sale):
		return CommandResult.rejected("lot_changed", "Le lot a changé.")
	var q := Rules.quote(host.rs, a.state, a._parcels[pid], sale)
	if q.reason != "":
		return CommandResult.rejected("ineligible", q.reason)
	var offer := int(p.get("bid_cents",0))
	var expected := Rules.bid_payload(sale, q, offer)
	for key in expected:
		if p.get(key) != expected[key]:
			return CommandResult.rejected("bid_changed", "Le devis a changé. Actualise la vente avant de miser.")
	if offer < int(q.minimum) or offer > Rules.MAX_CENTS:
		return CommandResult.rejected("bad_price")
	var total := offer
	if a.state.cash() < total:
		return CommandResult.rejected("insufficient_funds", "Solde insuffisant.")
	if int(sale.leader) > 0:
		var previous: LocalAuthority = host.engines.get(int(sale.leader))
		if previous == null or not reserved(previous, sale):
			return CommandResult.rejected("escrow_mismatch")
		refund(previous, sale, "Offre dépassée")
		var delay := int(host.rs.atelier.bid_extension_minutes) * 60000
		if int(sale.end_ms) - now <= delay:
			sale.end_ms = mini(int(sale.end_ms) + delay, int(sale.original_end) + int(host.rs.atelier.bid_max_extension_hours) * 3600000)
	sale.version = int(sale.version) + 1
	sale.count = int(sale.count) + 1
	sale.leader = hid
	sale.bid = offer
	a.record_cash(-total, "Réservation d’enchère", "Parcelle n° %d" % pid, {"sale_id":sale.id, "gross":offer})
	var hold := {"total":total, "bid":offer, "version":sale.version,
		"seq":a.state.society.cash_sequence}
	a.state.society.get_or_add("parcel_escrows",{})[sale.id] = hold
	a.state.society.get_or_add("parcel_offers",{})[sale.id] = hold.duplicate()
	if int(sale.count) == 1:
		notice(seller, sale, "Première offre reçue", "%s ducats · vente engagée." % Money.amount(offer))
	changed(host, sale)
	return CommandResult.ok()


static func intact(st: GameState, sale: Dictionary) -> bool:
	var pid := int(sale.pid)
	return st.owners.has(pid) and int(st.plot_state(pid).get("epoch",0)) == int(sale.epoch) \
		and Rules.lot(st,pid) == normalized(sale.lot)


static func normalized(lot: Dictionary) -> Dictionary:
	# La liaison JSON relit les nombres comme des flottants.
	var out := {"level":int(lot.level), "sites":[], "pads":[]}
	for key in ["sites","pads"]:
		for item: Array in lot[key]:
			out[key].append([str(item[0]),int(item[1]),int(item[2])])
	return out


static func changed(host: WorldHost, sale: Dictionary) -> void:
	host._sink.append({"holding_id":0, "type":"ParcelSalesChanged", "payload":{"id":sale.id,"parcel_id":sale.pid}, "tick":host.tick})


static func notice(a: LocalAuthority, sale: Dictionary, title: String, detail: String) -> void:
	var payload := {"id":sale.id, "version":sale.version, "title":title, "detail":"N° %d · %s" % [sale.pid, detail]}
	a.event_emitted.emit(GameEvent.make("ParcelAuctionNotice", payload, a.state.tick))


static func close(host: WorldHost, seller: LocalAuthority, sale: Dictionary, status: String, reason: String) -> void:
	sale.status = status
	sale.reason = reason
	sale.version = int(sale.version) + 1
	# Une vente relue après redémarrage porte un numéro flottant : str(4566.0) ne désigne pas la clé "4566".
	seller.state.society.parcel_sales.erase(str(int(sale.pid)))
	seller.state.society.get_or_add("sale_history", {})[sale.id] = sale
	if status != "withdrawn":
		notice(seller, sale, "Parcelle vendue" if status == "sold" else "Vente terminée", reason)
	changed(host, sale)


## Toute panne d'intégrité du séquestre interrompt le lot de ticks. Le monde
## reprend au dernier état durable, sans fabriquer de remboursement.
static func settle(host: WorldHost, ids: Array, now := -1) -> bool:
	if now < 0:
		now = host.tick * host.tick_milliseconds
	var due := []
	for hid in ids:
		var sales: Dictionary = host.engines[hid].state.society.get("parcel_sales",{})
		for key: String in sales.keys():
			var sale: Dictionary = sales[key]
			# Reste d'une clôture antérieure, déjà notifiée et inscrite à l'historique.
			if str(sale.status) != "open":
				sales.erase(key)
			elif int(sale.end_ms) <= now:
				due.append(sale)
	due.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		if int(a.end_ms) == int(b.end_ms):
			return str(a.id).naturalnocasecmp_to(str(b.id)) < 0
		return int(a.end_ms) < int(b.end_ms))
	for sale: Dictionary in due:
		var seller: LocalAuthority = host.engines[int(sale.seller)]
		if int(sale.count) == 0:
			close(host, seller, sale, "unsold", "Aucune offre · terrain à nouveau disponible.")
			continue
		var buyer: LocalAuthority = host.engines.get(int(sale.leader))
		if buyer == null or not reserved(buyer, sale):
			return false
		var pid := int(sale.pid)
		var q := Rules.quote(host.rs, buyer.state, buyer._parcels[pid], sale)
		var reason := str(q.reason)
		if not intact(seller.state, sale) or int(host.owners_all.get(pid,{}).get("holding",0)) != int(sale.seller):
			reason = "Titre ou lot modifié."
		if not reason.is_empty():
			refund(buyer, sale, "Vente annulée · " + reason)
			close(host, seller, sale, "cancelled", reason)
			continue
		transfer(host.rs, seller.state, buyer, sale)
		buyer.state.society.parcel_escrows.erase(sale.id)
		buyer.state.society.parcel_offers[sale.id].settled = true
		seller.record_cash(int(sale.bid), "Vente de parcelle", "Parcelle n° %d" % pid, {"sale_id":sale.id})
		close(host, seller, sale, "sold", "%s ducats versés au vendeur." % Money.amount(int(sale.bid)))
		notice(buyer, sale, "Enchère remportée", "Titre et bâtiments reçus.")
	return true


static func transfer(rs: Ruleset, source: GameState, target: LocalAuthority, sale: Dictionary) -> void:
	var pid := int(sale.pid)
	var dest := target.state
	# Valorisation privée reprise chez le nouvel acquéreur. Le lot public
	# et le montant de l'enchère n'interviennent jamais dans le registre.
	var ledger := GameState.Investment
	dest.owners[pid] = dest.company_id()
	dest.society.plot_epoch = int(dest.society.get("plot_epoch",0)) + 1
	var plot := GameState.Land.fresh()
	plot.epoch = dest.society.plot_epoch
	plot.level = int(sale.lot.level)
	dest.parcel_development[str(pid)] = plot
	for row: Array in sale.lot.pads:
		plot.services[row[0]] = {"slot":int(row[1]), "level":int(row[2]), "upgrade_to":0, "upgrade_left":0}
		var service := source.service(pid, str(row[0]))
		var pad: Dictionary = plot.services[row[0]]
		if service.has("investment"):
			pad.investment = service.investment.duplicate(true)
			pad.investment.instance = ledger.identity(pid, int(plot.epoch), int(pad.slot), str(row[0]), 0, str(sale.id))
		ledger.progress(source.society, pid, str(row[0]), int(row[2]))
	if not sale.lot.sites.is_empty():
		# Une première acquisition équipée n'est pas une première construction.
		dest.energy_ready = true
	for row: Array in sale.lot.sites:
		while not dest.building_by_id(dest.next_building_id).is_empty():
			dest.next_building_id += 1
		var b := {"id":dest.next_building_id, "parcel_id":pid, "slot":int(row[1]), "enterprise_id":dest.company_id(),
			"type":str(row[0]), "level":int(row[2]), "progress":0, "running":false, "lines":[],
			"upgrade_to":0, "upgrade_left":0, "cycles":0}
		dest.next_building_id += 1
		var original := source.building_on(pid, int(b.slot))
		if original.has("investment"):
			b.investment = original.investment.duplicate(true)
			b.investment.instance = ledger.identity(pid, int(plot.epoch), int(b.slot), str(b.type), int(b.id), str(sale.id))
		ledger.progress(source.society, pid, str(int(b.slot)), int(b.level))
		target._apply_site_effects(b, target._parcels[pid], str(rs.building(str(b.type)).family))
		for i in rs.lines_for(rs.building(str(b.type)), int(b.level)):
			b.lines.append({"queue":[], "acc":0, "running":false, "e_paid":0, "cyc":0})
		dest.buildings.append(b)
	# Le stock commun ne change pas. Une ancienne provenance ne redépose
	# jamais chez l’acquéreur (StockRules.deposit vérifie le détenteur).
	source.plot_stocks.erase(str(pid))
	source.parcel_development.erase(str(pid))
	source.owners.erase(pid)
	source.buildings = source.buildings.filter(func(b): return int(b.parcel_id) != pid)
	EnergyRules.clamp_pool(rs, source)
