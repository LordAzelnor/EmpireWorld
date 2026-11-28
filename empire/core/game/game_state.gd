class_name GameState
extends RefCounted
## État de la partie du joueur (société, entreprises, parcelles possédées). Données pures,
## sérialisables ; seule l'autorité le modifie, le client en reçoit des copies (snapshot).
##
## Modèle (validé) : Joueur -> Société (liquidités communes, niveau) -> Entreprises (une par
## famille d'activité) -> Parcelles (appartiennent à l'entreprise).

var society: Dictionary = {}       # name, cash (centimes), level, xp
var enterprises: Array = []        # { id, name, family }
var owners: Dictionary = {}        # id de parcelle (int) -> id d'entreprise (int)
var next_enterprise_id: int = 1
var buildings: Array = []          # { id, parcel_id, enterprise_id, type, progress (heures), running }
var inventory: Dictionary = {}     # id de produit -> quantité (entier), commun à la société
var next_building_id: int = 1
var market: Dictionary = {}        # id de produit -> { sat (unités vendues récemment), hist (prix) }
var employees: Array = []          # employés du joueur (voir EmployeeRules)
var hired_candidates: Array = []   # ids de candidats déjà embauchés (retirés du pool)
var listings: Array = []           # annonces du marché (voir ListingRules)
var next_listing_id: int = 1
var energy: Dictionary = {}        # id de parcelle -> énergie en millièmes d'unité (voir Ruleset.energy_*)
var tick: int = 0                  # heures de jeu écoulées (temps autoritaire)


func has_society() -> bool:
	return not society.is_empty()


func cash() -> int:
	return int(society.get("cash", 0))


func level() -> int:
	return int(society.get("level", 1))


func owned_count() -> int:
	return owners.size()


func enterprise(id: int) -> Dictionary:
	for e in enterprises:
		if int((e as Dictionary)["id"]) == id:
			return e
	return {}


## Id de la première entreprise dont la famille accepte la parcelle (famille 1 ou 2), ou -1.
func enterprise_for_families(family: String, family2: String) -> int:
	for e in enterprises:
		var d: Dictionary = e
		if str(d["family"]) == family or (family2 != "" and str(d["family"]) == family2):
			return int(d["id"])
	return -1


func parcels_of(enterprise_id: int) -> Array:
	var ids: Array = []
	for pid in owners:
		if int(owners[pid]) == enterprise_id:
			ids.append(int(pid))
	return ids


func building_on(parcel_id: int) -> Dictionary:
	for b in buildings:
		if int((b as Dictionary)["parcel_id"]) == parcel_id:
			return b
	return {}


## Manager (non suspendu) affecté à une entreprise, ou {}.
func manager_of(enterprise_id: int) -> Dictionary:
	for e in employees:
		var d: Dictionary = e
		if str(d.get("role", "worker")) == "manager" and int(d.get("enterprise", 0)) == enterprise_id and not bool(d["suspended"]):
			return d
	return {}


func employee(id: int) -> Dictionary:
	for e in employees:
		if int((e as Dictionary)["id"]) == id:
			return e
	return {}


## Employés actifs (non suspendus) affectés à un bâtiment.
## Employés (non suspendus) d'une ligne de production d'un bâtiment.
func team_of_line(building_id: int, line: int) -> Array:
	var team: Array = []
	for e in employees:
		var d: Dictionary = e
		if int(d["assigned"]) == building_id and int(d.get("line", 0)) == line and not bool(d["suspended"]):
			team.append(d)
	return team


func team_of(building_id: int) -> Array:
	var team: Array = []
	for e in employees:
		var d: Dictionary = e
		if int(d["assigned"]) == building_id and not bool(d["suspended"]):
			team.append(d)
	return team


## Énergie (millièmes) de la parcelle.
func energy_of(parcel_id: int) -> int:
	return int(energy.get(parcel_id, 0))


