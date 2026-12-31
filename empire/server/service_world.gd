extends RefCounted
## Opérations de service demandées par la passerelle : fin des propositions d'un joueur bloqué, départ définitif d'un joueur.
## Même contrat que l'administration : un jeton ouvert, des lignes à écrire, puis confirm ou revert selon la base.

const Exchange = preload("res://empire/server/parcel_exchange.gd")
const GONE := "Joueur supprimé"


static func apply(host: WorldHost, req: Dictionary) -> Dictionary:
	if not host._open.is_empty():
		return {"ok": false, "error": "Transaction en cours."}
	var hid := int(req.get("holding_id", 0))
	if not host.engines.has(hid):
		return {"ok": false, "error": "Société introuvable."}
	var touched: Array
	match str(req.get("action", "")):
		"end_proposals": touched = [hid, int(req.get("peer_id", 0))]
		"wind_down": touched = _bound(host, hid)
		"remove": touched = [hid]
		_: return {"ok": false, "error": "Opération inconnue."}
	touched = touched.filter(func(id: int) -> bool: return host.engines.has(id))
	host.online_since = req.get("online_since", {})
	var before := host._public_snapshot(touched)
	var token := host._begin(touched)
	var elapsed := int(req.get("elapsed_ms", -1))
	for id: int in touched:
		var a: LocalAuthority = host.engines[id]
		if host.tick_milliseconds == GameTime.HOUR_MS and elapsed >= 0 and a.state.has_society():
			host._advance_holding(id, mini(elapsed, (host.tick + 1) * GameTime.HOUR_MS - 1))
		a.cash_time_ms = 0
		a.cash_mode = "auto" if host.online_since.has(str(id)) else "away"
	match str(req.action):
		"end_proposals": _end_deals(host, hid, func(d: Dictionary) -> bool:
			return d.status == "proposed" and d.proposer == "peer" and int(d.peer_id) == int(req.peer_id), "refused")
		"wind_down": _wind_down(host, hid)
		"remove": _remove(host, hid)
	var events: Array = host._sink.duplicate()
	host._sink.clear()
	events.append_array(host._public_events(touched, before))
	var rows := {}
	var pre: Dictionary = host._open.pre
	for id: int in touched:
		var st: GameState = host.engines[id].state
		if JSON.stringify(st.to_dict()) != JSON.stringify(pre[id]):
			rows[str(id)] = HoldingCodec.to_rows(id, st)
	return {"ok": true, "token": token, "rows": rows, "tick": host.tick, "events": events, "deadlines": host._deadlines_of(rows.keys()), "result": {}}


## Ce joueur et tous ceux qu'un contrat ou une enchère lie à lui.
static func _bound(host: WorldHost, hid: int) -> Array:
	var ids := [hid]
	var mine: GameState = host.engines[hid].state
	for sale: Dictionary in mine.society.get("parcel_sales", {}).values():
		ids.append(int(sale.leader))
	for other: int in host.holding_ids():
		var a: LocalAuthority = host.engines[other]
		if a._deals().any(func(d: Dictionary) -> bool: return int(d.get("peer_id", 0)) == hid) \
				or a.state.society.get("parcel_sales", {}).values().any(func(s: Dictionary) -> bool: return int(s.leader) == hid):
			ids.append(other)
	var out := []
	for id: int in ids:
		if id > 0 and not out.has(id):
			out.append(id)
	return out


static func _end_deals(host: WorldHost, hid: int, wanted: Callable, reason: String) -> void:
	var a: LocalAuthority = host.engines[hid]
	for d: Dictionary in a._deals().duplicate():
		if not d.has("peer_id") or str(d.status) not in ["proposed", "active"] or not wanted.call(d):
			continue
		var b: LocalAuthority = host.engines.get(int(d.peer_id))
		var mirror: Dictionary = b._deal(int(d.peer_deal)) if b != null else {}
		a._end_deal(d, reason)
		a.event_emitted.emit(GameEvent.make("DealUpdated", {"id": d.id}, host.tick))
		if not mirror.is_empty() and int(mirror.get("peer_id", 0)) == hid and str(mirror.status) != "ended":
			b._end_deal(mirror, reason)
			b.event_emitted.emit(GameEvent.make("DealUpdated", {"id": mirror.id}, host.tick))


## Premier temps d'un départ : chacun récupère ce qu'il a engagé. Le titre des parcelles ne bouge pas encore,
## la base vérifie chaque séquestre rendu contre le propriétaire en place.
static func _wind_down(host: WorldHost, hid: int) -> void:
	var a: LocalAuthority = host.engines[hid]
	if not a.state.has_society():
		return
	_end_deals(host, hid, func(_d: Dictionary) -> bool: return true, "account_removed")
	for other: int in host.engines:
		if other == hid:
			continue
		var b: LocalAuthority = host.engines[other]
		for d: Dictionary in b._deals():
			if int(d.get("peer_id", 0)) == hid:
				d.partner = GONE
		for sale: Dictionary in b.state.society.get("parcel_sales", {}).values():
			if int(sale.leader) != hid or str(sale.status) != "open" or not Exchange.reserved(a, sale):
				continue
			# Son offre disparaît. La vente du voisin continue, au prix de départ et jusqu'à la même heure.
			Exchange.refund(a, sale, "Offre retirée")
			sale.version = int(sale.version) + 1
			sale.leader = 0
			sale.bid = 0
			sale.count = 0
			Exchange.notice(b, sale, "Offre retirée", "L’acheteur a quitté le jeu. La vente continue au prix de départ.")
			Exchange.changed(host, sale)
	for sale: Dictionary in a.state.society.get("parcel_sales", {}).values().duplicate():
		if str(sale.status) != "open":
			continue
		if int(sale.leader) > 0 and host.engines.has(int(sale.leader)):
			Exchange.refund(host.engines[int(sale.leader)], sale, "Vente annulée · le vendeur a quitté le jeu.")
		Exchange.close(host, a, sale, "cancelled", "Vente annulée.")
	for key: String in a.state.society.get("land_bids", {}).keys():
		a.release_bid(int(key))
	for l: Dictionary in a.state.listings:
		if l.seller == "player" and l.kind == "employee":
			host.release_staff(l.employee)
	a.state.listings = a.state.listings.filter(func(l: Dictionary) -> bool: return str(l.seller) != "player")


## Second temps : terrains rendus au monde, employés rendus au bureau, stocks, argent et jetons effacés. La société redevient vierge.
static func _remove(host: WorldHost, hid: int) -> void:
	var a: LocalAuthority = host.engines[hid]
	for person: Dictionary in a.state.employees:
		host.release_staff(person)
	a.state = GameState.new()
	a.state.tick = host.tick
	a.state.world_owners = host.owners_all
