class_name TutorialRules
extends RefCounted
## Aide progressive. Les étapes sont des données (`empire/data/tutorial.json`) : { id, title, text, check }.
## `check` : "manual" (bouton OK), "flag:<nom>" (le joueur a ouvert un écran), ou une condition
## sur l'état du jeu : selected_parcel, has_parcel, has_building, employees_2, assigned_2, running, sold, level2.
## Champs facultatifs : `targets` (noms des éléments à entourer, du plus précis au plus général), `lock` (écran verrouillé
## sauf la cible), `wait` / `wait_text` (condition d'attente : tant qu'elle est vraie, on explique au lieu de guider).
## Pour ajouter une étape, ajouter une ligne au JSON (et une condition ici si elle est nouvelle).

const PATH: String = "res://empire/data/tutorial.json"


static func steps() -> Array:
	return DataLoader.load_json(PATH).get("steps", [])


static func is_done(check: String, state: GameState, flags: Dictionary, selected_parcel: int) -> bool:
	if check.begins_with("flag:"):
		return bool(flags.get(check.substr(5), false))
	match check:
		"selected_parcel":
			return selected_parcel >= 0
		"has_parcel":
			return state.owned_count() > 0
		"has_building":
			return not state.buildings.is_empty()
		"employees_2":
			return state.employees.size() >= 2
		"assigned_2":
			var n: int = 0
			for e in state.employees:
				if int((e as Dictionary)["assigned"]) != 0:
					n += 1
			return n >= 2
		"running":
			for b in state.buildings:
				if bool((b as Dictionary)["running"]):
					return true
			return false
		"sold":
			if state.society.get("product_published", false):
				return true
			for listing: Dictionary in state.listings:
				if listing.get("kind") == "product" and listing.get("seller") == "player":
					return true
			return false
		"level2":
			for b in state.buildings:
				if int((b as Dictionary)["level"]) >= 2:
					return true
			return false
	return false


## Conditions d'attente : l'étape n'est pas guidable pour le moment (ex. rien à vendre tant qu'aucun cycle n'a livré).
static func is_waiting(cond: String, state: GameState) -> bool:
	match cond:
		"no_stock":
			var t: Dictionary = StockRules.totals(state)
			for k in t:
				if int(t[k]) > 0:
					return false
			return true
		"upgrading":
			for b in state.buildings:
				if int((b as Dictionary).get("upgrade_left", 0)) > 0:
					return true
			return false
	return false
