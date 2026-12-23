extends RefCounted
## Fraction d'XP exacte, indépendante des futurs barèmes. Deux entiers positifs
## en base 10^6 restent sérialisables en JSON même après de nombreux taux premiers
## entre eux. Le dénominateur ne croît pas pour un barème déjà rencontré.
const BASE := 1000000


static func _multiply(a: Array, k: int) -> Array:
	var result := []
	var carry := 0
	for digit in a:
		carry += int(digit) * k
		result.append(carry % BASE)
		carry /= BASE
	while carry > 0:
		result.append(carry % BASE)
		carry /= BASE
	return result


static func _combine(a: Array, b: Array, sign_: int) -> Array:
	var result := []
	var carry := 0
	for i in maxi(a.size(), b.size()):
		carry += (int(a[i]) if i < a.size() else 0) + sign_ * (int(b[i]) if i < b.size() else 0)
		result.append(posmod(carry, BASE))
		carry = -1 if carry < 0 else carry / BASE
	if carry < 0:
		return []
	if carry > 0:
		result.append(carry)
	while result.size() > 1 and result.back() == 0:
		result.pop_back()
	return result


static func _divide(a: Array, divisor: int) -> Dictionary:
	var quotient := a.duplicate()
	var rest := 0
	for i in range(a.size()-1, -1, -1):
		rest = rest * BASE + int(a[i])
		quotient[i] = rest / divisor
		rest %= divisor
	while quotient.size() > 1 and quotient.back() == 0:
		quotient.pop_back()
	return {"whole":quotient, "rest":rest}


static func credit(society: Dictionary, cents: int, amount: int, per: int) -> int:
	if cents <= 0 or amount <= 0:
		return 0
	var rem := (cents % per) * amount
	var whole := (cents / per) * amount + rem / per
	rem %= per
	if rem == 0:
		return whole
	var old: Dictionary = society.get("sale_xp_fraction", {})
	var den: Array = old.get("den", [1])
	var factor := per
	var r := int(_divide(den, per).rest)
	while r != 0:
		var next := factor % r
		factor = r
		r = next
	var step := per / factor
	var left := _multiply(old.get("num", [0]), step)
	var right := _multiply(_divide(den, factor).whole, rem)
	var num := _combine(left, right, 1)
	den = _multiply(den, step)
	# La somme de deux fractions propres est strictement inférieure à deux.
	var excess := _combine(num, den, -1)
	if not excess.is_empty():
		whole += 1
		num = excess
	if num == [0]:
		society.erase("sale_xp_fraction")
	else:
		society.sale_xp_fraction = {"num":num, "den":den}
	return whole
