class_name WorldHost
extends RefCounted
## Monde partagé du serveur headless. Une société (« holding ») = un moteur LocalAuthority : les règles de production, de vente,
## d'énergie, d'entrepôts et de formation sont donc EXACTEMENT celles du mode solo. Le serveur ajoute seulement ce qui est
## commun au monde : registre des parcelles, annonces publiques, achat entre joueurs, avance de l'horloge.
##
## Protocole transactionnel avec le service Node (qui possède la base) :
##   process_command() / advance_to()  -> modifient la mémoire et renvoient les lignes à écrire + les événements ; un jeton est ouvert ;
##   confirm(jeton)  -> la transaction SQL a été validée : on oublie les images « avant » ;
##   revert(jeton)   -> la transaction a échoué : la mémoire revient EXACTEMENT au dernier état validé.
## Un seul jeton à la fois (Node sérialise les écritures d'un monde).

const Exchange = preload("res://empire/server/parcel_exchange.gd")
const MAX_CATCHUP_TICKS: int = 24

var rs: Ruleset
var seed_value: int = 0
var world: Dictionary = {}
var tick: int = 0
var online_since := {}
var epoch_ms: int = 0
var recruited_juniors: Array[int] = []  # identifiants vendus dans le monde pendant la journée de jeu
var _junior_epoch: int = -1
var _junior_catalog: Dictionary = {}
var engines: Dictionary = {}       # id de société (int) -> LocalAuthority
var owners_all: Dictionary = {}    # id de parcelle -> { holding, name } : partagé par référence avec chaque GameState (state.world_owners)

var _sink: Array = []              # événements collectés pendant l'opération courante
var _open: Dictionary = {}         # jeton ouvert : { token, pre: { holding -> état }, tick }
var tick_milliseconds: int = 150000
var _next_token: int = 1
var _seq: int = 0
var _trade: Dictionary = {}        # dernier échange entre joueurs de la commande en cours (décrit à la base pour ses gardes SQL)


func _init(p_rs: Ruleset, p_seed: int, p_world: Dictionary = {}) -> void:
	rs = p_rs
	seed_value = p_seed
	world = p_world if not p_world.is_empty() else ParcelAtlas.world(p_seed)


# --- Sociétés ------------------------------------------------------------------------------

func ensure_holding(hid: int) -> LocalAuthority:
	if engines.has(hid):
		return engines[hid]
	var a := LocalAuthority.new()
	a.npc_employee_market = false   # le bureau en ligne est commun au monde, les PNJ ne rachètent pas les cartes des joueurs
	a.dedupe_commands = false   # l'idempotence durable est celle de la base (par monde et par compte) ; une commande annulée peut être rejouée
	a.setup(rs, seed_value, "", world)
	a.state.tick = tick
	a.tick_milliseconds = tick_milliseconds
	a.state.world_owners = owners_all
	a.event_emitted.connect(func(e: GameEvent) -> void: _sink.append({"holding_id": hid, "type": e.type, "payload": e.payload, "tick": e.tick}))
	engines[hid] = a
	return a


## Installe une société lue en base (démarrage ou reprise après redémarrage de ce processus).
func load_holding(rows: Dictionary) -> String:
	var hid: int = int(rows["holding_id"])
	var restored := HoldingCodec.from_rows(rows)
	if not restored.migration_error.is_empty():
		return restored.migration_error
	var a: LocalAuthority = ensure_holding(hid)
	a.state = restored
	a.restore_holding()
	a.purge_npc_employees()
	a.state.world_owners = owners_all
	if not a.state.has_society():
		a.state.tick = tick
	_rebuild_owners()
	return ""


func set_tick(t: int) -> void:
	tick = t
	for hid in engines:
		var a: LocalAuthority = engines[hid]
		if not a.state.has_society():
			a.state.tick = t


func holding_ids() -> Array:
	var ids: Array = engines.keys()
	ids.sort()
	return ids


func holding_name(hid: int) -> String:
	return str((engines[hid] as LocalAuthority).state.society.get("name", "")) if engines.has(hid) else ""


func _rebuild_owners() -> void:
	owners_all.clear()
	for hid in holding_ids():
		var a: LocalAuthority = engines[hid]
		for pid in a.state.owners:
			owners_all[int(pid)] = {"holding": int(hid), "name": holding_name(int(hid))}