## Niveau d'un bâtiment d'entreprise (0 = pas construit).
func hq_level(enterprise_id: int, kind: String) -> int:
	return int((enterprise(enterprise_id).get("hq", {}) as Dictionary).get(kind, 0))


## Entreprise propriétaire d'un bâtiment, ou {}.
func enterprise_of_building(b: Dictionary) -> Dictionary:
	return enterprise(int(b.get("enterprise_id", -1)))


func stock(product_id: String) -> int:
	return int(inventory.get(product_id, 0))


func add_stock(product_id: String, qty: int) -> void:
	inventory[product_id] = stock(product_id) + qty


func _energy_out() -> Dictionary:
	var out: Dictionary = {}
	for k in energy:
		out[str(k)] = int(energy[k])
	return out


## Nombre d'emplacements de construction d'entreprise par parcelle bâtie.
const HQ_SLOTS: int = 3


static func _hq_from(h: Dictionary) -> Dictionary:
	var place: Dictionary = {}
	var src: Dictionary = h.get("place", {})
	for k in src:
		var pd: Dictionary = src[k]
		place[str(k)] = {"parcel": int(pd.get("parcel", 0)), "slot": int(pd.get("slot", 0))}
	return {"management": int(h.get("management", 0)), "warehouse": int(h.get("warehouse", 0)), "logistics": int(h.get("logistics", 0)),
		"upgrade_kind": str(h.get("upgrade_kind", "")), "upgrade_to": int(h.get("upgrade_to", 0)), "upgrade_left": int(h.get("upgrade_left", 0)),
		"place": place}


## Bâtiment d'entreprise posé sur l'emplacement `slot` de la parcelle (id du type), ou "".
func hq_at(parcel_id: int, slot: int) -> String:
	var eid: int = int(owners.get(parcel_id, -1))
	var place: Dictionary = (enterprise(eid).get("hq", {}) as Dictionary).get("place", {})
	for k in place:
		var pd: Dictionary = place[k]
		if int(pd["parcel"]) == parcel_id and int(pd["slot"]) == slot:
			return str(k)
	return ""


func to_dict() -> Dictionary:
	var o: Dictionary = {}
	for pid in owners:
		o[str(pid)] = int(owners[pid])
	return {
		"society": society.duplicate(true),
		"enterprises": enterprises.duplicate(true),
		"owners": o,
		"energy": _energy_out(),
		"next_enterprise_id": next_enterprise_id,
		"buildings": buildings.duplicate(true),
		"inventory": inventory.duplicate(true),
		"next_building_id": next_building_id,
		"tick": tick,
		"market": market.duplicate(true),
		"employees": employees.duplicate(true),
		"hired_candidates": hired_candidates.duplicate(),
		"listings": listings.duplicate(true),
		"next_listing_id": next_listing_id,
	}


