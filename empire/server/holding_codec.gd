class_name HoldingCodec
extends RefCounted
## Passage entre l'état d'une société en mémoire (GameState) et les LIGNES persistées par le service Node/PostgreSQL.
## Le serveur Godot décide, la base garde : Node ne connaît que ce contrat de lignes, jamais la forme interne de GameState.
##
## rows = {
##   holding_id,
##   holding:     { name, founded, cash_cents, level, xp },
##   enterprises: [ { id, name, family, hq } ],
##   stocks:      [ { enterprise_id, product, qty } ],               # unités entières
##   owners:      [ { parcel_id, enterprise_id } ],
##   listings:    [ { id, kind, product, qty, qty0, unit_cents, expires_tick, sold, earned_cents, acc, src, seller_name, employee } ],   # annonces du joueur
##   extra:       { ... tout le reste de l'état (bâtiments, employés, contrats, marché, annonces PNJ, énergie en millièmes...) }
## }
## Les identifiants (entreprise, annonce, bâtiment...) sont ceux du prototype solo : ils se répètent d'une société à l'autre ;
## c'est le couple (monde, société) porté par chaque ligne qui les rend uniques.

const SPLIT_KEYS: Array = ["cash_entries", "society", "enterprises", "owners", "stocks", "listings"]


static func to_rows(holding_id: int, st: GameState) -> Dictionary:
	var d: Dictionary = st.to_dict()
	var soc: Dictionary = (d["society"] as Dictionary).duplicate(true)
	var holding: Dictionary = {"name": str(soc.get("name", "")), "founded": st.has_society(), "cash_cents": int(soc.get("cash", 0)),
		"level": int(soc.get("level", 1)), "xp": int(soc.get("xp", 0))}
	for k in ["name", "cash", "level", "xp"]:
		soc.erase(k)
	var enterprises: Array = []
	for e in d["enterprises"]:
		enterprises.append({"id": int((e as Dictionary)["id"]), "name": str((e as Dictionary)["name"]), "family": str((e as Dictionary)["family"]), "hq": (e as Dictionary)["hq"]})
	var stocks: Array = []
	var stock_in: Dictionary = d["stocks"]
	var eids: Array = stock_in.keys()
	eids.sort_custom(func(a: Variant, b: Variant) -> bool: return int(a) < int(b))
	for eid in eids:
		var inv: Dictionary = stock_in[eid]
		var pids: Array = inv.keys()
		pids.sort()
		for pid in pids:
			if int(inv[pid]) > 0:
				stocks.append({"enterprise_id": int(eid), "product": str(pid), "qty": int(inv[pid])})
	var owners: Array = []
	var pids2: Array = (d["owners"] as Dictionary).keys()
	pids2.sort_custom(func(a: Variant, b: Variant) -> bool: return int(a) < int(b))
	for pid in pids2:
		owners.append({"parcel_id": int(pid), "enterprise_id": int(d["owners"][pid])})
	var listings: Array = []
	var npc: Array = []
	for l in d["listings"]:
		var ld: Dictionary = l
		if str(ld["seller"]) == "player":
			listings.append({"id": int(ld["id"]), "kind": str(ld["kind"]), "product": str(ld["product"]), "qty": int(ld["qty"]), "qty0": int(ld.get("qty0", ld["qty"])),
				"unit_cents": int(ld["unit_cents"]), "expires_tick": int(ld["expires"]), "sold": int(ld.get("sold", 0)), "earned_cents": int(ld.get("earned", 0)),
				"acc": int(ld.get("acc", 0)), "src": ld.get("src", []), "seller_name": str(ld.get("seller_name", "")), "employee": ld.get("employee", {})})
		else:
			npc.append(ld)
	var extra: Dictionary = {}
	for k in d:
		if not SPLIT_KEYS.has(k):
			extra[k] = d[k]
	extra["society"] = soc
	extra["npc_listings"] = npc
	for item: Dictionary in d.listings:
		if item.seller == "player" and item.has("expires_ms"):
			if not extra.has("expires_ms"):
				extra.expires_ms = {}
			extra.expires_ms[str(int(item.id))] = int(item.expires_ms)
	return {"cash_entries": st.cash_entries.duplicate(true), "holding_id": holding_id, "holding": holding, "enterprises": enterprises, "stocks": stocks, "owners": owners, "listings": listings, "extra": extra}


## Au chargement d’une société antérieure à EW-071, le stockage complète
## uniquement ces champs dans les enregistrements existants, sous verrou.
static func investments(st: GameState) -> Dictionary:
	var result := {"buildings": {}, "services": {}}
	for b: Dictionary in st.buildings:
		result.buildings[str(int(b.id))] = b.investment
	for pid: String in st.parcel_development:
		var tasks: Dictionary = st.parcel_development[pid].services
		if not tasks.is_empty():
			result.services[pid] = {}
			for kind: String in tasks:
				result.services[pid][kind] = tasks[kind].investment
	if st.society.has("site_progress"):
		result.site_progress = st.society.site_progress
	return result


static func from_rows(rows: Dictionary) -> GameState:
	var h: Dictionary = rows["holding"]
	var extra: Dictionary = (rows.get("extra", {}) as Dictionary).duplicate(true)
	var d: Dictionary = {"cash_entries": rows.get("cash_entries", [])}
	for k in extra:
		if k != "npc_listings" and k != "society":
			d[k] = extra[k]
	var soc: Dictionary = {}
	if bool(h.get("founded", false)):
		soc = (extra.get("society", {}) as Dictionary).duplicate(true)
		soc["name"] = str(h["name"])
		soc["cash"] = int(h["cash_cents"])
		soc["level"] = int(h["level"])
		soc["xp"] = int(h["xp"])
	d["society"] = soc
	d["enterprises"] = rows.get("enterprises", [])
	var stocks: Dictionary = {}
	for s in rows.get("stocks", []):
		var sd: Dictionary = s
		var key: String = str(int(sd["enterprise_id"]))
		if not stocks.has(key):
			stocks[key] = {}
		stocks[key][str(sd["product"])] = int(sd["qty"])
	d["stocks"] = stocks
	var owners: Dictionary = {}
	for o in rows.get("owners", []):
		owners[str(int((o as Dictionary)["parcel_id"]))] = int((o as Dictionary)["enterprise_id"])
	d["owners"] = owners
	var listings: Array = []
	for l in rows.get("listings", []):
		var ld: Dictionary = l
		listings.append({"id": int(ld["id"]), "kind": str(ld["kind"]), "seller": "player", "seller_name": str(ld.get("seller_name", "")), "product": str(ld.get("product", "")),
			"qty": int(ld["qty"]), "qty0": int(ld.get("qty0", ld["qty"])), "unit_cents": int(ld["unit_cents"]), "expires": int(ld["expires_tick"]), "sold": int(ld.get("sold", 0)),
			"earned": int(ld.get("earned_cents", 0)), "acc": int(ld.get("acc", 0)), "src": ld.get("src", []), "employee": ld.get("employee", {})})
		var key := str(int(ld.id))
		if extra.get("expires_ms", {}).has(key):
			listings.back().expires_ms = int(extra.expires_ms[key])
	listings.append_array(extra.get("npc_listings", []))
	d["listings"] = listings
	return GameState.from_dict(d, "holding-%d" % int(rows.get("holding_id", 0)))