# --- Transactions ----------------------------------------------------------------------------

func _begin(hids: Array) -> int:
	var token: int = _next_token
	_next_token += 1
	var pre: Dictionary = {}
	for hid in hids:
		pre[int(hid)] = (engines[hid] as LocalAuthority).state.to_dict()
	_open = {"token": token, "pre": pre, "tick": tick, "junior_hires": recruited_juniors.duplicate()}
	_sink.clear()
	return token


func confirm(token: int) -> bool:
	if _open.is_empty() or int(_open["token"]) != token:
		return false
	if _open.has("records"):
		WorldContent.apply(rs,_open.records,true)
		for a: LocalAuthority in engines.values():
			WorldContent.reconcile_lines(rs,a.state)
	for h in _open.pre:
		(engines[h] as LocalAuthority).state.cash_entries.clear()
	_open = {}
	return true


## Remet la mémoire dans l'état validé précédent (la transaction SQL a échoué).
func revert(token: int) -> bool:
	if _open.is_empty() or int(_open["token"]) != token:
		return false
	var pre: Dictionary = _open["pre"]
	for hid in pre:
		var a: LocalAuthority = engines[int(hid)]
		a.state = GameState.from_dict(pre[hid])
		a.state.world_owners = owners_all
	tick = int(_open["tick"])
	recruited_juniors.assign(_open["junior_hires"])
	_open = {}
	_sink.clear()
	_rebuild_owners()
	return true


# --- Commandes -------------------------------------------------------------------------------

