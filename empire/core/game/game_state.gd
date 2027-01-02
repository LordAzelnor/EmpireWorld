class_name GameState
extends RefCounted
## État de la partie du joueur (société, entreprises, parcelles possédées). Données pures,
## sérialisables ; seule l'autorité le modifie, le client en reçoit des copies (snapshot).
##
## Modèle (validé) : Joueur -> Société (liquidités communes, niveau) -> Entreprises (une par
## famille d'activité) -> Parcelles (appartiennent à l'entreprise).

## Portefeuille et collection privés, conservés dans la sauvegarde et les données de la société.
var owned_skins: Array = []
var shop_receipts: Dictionary = {}  # Achats solo confirmés, conservés avec le débit et les récompenses.
var empire_tokens: int = 0:
	set(value):
		empire_tokens = maxi(0, value)

## En solo, historique persistant. En ligne, écritures en attente de confirmation SQL.
var cash_entries: Array = []
var society: Dictionary = {}       # name, cash (centimes), level, xp
var enterprises: Array = []        # { id, name, family }
var owners: Dictionary = {}        # id de parcelle (int) -> id d'entreprise (int)
var next_enterprise_id: int = 1
var buildings: Array = []          # { id, parcel_id, enterprise_id, type, progress (heures), running }
var stocks: Dictionary = {}        # id d'entreprise -> { id de produit -> quantité } : un entrepôt par entreprise (voir StockRules ; clé 0 = sans entreprise)
var legacy_inventory: Dictionary = {}   # lecture d'une ancienne sauvegarde (inventaire global), migrée au chargement
var next_building_id: int = 1
var market: Dictionary = {}        # id de produit -> { sat (unités vendues récemment), hist (prix) }
var employees: Array = []          # employés du joueur (voir EmployeeRules)
var hired_candidates: Array = []   # ids de candidats déjà embauchés (retirés du pool)
var listings: Array = []           # annonces du marché (voir ListingRules)
var next_listing_id: int = 1
var energy_pool: int = 0           # réserve d'énergie commune au joueur, en millièmes d'unité (voir EnergyRules)
var solar_pool: int = 0            # inclus dans energy_pool, jamais une seconde réserve
var natural_remainder: int = 0     # millièmes × ms conservés entre tranches
var solar_remainder: int = 0
var energy_ready: bool = false     # la réserve a-t-elle été initialisée ? (ensuite, plus de capacité ne crée pas d'énergie)
var legacy_energy: Dictionary = {} # ancienne énergie par parcelle (migration)
var phase_ms: int = 0
var tick: int = 0                  # heures de jeu écoulées (temps autoritaire)
## Monde partagé (multijoueur) — jamais sauvegardé ici : fourni par le serveur dans la copie envoyée au client. Vides en solo.
var world_bids: Dictionary = {}
var world_sales: Dictionary = {} # Ventes entre joueurs indexées par identité de vente.
var world_owners: Dictionary = {}     # id de parcelle -> { holding, name } pour TOUTES les sociétés du monde
var world_players: Array = []         # profils publics des AUTRES joueurs du monde en ligne (voir RankingRules.world_entry) ; jamais sauvegardé
var foreign_listings: Array = []      # annonces de produits publiées par les AUTRES joueurs (voir TradeRules.public_listing)


func for_sale(pid: int) -> bool:
	return society.get("parcel_sales", {}).has(str(pid))


func sale_on(pid: int) -> String:
	for sale: Dictionary in world_sales.values():
		if int(sale.pid) == pid and sale.status == "open":
			return str(sale.id)
	return ""


func auction_reserve() -> int:
	var total := 0
	for entry: Dictionary in society.get("parcel_escrows", {}).values():
		total += int(entry.total)
	return total


func has_society() -> bool:
	return not society.is_empty()


func cash() -> int:
	return int(society.get("cash", 0))


func level() -> int:
	return int(society.get("level", 1))


