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

const DealRules := preload("res://empire/core/game/deal_rules.gd")
const Exchange = preload("res://empire/server/parcel_exchange.gd")
const MAX_CATCHUP_TICKS: int = 24
const FREE_STAFF_SHOWN := 50   # au-delà, les anciens employés attendent leur tour

var rs: Ruleset
var seed_value: int = 0
var world: Dictionary = {}
var tick: int = 0
var online_since := {}
var epoch_ms: int = 0
var recruited_juniors: Array[int] = []  # identifiants vendus dans le monde pendant la journée de jeu
var free_staff := {}   # employés rendus au bureau : numéro d'offre -> employé, du plus ancien au plus récent
var _last_free := 0
var _junior_epoch: int = -1
var _junior_catalog: Dictionary = {}
var engines: Dictionary = {}       # id de société (int) -> LocalAuthority
var owners_all: Dictionary = {}    # id de parcelle -> { holding, name } : partagé par référence avec chaque GameState (state.world_owners)

var _sink: Array = []              # événements collectés pendant l'opération courante
var _open: Dictionary = {}         # jeton ouvert : { token, pre: { holding -> état }, tick }
var tick_milliseconds: int = 3600000
var _next_token: int = 1
var _seq: int = 0
const Materials := preload("res://empire/core/game/work_materials.gd")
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
	if restored.society.has("deals"):
		restored.society.deals = DealRules.unique(restored.society.deals)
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
	_open = {"token": token, "pre": pre, "tick": tick, "junior_hires": recruited_juniors.duplicate(), "free_staff": free_staff.duplicate()}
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
	free_staff = _open["free_staff"]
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
	var basket := {}
	if type == "BuyMaterials":
		# La liste des sociétés à verrouiller vient des offres du serveur.
		basket = Materials.quote(rs, a.state, payload, public_listings(hid))
		for part: Dictionary in basket.get("lines", []):
			var owner := TradeRules.holding_of(int(part.listing_id))
			if owner > 0 and engines.has(owner) and not touched.has(owner):
				touched.append(owner)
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
		# L’intervalle avant la commande appartient à l’ancien état, y compris
		# pour le vendeur ou le partenaire dont les ressources vont changer.
		if tick_milliseconds == GameTime.HOUR_MS and elapsed_ms >= 0:
			_advance_holding(int(h), mini(elapsed_ms, (tick + 1) * GameTime.HOUR_MS - 1))
		authority.cash_time_ms = 0
		authority.cash_mode = "hand" if h == hid else ("auto" if online_since.has(str(h)) else "away")
	_trade = {}
	var result: CommandResult
	if type in Exchange.COMMANDS:
		result = Exchange.execute(self, hid, type, payload, maxi(elapsed_ms, tick * tick_milliseconds))
	elif type == "QuoteMaterials":
		result = Materials.proposal(Materials.quote(rs, a.state, payload, public_listings(hid)), tick)
	elif type == "BuyMaterials":
		# La progression avant commande peut produire un matériau ou expirer
		# une offre. Refuser tout changement de panier après le choix des vendeurs.
		var fresh := Materials.quote(rs, a.state, payload, public_listings(hid))
		if fresh.get("basket", "") != basket.get("basket", ""):
			result = CommandResult.rejected("quote_changed")
		else:
			result = _buy_materials(hid, payload, fresh)
		if not result.accepted:
			# Annuler également les mouvements et événements des premiers vendeurs.
			revert(token)
			_trade = {}
			touched = [hid]
			token = _begin(touched)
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
		result = _hire_at_office(hid, view_lid)
	elif type == "BuyListing" and TradeRules.is_view_id(view_lid):
		result = _buy_player_listing(hid, seller, payload)
	else:
		if type == "CheckIn" or type == "ClaimDaily":
			payload["date"] = Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()))   # la date de référence est celle du serveur
		_seq += 1
		var gc := GameCommand.new()
		gc.command_id = "srv-%d" % _seq
		if type in ["BuildBuilding","UpgradeBuilding","UpgradeHq","DemolishBuilding"]:
			# La séquence mémoire repart de zéro après redémarrage. L'identifiant
			# persistant de la commande distingue aussi deux services réinstallés.
			gc.command_id = str(cmd.get("command_id", gc.command_id))
		gc.type = type
		gc.payload = payload
		var leaving: Dictionary = a.state.employee(int(payload.get("employee_id", -1))).duplicate(true) if type == "DismissEmployee" else {}
		if type == "AccelerateTask":
			a.boost_phase = func() -> int: return maxi(0, elapsed_ms - a.state.tick * a.tick_milliseconds)
		result = a.submit(gc)
		a.boost_phase = Callable()
		if result.accepted and not leaving.is_empty():
			release_staff(leaving)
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
	if not result.deal_quota.is_empty():
		out.result.deal_quota = result.deal_quota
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
		if pid == "energy" or rs.product(pid).is_empty():
			return CommandResult.rejected("unknown_product")
		if unit < 1 or unit > a._ref_price(pid) * ListingRules.MAX_PRICE_FACTOR:
			return CommandResult.rejected("bad_price")
		# Les montants doivent aussi traverser JSON sans perte de précision.
		if qty < 1 or qty > 9007199254740991 / unit:
			return CommandResult.rejected("bad_qty")
		if frequency not in ["once", "daily", "weekly"]:
			return CommandResult.rejected("bad_recurrence")
		for authority: LocalAuthority in [a, b]:
			var limit := DealRules.check(rs, authority.state, true, authority == b)
			if limit != null:
				return limit
		d = a._new_deal(role, holding_name(peer_id), pid, qty, unit, "proposed", "player", frequency)
		mirror = b._new_deal("buyer" if role == "seller" else "seller", holding_name(hid), pid, qty, unit, "proposed", "peer", frequency)
		d.merge({"peer_id": peer_id, "peer_deal": mirror.id})
		mirror.merge({"peer_id": hid, "peer_deal": d.id})
	else:
		d = a._deal(int(payload.get("id", -1)))
		mirror = b._deal(int(d.get("peer_deal", -1)))
		if d.is_empty() or DealRules.expired(a.state, d) or DealRules.expired(b.state, mirror):
			return CommandResult.rejected("unknown_deal")
		if not DealRules.pair(hid, d, mirror):
			return CommandResult.rejected("deal_review")
		if type == "AnswerDeal":
			if d.status != "proposed" or d.proposer != "peer" or typeof(payload.get("accept")) != TYPE_BOOL:
				return CommandResult.rejected("unknown_deal")
			if payload.accept:
				for authority: LocalAuthority in [a, b]:
					var limit := DealRules.check(rs, authority.state, false, authority == b)
					if limit != null:
						return limit
				var lack := _pair_delivery(a, d, b, mirror)
				if lack != "":
					return CommandResult.rejected(lack)
			else:
				a._end_deal(d, "refused")
				b._end_deal(mirror, "refused")
		else:
			var withdrawal: bool = d.status == "proposed" and d.proposer == "player"
			if (not withdrawal and d.status != "active") or payload.get("withdraw", withdrawal) != withdrawal:
				return CommandResult.rejected("unknown_deal")
			var reason := "withdrawn" if withdrawal else "resigned"
			a._end_deal(d, reason)
			b._end_deal(mirror, reason)
	a.event_emitted.emit(GameEvent.make("DealUpdated", {"id": d.id}, tick))
	b.event_emitted.emit(GameEvent.make("DealUpdated", {"id": mirror.id}, tick))
	return CommandResult.ok([])


