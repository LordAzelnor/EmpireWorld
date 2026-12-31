class_name ListingRules
extends RefCounted
## Marché entre joueurs (docs/ECONOMY.md) : annonces d'employés (cartes) et de matières premières,
## au prix fixé par le vendeur. Une annonce : { id, kind ("product"|"employee"), seller ("player"|"npc"),
## seller_name, product, qty, unit_cents (prix à l'unité ; prix total pour un employé), employee }.
## En solo, des vendeurs et acheteurs simulés (PNJ) tiennent lieu des autres joueurs.

const MAX_PLAYER_LISTINGS: int = 12
const LISTING_HOURS: int = 72           # durée d'une annonce du joueur avant expiration
const MAX_PRICE_FACTOR: int = 5        # un prix ne peut dépasser 5× le prix de référence
const NPC_SELLERS: Array = ["Comptoir du Nord", "Maison Lambert", "Négoce Atlas", "Coopérative du Sud", "Agence Horizon", "Les Frères Garnier", "Halle Centrale", "Société Delmas"]
const PRODUCTS_PER_EPOCH: int = 8


static func epoch(tick: int) -> int:
	return tick / 24


## Annonces PNJ de l'époque : les candidats (employés à vendre) et quelques lots de matières.
## `first_id` : premier identifiant libre ; `ref_price` : Callable(product_id) -> prix de référence (centimes).
static func generate_npc(rs: Ruleset, world_seed: int, tick: int, first_id: int, ref_price: Callable) -> Array:
	var out: Array = []
	var ep: int = epoch(tick)
	var next_id: int = first_id
	for i in int(rs.employees["pool_size"]):
		var c: Dictionary = EmployeeRules.candidate(rs, world_seed, ep, i)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world_seed, ep, i, "npc_emp"])
		var price: int = EmployeeRules.value_cents(rs, c) * rng.randi_range(950, 1300) / 1000
		out.append({"id": next_id, "kind": "employee", "seller": "npc", "seller_name": NPC_SELLERS[rng.randi_range(0, NPC_SELLERS.size() - 1)],
			"product": "", "qty": 1, "unit_cents": maxi(price, 100), "employee": c})
		next_id += 1
	var ids: Array = []
	for p in rs.products:
		ids.append(str((p as Dictionary)["id"]))
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = hash([world_seed, ep, "npc_lots"])
	for n in PRODUCTS_PER_EPOCH:
		var pid: String = ids[rng2.randi_range(0, ids.size() - 1)]
		var ref: int = int(ref_price.call(pid))
		out.append({"id": next_id, "kind": "product", "seller": "npc", "seller_name": NPC_SELLERS[rng2.randi_range(0, NPC_SELLERS.size() - 1)],
			"product": pid, "qty": rng2.randi_range(40, 300), "unit_cents": maxi(ref * rng2.randi_range(880, 1250) / 1000, 1), "employee": {}})
		next_id += 1
	return out


## Identifiants négatifs réservés aux offres du bureau, distincts des annonces privées et publiques.
## Le pas réserve des emplacements pour une rotation entière. Une offre périmée ne peut viser son successeur.
static func junior_offers(rs: Ruleset, world_seed: int, tick: int) -> Array:
	var ep := epoch(tick)
	var out: Array = []
	for employee: Dictionary in EmployeeRules.junior_roster(rs, world_seed, ep):
		out.append(office_offer(rs, -(ep * 100 + out.size() + 2), employee))
	return out


static func office_offer(rs: Ruleset, lid: int, employee: Dictionary) -> Dictionary:
	return {"id": lid, "kind": "employee", "seller": "npc", "seller_name": "Bureau de recrutement",
		"product": "", "qty": 1, "unit_cents": EmployeeRules.pool_price_cents(rs, employee), "employee": employee}


## Chance (‰) par heure qu'un acheteur PNJ prenne une annonce, selon prix / référence (‰).
static func npc_chance_permille(ratio_permille: int) -> int:
	if ratio_permille <= 900:
		return 600
	if ratio_permille <= 1000:
		return 330
	if ratio_permille <= 1100:
		return 140
	if ratio_permille <= 1250:
		return 35
	return 0


static func total_cents(l: Dictionary) -> int:
	return int(l["unit_cents"]) * int(l["qty"]) if str(l["kind"]) == "product" else int(l["unit_cents"])