## Parcelle possédée par une autre société du monde (multijoueur) ?
func taken_by_other(parcel_id: int) -> bool:
	return world_owners.has(parcel_id) and not owners.has(parcel_id)


func owned_count() -> int:
	return owners.size()


func enterprise(id: int) -> Dictionary:
	for e in enterprises:
		if int((e as Dictionary)["id"]) == id:
			return e
	return {}


func company_id() -> int:
	return int(enterprises[0].id) if enterprises.size() == 1 else -1


func parcels_of(enterprise_id: int) -> Array:
	var ids: Array = []
	for pid in owners:
		if int(owners[pid]) == enterprise_id:
			ids.append(int(pid))
	return ids


const Investment := preload("res://empire/core/game/investment.gd")
const ACTIVITY_SLOTS := 3
const Land := preload("res://empire/core/game/parcel_development.gd")
const Migration := preload("res://empire/core/game/parcel_migration.gd")
var parcel_development: Dictionary = {}
var plot_stocks: Dictionary = {}  # Sous-ensemble localisé des stocks d’entreprise.
var migration_error := ""


func plot_state(pid: int) -> Dictionary:
	return parcel_development.get(str(pid), Land.fresh())


func plot_level(pid: int) -> int:
	return int(plot_state(pid).level)


func service(pid: int, kind: String) -> Dictionary:
	return plot_state(pid).services.get(kind, {})


func service_level(pid: int, kind: String) -> int:
	return int(service(pid, kind).get("level", 0))


func plot_bonus(rs: Ruleset, pid: int, kind: String, key: String) -> int:
	return Land.bonus(rs, plot_level(pid), kind, key, service_level(pid, kind))


func available_sites(parcel_id: int) -> int:
	return Land.sites(plot_level(parcel_id))


func site_requirement(_rs: Ruleset, _pid: int, slot: int) -> String:
	return "Niveau de parcelle %d requis" % int(Land.rules.activity_levels[slot])


func building_on(parcel_id: int, slot: int = -1) -> Dictionary:
	for b in buildings:
		if int(b["parcel_id"]) == parcel_id and (slot < 0 or int(b.get("slot", 0)) == slot):
			return b
	return {}


func building_by_id(id: int) -> Dictionary:
	for b: Dictionary in buildings:
		if int(b.id) == id:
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


## Entreprise propriétaire d'un bâtiment, ou {}.
func enterprise_of_building(b: Dictionary) -> Dictionary:
	return enterprise(int(b.get("enterprise_id", -1)))


## Quantité disponible au total (toutes les entreprises) ; le détail par entrepôt est dans StockRules.
func stock(product_id: String) -> int:
	return StockRules.total(self, product_id)


func _stocks_out() -> Dictionary:
	var out: Dictionary = {}
	for eid in stocks:
		out[str(eid)] = (stocks[eid] as Dictionary).duplicate()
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
	var services: Dictionary = plot_state(parcel_id).services
	for kind in services:
		if int(services[kind].slot) == slot:
			return str(kind)
	return ""


## EW-072 · Le titre, son niveau et son apparence ont la même durée de vie.
## Une propriété fraîche ne lit jamais un ancien équipement de société.
var skin_rights_pending := false
static var _skin_defs: Dictionary = DataLoader.load_json("res://empire/data/skins.json")


func parcel_skin(pid: int) -> String:
	if not owners.has(pid) or skin_rights_pending:
		return ""
	var chosen := str(plot_state(pid).get("skin", ""))
	return chosen if chosen in owned_skins else ""


## Le périmètre est celui que le joueur a vu. L’époque distingue même une
## vente suivie d’un rachat du même terrain par la même personne.
func skin_scope() -> String:
	var keys := owners.keys()
	keys.sort()
	var entries := PackedStringArray()
	for pid: int in keys:
		entries.append("%d/%d/%s" % [pid, int(plot_state(pid).get("epoch",0)), parcel_skin(pid)])
	return "|".join(entries).sha256_text()


