extends RefCounted
## Niveaux, devis et contributions locales. Les pourcentages utilisent le point de base (1/100 %).
static var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://empire/data/parcel_development.json"))

static func fresh() -> Dictionary:
	return {"level": 1, "upgrade_to": 0, "upgrade_left": 0, "services": {}}

static func factor(level: int) -> int:
	return 10000 + (level - 1) * int(rules.productivity_bps_per_level)

static func cost(target: int, proposal: Dictionary = {}) -> int:
	return int(proposal.get("price_factor_cents", rules.price_factor_cents)) * target * (target - 1)

static func hours(target: int) -> int:
	return int(rules.hours[target])

static func sites(level: int) -> int:
	var count := 0
	for required in rules.activity_levels:
		count += int(level >= int(required))
	return count

static func bonus(rs: Ruleset, level: int, kind: String, key: String, service_level: int) -> int:
	return rs.hq_bonus(kind, key, service_level) * factor(level) / 1000

static func capacity(rs: Ruleset, level: int, warehouse: int) -> int:
	var base := rs.warehouse_capacity(0)
	return base + (rs.warehouse_capacity(warehouse) - base) * factor(level) / 10000
