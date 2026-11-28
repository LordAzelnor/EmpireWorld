class_name Ruleset
extends RefCounted
## Règles de jeu chargées depuis les définitions (data/*.json), sans dépendance à l'arbre
## de scène : utilisable côté client, serveur headless et tests.

const DEFAULT_DIR: String = "res://empire/data/"

var rarities: Array = []
var families: Array = []
var levels: Dictionary = {}
var world: Dictionary = {}
var errors: PackedStringArray = PackedStringArray()


static func load_from_dir(dir: String = DEFAULT_DIR) -> Ruleset:
	var rs := Ruleset.new()
	rs.rarities = DataLoader.load_json(dir + "rarities.json").get("rarities", [])
	rs.families = DataLoader.load_json(dir + "families.json").get("families", [])
	rs.levels = DataLoader.load_json(dir + "levels.json")
	rs.world = DataLoader.load_json(dir + "world.json")
	rs.errors = DataValidator.validate(rs.rarities, rs.families, rs.levels, rs.world)
	return rs


# --- Temps -----------------------------------------------------------------

func time_scale() -> float:
	return float(world.get("time_scale", 24.0))


func tick_game_hours() -> int:
	return int(world.get("tick_game_hours", 1))


# --- Raretés (S la plus haute, H la plus basse) -----------------------------

func rarity_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for entry in rarities:
		var r: Dictionary = entry
		ids.append(str(r.get("id", "")))
	return ids


func get_rarity(id: String) -> Dictionary:
	for entry in rarities:
		var r: Dictionary = entry
		if str(r.get("id", "")) == id:
			return r
	return {}


func rarity_weights() -> PackedInt32Array:
	var weights: PackedInt32Array = PackedInt32Array()
	for entry in rarities:
		var r: Dictionary = entry
		weights.append(int(r.get("proportion_permille", 0)))
	return weights


## Tire une rareté selon les proportions cibles (même échelle pour parcelles et employés).
func roll_rarity(rng: GameRng) -> String:
	var index: int = rng.pick_weighted(rarity_weights())
	if index < 0:
		return ""
	return rarity_ids()[index]


func min_level_for_rarity(id: String) -> int:
	return int(get_rarity(id).get("min_level_to_acquire", 1))


## "purchase" (prix d'achat) ou "system_auction" (enchère système : raretés S et A).
func acquisition_mode(id: String) -> String:
	return str(get_rarity(id).get("acquisition", "purchase"))


func can_acquire_rarity(level: int, id: String) -> bool:
	return level >= min_level_for_rarity(id)


# --- Plafonds (D-29) ---------------------------------------------------------

## Nombre maximal de parcelles pour un niveau de société (plafond strict).
func max_parcels(level: int) -> int:
	var best: int = 0
	for entry in levels.get("parcel_caps", []):
		var c: Dictionary = entry
		if level >= int(c.get("min_level", 1)):
			best = int(c.get("max_parcels", 0))
	return best
