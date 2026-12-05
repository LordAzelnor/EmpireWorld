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
static func amount(cents: int, trim_zeros: bool = false) -> String:
	var sign_str: String = "-" if cents < 0 else ""
	var units: int = absi(cents / CENTS_PER_UNIT)
	var frac: int = absi(cents % CENTS_PER_UNIT)
	var whole := sign_str + grouped(units)
	if trim_zeros and frac == 0:
		return whole
	return "%s,%02d" % [whole, frac]


static func grouped(value: int) -> String:
	var digits: String = str(value)
	var out: String = ""
	var count: int = 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = NBSP + out
	return out


static func format(cents: int, symbol: String = "") -> String:
	return amount(cents) + NBSP + (_unit(cents) if symbol.is_empty() else symbol)


static func format_short(cents: int, symbol: String = "") -> String:
	return amount(cents, true) + NBSP + (_unit(cents) if symbol.is_empty() else symbol)


static func _unit(cents: int) -> String:
	return "ducat" if cents > -200 and cents < 200 else "ducats"
