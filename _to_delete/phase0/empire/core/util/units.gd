class_name Units
extends RefCounted
## Quantités en milli-unités (int) : 1 kg = 1000, 1 pièce = 1000.
## Même principe que Money : aucun float pour les stocks.

const MILLI: int = 1000


static func from_units(quantity: float) -> int:
	return roundi(quantity * MILLI)


static func to_units(milli: int) -> float:
	return float(milli) / MILLI


@warning_ignore("integer_division")
static func format(milli: int, unit: String = "") -> String:
	var abs_milli: int = absi(milli)
	var whole: int = abs_milli / MILLI
	var frac: int = abs_milli % MILLI
	var sign_str: String = "-" if milli < 0 else ""
	var text: String = "%s%d" % [sign_str, whole]
	if frac != 0:
		text += ",%03d" % frac
		text = text.rstrip("0")
	if unit != "":
		text += " " + unit
	return text