func skin_request(pid: int, id: String) -> Dictionary:
	if pid == -1:
		return {"skin":id, "scope":"all", "holdings":skin_scope()}
	return {"skin":id, "parcel_id":pid, "epoch":int(plot_state(pid).get("epoch",0)), "previous":parcel_skin(pid)}


func _restore_skins(data: Dictionary) -> void:
	var legacy := str(society.get("parcel_skin", "")) if int(data.get("appearance_schema",0)) == 0 else ""
	society.erase("parcel_skin")
	var rights_loaded := data.get("owned_skins") is Array
	for pid: int in owners:
		var plot := plot_state(pid)
		# La présence de la clé distingue Original explicite d’un terrain sans choix.
		if legacy.is_empty() and not plot.has("skin"):
			continue
		var candidate := str(plot.get("skin", legacy))
		if candidate == "original":
			candidate = ""
		if not candidate.is_empty():
			if not rights_loaded:
				# Sauvegarder la demande sur le seul titre concerné, en attente du profil.
				skin_rights_pending = true
			elif candidate not in owned_skins or not _skin_defs.skins.any(func(s): return s.id == candidate):
				candidate = ""
		plot.skin = candidate


## Données strictement visuelles. Aucun identifiant de bâtiment, cycle, stock ou salarié.
func public_plots() -> Dictionary:
	var out := {}
	for pid in owners:
		var plot := plot_state(pid)
		var pads := []
		for kind: String in plot.services:
			var service_data: Dictionary = plot.services[kind]
			if int(service_data.level) > 0:
				pads.append([kind, int(service_data.slot), int(service_data.level)])
		out[int(pid)] = {"level":int(plot.level), "sites":[], "pads":pads}
		var chosen := parcel_skin(pid)
		if not chosen.is_empty():
			out[int(pid)].skin = chosen
	for b: Dictionary in buildings:
		var pid := int(b.parcel_id)
		if out.has(pid) and int(b.level) > 0:
			out[pid].sites.append([str(b.type), int(b.get("slot",0)), int(b.level)])
	return out


func to_dict() -> Dictionary:
	var o: Dictionary = {}
	for pid in owners:
		o[str(pid)] = int(owners[pid])
	return {
		"society": society.duplicate(true),
		"cash_entries": cash_entries.duplicate(true),
		"empire_tokens": empire_tokens,
		"owned_skins": null if skin_rights_pending else owned_skins.duplicate(),
		"appearance_schema": 1,
		"energy_schema": 1,
		"shop_receipts": shop_receipts.duplicate(),
		"enterprises": enterprises.duplicate(true),
		"owners": o,
		"parcel_schema": 1,
		"investment_schema": 1,
		"parcel_development": parcel_development.duplicate(true),
		"plot_stocks": plot_stocks.duplicate(true),
		"energy_pool": energy_pool,
		"solar_pool": solar_pool,
		"natural_remainder": natural_remainder,
		"solar_remainder": solar_remainder,
		"energy_ready": energy_ready,
		"next_enterprise_id": next_enterprise_id,
		"buildings": buildings.duplicate(true),
		"stocks": _stocks_out(),
		"next_building_id": next_building_id,
		"tick": tick,
		"phase_ms": phase_ms,
		"market": market.duplicate(true),
		"employees": employees.duplicate(true),
		"hired_candidates": hired_candidates.duplicate(),
		"listings": listings.duplicate(true),
		"next_listing_id": next_listing_id,
	}


