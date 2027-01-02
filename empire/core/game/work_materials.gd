extends RefCounted
## EW-066. Même calcul chiffré sur la fiche et dans les deux autorités.
## Le client confirme des empreintes. Il ne prescrit ni quantité, ni prix, ni vendeur.


static func terms(rs: Ruleset, kind: String, target: int, cost: int) -> Dictionary:
	var key := "%s:%d" % [kind, target]
	var minutes := rs.work_minutes(kind, target)
	var revision := int(rs.work_revision.get(key, 0))
	var needs := {}
	for item: Dictionary in rs.work_materials.get(key, []):
		var product := str(item.get("product", ""))
		var qty := int(item.get("qty", 0))
		if product.is_empty() or rs.product(product).is_empty() or needs.has(product) or qty <= 0 or qty != item.qty:
			return {"reason":"invalid_materials"}
		needs[product] = qty
	var stamp := JSON.stringify([key, cost, minutes, revision, needs], "", true).sha256_text()
	return {"kind":kind, "target":target, "cost":cost, "minutes":minutes, "revision":revision,
		"needs":needs, "stamp":stamp, "reason":""}


## Aucun prélèvement avant la vérification de toutes les références et du devis.
## Sans règle publiée le protocole précédent reste accepté pour les travaux en Ducats seuls.
static func consume(rs: Ruleset, st: GameState, args: Dictionary, kind: String, target: int, cost: int) -> String:
	var data := terms(rs, kind, target, cost)
	if data.reason != "":
		return data.reason
	var plot := int(args.parcel_id)
	var site_key := ("b" if rs.hq_kind(kind).is_empty() else "s") + str(int(args.get("slot", 0)))
	# Une reconstruction demande toujours un nouveau devis, même sans intrants.
	var replacement: bool = target == 1 and st.plot_state(plot).get("replacements", {}).has(site_key)
	if replacement or args.has("work_quote") or not data.needs.is_empty() or data.revision > 0:
		if args.get("work_quote", "") != data.stamp or args.get("epoch", -1) != st.plot_state(plot).get("epoch", 0):
			return "quote_changed"
	if st.cash() < cost:
		return "insufficient_funds"
	for product: String in data.needs:
		if st.stock(product) < int(data.needs[product]):
			return "materials_missing"
	for product: String in data.needs:
		StockRules.take(st, product, int(data.needs[product]), int(st.owners[plot]), plot)
	return ""


static func upgrade_cost(rs: Ruleset, st: GameState, b: Dictionary, target: int) -> int:
	var price := rs.upgrade_cost_cents(rs.building(str(b.type)), target)
	var cut := EmployeeRules.manager_bonus_permille(rs, st.manager_of(int(b.enterprise_id)), "upgrade_cost")
	return price * (1000 - mini(cut, 500)) / 1000


## Reconstituer la cible depuis le terrain. Un achat de matériaux n'est jamais
## accepté pour un site vendu, bloqué, déjà occupé ou une amélioration en cours.
static func site(rs: Ruleset, st: GameState, p: Dictionary) -> Dictionary:
	var pid := int(p.get("parcel_id", -1))
	if not st.has_society() or not st.owners.has(pid):
		return {"reason":"parcel_not_owned"}
	if st.for_sale(pid):
		return {"reason":"parcel_for_sale"}
	var slot := int(p.get("slot", 0))
	match str(p.get("action", "")):
		"BuildBuilding":
			var def := rs.building(str(p.get("building_id", "")))
			if def.is_empty() or not rs.is_activity_building(def):
				return {"reason":"building_unavailable"}
			if slot < 0 or slot >= mini(GameState.ACTIVITY_SLOTS, st.available_sites(pid)):
				return {"reason":"slot_locked"}
			if not st.building_on(pid, slot).is_empty():
				return {"reason":"parcel_built"}
			if def.id == EnergyRules.PLANT and not EnergyRules.plant(st, pid).is_empty():
				return {"reason":"solar_exists"}
			if st.level() < rs.building_required_level(def):
				return {"reason":"level_too_low"}
			return terms(rs, def.id, 1, int(def.cost_cents))
		"UpgradeBuilding":
			var b := st.building_by_id(int(p.get("building_id", -1)))
			if b.is_empty() or int(b.parcel_id) != pid:
				return {"reason":"no_building"}
			if b.type == EnergyRules.PLANT:
				return {"reason":"max_building_level"}
			var target := int(b.level) + 1
			if int(b.upgrade_to) != 0:
				return {"reason":"upgrading"}
			if target > rs.building_max_level() or st.level() < rs.upgrade_min_player_level(target):
				return {"reason":"level_too_low"}
			return terms(rs, str(b.type), target, upgrade_cost(rs, st, b, target))
		"UpgradeHq":
			var kind := str(p.get("kind", ""))
			if rs.hq_kind(kind).is_empty() or slot < 0 or slot >= GameState.HQ_SLOTS:
				return {"reason":"unknown_hq"}
			var task := st.service(pid, kind)
			if (task.is_empty() and st.hq_at(pid, slot) != "") or (not task.is_empty() and int(task.slot) != slot):
				return {"reason":"spot_taken"}
			var target := int(task.get("level", 0)) + 1
			if int(task.get("upgrade_to", 0)) != 0:
				return {"reason":"upgrading"}
			if st.plot_level(pid) < int(GameState.Land.rules.service_levels[kind]):
				return {"reason":"slot_locked"}
			if target > rs.hq_max_level() or st.level() < rs.hq_min_player_level(target):
				return {"reason":"level_too_low"}
			return terms(rs, kind, target, rs.hq_cost_cents(kind, target))
	return {"reason":"quote_changed"}


