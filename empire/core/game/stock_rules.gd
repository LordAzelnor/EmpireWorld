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
	var fam: String = rs.product_family(pid)
	if fam != "":
		var e: int = state.enterprise_for_families(fam, "")
		if e >= 0:
			return e
	return oldest_enterprise(state)


static func oldest_enterprise(state: GameState) -> int:
	var best: int = 0
	for e in state.enterprises:
		var id: int = int((e as Dictionary)["id"])
		if best == 0 or id < best:
			best = id
	return best


static func capacity(rs: Ruleset, state: GameState, eid: int) -> int:
	return rs.warehouse_capacity(state.hq_level(eid, "warehouse"))


## Place libre pour un produit dans l'entrepôt d'une entreprise (capacité par produit).
static func room(rs: Ruleset, state: GameState, eid: int, pid: String) -> int:
	return maxi(capacity(rs, state, eid) - in_enterprise(state, eid, pid), 0)


## Crédit brut (sans contrôle de capacité) ; ne fait rien pour une quantité nulle ou négative.
static func deposit(state: GameState, eid: int, pid: String, qty: int) -> void:
	if qty <= 0:
		return
	var inv: Dictionary = state.stocks.get(eid, {})
	inv[pid] = int(inv.get(pid, 0)) + qty
	state.stocks[eid] = inv


## Crédit à la destination par défaut du produit.
static func give(rs: Ruleset, state: GameState, pid: String, qty: int) -> void:
	deposit(state, default_enterprise(rs, state, pid), pid, qty)


## Prélève `qty` unités (tout ou rien). Renvoie la provenance [{eid, qty}] ; [] si impossible.
static func take(state: GameState, pid: String, qty: int, prefer_eid: int = -1) -> Array:
	if qty <= 0 or total(state, pid) < qty:
		return []
	var order: Array = []
	if state.stocks.has(prefer_eid):
		order.append(prefer_eid)
	var ids: Array = state.stocks.keys()
	ids.sort()
	for eid in ids:
		if int(eid) != prefer_eid:
			order.append(int(eid))
	var left: int = qty
	var src: Array = []
	for eid in order:
		if left <= 0:
			break
		var have: int = in_enterprise(state, int(eid), pid)
		var t: int = mini(have, left)
		if t <= 0:
			continue
		var inv: Dictionary = state.stocks[eid]
		if have - t <= 0:
			inv.erase(pid)
		else:
			inv[pid] = have - t
		src.append({"eid": int(eid), "qty": t})
		left -= t
	return src


## Restitue une provenance (annulation, expiration, remboursement) à ses entrepôts d'origine.
static func give_back(rs: Ruleset, state: GameState, pid: String, src: Array, fallback_qty: int = 0) -> void:
	if src.is_empty():
		give(rs, state, pid, fallback_qty)   # ancienne réservation sans provenance
		return
	for s in src:
		deposit(state, int((s as Dictionary)["eid"]), pid, int((s as Dictionary)["qty"]))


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
			give(rs, state, str(pid), q)
	state.legacy_inventory.clear()


## Outil de test / de capture : fixe le total d'un produit (retire tout, puis crédite la destination par défaut).
static func set_total(rs: Ruleset, state: GameState, pid: String, qty: int) -> void:
	for eid in state.stocks:
		(state.stocks[eid] as Dictionary).erase(pid)
	give(rs, state, pid, qty)