static func from_dict(d: Dictionary, legacy_owner := "") -> GameState:
	var s := GameState.new()
	s.cash_entries = d.get("cash_entries", []).duplicate(true)
	for tx: Dictionary in s.cash_entries:
		for key in ["seq", "at_ms", "net", "before_cents", "after_cents"]:
			tx[key] = int(tx[key])
		var details: Dictionary = tx.details
		for key in ["qty", "unit_cents", "gross", "fees", "bonus", "level", "parcel_id", "listing_id", "contract_id", "slot", "construction", "upgrades", "estimated", "unknown", "revision", "percent", "refund"]:
			if details.has(key):
				details[key] = int(details[key])
		for person: Dictionary in details.get("employees", []):
			person.wage = int(person.wage)
			person.id = int(person.id)
			if person.has("gross"):
				person.gross = int(person.gross)
	if int(d.get("investment_schema", 0)) > 1:
		s.migration_error = "Version du registre des travaux incompatible"
		return s
	if int(d.get("parcel_schema", 0)) > 1:
		s.migration_error = "Version des parcelles incompatible"
		return s
	if int(d.get("parcel_schema", 0)) == 0 and not d.get("society", {}).is_empty():
		var converted := Migration.upgrade(d)
		if converted.has("error"):
			s.migration_error = str(converted.error)
			return s
		d = converted.data
	if not d.get("society", {}).is_empty() and d.get("enterprises", []).size() != 1:
		s.migration_error = "Nombre d’entreprises incompatible avec la version de la sauvegarde"
		return s
	for key in d.get("parcel_development", {}):
		var plot: Dictionary = d.parcel_development[key].duplicate(true)
		for field in ["level", "upgrade_to", "upgrade_left", "epoch", "work_left_ms", "work_total_ms"]:
			if plot.has(field):
				plot[field] = int(plot[field])
		for task: Dictionary in plot.services.values():
			for field in ["level", "upgrade_to", "upgrade_left", "slot", "work_left_ms", "work_total_ms"]:
				if task.has(field):
					task[field] = int(task[field])
		s.parcel_development[str(key)] = plot
	for key in d.get("plot_stocks", {}):
		var amounts := {}
		for product in d.plot_stocks[key]:
			amounts[product] = int(d.plot_stocks[key][product])
		s.plot_stocks[str(key)] = amounts
	if int(d.get("energy_schema",0)) > 1:
		s.migration_error = "Version du registre d’énergie incompatible"
		return s
	if int(d.get("appearance_schema",0)) > 1:
		s.migration_error = "Version des apparences incompatible"
		return s
	if d.get("owned_skins") is Array:
		s.owned_skins = d.owned_skins.duplicate()
	s.shop_receipts = d.get("shop_receipts", {}).duplicate()
	s.empire_tokens = int(d.get("empire_tokens", 0))
	var soc: Dictionary = d.get("society", {})
	if legacy_owner.is_empty():
		legacy_owner = str(soc.get("name", ""))
	for k in soc:
		s.society[k] = soc[k]
	if s.has_society():
		for site: String in s.society.get("site_progress", {}):
			s.society.site_progress[site] = int(s.society.site_progress[site])
		for k in ["cash_sequence", "cash_since_ms", "cycle_credit"]:
			if s.society.has(k):
				s.society[k] = int(s.society[k])
		s.society["cash"] = int(s.society.get("cash", 0))
		s.society["level"] = int(s.society.get("level", 1))
		if s.society.has("plot_epoch"):
			s.society.plot_epoch = int(s.society.plot_epoch)
		s.society["xp"] = int(s.society.get("xp", 0))
		if s.society.has("sale_xp_fraction"):
			var fraction: Dictionary = s.society.sale_xp_fraction
			for key in ["num","den"]:
				fraction[key] = fraction[key].map(func(n): return int(n))
		if soc.has("unseen_recruits"):
			var receipts := {}
			for key: String in soc.unseen_recruits:
				var recruits := []
				for e: Dictionary in soc.unseen_recruits[key]:
					recruits.append(_employee_from(e, legacy_owner))
				receipts[key] = recruits
			s.society.unseen_recruits = receipts
		if s.society.has("next_employee_id"):
			s.society.next_employee_id = int(s.society.next_employee_id)
		s.society["sales_total"] = int(s.society.get("sales_total", 0))
	for e in d.get("enterprises", []):
		var ed: Dictionary = e
		s.enterprises.append({"id": int(ed["id"]), "name": str(ed["name"]), "family": str(ed["family"]), "hq": _hq_from(ed.get("hq", {}))})
	var energy_in: Dictionary = d.get("energy", {})   # ancienne sauvegarde : énergie par parcelle
	for k in energy_in:
		s.legacy_energy[int(k)] = int(energy_in[k])
	s.energy_pool = maxi(0, int(d.get("energy_pool", 0)))
	s.energy_ready = bool(d.get("energy_ready", false))
	s.solar_pool = clampi(int(d.get("solar_pool", 0)), 0, s.energy_pool) if s.energy_ready else 0
	s.natural_remainder = maxi(0, int(d.get("natural_remainder", 0)))
	s.solar_remainder = maxi(0, int(d.get("solar_remainder", 0)))
	var owners_in: Dictionary = d.get("owners", {})
	for k in owners_in:
		if int(owners_in[k]) != s.company_id():
			s.migration_error = "Parcelle %s : propriétaire inconnu" % k
			return s
		s.owners[int(k)] = int(owners_in[k])
		if not s.parcel_development.has(str(k)):
			s.parcel_development[str(k)] = Land.fresh()
	s._restore_skins(d)
	s.next_enterprise_id = int(d.get("next_enterprise_id", s.enterprises.size() + 1))
	for b in d.get("buildings", []):
		var bd: Dictionary = b
		var lines: Array = []
		for ln in bd.get("lines", []):
			var q: Array = []
			for o in (ln as Dictionary).get("queue", []):
				q.append({"task_id": str(o.get("task_id", "legacy-%d" % q.size())), "recipe": int((o as Dictionary)["recipe"]), "left": int((o as Dictionary)["left"]), "made": int((o as Dictionary).get("made", 0)), "qty0": int((o as Dictionary).get("qty0", 0))})
				if o.has("legacy_tick_ms"):
					q.back().legacy_tick_ms = int(o.legacy_tick_ms)
				if o.has("recipe_snapshot"):
					q.back()["recipe_snapshot"] = o.recipe_snapshot.duplicate(true)
					q.back()["recipe_revision"] = int(o.get("recipe_revision", 0))
				for field in ["cycle_energy_milli", "energy_paid", "solar_paid"]:
					if o.has(field):
						q.back()[field] = int(o[field])
			var line_out: Dictionary = {"queue": q, "acc": int((ln as Dictionary).get("acc", 0)), "running": bool((ln as Dictionary).get("running", false)),
				"e_paid": int((ln as Dictionary).get("e_paid", 0)), "cyc": int((ln as Dictionary).get("cyc", 0))}
			for field in ["work_remainder", "work_sub", "legacy_elapsed_ms"]:
				if ln.has(field):
					line_out[field] = int(ln[field])
			if (ln as Dictionary).has("progress"):
				line_out["legacy_progress"] = int((ln as Dictionary)["progress"])   # sauvegarde v1-v2 : heures écoulées du cycle (converti par la migration v3)
			if (ln as Dictionary).has("taken"):
				var taken_in: Array = []
				for t in ((ln as Dictionary)["taken"] as Array):
					taken_in.append({"parcel": int(t.get("parcel", 0)), "product": str((t as Dictionary)["product"]), "eid": int((t as Dictionary)["eid"]), "qty": int((t as Dictionary)["qty"])})
				line_out["taken"] = taken_in
			if ln.has("g_paid"):
				line_out.g_paid = int(ln.g_paid)
			var sale_in: Dictionary = (ln as Dictionary).get("sale", {})
			if not sale_in.is_empty():
				line_out["sale"] = {"product": str(sale_in["product"]), "qty": int(sale_in["qty"]), "left": int(sale_in["left"]), "unit_cents": int(sale_in["unit_cents"]),
					"acc": int(sale_in.get("acc", 0)), "earned": int(sale_in.get("earned", 0)), "src": _src_from(sale_in.get("src", []))}
				for field in ["energy_paid", "solar_paid", "time_remainder", "legacy_tick_ms", "legacy_elapsed_ms", "manager_remainder", "level_remainder"]:
					if sale_in.has(field):
						line_out.sale[field] = int(sale_in[field])
			lines.append(line_out)
		if lines.is_empty() and bd.type != EnergyRules.PLANT:   # ancienne sauvegarde : une seule ligne en continu
			lines.append({"queue": [{"recipe": int(bd.get("recipe_idx", 0)), "left": -1, "made": 0, "qty0": 0}], "acc": 0, "legacy_progress": int(bd.get("progress", 0)), "running": bool(bd.get("running", false))})
		s.buildings.append({"id": int(bd["id"]), "parcel_id": int(bd["parcel_id"]), "enterprise_id": int(bd["enterprise_id"]),
			"slot": int(bd.get("slot", 0)), "effects": bd.get("effects", {}), "favored": bool(bd.get("favored", false)),
			"type": str(bd["type"]), "level": int(bd.get("level", 1)), "progress": int(bd.get("progress", 0)), "running": bool(bd.get("running", false)),
			"lines": lines, "upgrade_to": int(bd.get("upgrade_to", 0)), "upgrade_left": int(bd.get("upgrade_left", 0)), "cycles": int(bd.get("cycles", 0))})
		for field in ["work_total_ms", "work_left_ms"]:
			if bd.has(field):
				s.buildings.back()[field] = int(bd[field])
		# Un bâtiment existant (travaux payés compris) conserve sa place. Seul son niveau terminé ouvre la suivante.

	Investment.restore(d, s.buildings, s.parcel_development)
	var inv: Dictionary = d.get("inventory", {})   # ancienne sauvegarde : inventaire global
	for k in inv:
		s.legacy_inventory[str(k)] = int(inv[k])
	var stocks_in: Dictionary = d.get("stocks", {})
	for k in stocks_in:
		var one: Dictionary = {}
		for pid in (stocks_in[k] as Dictionary):
			if int(stocks_in[k][pid]) > 0:
				one[str(pid)] = int(stocks_in[k][pid])
		s.stocks[int(k)] = one
	for e in s.enterprises:
		if not s.stocks.has(int((e as Dictionary)["id"])):
			s.stocks[int((e as Dictionary)["id"])] = {}
	s.next_building_id = int(d.get("next_building_id", s.buildings.size() + 1))
	s.tick = int(d.get("tick", 0))
	s.phase_ms = clampi(int(d.get("phase_ms", 0)), 0, GameTime.HOUR_MS - 1)
	for e in d.get("employees", []):
		s.employees.append(_employee_from(e, legacy_owner))
	s.next_listing_id = int(d.get("next_listing_id", 1))
	for l in d.get("listings", []):
		var ld: Dictionary = l
		s.listings.append({"id": int(ld["id"]), "kind": str(ld["kind"]), "seller": str(ld["seller"]), "seller_name": str(ld.get("seller_name", "")),
			"product": str(ld.get("product", "")), "qty": int(ld.get("qty", 1)), "unit_cents": int(ld["unit_cents"]), "expires": int(ld.get("expires", s.tick + ListingRules.LISTING_HOURS)),
			"employee": _employee_from(ld["employee"], legacy_owner) if not (ld.get("employee", {}) as Dictionary).is_empty() else {},
			"qty0": int(ld.get("qty0", ld.get("qty", 1))), "sold": int(ld.get("sold", 0)), "earned": int(ld.get("earned", 0)), "acc": int(ld.get("acc", 0)), "src": _src_from(ld.get("src", []))})
		if ld.has("expires_ms"):
			s.listings.back().expires_ms = int(ld.expires_ms)
	for h in d.get("hired_candidates", []):
		s.hired_candidates.append(int(h))
	s.world_bids = d.get("world_bids", {})
	s.world_sales = d.get("world_sales", {})
	var wo: Dictionary = d.get("world_owners", {})
	for k in wo:
		s.world_owners[int(k)] = {"holding": int((wo[k] as Dictionary)["holding"]), "name": str((wo[k] as Dictionary).get("name", ""))}
		if wo[k].get("display") is Dictionary:
			s.world_owners[int(k)]["display"] = wo[k].display.duplicate(true)
	for wp in d.get("world_players", []):
		var pd: Dictionary = wp
		s.world_players.append({"id": int(pd["id"]), "name": str(pd.get("name", "")), "is_player": false, "simulated": false, "level": int(pd.get("level", 1)),
			"enterprise_value": int(pd.get("enterprise_value", 0)), "sales_total": int(pd.get("sales_total", 0)), "wealth": int(pd.get("wealth", 0)),
			"enterprises": int(pd.get("enterprises", 0)), "parcels": int(pd.get("parcels", 0))})
	for fl in d.get("foreign_listings", []):
		var fd: Dictionary = fl
		var is_emp: bool = str(fd.get("kind", "product")) == "employee"
		s.foreign_listings.append({"id": int(fd["id"]), "kind": "employee" if is_emp else "product", "seller": "other", "holding_id": int(fd.get("holding_id", 0)), "seller_name": str(fd.get("seller_name", "")),
			"product": str(fd.get("product", "")), "qty": int(fd["qty"]), "unit_cents": int(fd["unit_cents"]), "expires": int(fd.get("expires", 0)), "expires_ms": GameTime.deadline(fd, "expires"), "employee": _employee_from(fd.get("employee", {}), "holding-%d" % int(fd.get("holding_id", 0))) if is_emp else {}})
	var mk: Dictionary = d.get("market", {})
	for k in mk:
		var hist: Array = []
		for v in (mk[k] as Dictionary).get("hist", []):
			hist.append(int(v))
		s.market[str(k)] = {"sat": int((mk[k] as Dictionary).get("sat", 0)), "hist": hist}
		if str(k) == "energy":
			s.market.energy.volume = maxi(0, int(mk[k].get("volume", 0)))
			s.market.energy.hour = int(mk[k].get("hour", -1))
	return s