func _pair_delivery(a: LocalAuthority, d: Dictionary, b: LocalAuthority, mirror: Dictionary) -> String:
	# La validation utilise exactement les règles de la livraison, avant toute mutation.
	var lack := a.deal_resources_missing(d)
	if lack.is_empty():
		lack = b.deal_resources_missing(mirror)
		if d.status == "proposed" and not lack.is_empty():
			return "peer_" + lack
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
		for d: Dictionary in DealRules.canonical(a._deals()):
			if not d.has("peer_id") or d.proposer != "player" or d.status != "active" or not GameTime.due(a.state, d, "next"):
				continue
			var b: LocalAuthority = engines.get(int(d.peer_id))
			if b == null:
				continue
			var mirror := b._deal(int(d.peer_deal))
			if not DealRules.pair(hid, d, mirror) or not GameTime.due(b.state, mirror, "next"):
				continue
			var lack := _pair_delivery(a, d, b, mirror)
			if not lack.is_empty():
				for item: Array in [[a, d], [b, mirror]]:
					var engine: LocalAuthority = item[0]
					var side: Dictionary = item[1]
					side.fails = int(side.fails) + 1
					GameTime.schedule(engine.state, side, "next", engine.deal_interval_hours(side) * GameTime.HOUR_MS)
					engine.event_emitted.emit(GameEvent.make("DealSkipped", {"id": side.id, "reason": lack, "product": side.product, "partner": side.partner}, tick))


