class_name Money
extends RefCounted
## Monnaie en centimes (int). Aucun float pour l'argent : pas d'erreur d'arrondi cumulée,
## sérialisation sûre. Tous les calculs d'argent passent par ces fonctions.

const CENTS_PER_UNIT: int = 100
const NBSP: String = " "


static func from_units(units: float) -> int:
	return roundi(units * CENTS_PER_UNIT)


## Division entière arrondie au plus proche (moitié vers l'infini), déterministe.
@warning_ignore("integer_division")
static func div_round(numerator: int, denominator: int) -> int:
	assert(denominator > 0, "div_round : dénominateur strictement positif attendu")
	var half: int = denominator / 2
	if numerator >= 0:
		return (numerator + half) / denominator
	return -((-numerator + half) / denominator)


## Applique un pourcentage exprimé en centièmes de pour cent : 300 = 3,00 %.
static func mul_percent(cents: int, percent_x100: int) -> int:
	return div_round(cents * percent_x100, 10000)


## Applique un ratio num/den (ex. multiplicateur de rareté en millièmes : 12000/1000).
static func mul_ratio(cents: int, numerator: int, denominator: int) -> int:
	return div_round(cents * numerator, denominator)


@warning_ignore("integer_division")
static func format(cents: int, symbol: String = "$") -> String:
	var sign_str: String = "-" if cents < 0 else ""
	var abs_cents: int = absi(cents)
	var units: int = abs_cents / CENTS_PER_UNIT
	var frac: int = abs_cents % CENTS_PER_UNIT
	return "%s%s,%02d%s%s" % [sign_str, _group(units), frac, NBSP, symbol]


static func _group(value: int) -> String:
	var digits: String = str(value)
	var out: String = ""
	var count: int = 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = NBSP + out
	return out


## Comme format(), mais sans « ,00 » quand le montant est rond (1 500 $).
static func format_short(cents: int, symbol: String = "$") -> String:
	return format(cents, symbol).replace(",00", "")
