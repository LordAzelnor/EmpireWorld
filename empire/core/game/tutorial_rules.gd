class_name TutorialRules
extends RefCounted
## Aide progressive. Les étapes sont des données (`empire/data/tutorial.json`) : { id, title, text, check }.
## `check` : "manual" (bouton OK), "flag:<nom>" (le joueur a ouvert un écran), ou une condition
## sur l'état du jeu : selected_parcel, has_parcel, has_building, employees_2, assigned_2, running, sold, level2.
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
			return int(state.society.get("sales_total", 0)) > 0 or state.player_listing_count() > 0
		"level2":
			for b in state.buildings:
				if int((b as Dictionary)["level"]) >= 2:
					return true
			return false
	return false