func _junior_offers() -> Dictionary:
	var ep := ListingRules.epoch(tick)
	if ep != _junior_epoch:
		_junior_catalog.clear()
		for offer: Dictionary in ListingRules.junior_offers(rs, seed_value, tick):
			_junior_catalog[offer.id] = offer
		_junior_epoch = ep
	return _junior_catalog


## Employés du monde : au travail, en vente entre joueurs ou libres au bureau.
func staff_count() -> int:
	var n := free_staff.size()
	for a: LocalAuthority in engines.values():
		n += a.state.employees.size()
		for l: Dictionary in a.state.listings:
			n += int(l.seller == "player" and l.kind == "employee")
	return n


func staff_limit() -> int:
	return rs.staff_per_company() * engines.values().filter(func(a: LocalAuthority) -> bool: return a.state.has_society()).size()


## Un employé quitte sa compagnie sans être vendu : il garde son profil et attend au bureau.
## Le numéro d'offre vient de l'heure, il ne sert donc jamais deux fois.
func release_staff(person: Dictionary) -> void:
	var e := person.duplicate(true)
	e.merge({"id": 0, "assigned": 0, "line": 0, "enterprise": 0, "suspended": false, "training": {}}, true)
	_last_free = mini(_last_free - 1, -roundi(Time.get_unix_time_from_system() * 1000))
	free_staff[_last_free] = e
	_sink.append({"holding_id": 0, "type": "EmployeeReleased", "payload": {"listing_id": _last_free, "employee": e}, "tick": tick})


static func _profile(e: Dictionary) -> String:
	return "%s|%s|%s" % [e.spec, e.rarity, e.get("role", "worker")]


## Offres du bureau, communes au monde. Un ancien employé passe avant une création : il prend la place d'un débutant de même
## spécialité, même rang et même rôle. Une fois la limite du monde atteinte, le bureau ne crée plus personne.
func office_offers() -> Dictionary:
	var offers := {}
	var filled := {}
	for lid: int in free_staff.keys().slice(0, FREE_STAFF_SHOWN):
		var person: Dictionary = free_staff[lid]
		offers[lid] = ListingRules.office_offer(rs, lid, person)
		filled[_profile(person)] = int(filled.get(_profile(person), 0)) + 1
	if staff_count() >= staff_limit():
		return offers
	var juniors := _junior_offers()
	for lid: int in juniors:
		if recruited_juniors.has(lid):
			continue
		var place := _profile(juniors[lid].employee)
		if int(filled.get(place, 0)) > 0:
			filled[place] -= 1
		else:
			offers[lid] = juniors[lid]
	return offers