func process_command(hid: int, cmd: Dictionary, elapsed_ms: int = -1) -> Dictionary:
	if not _open.is_empty():
		return {"error": "transaction_open"}
	var a: LocalAuthority = ensure_holding(hid)
	var type: String = str(cmd.get("type", ""))
	var payload: Dictionary = cmd.get("payload", {})
	var touched: Array = [hid]
	if type in Exchange.COMMANDS:
		var sale := Exchange.current(self, int(payload.get("parcel_id",0)))
		for other in [int(sale.get("seller",0)), int(sale.get("leader",0))]:
			if engines.has(other) and not touched.has(other):
				touched.append(other)
	var seller: int = 0
	var view_lid: int = int(payload.get("listing_id", 0))
	if type == "BuyListing" and TradeRules.is_view_id(view_lid):
		seller = TradeRules.holding_of(view_lid)
		if engines.has(seller) and seller != hid:
			touched.append(seller)
	var incumbent: Dictionary = {}
	if type == "PlaceLandBid":
		var pid := int(payload.get("parcel_id",0))
		for other in engines:
			incumbent = (engines[other] as LocalAuthority).own_bid(pid)
			if not incumbent.is_empty():
				seller = int(other)
				if seller != hid:
					touched.append(seller)
				break
	var peer_id := 0
	var bilateral := type == "ProposeDeal"
	if bilateral:
		peer_id = int(payload.get("partner_id", 0))
	elif type in ["AnswerDeal", "CancelDeal"]:
		var deal := a._deal(int(payload.get("id", -1)))
		bilateral = deal.has("peer_id")
		peer_id = int(deal.get("peer_id", 0))
	if bilateral and peer_id != hid and engines.has(peer_id):
		touched.append(peer_id)
	var before_public: Dictionary = _public_snapshot(touched)
	var token: int = _begin(touched)
	for h in touched:
		var authority := engines[h] as LocalAuthority
		authority.cash_time_ms = 0
		authority.cash_mode = "hand" if h == hid else ("auto" if online_since.has(str(h)) else "away")
	_trade = {}
	var result: CommandResult
	if type in Exchange.COMMANDS:
		result = Exchange.execute(self, hid, type, payload, maxi(elapsed_ms, tick * tick_milliseconds))
	elif bilateral:
		result = _bilateral_command(hid, peer_id, type, payload)
	elif type == "PlaceLandBid":
		result = a.place_bid(payload, incumbent, elapsed_ms)
		if result.accepted:
			for ev in result.events:
				a.event_emitted.emit(ev)
			if seller != 0 and seller != hid:
				(engines[seller] as LocalAuthority).release_bid(int(payload.parcel_id))
	elif type == "ResetGame":
		result = CommandResult.rejected("unsupported_online")   # on n'efface pas une société d'un monde partagé
	elif type == "BuyListing" and view_lid <= -2:
		result = _hire_junior(hid, view_lid)
	elif type == "BuyListing" and TradeRules.is_view_id(view_lid):
		result = _buy_player_listing(hid, seller, payload)
	else:
		if type == "CheckIn" or type == "ClaimDaily":
			payload["date"] = Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()))   # la date de référence est celle du serveur
		_seq += 1
		var gc := GameCommand.new()
		gc.command_id = "srv-%d" % _seq
		gc.type = type
		gc.payload = payload
		if type == "AccelerateTask":
			a.boost_phase = func() -> int: return maxi(0, elapsed_ms - a.state.tick * a.tick_milliseconds)
		result = a.submit(gc)
		a.boost_phase = Callable()
	var events: Array = _sink.duplicate()
	_sink.clear()
	events.append_array(_public_events(touched, before_public))
	var rows: Dictionary = {}
	var pre: Dictionary = _open["pre"]
	for h in touched:
		var st: GameState = (engines[h] as LocalAuthority).state
		if JSON.stringify(st.to_dict()) != JSON.stringify(pre[h]):
			rows[str(h)] = HoldingCodec.to_rows(int(h), st)
	var res_events: Array = []
	for e in result.events:
		res_events.append({"type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
	var out: Dictionary = {"token": token, "result": {"accepted": result.accepted, "reason": result.reason_code, "detail": result.detail, "events": res_events}, "rows": rows, "events": events, "tick": tick,
		"deadlines": _deadlines_of(rows.keys())}
	if result.accepted and not _trade.is_empty():
		out["trade"] = _trade
	return out


## Les deux écritures privées sont persistées dans la même transaction versionnée.
## Les identifiants locaux sont indépendants des changements de pseudonyme.
func _bilateral_command(hid: int, peer_id: int, type: String, payload: Dictionary) -> CommandResult:
	if peer_id <= 0 or hid == peer_id or not engines.has(peer_id):
		return CommandResult.rejected("unknown_partner")
	var a: LocalAuthority = engines[hid]
	var b: LocalAuthority = engines[peer_id]
	if not a.state.has_society() or not b.state.has_society():
		return CommandResult.rejected("no_society")
	var d: Dictionary
	var mirror: Dictionary
	if type == "ProposeDeal":
		var role := str(payload.get("role", ""))
		var pid := str(payload.get("product", ""))
		var qty := int(payload.get("qty", 0))
		var unit := int(payload.get("unit_cents", 0))
		var frequency := str(payload.get("recurrence", "daily"))
		if role not in ["seller", "buyer"]:
			return CommandResult.rejected("bad_role")
		if rs.product(pid).is_empty():
			return CommandResult.rejected("unknown_product")
		if unit < 1 or unit > a._ref_price(pid) * ListingRules.MAX_PRICE_FACTOR:
			return CommandResult.rejected("bad_price")
		# Les montants doivent aussi traverser JSON sans perte de précision.
		if qty < 1 or qty > 9007199254740991 / unit:
			return CommandResult.rejected("bad_qty")
		if frequency not in ["once", "daily", "weekly"]:
			return CommandResult.rejected("bad_recurrence")
		for authority: LocalAuthority in [a, b]:
			if authority._count_deals("proposed") >= rs.deal_param("max_proposals") or authority._count_deals("active") >= rs.deal_param("max_active"):
				return CommandResult.rejected("too_many_deals")
		d = a._new_deal(role, holding_name(peer_id), pid, qty, unit, "proposed", "player", frequency)
		mirror = b._new_deal("buyer" if role == "seller" else "seller", holding_name(hid), pid, qty, unit, "proposed", "peer", frequency)
		d.merge({"peer_id": peer_id, "peer_deal": mirror.id})
		mirror.merge({"peer_id": hid, "peer_deal": d.id})
	else:
		d = a._deal(int(payload.get("id", -1)))
		mirror = b._deal(int(d.get("peer_deal", -1)))
		if mirror.is_empty() or int(mirror.get("peer_id", 0)) != hid or int(mirror.get("peer_deal", -1)) != int(d.id) or str(mirror.status) != str(d.status):
			return CommandResult.rejected("unknown_deal")
		if type == "AnswerDeal":
			if d.status != "proposed" or d.proposer != "peer" or typeof(payload.get("accept")) != TYPE_BOOL:
				return CommandResult.rejected("unknown_deal")
			if payload.accept:
				if a._count_deals("active") >= rs.deal_param("max_active") or b._count_deals("active") >= rs.deal_param("max_active"):
					return CommandResult.rejected("too_many_deals")
				var lack := _pair_delivery(a, d, b, mirror)
				if lack != "":
					return CommandResult.rejected(lack)
			else:
				a._end_deal(d, "refused")
				b._end_deal(mirror, "refused")
		else:
			if d.status != "active":
				return CommandResult.rejected("unknown_deal")
			a._end_deal(d, "resigned")
			b._end_deal(mirror, "resigned")
	a.event_emitted.emit(GameEvent.make("DealUpdated", {"id": d.id}, tick))
	b.event_emitted.emit(GameEvent.make("DealUpdated", {"id": mirror.id}, tick))
	return CommandResult.ok([])


func _pair_delivery(a: LocalAuthority, d: Dictionary, b: LocalAuthority, mirror: Dictionary) -> String:
	# La validation utilise exactement les règles de la livraison, avant toute mutation.
	var lack := a.deal_resources_missing(d)
	if lack.is_empty():
		lack = b.deal_resources_missing(mirror)
	if not lack.is_empty():
		return lack
	d.status = "active"
	mirror.status = "active"
	a._deliver_deal(d)
	b._deliver_deal(mirror)
	return ""


func _advance_bilateral(all: Array) -> void:
	for hid: int in all:
		var a: LocalAuthority = engines[hid]
		for d: Dictionary in a._deals().duplicate():
			if not d.has("peer_id") or d.proposer != "player" or d.status != "active" or int(d.next) > tick:
				continue
			var b: LocalAuthority = engines.get(int(d.peer_id))
			if b == null:
				continue
			var mirror := b._deal(int(d.peer_deal))
			if mirror.is_empty() or mirror.status != "active":
				continue
			var lack := _pair_delivery(a, d, b, mirror)
			if not lack.is_empty():
				for item: Array in [[a, d], [b, mirror]]:
					var engine: LocalAuthority = item[0]
					var side: Dictionary = item[1]
					side.fails = int(side.fails) + 1
					side.next = tick + engine.deal_interval_hours(side)
					engine.event_emitted.emit(GameEvent.make("DealSkipped", {"id": side.id, "reason": lack, "product": side.product, "partner": side.partner}, tick))


func _junior_offers() -> Dictionary:
	var ep := ListingRules.epoch(tick)
	if ep != _junior_epoch:
		_junior_catalog.clear()
		for offer: Dictionary in ListingRules.junior_offers(rs, seed_value, tick):
			_junior_catalog[offer.id] = offer
		_junior_epoch = ep
	return _junior_catalog


func _hire_junior(hid: int, lid: int) -> CommandResult:
	var buyer: LocalAuthority = engines[hid]
	var offer: Dictionary = _junior_offers().get(lid, {})
	if not buyer.state.has_society():
		return CommandResult.rejected("no_society")
	if offer.is_empty() or recruited_juniors.has(lid):
		return CommandResult.rejected("listing_gone")
	var reason := EmployeeRules.hire_blocked(rs, buyer.state, offer.employee, int(offer.unit_cents))
	if reason != "":
		return CommandResult.rejected(reason)
	var events := buyer.apply_player_employee_purchase(lid, offer.employee, int(offer.unit_cents))
	for ev: GameEvent in events:
		buyer.event_emitted.emit(ev)
	recruited_juniors.append(lid)
	_sink.append({"holding_id": 0, "type": "JuniorRecruited", "payload": {"listing_id": lid}, "tick": tick})
	return CommandResult.ok(events)


## Achat d'une annonce d'un autre joueur : contrôle (TradeRules) puis effets sur les deux sociétés (une autorité chacune).
func _buy_player_listing(buyer: int, seller: int, payload: Dictionary) -> CommandResult:
	var b: LocalAuthority = engines[buyer]
	if not engines.has(seller):
		return CommandResult.rejected("listing_gone")
	var s: LocalAuthority = engines[seller]
	var view_id: int = int(payload["listing_id"])
	var chk: Dictionary = TradeRules.check(rs, b.state, buyer, s.state, seller, TradeRules.local_id(view_id), int(payload.get("qty", -1)), int(payload.get("enterprise_id", 0)))
	if not bool(chk["ok"]):
		return CommandResult.rejected(str(chk["reason"]))
	var l: Dictionary = s.state.listing(TradeRules.local_id(view_id))
	if int(payload.get("expected_unit_cents", l.unit_cents)) != int(l.unit_cents):
		return CommandResult.rejected("invalid_price", "Le prix a changé. Vérifie la nouvelle offre.")
	if str(l["kind"]) == "employee":
		var price: int = int(chk["cost"])
		_trade = {"seller": seller, "buyer": buyer, "listing_id": int(l["id"]), "product": "", "qty": 1, "cost": price, "unit_cents": price, "dest": 0}
		var emp: Dictionary = (l["employee"] as Dictionary).duplicate(true)
		var sale_ev: Array = s.apply_player_employee_sale(int(l["id"]), price)
		var buy_ev: Array = b.apply_player_employee_purchase(view_id, emp, price)
		for e in sale_ev:
			_sink.append({"holding_id": seller, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
		for e in buy_ev:
			_sink.append({"holding_id": buyer, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
		return CommandResult.ok(buy_ev)
	var pid: String = str(l["product"])
	var qty: int = int(chk["qty"])
	var cost: int = int(chk["cost"])
	_trade = {"seller": seller, "buyer": buyer, "listing_id": int(l["id"]), "product": pid, "qty": qty, "cost": cost, "unit_cents": int(chk["unit_cents"]), "dest": int(chk["dest"])}
	var amounts := TradeRules.settlement(rs, cost)
	_trade.merge(amounts)
	var sale_events: Array = s.apply_player_sale(int(l["id"]), qty, int(amounts.credit), cost, holding_name(buyer))
	var buy_events: Array = b.apply_player_purchase(view_id, pid, qty, int(amounts.debit), int(chk["dest"]), cost, holding_name(seller))
	for e in sale_events:
		_sink.append({"holding_id": seller, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
	for e in buy_events:
		_sink.append({"holding_id": buyer, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
	return CommandResult.ok(buy_events)


# --- Horloge ---------------------------------------------------------------------------------

## Fait avancer le monde jusqu'au tick `target` (au plus `max_ticks` d'un coup). Ordre de simulation de la branche : une heure de jeu
## après l'autre, sociétés par identifiant croissant ; chaque société fait sa propre heure complète (marché, salaires, contrats, ventes PNJ, production).
func advance_to(target: int, max_ticks: int = MAX_CATCHUP_TICKS) -> Dictionary:
	if not _open.is_empty():
		return {"error": "transaction_open"}
	var n: int = mini(target - tick, max_ticks)
	if n <= 0:
		return {"token": 0, "from": tick, "to": tick, "rows": {}, "events": [], "deadlines": {}}
	var all: Array = holding_ids()
	var before_public: Dictionary = _public_snapshot(all)
	var from_tick: int = tick
	var token: int = _begin(all)
	for i in n:
		tick += 1
		for h in all:
			var authority := engines[h] as LocalAuthority
			var stamp := epoch_ms + tick * tick_milliseconds if epoch_ms > 0 else roundi(Time.get_unix_time_from_system() * 1000)
			authority.cash_time_ms = stamp
			authority.cash_mode = "auto" if online_since.has(str(h)) and int(online_since[str(h)]) <= stamp else "away"
		if ListingRules.epoch(tick) != ListingRules.epoch(tick - 1):
			recruited_juniors.clear()
			_sink.append({"holding_id": 0, "type": "RecruitmentRenewed", "payload": {}, "tick": tick})
		for hid in all:
			(engines[hid] as LocalAuthority).advance(1)
		_advance_bilateral(all)
		if not Exchange.settle(self, all):
			revert(token)
			return {"error":"escrow_mismatch"}
	var events: Array = _sink.duplicate()
	_sink.clear()
	events.append_array(_public_events(all, before_public))
	var rows: Dictionary = {}
	for hid in all:
		var st: GameState = (engines[hid] as LocalAuthority).state
		if st.has_society():
			rows[str(hid)] = HoldingCodec.to_rows(int(hid), st)
	return {"token": token, "from": from_tick, "to": tick, "rows": rows, "events": events, "deadlines": _deadlines_of(rows.keys())}


# --- Vues publiques ---------------------------------------------------------------------------

## Annonces de produits publiées par les sociétés (hors `except_holding`) : { id de vue -> annonce publique }.
func public_listings(except_holding: int = 0) -> Array:
	var out: Array = []
	for hid in holding_ids():
		if int(hid) == except_holding:
			continue
		var a: LocalAuthority = engines[hid]
		for l in a.state.listings:
			var ld: Dictionary = l
			if str(ld["seller"]) == "player" and int(ld["qty"]) > 0:
				out.append(TradeRules.public_listing(int(hid), holding_name(int(hid)), ld))
	return out


## Profils publics des sociétés fondées (hors `except_holding`) : mêmes champs que le Classement (nom, niveau, fortune, valeur des
## entreprises, chiffre d'affaires, entreprises, parcelles). Rien de privé (pas de stock détaillé, d'employés, ni d'annonces ici).
func public_players(except_holding: int = 0) -> Array:
	var out: Array = []
	for hid in holding_ids():
		if int(hid) == except_holding:
			continue
		var st: GameState = (engines[hid] as LocalAuthority).state
		if st.has_society():
			out.append(RankingRules.world_entry(rs, st, int(hid), RankingRules.stock_value(rs, st, seed_value)))
	return out


## Copie de l'état d'une société telle que son propriétaire la voit : son état privé + les informations publiques du monde.
func view(hid: int) -> Dictionary:
	var a: LocalAuthority = ensure_holding(hid)
	var d: Dictionary = a.state.to_dict()
	d.erase("cash_entries")
	var wo: Dictionary = {}
	# Ne pas enrichir owners_all lui-même, partagé entre les sociétés.
	for pid in owners_all:
		wo[str(pid)] = owners_all[pid].duplicate()
	for other in holding_ids():
		if int(other) == hid:
			continue
		var foreign: GameState = (engines[other] as LocalAuthority).state
		var display := foreign.public_plots()
		for pid in display:
			if wo.has(str(pid)) and int(wo[str(pid)].holding) == int(other):
				wo[str(pid)]["display"] = display[pid]
	d["world_bids"] = public_bids()
	d["world_sales"] = Exchange.view(self, hid)
	# Le client utilise exclusivement la projection publique du catalogue.
	d.society.erase("sale_history")
	for sale: Dictionary in d.society.get("parcel_sales",{}).values():
		sale.erase("leader")
	d["world_owners"] = wo
	if a.state.has_society():
		for offer: Dictionary in _junior_offers().values():
			if not recruited_juniors.has(int(offer.id)):
				d["listings"].append(offer.duplicate(true))
	d["foreign_listings"] = public_listings(hid)
	d["world_players"] = public_players(hid)
	d["holding_id"] = hid
	d.storage_capacity = StockRules.capacity(rs,a.state)
	d.energy_capacity = EnergyRules.total_cap_milli(rs,a.state)
	if not rs.published.is_empty():
		d.published = rs.published
	return d


func public_bids() -> Dictionary:
	var bids := {}
	for hid in engines:
		var active: Dictionary = (engines[hid] as LocalAuthority).state.society.get("land_bids",{})
		for key in active:
			bids[key] = {"bid":int(active[key].bid), "end_ms":int(active[key].end_ms)}
	return bids


func _public_snapshot(hids: Array) -> Dictionary:
	var listings: Dictionary = {}
	for l in public_listings(0):
		listings[int((l as Dictionary)["id"])] = l
	var owners: Dictionary = owners_all.duplicate(true)
	return {"listings": listings, "owners": owners, "bids":public_bids()}


## Événements publics (journal sans propriétaire) : différences d'annonces et de propriétaires de parcelles.
func _public_events(_hids: Array, before: Dictionary) -> Array:
	_rebuild_owners()
	var out: Array = []
	var after_l: Dictionary = {}
	for l in public_listings(0):
		after_l[int((l as Dictionary)["id"])] = l
	var before_l: Dictionary = before["listings"]
	var ids: Array = after_l.keys()
	ids.sort()
	for id in ids:
		if not before_l.has(id) or JSON.stringify(before_l[id]) != JSON.stringify(after_l[id]):
			out.append({"holding_id": 0, "type": "PublicListingUpserted", "payload": {"listing": after_l[id]}, "tick": tick})
	var gone: Array = before_l.keys()
	gone.sort()
	for id in gone:
		if not after_l.has(id):
			out.append({"holding_id": 0, "type": "PublicListingRemoved", "payload": {"listing_id": int(id), "holding_id": TradeRules.holding_of(int(id))}, "tick": tick})
	if before.bids != public_bids():
		out.append({"holding_id":0, "type":"LandAuctionsChanged", "payload":{}, "tick":tick})
	var before_o: Dictionary = before["owners"]
	for pid in before_o:
		if not owners_all.has(pid):
			out.append({"holding_id":0,"type":"ParcelOwnerChanged","payload":{"parcel_id":int(pid),"holding_id":0,"name":""},"tick":tick})
	var pids: Array = owners_all.keys()
	pids.sort()
	for pid in pids:
		if not before_o.has(pid) or int((before_o[pid] as Dictionary)["holding"]) != int((owners_all[pid] as Dictionary)["holding"]):
			out.append({"holding_id": 0, "type": "ParcelOwnerChanged", "payload": {"parcel_id": int(pid), "holding_id": int((owners_all[pid] as Dictionary)["holding"]), "name": str((owners_all[pid] as Dictionary)["name"])}, "tick": tick})
	return out


# --- Échéances ---------------------------------------------------------------------------------

## Échéances en cours d'une société : [{ kind, ref, due_tick }]. Le décompte affiché sur le téléphone en découle (heure serveur).
func deadlines_of(hid: int) -> Array:
	var out: Array = []
	if not engines.has(hid):
		return out
	var a: LocalAuthority = engines[hid]
	var st: GameState = a.state
	for sale: Dictionary in st.society.get("parcel_sales",{}).values():
		out.append({"kind":"parcel_sale", "ref":str(sale.id), "due_tick":ceili(float(sale.end_ms) / tick_milliseconds)})
	for bv in st.buildings:
		var b: Dictionary = bv
		if int(b.get("upgrade_to", 0)) > 0:
			out.append({"kind": "building_upgrade", "ref": "b%d" % int(b["id"]), "due_tick": st.tick + int(b["upgrade_left"])})
		if rs.is_sales(rs.building(str(b["type"]))):
			continue
		for li in (b["lines"] as Array).size():
			var line: Dictionary = (b["lines"] as Array)[li]
			if not bool(line.get("running", false)) or (line["queue"] as Array).is_empty():
				continue
			var mult: int = a.production_mult(b, li)
			if mult <= 0:
				continue
			var recipe: Dictionary = ProductionRules.order_recipe(rs,b,line.queue[0])
			var left: int = maxi(ProductionRules.unit_work(recipe) - int(line.get("acc", 0)), 0)
			var budget: int = maxi(ProductionRules.hour_budget(mult), 1)
			out.append({"kind": "production_unit", "ref": "b%d:l%d" % [int(b["id"]), li], "due_tick": st.tick + maxi((left + budget - 1) / budget, 1)})
	for key in st.parcel_development:
		var plot := st.plot_state(int(key))
		if int(plot.upgrade_to) > 0:
			out.append({"kind":"parcel_upgrade", "ref":"p%s" % key, "due_tick":st.tick + int(plot.upgrade_left)})
		for kind in plot.services:
			var service: Dictionary = plot.services[kind]
			if int(service.upgrade_to) > 0:
				out.append({"kind":"service_upgrade", "ref":"p%s:%s" % [key,kind], "due_tick":st.tick + int(service.upgrade_left)})
	for l in st.listings:
		var ld: Dictionary = l
		if str(ld["seller"]) == "player":
			out.append({"kind": "listing_expiry", "ref": "l%d" % int(ld["id"]), "due_tick": int(ld["expires"])})
	for e in st.employees:
		var tr: Dictionary = (e as Dictionary).get("training", {})
		if not tr.is_empty():
			out.append({"kind": "training", "ref": "e%d" % int((e as Dictionary)["id"]), "due_tick": int(tr["end"])})
	return out


func _deadlines_of(hid_keys: Array) -> Dictionary:
	var out: Dictionary = {}
	for k in hid_keys:
		out[str(k)] = deadlines_of(int(k))
	return out