static func from_dict(d: Dictionary) -> GameState:
	var s := GameState.new()
	var soc: Dictionary = d.get("society", {})
	for k in soc:
		s.society[k] = soc[k]
	if s.has_society():
		s.society["cash"] = int(s.society.get("cash", 0))
		s.society["level"] = int(s.society.get("level", 1))
		s.society["xp"] = int(s.society.get("xp", 0))
		s.society["sales_total"] = int(s.society.get("sales_total", 0))
	for e in d.get("enterprises", []):
		var ed: Dictionary = e
		s.enterprises.append({"id": int(ed["id"]), "name": str(ed["name"]), "family": str(ed["family"]), "hq": _hq_from(ed.get("hq", {}))})
	var energy_in: Dictionary = d.get("energy", {})
	for k in energy_in:
		s.energy[int(k)] = int(energy_in[k])
	var owners_in: Dictionary = d.get("owners", {})
	for k in owners_in:
		s.owners[int(k)] = int(owners_in[k])
	s.next_enterprise_id = int(d.get("next_enterprise_id", s.enterprises.size() + 1))
	for b in d.get("buildings", []):
		var bd: Dictionary = b
		var lines: Array = []
		for ln in bd.get("lines", []):
			var q: Array = []
			for o in (ln as Dictionary).get("queue", []):
				q.append({"recipe": int((o as Dictionary)["recipe"]), "left": int((o as Dictionary)["left"])})
			var line_out: Dictionary = {"queue": q, "progress": int((ln as Dictionary).get("progress", 0)), "running": bool((ln as Dictionary).get("running", false))}
			var sale_in: Dictionary = (ln as Dictionary).get("sale", {})
			if not sale_in.is_empty():
				line_out["sale"] = {"product": str(sale_in["product"]), "qty": int(sale_in["qty"]), "left": int(sale_in["left"]), "unit_cents": int(sale_in["unit_cents"]),
					"acc": int(sale_in.get("acc", 0)), "earned": int(sale_in.get("earned", 0))}
			lines.append(line_out)
		if lines.is_empty():   # ancienne sauvegarde : une seule ligne en continu
			lines.append({"queue": [{"recipe": int(bd.get("recipe_idx", 0)), "left": -1}], "progress": int(bd.get("progress", 0)), "running": bool(bd.get("running", false))})
		s.buildings.append({"id": int(bd["id"]), "parcel_id": int(bd["parcel_id"]), "enterprise_id": int(bd["enterprise_id"]),
			"type": str(bd["type"]), "level": int(bd.get("level", 1)), "progress": int(bd.get("progress", 0)), "running": bool(bd.get("running", false)),
			"lines": lines, "upgrade_to": int(bd.get("upgrade_to", 0)), "upgrade_left": int(bd.get("upgrade_left", 0)), "cycles": int(bd.get("cycles", 0))})
	var inv: Dictionary = d.get("inventory", {})
	for k in inv:
		s.inventory[str(k)] = int(inv[k])
	s.next_building_id = int(d.get("next_building_id", s.buildings.size() + 1))
	s.tick = int(d.get("tick", 0))
	for e in d.get("employees", []):
		s.employees.append(_employee_from(e))
	s.next_listing_id = int(d.get("next_listing_id", 1))
	for l in d.get("listings", []):
		var ld: Dictionary = l
		s.listings.append({"id": int(ld["id"]), "kind": str(ld["kind"]), "seller": str(ld["seller"]), "seller_name": str(ld.get("seller_name", "")),
			"product": str(ld.get("product", "")), "qty": int(ld.get("qty", 1)), "unit_cents": int(ld["unit_cents"]), "expires": int(ld.get("expires", s.tick + ListingRules.LISTING_HOURS)),
			"employee": _employee_from(ld["employee"]) if not (ld.get("employee", {}) as Dictionary).is_empty() else {}})
	for h in d.get("hired_candidates", []):
		s.hired_candidates.append(int(h))
	var mk: Dictionary = d.get("market", {})
	for k in mk:
		var hist: Array = []
		for v in (mk[k] as Dictionary).get("hist", []):
			hist.append(int(v))
		s.market[str(k)] = {"sat": int((mk[k] as Dictionary).get("sat", 0)), "hist": hist}
	return s


static func _employee_from(ed: Dictionary) -> Dictionary:
	var sk: Dictionary = {}
	for k in (ed["skills"] as Dictionary):
		sk[str(k)] = int(ed["skills"][k])
	return {"id": int(ed["id"]), "name": str(ed["name"]), "age": int(ed["age"]), "rarity": str(ed["rarity"]),
		"skills": sk, "spec": str(ed["spec"]), "assigned": int(ed.get("assigned", 0)), "line": int(ed.get("line", 0)), "role": str(ed.get("role", "worker")), "enterprise": int(ed.get("enterprise", 0)), "suspended": bool(ed.get("suspended", false))}


func listing(id: int) -> Dictionary:
	for l in listings:
		if int((l as Dictionary)["id"]) == id:
			return l
	return {}


func player_listing_count() -> int:
	var n: int = 0
	for l in listings:
		if str((l as Dictionary)["seller"]) == "player":
			n += 1
	return n