## Provenance d'une réservation : [{eid, qty}].
static func _src_from(a: Variant) -> Array:
	var out: Array = []
	for x in (a as Array):
		out.append({"parcel": int(x.get("parcel", 0)), "eid": int((x as Dictionary)["eid"]), "qty": int((x as Dictionary)["qty"])})
	return out


static func _training_from(t: Dictionary) -> Dictionary:
	if t.is_empty():
		return {}
	return {"end_ms":GameTime.deadline(t, "end"), "skill": str(t["skill"]), "from": int(t["from"]), "to": int(t["to"]), "start": int(t["start"]), "end": int(t["end"]), "cost": int(t.get("cost", 0)),
		"assigned": int(t.get("assigned", 0)), "line": int(t.get("line", 0)), "enterprise": int(t.get("enterprise", 0))}


static func _employee_from(ed: Dictionary, legacy_owner := "") -> Dictionary:
	var sk: Dictionary = {}
	for k in (ed["skills"] as Dictionary):
		sk[str(k)] = int(ed["skills"][k])
	var person := {"id": int(ed["id"]), "name": str(ed["name"]), "age": int(ed["age"]), "rarity": str(ed["rarity"]),
		"skills": sk, "spec": str(ed["spec"]), "assigned": int(ed.get("assigned", 0)), "line": int(ed.get("line", 0)), "role": str(ed.get("role", "worker")), "enterprise": int(ed.get("enterprise", 0)), "suspended": bool(ed.get("suspended", false)),
		"train_level": int(ed.get("train_level", 1)), "training": _training_from(ed.get("training", {}))}
	for key: String in ["portrait", "base_wage"]:
		if ed.has(key):
			person[key]=int(ed[key])
	if ed.has("talent"):
		person.talent = ed.talent.duplicate(true)
		for field: String in ["version", "job_pct", "trait_pct"]:
			person.talent[field] = int(person.talent[field])
	return EmployeeRules.with_profile(person, legacy_owner)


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
