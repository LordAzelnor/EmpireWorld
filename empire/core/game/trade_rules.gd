class_name TradeRules
extends RefCounted
## Achat d'une annonce (produit ou carte d'employé) publiée par un AUTRE joueur (monde partagé). Fonction pure : le serveur s'en sert pour
## décider, l'interface pour expliquer un refus. Les effets (argent, stocks, annonce, XP) sont appliqués par chaque autorité
## (LocalAuthority.apply_player_purchase / apply_player_sale), de sorte qu'une règle de vente ne vit qu'à un seul endroit.
##
## Une annonce d'un autre joueur est présentée à l'acheteur avec un identifiant de VUE : holding * VIEW_ID_BASE + id local.
## (Les identifiants locaux se répètent d'une société à l'autre, ceux des annonces PNJ de l'acheteur aussi.)
## La commission est arrondie au centime par exécution, indépendamment pour chaque côté.

const VIEW_ID_BASE: int = 1000000000


static func settlement(rs: Ruleset, gross: int) -> Dictionary:
	var buy := Money.mul_percent(gross, int(rs.sales.buyer_fee_bps))
	var sell := Money.mul_percent(gross, int(rs.sales.seller_fee_bps))
	return {"gross":gross, "buyer_fee":buy, "seller_fee":sell, "debit":gross + buy, "credit":gross - sell}


## Plus grande quantité achetable, frais au centime par opération compris.
static func affordable(rs: Ruleset, price: int, cash: int, volume: int) -> int:
	if price <= 0 or cash <= 0:
		return 0
	var lo := 0
	var hi := mini(volume, cash / price)
	while lo < hi:
		var n := (lo + hi + 1) / 2
		if settlement(rs, n * price).debit <= cash:
			lo = n
		else:
			hi = n - 1
	return lo


## La contrepartie est le marché du jeu. L’énergie ne figure jamais dans rs.products
## (stock, achat d’intrants et contrats). Une vente subit la saturation du marché.
static func energy_quote(rs: Ruleset, st: GameState, seed_value: int, buy: bool, qty: int) -> Dictionary:
	var price := MarketRules.price_cents(rs, st, seed_value, "energy")
	var cap := EnergyRules.total_cap_milli(rs, st)
	var now := EnergyRules.now_milli(rs, st)
	var free := maxi(0, cap - now) / 1000 if buy else mini(st.solar_pool, now) / 1000
	var book: Dictionary = st.market.get("energy", {})
	var used := int(book.get("volume", 0)) if int(book.get("hour", -1)) == st.tick else 0
	var volume := maxi(0, rs.product_depth("energy") - used)
	var limit := mini(volume, free)
	var most := affordable(rs, price, st.cash(), limit) if buy else limit
	var n := clampi(qty, 0, rs.product_depth("energy"))
	var gross := n * price if buy else MarketRules.sale_cents(rs, st, seed_value, "energy", n)
	var bill := settlement(rs, gross)
	var delta := -int(bill.debit) if buy else int(bill.credit)
	var fee := int(bill.buyer_fee if buy else bill.seller_fee)
	var why := ""
	if qty <= 0:
		why = "Choisis une quantité entière positive."
	elif qty > volume:
		why = "Volume du marché épuisé. Attends la prochaine heure de jeu." if not volume else "Volume restant · %d" % volume
	elif qty > free:
		why = "Place disponible · %d. Consomme de l’énergie." % free if buy else "Seule l’énergie solaire en réserve est revendable · %d." % free
	elif st.cash() + delta < 0:
		why = "Il te manque %s ducats, frais compris." % Money.amount(-st.cash() - delta)
	elif st.cash() + delta > Ruleset.MAX_SAFE_CENTS or delta == 0:
		why = "Ce montant dépasse les limites de la trésorerie."
	return {"price":price, "gross":gross, "fee":fee, "delta":delta, "free":free, "most":most, "used":used,
		"volume":volume, "now":now, "cap":cap, "reason":why, "balance":st.cash()+delta,
		"request":{"side":"buy" if buy else "sell", "qty":qty, "unit":price, "gross":gross, "fee":fee}}


static func quote_text(amounts: Dictionary, buyer: bool) -> String:
	return "Brut %s · frais %s · %s %s" % [Money.format_short(amounts.gross),
		Money.format_short(amounts.buyer_fee if buyer else amounts.seller_fee),
		"à payer" if buyer else "net", Money.format_short(amounts.debit if buyer else amounts.credit)]


