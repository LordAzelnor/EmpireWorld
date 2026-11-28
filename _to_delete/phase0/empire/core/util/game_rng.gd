class_name GameRng
extends RefCounted
## Générateur pseudo-aléatoire déterministe (variante de SplitMix64), indépendant de la
## version de Godot. Mêmes entrées -> mêmes sorties : indispensable pour les tests,
## l'enquête sur un bug et la détection de triche.
##
## Usage : GameRng.derive(world_seed, entity_id, tick, purpose)
## purpose : entier qui sépare les usages (génération de parcelle, d'employé, de pool...).

const _GOLDEN: int = -7046029254386353131 # 0x9E3779B97F4A7C15
const _M1: int = -4658895280553007687 # 0xBF58476D1CE4E5B9
const _M2: int = -7723592293110705685 # 0x94D049BB133111EB

var _state: int = 0


static func derive(world_seed: int, entity_id: int, tick: int, purpose: int) -> GameRng:
	var rng := GameRng.new()
	var s: int = _finalize(world_seed + _GOLDEN)
	s = _finalize((s ^ entity_id) + _GOLDEN)
	s = _finalize((s ^ tick) + _GOLDEN)
	s = _finalize((s ^ purpose) + _GOLDEN)
	rng._state = s
	return rng


## Décalage logique à droite (Godot décale arithmétiquement les entiers négatifs).
static func _lsr(value: int, bits: int) -> int:
	return (value >> bits) & ~(-1 << (64 - bits))


static func _finalize(z: int) -> int:
	z = (z ^ _lsr(z, 30)) * _M1
	z = (z ^ _lsr(z, 27)) * _M2
	return z ^ _lsr(z, 31)


## Entier 64 bits (signé) suivant.
func next_int() -> int:
	_state += _GOLDEN
	return _finalize(_state)


## Entier dans [low, high] inclus.
func range_int(low: int, high: int) -> int:
	assert(high >= low, "range_int : high < low")
	var span: int = high - low + 1
	var r: int = _lsr(next_int(), 1) # 63 bits, positif
	return low + (r % span)


## Flottant dans [0, 1) (usage cosmétique uniquement : jamais pour de l'argent).
func next_float() -> float:
	return float(_lsr(next_int(), 11)) / 9007199254740992.0


## Vrai avec une probabilité de `permille` / 1000.
func chance_permille(permille: int) -> bool:
	return range_int(0, 999) < permille


## Tirage pondéré : renvoie l'index choisi, ou -1 si tous les poids sont nuls.
func pick_weighted(weights: PackedInt32Array) -> int:
	var total: int = 0
	for w in weights:
		total += w
	if total <= 0:
		return -1
	var roll: int = range_int(0, total - 1)
	var acc: int = 0
	for i in weights.size():
		acc += weights[i]
		if roll < acc:
			return i
	return weights.size() - 1
