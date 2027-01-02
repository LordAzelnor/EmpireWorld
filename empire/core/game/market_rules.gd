class_name MarketRules
extends RefCounted
## Marché (solo) : le prix d'un produit = prix de base × fluctuation quotidienne déterministe ×
## facteur de saturation. Vendre sature le marché (le prix baisse) ; la saturation se résorbe
## avec le temps. Tout est entier / déterministe : même graine et même temps = même prix.

const HISTORY: int = 48            # heures de prix gardées pour les courbes
const DECAY_PERMILLE: int = 985    # la saturation est multipliée par 0,985 chaque heure
const FLOOR_PERMILLE: int = 600    # le prix ne tombe jamais sous 60 % (saturation maximale)


static func _hash(a: int, b: int, c: int) -> int:
	var n: int = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791) ^ 0x2545F491
	n = (n ^ (n >> 13)) * 1274126177
	return (n ^ (n >> 16)) & 0xffffff


static func _unit(product_id: String, seed_value: int, day: int) -> float:
	return float(_hash(product_id.hash() & 0xffffff, seed_value & 0xffffff, day)) / 16777216.0


## Fluctuation (‰ autour de 1000), lissée entre deux jours.
static func wobble_permille(rs: Ruleset, product_id: String, seed_value: int, tick: int) -> int:
	var day: int = tick / 24
	var t: float = float(tick % 24) / 24.0
	t = t * t * (3.0 - 2.0 * t)
	var a: float = _unit(product_id, seed_value, day)
	var b: float = _unit(product_id, seed_value, day + 1)
	var n: float = lerpf(a, b, t) * 2.0 - 1.0
	return 1000 + int(round(n * float(rs.product_volatility(product_id))))


static func saturation_permille(rs: Ruleset, state: GameState, product_id: String, extra: int = 0) -> int:
	var sat: int = int((state.market.get(product_id, {}) as Dictionary).get("sat", 0)) + extra
	var depth: int = rs.product_depth(product_id)
	return FLOOR_PERMILLE + (1000 - FLOOR_PERMILLE) * depth / (depth + sat)


## Prix unitaire courant en centimes.
static func price_cents(rs: Ruleset, state: GameState, seed_value: int, product_id: String, extra_sat: int = 0) -> int:
	var base: int = rs.product_price_cents(product_id)
	var wob: int = wobble_permille(rs, product_id, seed_value, state.tick)
	return maxi(1, base * wob / 1000 * saturation_permille(rs, state, product_id, extra_sat) / 1000)


## Produit d'une vente de `qty` unités : prix moyen entre avant et après saturation.
static func sale_cents(rs: Ruleset, state: GameState, seed_value: int, product_id: String, qty: int) -> int:
	var before: int = price_cents(rs, state, seed_value, product_id, 0)
	var after: int = price_cents(rs, state, seed_value, product_id, qty)
	return qty * (before + after) / 2


static func register_sale(state: GameState, product_id: String, qty: int) -> void:
	var m: Dictionary = state.market.get(product_id, {"sat": 0, "hist": []})
	m["sat"] = int(m.get("sat", 0)) + qty
	state.market[product_id] = m


## Une heure passe : la saturation se résorbe et le prix du moment est ajouté à l'historique.
static func hourly(rs: Ruleset, state: GameState, seed_value: int) -> void:
	for p in rs.products + [{"id":"energy"}]:
		var id: String = str((p as Dictionary)["id"])
		var m: Dictionary = state.market.get(id, {"sat": 0, "hist": []})
		m["sat"] = int(m.get("sat", 0)) * DECAY_PERMILLE / 1000
		var hist: Array = m.get("hist", [])
		hist.append(price_cents(rs, state, seed_value, id))
		while hist.size() > HISTORY:
			hist.pop_front()
		m["hist"] = hist
		state.market[id] = m
