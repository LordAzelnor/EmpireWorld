extends SceneTree
## Le mode solo n'a pas bougé : une sauvegarde historique reprise par l'autorité locale se recharge à l'identique, le parcours local continue
## (annonce, annulation avec retour au bon entrepôt), et rien du monde partagé (world_owners, foreign_listings) n'entre dans la sauvegarde.
##   godot --headless --path . --script res://empire/tests/run_solo_reload_tests.gd

const SAVE: String = "user://solo_reload_test.json"

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func check(c: bool, m: String) -> void:
	_checks += 1
	if not c:
		_failures.append(m)


func _norm(st: GameState) -> Dictionary:
	var d: Dictionary = GameState.from_dict(st.to_dict()).to_dict()
	var ls: Array = d["listings"]
	ls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	return JSON.parse_string(JSON.stringify(d))   # comme le fichier : les entiers y deviennent des flottants des deux côtés


func _initialize() -> void:
	var rs: Ruleset = Ruleset.load_from_dir()
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var world: Dictionary = ParcelAtlas.world(2026)
	var a := LocalAuthority.new()
	a.setup(rs, 2026, SAVE, world)
	check(a.submit(GameCommand.make("FoundSociety", {"name": "Solo SA", "family": "agriculture"})).accepted, "solo : fondation")
	var pid: int = -1
	for p in world["parcels"]:
		var d: Dictionary = p
		if str(d["family"]) == "agriculture" and str(d["family2"]) == "" and ["E", "F", "G", "H"].has(str(d["rarity"])):
			pid = int(d["id"])
			break
	check(a.submit(GameCommand.make("AcquireParcel", {"parcel_id": pid,"price_cents":rs.purchase_price(a._parcels[pid],0)})).accepted, "solo : parcelle")
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id": pid, "building_id": "field_wheat"})).accepted, "solo : champ de blé")
	var bid: int = int(a.state.building_on(pid)["id"])
	check(a.submit(GameCommand.make("AssignEmployee", {"employee_id": LocalAuthority.STARTER_ID, "building_id": bid})).accepted, "solo : employé affecté")
	check(a.submit(GameCommand.make("StartProduction", {"parcel_id": pid, "line": 0, "recipe": 0, "count": 100})).accepted, "solo : production lancée à la main")
	a.advance(40)
	var wheat: int = a.state.stock("wheat")
	check(wheat >= 10, "solo : le champ a produit (%d blés)" % wheat)
	check(a.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 10, "unit_cents": 150})).accepted, "solo : annonce publiée")
	a.advance(2)
	a.touch(1.0e9)   # comme le jeu à chaque tick d'horloge : écrit la sauvegarde
	var before: Dictionary = _norm(a.state)

	# --- Rechargement de la sauvegarde ---------------------------------------------------------
	var txt: String = FileAccess.get_file_as_string(SAVE)
	var parsed: Dictionary = JSON.parse_string(txt)
	check(int(parsed["version"]) == LocalAuthority.SAVE_VERSION and LocalAuthority.SAVE_VERSION == 5, "sauvegarde au format v5")
	check(not txt.contains("world_owners") and not txt.contains("foreign_listings"), "aucune donnée du monde partagé dans la sauvegarde solo")
	# Copie du format historique : seul le registre géographique était implicite dans la graine.
	parsed.version = 3
	parsed.erase("retired")
	var writer := FileAccess.open(SAVE, FileAccess.WRITE)
	writer.store_string(JSON.stringify(parsed))
	writer.close()
	var b := LocalAuthority.new()
	b.setup(rs, 2026, SAVE, world)
	check(b.load_error == "" and int(JSON.parse_string(FileAccess.get_file_as_string(SAVE)).version) == 5, "migration v3 vers v5 persistée")
	var again := LocalAuthority.new()
	again.start(rs, 2026, SAVE)
	check(_norm(again.state) == _norm(b.state), "second démarrage idempotent")
	var after: Dictionary = _norm(b.state)
	check(JSON.stringify(after) == JSON.stringify(before), "la sauvegarde rechargée est identique à l'état d'avant")
	check(b.state.world_owners.is_empty() and b.state.foreign_listings.is_empty(), "solo : aucun propriétaire ni annonce « d'un autre joueur »")
	check(b.state.owners.has(pid) and b.state.has_society(), "société et parcelle retrouvées")

	# --- Le parcours local continue ----------------------------------------------------------------
	b.advance(5)
	var mine: Array = b.state.listings.filter(func(l: Dictionary) -> bool: return str(l["seller"]) == "player")
	check(mine.size() == 1, "l'annonce du joueur est toujours là")
	var left: int = int((mine[0] as Dictionary)["qty"])
	var stock_before: int = b.state.stock("wheat")
	var r: CommandResult = b.submit(GameCommand.make("CancelListing", {"listing_id": int((mine[0] as Dictionary)["id"])}))
	check(r.accepted, "annulation de l'annonce")
	check(b.state.stock("wheat") == stock_before + left, "le reliquat revient dans l'entrepôt d'origine (%d + %d)" % [stock_before, left])
	check(b.submit(GameCommand.make("ListProduct", {"product": "wheat", "qty": 5, "unit_cents": 140})).accepted, "nouvelle annonce après rechargement")
	var tick_before: int = b.state.tick
	b.advance(3)
	check(b.state.tick == tick_before + 3, "le temps avance en local")

	var retired_owner := int(world.retired[0])
	var retired_bid := int(world.retired[1])
	parsed.version = 5
	parsed.state.owners[str(retired_owner)] = parsed.state.owners[str(pid)]
	parsed.state.society.land_bids = {str(retired_bid): {"total":1500000, "end_ms":4102444800000}}
	writer = FileAccess.open(SAVE, FileAccess.WRITE)
	writer.store_string(JSON.stringify(parsed))
	writer.close()
	var preserved := LocalAuthority.new()
	preserved.start(rs, 2026, SAVE)
	var saved_plan: Array = preserved.world().retired
	check(preserved.load_error.is_empty() and preserved._parcels.size() == 4200, "quota du monde migré")
	for protected_id: int in [retired_owner, retired_bid]:
		check(preserved._parcels.get(protected_id) == ParcelAtlas.historical_plot(protected_id), "emplacement et nom conservés %d" % protected_id)
	check(preserved.state.owners.has(retired_owner) and preserved.state.society.land_bids[str(retired_bid)].total == 1500000, "propriété et mise conservées")
	for region: Dictionary in preserved.world().regions:
		check(region.parcel_count == region.quota, "retrait de remplacement dans la même région")
	preserved.state.owners.erase(retired_owner)
	preserved.state.society.land_bids.clear()
	preserved.touch(1.0e9)
	var reopened := LocalAuthority.new()
	reopened.start(rs, 2026, SAVE)
	check(reopened.world().retired == saved_plan, "le cadastre reste stable après une cession")
	parsed.version = 3
	parsed.world_seed = 2027
	writer = FileAccess.open(SAVE, FileAccess.WRITE)
	writer.store_string(JSON.stringify(parsed))
	writer.close()
	var incompatible := FileAccess.get_file_as_string(SAVE)
	var refused := LocalAuthority.new()
	refused.start(rs, 2027, SAVE)
	refused.touch(1.0e9)
	check(refused.load_error.contains("Collision") and incompatible == FileAccess.get_file_as_string(SAVE), "collision signalée sans écraser la sauvegarde")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("--------------------------------")
	if _failures.is_empty():
		print("OK : %d vérifications (solo, migration v3 → v5)" % _checks)
		quit(0)
	else:
		for f in _failures:
			printerr("ECHEC : " + f)
		printerr("%d échec(s) sur %d vérifications" % [_failures.size(), _checks])
		quit(1)
