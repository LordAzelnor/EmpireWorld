extends RefCounted
## Règles partagées entre le devis du marché et le monde. Montants en centimes.
const MAX_CENTS := 9007199254740991

static func amount(text: String) -> int:
	var parts := text.strip_edges().replace(",", ".").split(".")
	if parts.size() > 2 or parts[0].is_empty() or parts[0].length() > 14:
		return -1
	for part in parts:
		if part.is_empty() or not part.is_valid_int() or part.begins_with("+") or part.begins_with("-"):
			return -1
	var value := int(parts[0]) * 100
	if parts.size() == 2:
		if parts[1].length() > 2:
			return -1
		value += int(parts[1].rpad(2, "0"))
	return value if value > 0 and value <= MAX_CENTS else -1


static func lot(st: GameState, pid: int) -> Dictionary:
	# La forme publique sert aussi d'empreinte, indépendamment de l'ordre des clés JSONB.
	var data := {"level":st.plot_level(pid), "sites":[], "pads":[]}
	for slot in GameState.ACTIVITY_SLOTS:
		var b := st.building_on(pid, slot)
		if not b.is_empty():
			data.sites.append([str(b.type), slot, int(b.level)])
	for slot in GameState.HQ_SLOTS:
		var kind := st.hq_at(pid, slot)
		if not kind.is_empty() and st.service_level(pid, kind) > 0:
			data.pads.append([kind, slot, st.service_level(pid, kind)])
	return data


static func blocked(st: GameState, pid: int) -> String:
	if not st.owners.has(pid) or st.company_id() <= 0 or int(st.owners[pid]) != st.company_id():
		return "Parcelle hors de ton entreprise."
	if st.for_sale(pid):
		return "Parcelle déjà aux enchères."
	var plot := st.plot_state(pid)
	if int(plot.upgrade_to) > 0:
		return "Amélioration de la parcelle en cours."
	for service: Dictionary in plot.services.values():
		if int(service.upgrade_to) > 0:
			return "Chantier de service en cours."
	if plot.services.is_empty() and st.building_on(pid).is_empty():
		return "Terrain nu · utilise la cession de terrain."
	for b: Dictionary in st.buildings:
		if int(b.parcel_id) != pid:
			continue
		if int(b.upgrade_to) > 0:
			return "Amélioration de bâtiment en cours."
		for line: Dictionary in b.lines:
			if not line.get("sale", {}).is_empty():
				return "Rayon approvisionné · termine ou annule la vente."
			if not line.get("queue", []).is_empty() or line.running:
				return "Production en cours ou en attente · termine ou retire l’ordre."
			if not line.get("taken", []).is_empty() or int(line.get("e_paid", 0)) > 0:
				return "Des ressources sont encore réservées à une ligne."
	return ""


static func staff(st: GameState, pid: int) -> Array:
	var result := []
	# Un manager est attaché à l’entreprise, pas au bureau local. Seules les
	# affectations à un site (y compris les retours de formation) sont retirées.
	for e: Dictionary in st.employees:
		for assignment: Dictionary in [e, e.get("training", {})]:
			var site := st.building_by_id(int(assignment.get("assigned", 0)))
			if int(site.get("parcel_id", -1)) == pid:
				result.append(e)
				break
	return result


static func preview(rs: Ruleset, st: GameState, pid: int) -> Dictionary:
	var reason := blocked(st, pid)
	var used := StockRules.used(st)
	var capacity := StockRules.capacity(rs, st)
	if not st.for_sale(pid):
		capacity -= StockRules.contribution(rs, st, pid)
	var excess := st.employees.size() - rs.max_employees(st.level())
	if reason == "" and used > capacity:
		reason = "Stock · libère %d place(s) avant la vente." % (used - capacity)
	if reason == "" and excess > 0:
		reason = "Effectif · %d employé(s) au-delà de la limite." % excess
	var people := []
	var ids := []
	for e: Dictionary in staff(st, pid):
		people.append(str(e.name))
		ids.append(int(e.id))
	ids.sort()
	var data := lot(st, pid)
	var seal := [pid, int(st.plot_state(pid).get("epoch",0)), int(st.society.get("sale_seq",0)),
		data, ids, capacity, int(rs.atelier.bid_hours)]
	return {"pid":pid, "lot":data, "people":people, "used":used, "capacity":capacity,
		"reason":reason, "quote":JSON.stringify(seal).sha256_text()}


static func restriction(rs: Ruleset, st: GameState, data: Dictionary) -> String:
	for row: Array in data.sites:
		var def := rs.building(str(row[0]))
		if def.is_empty() or not rs.is_activity_building(def):
			return "Bâtiment indisponible."
		var need := rs.building_required_level(def)
		if int(row[2]) > 1:
			need = maxi(need, rs.upgrade_min_player_level(int(row[2])))
		if st.level() < need:
			return "%s · niveau de société %d requis." % [def.name, need]
	for row: Array in data.pads:
		var def := rs.hq_kind(str(row[0]))
		if def.is_empty() or int(data.level) < int(GameState.Land.rules.service_levels[row[0]]):
			return "Service indisponible."
		var need := rs.hq_min_player_level(int(row[2]))
		if st.level() < need:
			return "%s · niveau de société %d requis." % [def.name, need]
	return ""


static func quote(rs: Ruleset, st: GameState, parcel: Dictionary, sale: Dictionary, owned := -1) -> Dictionary:
	if owned < 0:
		owned = st.owned_count()
	var eligibility := AcquisitionRules.eligible(rs, st, parcel, owned)
	var reason := ""
	if not eligibility.ok:
		reason = {"family_locked":"Spécialité non débloquée.", "level_too_low":"Rang %s non débloqué." % parcel.rarity,
			"insufficient_funds":"Référence hors capacité de paiement."}.get(eligibility.reason, "Entreprise requise.")
	else:
		reason = restriction(rs, st, sale.lot)
	var duty := maxi(0, int(eligibility.price) - rs.parcel_price_cents(str(parcel.rarity)))
	var minimum := int(sale.start) if int(sale.count) == 0 else rs.minimum_bid(parcel, int(sale.bid))
	return {"rank":owned+1, "duty":duty, "minimum":minimum, "reason":reason}


static func bid_payload(sale: Dictionary, q: Dictionary, cents: int) -> Dictionary:
	return {"parcel_id":int(sale.pid), "sale_id":sale.id, "version":int(sale.version),
		"last_bid_cents":int(sale.bid), "bid_cents":cents, "rank":int(q.rank),
		"duty_cents":int(q.duty), "minimum_cents":int(q.minimum)}
