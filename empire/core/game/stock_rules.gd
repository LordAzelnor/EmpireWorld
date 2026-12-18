class_name StockRules
extends RefCounted
## Stocks par entreprise (entrepôts) : toutes les lectures et tous les mouvements de stock passent ici.
## `state.stocks` : id d'entreprise -> { id de produit -> quantité }. La clé 0 garde le stock d'un joueur sans
## entreprise jusqu'à la première création.
## Un prélèvement commence par l'entreprise qui lance l'action, puis suit l'ordre croissant des identifiants ;
## il est « tout ou rien » : une quantité insuffisante laisse tous les soldes intacts.
## La provenance (liste [{eid, qty}]) accompagne les réservations (annonces, rayons, cycles) pour restituer le reliquat.


## Quantité totale d'un produit, toutes entreprises confondues (« Disponible au total »).
static func total(state: GameState, pid: String) -> int:
	var n: int = 0
	for eid in state.stocks:
		n += int((state.stocks[eid] as Dictionary).get(pid, 0))
	return n


## Quantité d'un produit dans l'entrepôt d'une entreprise.
static func in_enterprise(state: GameState, eid: int, pid: String) -> int:
	return int((state.stocks.get(eid, {}) as Dictionary).get(pid, 0))


## Détenteurs d'un produit : [{eid, qty}] triés par identifiant, quantités > 0 seulement.
static func holders(state: GameState, pid: String) -> Array:
	var ids: Array = state.stocks.keys()
	ids.sort()
	var out: Array = []
	for eid in ids:
		var q: int = in_enterprise(state, int(eid), pid)
		if q > 0:
			out.append({"eid": int(eid), "qty": q})
	return out


## Totaux par produit (bilan hors ligne, classement) : chaque entrepôt n'est compté qu'une fois.
static func totals(state: GameState) -> Dictionary:
	var out: Dictionary = {}
	for eid in state.stocks:
		var inv: Dictionary = state.stocks[eid]
		for pid in inv:
			out[str(pid)] = int(out.get(str(pid), 0)) + int(inv[pid])
	return out


## Entreprise qui reçoit un produit sans destination explicite : celle de sa famille, sinon la plus ancienne, sinon 0.
static func default_enterprise(rs: Ruleset, state: GameState, pid: String) -> int:
	return maxi(state.company_id(), 0)


static func oldest_enterprise(state: GameState) -> int:
	var best: int = 0
	for e in state.enterprises:
		var id: int = int((e as Dictionary)["id"])
		if best == 0 or id < best:
			best = id
	return best


## Le stock logique appartient au joueur. Les ventilations par parcelle décrivent sa provenance.
static func used(state: GameState) -> int:
	var occupied := 0
	for inventory: Dictionary in state.stocks.values():
		for quantity: int in inventory.values():
			occupied += quantity
	return occupied


static func contribution(rs: Ruleset, state: GameState, plot: int) -> int:
	return plot_capacity(rs, state, plot) - rs.warehouse_capacity(0)


static func capacity(rs: Ruleset, state: GameState, _eid := -1) -> int:
	var result := rs.warehouse_capacity(0)
	for plot in state.owners:
		if not state.for_sale(int(plot)):
			result += contribution(rs, state, int(plot))
	return result


static func plot_capacity(rs: Ruleset, state: GameState, plot: int) -> int:
	return GameState.Land.capacity(rs, state.plot_level(plot), state.service_level(plot, "warehouse"))


static func in_plot(state: GameState, plot: int, product: String) -> int:
	return int(state.plot_stocks.get(str(plot), {}).get(product, 0))


static func room(rs: Ruleset, state: GameState, _eid := -1, _pid := "", _plot := 0) -> int:
	return maxi(0, capacity(rs, state) - used(state))


## Crédit brut (sans contrôle de capacité) ; ne fait rien pour une quantité nulle ou négative.
static func deposit(state: GameState, eid: int, pid: String, qty: int, plot := 0) -> void:
	if qty <= 0:
		return
	var inv: Dictionary = state.stocks.get(eid, {})
	inv[pid] = int(inv.get(pid, 0)) + qty
	state.stocks[eid] = inv
	if plot > 0 and int(state.owners.get(plot, -1)) == eid:
		var local: Dictionary = state.plot_stocks.get(str(plot), {})
		local[pid] = int(local.get(pid, 0)) + qty
		state.plot_stocks[str(plot)] = local


## Entrée ordinaire : tous les produits consomment les mêmes places. Le refus ne livre rien.
static func give(rs: Ruleset, state: GameState, pid: String, qty: int) -> bool:
	if qty <= 0 or qty > room(rs, state):
		return false
	var eid := default_enterprise(rs, state, pid)
	var parcels := state.parcels_of(eid)
	parcels.sort()
	deposit(state, eid, pid, qty, int(parcels[0]) if not parcels.is_empty() else 0)
	return true