## Seuls les stocks utilisables comptent. Les réservations ont déjà quitté StockRules.
static func quote(rs: Ruleset, st: GameState, args: Dictionary, public_offers: Array) -> Dictionary:
	var q := site(rs, st, args)
	if q.reason != "":
		return q
	var offers := {}
	var products: Array = q.needs.keys()
	products.sort()
	for product in products:
		offers[product] = []
	for row: Dictionary in st.listings + public_offers:
		if row.kind != "product" or row.seller not in ["npc", "other"] or not offers.has(row.product):
			continue
		if int(row.qty) <= 0 or int(row.unit_cents) <= 0 or (row.has("expires") and GameTime.due(st, row, "expires")):
			continue
		offers[row.product].append(row)
	var lines := []
	var missing := {}
	var shortfall := {}
	var units := 0
	var gross := 0
	var fees := 0
	for product: String in products:
		var deficit := maxi(int(q.needs[product]) - st.stock(product), 0)
		if deficit == 0:
			continue
		missing[product] = deficit
		units += deficit
		offers[product].sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.id) < int(b.id) if int(a.unit_cents) == int(b.unit_cents) else int(a.unit_cents) < int(b.unit_cents))
		for offer: Dictionary in offers[product]:
			var qty := mini(deficit, int(offer.qty))
			var unit := int(offer.unit_cents)
			var payment := TradeRules.settlement(rs, qty * unit)
			gross += int(payment.gross)
			fees += int(payment.buyer_fee)
			lines.append({"listing_id":int(offer.id), "product":product, "qty":qty,
				"expected_unit_cents":unit, "gross":int(payment.gross), "fee":int(payment.buyer_fee)})
			deficit -= qty
			if deficit == 0:
				break
		if deficit > 0:
			shortfall[product] = deficit
	var blocked := ""
	if not shortfall.is_empty():
		blocked = "quantity_unavailable"
	elif units > StockRules.room(rs, st):
		blocked = "warehouse_full"
	elif st.cash() < gross + fees + int(q.cost):
		blocked = "insufficient_funds"
	var epoch := int(st.plot_state(int(args.parcel_id)).get("epoch", 0))
	var fingerprint := JSON.stringify([args.action, int(args.parcel_id), int(args.get("slot", 0)), epoch,
		q.stamp, missing, lines], "", true).sha256_text()
	q.merge({"epoch":epoch, "missing":missing, "lines":lines, "shortfall":shortfall, "blocked":blocked,
		"gross":gross, "fees":fees, "total":gross + fees, "balance":st.cash() - gross - fees - int(q.cost), "basket":fingerprint})
	return q


static func proposal(q: Dictionary, tick: int) -> CommandResult:
	if q.reason != "":
		return CommandResult.rejected(q.reason)
	return CommandResult.ok([GameEvent.make("MaterialsQuoted", q, tick)])


static func verify_purchase(q: Dictionary, args: Dictionary) -> String:
	if q.reason != "":
		return q.reason
	if args.get("confirmed") != true or args.get("work_quote") != q.stamp or args.get("epoch") != q.epoch:
		return "quote_changed"
	if q.blocked != "":
		return q.blocked
	if q.missing.is_empty() or args.get("basket") != q.basket:
		return "quote_changed"
	return ""
