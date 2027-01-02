extends SceneTree
## Devis sur l’état reçu par le vrai client de recette. Aucun accès SQL.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var body: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var rs := Ruleset.load_from_dir()
	WorldContent.apply(rs, body.state.get("published", []), true)
	var st := GameState.from_dict(body.state)
	var result := {}
	for order: Array in body.orders:
		var side := str(order[0])
		var quantity := int(order[1])
		result[side+str(quantity)] = TradeRules.energy_quote(rs, st, int(body.seed), side == "buy", quantity)
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	output.store_string(JSON.stringify(result))
	output.close()
	quit()
