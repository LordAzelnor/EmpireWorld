class_name EnergyRules
extends RefCounted
## Énergie commune au joueur (fonctions pures, partagées par l'autorité et l'interface).
## Une seule réserve (`state.energy_pool`, millièmes) alimente toutes les entreprises : son plafond et sa régénération
## horaire sont la somme des contributions des bâtiments, chacune avec les bonus de son entreprise.
## Une production, une mise en rayon ou une livraison de contrat prend toute son énergie d'un coup, au lancement. L'annuler rend la
## part de ce qui n'est pas encore produit ou vendu. La recharge est automatique :
## besoin des lignes × couverture, la couverture grandissant avec la longévité de la partie et la rétention
## (jours de connexion consécutifs), plus le bonus du pôle logistique de l'entreprise, le tout multiplié par la vitesse générale.


## Couverture (‰ du besoin) rechargée chaque heure pour une entreprise.
static func coverage(rs: Ruleset, state: GameState, enterprise_id: int) -> int:
	return rs.energy_coverage_permille(state.tick / 24, int(state.society.get("streak", 0)), 0)


## Énergie (millièmes) pour vendre ou livrer `qty` unités prélevées selon `src`.
static func sale_cost(rs: Ruleset, state: GameState, src: Array, qty: int) -> int:
	return tariff_cost(_tariff(rs, state, src), qty)


## Tarif d'une vente depuis une parcelle : {units: unités par point d'énergie (0 = gratuit), steps: [[quantité, poids], …]} dans l'ordre
## où le stock est prélevé. Un poids de 10 000 est le plein tarif, le pôle logistique de la parcelle d'origine le réduit.
static func sale_tariff(rs: Ruleset, state: GameState, product: String, eid: int, plot: int) -> Dictionary:
	return _tariff(rs, state, StockRules.sources(state, product, state.stock(product), eid, plot))


static func _tariff(rs: Ruleset, state: GameState, src: Array) -> Dictionary:
	return {"units": rs.energy_sale_units_per_energy(), "steps": src.map(func(row: Dictionary) -> Array:
		return [int(row.qty), 10000 - mini(6000, state.plot_bonus(rs, int(row.get("parcel", 0)), "logistics", "sale_energy_cut_permille_per_level"))])}


static func tariff_cost(tariff: Dictionary, qty: int) -> int:
	if int(tariff.units) <= 0:
		return 0
	var weighted := 0
	for step: Array in tariff.steps:
		var n := mini(qty, int(step[0]))
		weighted += n * int(step[1])
		qty -= n
	weighted += qty * 10000
	var divisor := 10 * int(tariff.units)
	return (weighted + divisor - 1) / divisor


## Plus grande quantité, au plus `qty`, que `available` millièmes d'énergie permettent de vendre.
static func tariff_max(tariff: Dictionary, available: int, qty: int) -> int:
	if int(tariff.units) <= 0:
		return qty
	var room := maxi(available, 0) * 10 * int(tariff.units)
	var total := 0
	for step: Array in tariff.steps + [[qty, 10000]]:
		var n := mini(mini(qty - total, int(step[0])), room / int(step[1]))
		total += n
		room -= n * int(step[1])
		if n < int(step[0]):
			break
	return total


## Énergie que rend l'arrêt d'une ligne : la part des unités qui ne seront pas produites, celle en cours comprise.
## Une commande lancée avant le débit au lancement n'a payé que son unité en cours.
static func line_refund(line: Dictionary) -> int:
	if (line.queue as Array).is_empty():
		return 0
	var order: Dictionary = line.queue[0]
	if order.has("energy_paid"):
		return int(order.energy_paid) * int(order.left) / maxi(int(order.qty0), 1)
	return int(line.get("e_paid", 0)) if bool(line.running) else 0


## Énergie que rend le retrait d'un rayon : la part des invendus. Rien pour une vente lancée quand elles étaient gratuites.
static func sale_refund(sale: Dictionary) -> int:
	return int(sale.get("energy_paid", 0)) * int(sale.left) / maxi(int(sale.qty), 1)


## Part d'un remboursement qui tient dans la réserve commune.
static func refund_room(rs: Ruleset, state: GameState, milli: int) -> int:
	return clampi(total_cap_milli(rs, state) - now_milli(rs, state), 0, milli)


## Contribution d'un bâtiment à la régénération horaire (millièmes).
static func regen_milli(rs: Ruleset, state: GameState, b: Dictionary) -> int:
	var family: String = str(rs.building(str(b["type"]))["family"])
	var local := state.plot_bonus(rs, int(b.parcel_id), "logistics", "energy_regen_permille_per_level")
	return rs.energy_recharge_milli(family, int(b["level"]), coverage(rs, state, int(b.enterprise_id)) * 10 + local)


## Contribution d'un bâtiment au plafond (millièmes).
static func cap_milli(rs: Ruleset, b: Dictionary) -> int:
	return rs.energy_cap(int(b["level"])) * 1000


## Plafond commun (millièmes) : somme des bâtiments du joueur.
static func total_cap_milli(rs: Ruleset, state: GameState) -> int:
	var n: int = 0
	for b in state.buildings:
		n += cap_milli(rs, b)
	return n


## Régénération horaire commune (millièmes).
static func total_regen_milli(rs: Ruleset, state: GameState) -> int:
	var n: int = 0
	for b in state.buildings:
		n += regen_milli(rs, state, b)
	return n


## Solde commun (millièmes). Une réserve jamais initialisée est considérée pleine.
static func now_milli(rs: Ruleset, state: GameState) -> int:
	return state.energy_pool if state.energy_ready else total_cap_milli(rs, state)


## Une perte indiquée dans un devis ou un reçu doit rester exacte au millième.
static func exact_amount(milli: int) -> String:
	return String.num(milli / 1000.0, 3).trim_suffix(".0").replace(".", ",")


## Texte court « 85/140 · +3,5/h » pour l'interface.
static func text(rs: Ruleset, state: GameState) -> String:
	var regen: float = float(total_regen_milli(rs, state)) / 1000.0
	return "%d/%d · +%s/h" % [now_milli(rs, state) / 1000, total_cap_milli(rs, state) / 1000, ("%.1f" % regen).replace(".", ",")]


## Migration d'une ancienne sauvegarde : somme des soldes valides des parcelles (bâties), bornée par la somme des plafonds.
static func migrate_pool(rs: Ruleset, state: GameState) -> void:
	if state.energy_ready or state.buildings.is_empty():
		state.legacy_energy.clear()
		return
	var sum: int = 0
	for b in state.buildings:
		var pid: int = int((b as Dictionary)["parcel_id"])
		sum += int(state.legacy_energy.get(pid, cap_milli(rs, b)))   # parcelle jamais initialisée : pleine
	state.energy_pool = mini(sum, total_cap_milli(rs, state))
	state.energy_ready = true
	state.legacy_energy.clear()