static func view_id(holding_id: int, listing_id: int) -> int:
	return holding_id * VIEW_ID_BASE + listing_id


static func is_view_id(listing_id: int) -> bool:
	return listing_id >= VIEW_ID_BASE


static func holding_of(listing_id: int) -> int:
	return listing_id / VIEW_ID_BASE


static func local_id(listing_id: int) -> int:
	return listing_id % VIEW_ID_BASE


## Version publique d'une annonce de produit d'un joueur (ce que voient les autres comptes : rien de privé, pas de provenance).
static func public_listing(holding_id: int, seller_name: String, l: Dictionary) -> Dictionary:
	if str(l["kind"]) == "employee":   # carte d'employé : ses caractéristiques sont publiques (comme sur le marché), rien d'autre
		return {"id": view_id(holding_id, int(l["id"])), "kind": "employee", "seller": "other", "holding_id": holding_id, "seller_name": seller_name,
			"product": "", "qty": 1, "unit_cents": int(l["unit_cents"]), "expires": int(l.get("expires", 0)), "expires_ms":GameTime.deadline(l, "expires"), "employee": (l["employee"] as Dictionary).duplicate(true)}
	return {"id": view_id(holding_id, int(l["id"])), "kind": "product", "seller": "other", "holding_id": holding_id, "seller_name": seller_name,
		"product": str(l["product"]), "qty": int(l["qty"]), "unit_cents": int(l["unit_cents"]), "expires": int(l.get("expires", 0)), "expires_ms":GameTime.deadline(l, "expires"), "employee": {}}


## Contrôle d'un achat. `qty_req` <= 0 : toute l'annonce. Renvoie { ok, reason, qty, cost, dest, unit_cents }.
static func check(rs: Ruleset, buyer: GameState, buyer_holding: int, seller: GameState, seller_holding: int, local_listing_id: int, qty_req: int, dest_req: int) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "", "qty": 0, "cost": 0, "dest": 0, "unit_cents": 0}
	if not buyer.has_society():
		out["reason"] = "no_society"
		return out
	if buyer_holding == seller_holding:
		out["reason"] = "own_listing"
		return out
	var l: Dictionary = seller.listing(local_listing_id) if seller != null else {}
	if l.is_empty() or str(l["seller"]) != "player" or GameTime.due(seller, l, "expires"):
		out["reason"] = "listing_gone"   # déjà vendue, retirée ou expirée
		return out
	if str(l["kind"]) == "employee":
		var emp: Dictionary = l.get("employee", {})
		var price: int = int(l["unit_cents"])
		if emp.is_empty():
			out["reason"] = "listing_gone"
		elif buyer.employees.size() >= rs.max_employees(buyer.level()):
			out["reason"] = "employee_cap_reached"
		elif EmployeeRules.is_manager(emp) and buyer.level() < rs.manager_min_level():
			out["reason"] = "manager_locked"
		elif buyer.cash() < price:
			out["reason"] = "insufficient_funds"
		else:
			out["ok"] = true
			out["qty"] = 1
			out["cost"] = price
			out["unit_cents"] = price
		return out
	var left: int = int(l["qty"])
	if left <= 0:
		out["reason"] = "listing_gone"
		return out
	var qty: int = qty_req if qty_req > 0 else left
	if qty > left:
		out["reason"] = "quantity_unavailable"   # quelqu'un a acheté une partie du lot : on ne change pas la quantité à l'insu de l'acheteur
		out["qty"] = left
		return out
	var pid: String = str(l["product"])
	var dest: int = dest_req
	if buyer.enterprise(dest).is_empty():
		dest = StockRules.default_enterprise(rs, buyer, pid)
	if StockRules.room(rs, buyer, dest, pid) < qty:
		out["reason"] = "warehouse_full"
		return out
	var cost: int = qty * int(l["unit_cents"])
	if buyer.cash() < int(settlement(rs, cost).debit):
		out["reason"] = "insufficient_funds"
		return out
	out["ok"] = true
	out["qty"] = qty
	out["cost"] = cost
	out["dest"] = dest
	out["unit_cents"] = int(l["unit_cents"])
	return out