## Prélève `qty` unités (tout ou rien). Renvoie la provenance [{eid, qty}] ; [] si impossible.
static func sources(state: GameState, pid: String, qty: int, prefer_eid := -1, plot := 0) -> Array:
	if qty <= 0 or total(state, pid) < qty:
		return []
	var eids := state.stocks.keys()
	eids.sort()
	if eids.has(prefer_eid):
		eids.erase(prefer_eid)
		eids.push_front(prefer_eid)
	var result := []
	var left := qty
	for eid in eids:
		var parcels := state.parcels_of(int(eid))
		parcels.sort()
		if parcels.has(plot):
			parcels.erase(plot)
			parcels.push_front(plot)
		var residual := in_enterprise(state, int(eid), pid)
		for p in parcels:
			var have := in_plot(state, int(p), pid)
			residual -= have
			var n := mini(left, have)
			if n > 0:
				result.append({"eid": int(eid), "parcel": int(p), "qty": n})
				left -= n
		var n := mini(left, residual)
		if n > 0:
			result.append({"eid": int(eid), "parcel": 0, "qty": n})
			left -= n
	return result if left == 0 else []


static func take(state: GameState, pid: String, qty: int, prefer_eid := -1, plot := 0) -> Array:
	var result := sources(state, pid, qty, prefer_eid, plot)
	for row: Dictionary in result:
		_subtract(state.stocks[int(row.eid)], pid, int(row.qty))
		if int(row.parcel) > 0:
			_subtract(state.plot_stocks[str(row.parcel)], pid, int(row.qty))
	return result


static func _subtract(inv: Dictionary, product: String, n: int) -> void:
	inv[product] = int(inv[product]) - n
	if int(inv[product]) == 0:
		inv.erase(product)


## Restitue une provenance (annulation, expiration, remboursement) à ses entrepôts d'origine.
static func give_back(rs: Ruleset, state: GameState, pid: String, src: Array, fallback_qty: int = 0) -> void:
	if src.is_empty():
		deposit(state, default_enterprise(rs, state, pid), pid, fallback_qty)   # ancienne réservation sans provenance
		return
	for s in src:
		deposit(state, int((s as Dictionary)["eid"]), pid, int((s as Dictionary)["qty"]), int(s.get("parcel", 0)))


## Réduit une provenance de `units` unités consommées (dans l'ordre de prélèvement) ; renvoie la provenance mise à jour.
static func consume(src: Array, units: int) -> Array:
	var left: int = units
	var out: Array = []
	for s in src:
		var d: Dictionary = (s as Dictionary).duplicate()
		var t: int = mini(int(d["qty"]), left)
		d["qty"] = int(d["qty"]) - t
		left -= t
		if int(d["qty"]) > 0:
			out.append(d)
	return out


static func src_total(src: Array) -> int:
	var n: int = 0
	for s in src:
		n += int((s as Dictionary)["qty"])
	return n


## Nettoie les produits à zéro (états comparables après sauvegarde / chargement).
static func prune(state: GameState) -> void:
	for eid in state.stocks:
		var inv: Dictionary = state.stocks[eid]
		for pid in inv.keys():
			if int(inv[pid]) <= 0:
				inv.erase(pid)


## Première entreprise créée : récupère le stock conservé sans entreprise.
static func adopt_unassigned(state: GameState, eid: int) -> void:
	var pool: Dictionary = state.stocks.get(0, {})
	for pid in pool:
		deposit(state, eid, str(pid), int(pool[pid]))
	state.stocks.erase(0)
	if not state.stocks.has(eid):
		state.stocks[eid] = {}


## Migration d'une ancienne sauvegarde (inventaire global) : chaque produit va à l'entreprise de sa famille,
## sinon à la plus ancienne ; sans entreprise, il reste dans la réserve 0. Les quantités ne sont pas plafonnées.
static func migrate_inventory(rs: Ruleset, state: GameState) -> void:
	var ids: Array = state.legacy_inventory.keys()
	ids.sort()
	for pid in ids:
		var q: int = int(state.legacy_inventory[pid])
		if q > 0:
			deposit(state, default_enterprise(rs, state, pid), str(pid), q)
	state.legacy_inventory.clear()


## Outil de test / de capture : fixe le total d'un produit (retire tout, puis crédite la destination par défaut).
static func set_total(rs: Ruleset, state: GameState, pid: String, qty: int) -> void:
	for inv: Dictionary in state.plot_stocks.values():
		inv.erase(pid)
	for eid in state.stocks:
		(state.stocks[eid] as Dictionary).erase(pid)
	var eid := default_enterprise(rs, state, pid)
	var plots := state.parcels_of(eid)
	plots.sort()
	deposit(state, eid, pid, qty, int(plots[0]) if not plots.is_empty() else 0)