func _hire_at_office(hid: int, lid: int) -> CommandResult:
	var buyer: LocalAuthority = engines[hid]
	var offer: Dictionary = office_offers().get(lid, {})
	if not buyer.state.has_society():
		return CommandResult.rejected("no_society")
	if offer.is_empty():
		return CommandResult.rejected("listing_gone")
	var reason := EmployeeRules.hire_blocked(rs, buyer.state, offer.employee, int(offer.unit_cents))
	if reason != "":
		return CommandResult.rejected(reason)
	var events := buyer.apply_player_employee_purchase(lid, offer.employee, int(offer.unit_cents))
	for ev: GameEvent in events:
		buyer.event_emitted.emit(ev)
	var former := free_staff.erase(lid)
	if not former:
		recruited_juniors.append(lid)
	_sink.append({"holding_id": 0, "type": "EmployeeRehired" if former else "JuniorRecruited", "payload": {"listing_id": lid}, "tick": tick})
	return CommandResult.ok(events)


## Un seul jeton WorldHost, une commande et une transaction SQL pour l'ensemble.
## Les annonces sont relues et réglées avec les mêmes primitives qu'un achat manuel.
func _buy_materials(hid: int, payload: Dictionary, basket: Dictionary) -> CommandResult:
	var reason := Materials.verify_purchase(basket, payload)
	if reason != "":
		return CommandResult.rejected(reason)
	var trades := []
	var npc_debit := 0
	var events := []
	for part: Dictionary in basket.lines:
		var result: CommandResult
		if TradeRules.is_view_id(int(part.listing_id)):
			var seller := TradeRules.holding_of(int(part.listing_id))
			result = _buy_player_listing(hid, seller, part)
			if not result.accepted:
				return result
			trades.append(_trade)
		else:
			var buyer: LocalAuthority = engines[hid]
			result = buyer._buy_listing(part, false)
			if not result.accepted:
				return result
			npc_debit += int(part.gross) + int(part.fee)
			for event: GameEvent in result.events:
				buyer.event_emitted.emit(event)
		events.append_array(result.events)
	_trade = {"parts":trades, "buyer":hid, "npc_debit":npc_debit, "total":basket.total}
	var summary := GameEvent.make("MaterialsBought", {"qty":basket.missing, "cost":basket.total}, tick)
	events.append(summary)
	(engines[hid] as LocalAuthority).event_emitted.emit(summary)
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
	if int(payload.get("expected_debit",amounts.debit)) != int(amounts.debit):
		_trade = {}
		return CommandResult.rejected("quote_changed", "Le total frais inclus a changé. Vérifie le devis.")
	_trade.merge(amounts)
	var sale_events: Array = s.apply_player_sale(int(l["id"]), qty, int(amounts.credit), cost, holding_name(buyer))
	var buy_events: Array = b.apply_player_purchase(view_id, pid, qty, int(amounts.debit), int(chk["dest"]), cost, holding_name(seller))
	for e in sale_events:
		_sink.append({"holding_id": seller, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
	for e in buy_events:
		_sink.append({"holding_id": buyer, "type": (e as GameEvent).type, "payload": (e as GameEvent).payload, "tick": (e as GameEvent).tick})
	return CommandResult.ok(buy_events)


# --- Horloge ---------------------------------------------------------------------------------

func _advance_holding(hid: int, elapsed: int) -> void:
	var a: LocalAuthority = engines[hid]
	var remaining := elapsed - GameTime.elapsed(a.state)
	if remaining <= 0:
		return
	var stamp := epoch_ms + (elapsed / GameTime.HOUR_MS) * tick_milliseconds + (elapsed % GameTime.HOUR_MS) * tick_milliseconds / GameTime.HOUR_MS
	a.cash_time_ms = stamp if epoch_ms > 0 else roundi(Time.get_unix_time_from_system() * 1000)
	a.cash_mode = "auto" if online_since.has(str(hid)) and int(online_since[str(hid)]) <= stamp else "away"
	a.advance_ms(remaining)


## Les échéances partagées (contrats et enchères) coupent la tranche des deux
## parties au même instant, même lors d’un rattrapage de plusieurs heures.
func _advance_group(ids: Array, target: int) -> bool:
	var times := {target:true}
	if tick_milliseconds == GameTime.HOUR_MS:
		for hid in ids:
			var a: LocalAuthority = engines[hid]
			for d: Dictionary in DealRules.canonical(a._deals()):
				if d.status == "active" and d.has("peer_id"):
					var due := GameTime.deadline(d, "next")
					if due <= target:
						times[due] = true
			for sale: Dictionary in a.state.society.get("parcel_sales", {}).values():
				if int(sale.end_ms) <= target:
					times[int(sale.end_ms)] = true
	var ordered := times.keys()
	ordered.sort()
	for stamp: int in ordered:
		for hid in ids:
			_advance_holding(int(hid), stamp)
		_advance_bilateral(ids)
		if not Exchange.settle(self, ids, stamp if tick_milliseconds == GameTime.HOUR_MS else tick * tick_milliseconds):
			return false
	return true


## Réveil sélectif entre deux heures. Le lot suit le même protocole transactionnel
## que les heures entières. Pas de parcours de toutes les sociétés par seconde.
func advance_partial(ids: Array, elapsed_ms: int) -> Dictionary:
	if not _open.is_empty() or elapsed_ms / GameTime.HOUR_MS != tick or tick_milliseconds != GameTime.HOUR_MS:
		return {"error":"clock_changed"}
	var touched := []
	for id in ids:
		if engines.has(int(id)) and not touched.has(int(id)):
			touched.append(int(id))
	var i := 0
	while i < touched.size():
		var a: LocalAuthority = engines[touched[i]]
		for d: Dictionary in DealRules.canonical(a._deals()):
			var expiry := DealRules.expiry(d)
			var due: bool = d.status == "active" and GameTime.deadline(d, "next") <= elapsed_ms
			if d.has("peer_id") and d.status in DealRules.LIVE and (due or (expiry >= 0 and expiry <= elapsed_ms)):
				var peer := int(d.peer_id)
				if engines.has(peer) and not touched.has(peer):
					touched.append(peer)
		for sale: Dictionary in a.state.society.get("parcel_sales", {}).values():
			var leader := int(sale.leader)
			if int(sale.end_ms) <= elapsed_ms and engines.has(leader) and not touched.has(leader):
				touched.append(leader)
		i += 1
	touched.sort()
	var before := _public_snapshot(touched)
	var token := _begin(touched)
	if not _advance_group(touched, elapsed_ms):
		revert(token)
		return {"error":"escrow_mismatch"}
	var events := _sink.duplicate()
	_sink.clear()
	events.append_array(_public_events(touched, before))
	var rows := {}
	for hid in touched:
		var st: GameState = engines[hid].state
		if st.has_society():
			rows[str(hid)] = HoldingCodec.to_rows(int(hid), st)
	return {"token":token, "from":tick, "to":tick, "rows":rows, "events":events, "deadlines":_deadlines_of(touched)}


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
		if ListingRules.epoch(tick) != ListingRules.epoch(tick - 1):
			recruited_juniors.clear()
			_sink.append({"holding_id": 0, "type": "RecruitmentRenewed", "payload": {}, "tick": tick})
		if not _advance_group(all, tick * GameTime.HOUR_MS):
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
	if a.state.has_society():
		d.society.deal_limits = DealRules.limits(rs)
		var shown := DealRules.visible(a.state)
		if shown.size() < a._deals().size():
			d.society.deal_review = true
		d.society.deals = shown.duplicate(true)
	for sale: Dictionary in d.society.get("parcel_sales",{}).values():
		sale.erase("leader")
	d["world_owners"] = wo
	if a.state.has_society():
		for offer: Dictionary in office_offers().values():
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
	# Projection sans identifiants privés ni coûts, limitée aux sociétés touchées.
	var displays := {}
	for hid in hids:
		displays[hid] = (engines[hid] as LocalAuthority).state.public_plots()
	var listings: Dictionary = {}
	for l in public_listings(0):
		listings[int((l as Dictionary)["id"])] = l
	var owners: Dictionary = owners_all.duplicate(true)
	return {"listings": listings, "owners": owners, "bids":public_bids(), "displays":displays}


## Événements publics (journal sans propriétaire) : différences d'annonces et de propriétaires de parcelles.
func _public_events(hids: Array, before: Dictionary) -> Array:
	_rebuild_owners()
	var out: Array = []
	# Un visiteur n'est pas dans la transaction. Un unique signal public suffit
	# pour que la passerelle lui adresse sa vue après le COMMIT.
	for hid in hids:
		var display := (engines[hid] as LocalAuthority).state.public_plots()
		if before.displays[hid] != display:
			out.append({"holding_id":0, "type":"ParcelDisplayChanged", "payload":{}, "tick":tick})
			break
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
		out.append({"kind":"parcel_sale", "ref":str(sale.id), "due_tick":ceili(float(sale.end_ms) / tick_milliseconds),"due_ms":int(sale.end_ms)})
	var now := GameTime.elapsed(st)
	var boost: Dictionary = st.society.get("gift_boost", {})
	if not GameTime.due(st, boost, "end"):
		out.append(_deadline("boost", "gift", GameTime.deadline(boost, "end")))
	for bid in st.society.get("land_bids", {}):
		var end := int(st.society.land_bids[bid].end_ms)
		out.append({"kind":"land_bid", "ref":str(bid), "due_tick":ceili(float(end) / tick_milliseconds), "due_ms":end})
	for b: Dictionary in st.buildings:
		if st.for_sale(int(b.parcel_id)):
			continue
		if int(b.upgrade_to) > 0:
			out.append(_deadline("building_upgrade", "b%d" % int(b.id), now + GameTime.work_left(b)))
			continue
		var sales := rs.is_sales(rs.building(str(b.type)))
		for li in b.lines.size():
			var delay := a.sale_delay(b, li) if sales else a.line_delay(b, li)
			if delay > 0:
				out.append(_deadline("sale_unit" if sales else "production_unit", "b%d:l%d" % [int(b.id), li], now + delay))
	for key in st.parcel_development:
		var plot := st.plot_state(int(key))
		if int(plot.upgrade_to) > 0:
			out.append(_deadline("parcel_upgrade", "p%s" % key, now + GameTime.work_left(plot)))
		for kind in plot.services:
			var service: Dictionary = plot.services[kind]
			if int(service.upgrade_to) > 0:
				out.append(_deadline("service_upgrade", "p%s:%s" % [key,kind], now + GameTime.work_left(service)))
	for l: Dictionary in st.listings:
		if str(l.seller) == "player":
			out.append(_deadline("listing_expiry", "l%d" % int(l.id), GameTime.deadline(l, "expires")))
	for e: Dictionary in st.employees:
		var tr: Dictionary = e.get("training", {})
		if not tr.is_empty():
			out.append(_deadline("training", "e%d" % int(e.id), GameTime.deadline(tr, "end")))
	for deal: Dictionary in DealRules.canonical(a._deals()):
		if deal.status not in DealRules.LIVE:
			continue
		var due := DealRules.expiry(deal)
		if deal.status == "active":
			var delivery := GameTime.deadline(deal, "next")
			due = delivery if due < 0 else mini(delivery, due)
		if due >= 0:
			out.append(_deadline("deal", str(deal.id), due))
	return out


func _deadline(kind: String, ref: String, elapsed: int) -> Dictionary:
	var out := {"kind":kind, "ref":ref, "due_tick":(elapsed + GameTime.HOUR_MS - 1) / GameTime.HOUR_MS}
	if tick_milliseconds == GameTime.HOUR_MS:
		out.due_ms = elapsed
	return out


func _deadlines_of(hid_keys: Array) -> Dictionary:
	var out: Dictionary = {}
	for k in hid_keys:
		out[str(k)] = deadlines_of(int(k))
	return out
