extends SceneTree
## EW-072 · droits, sélections et restauration, sur profil jetable.
const Codec := preload("res://empire/server/holding_codec.gd")
const Exchange := preload("res://empire/server/parcel_exchange.gd")
var rs := Ruleset.load_from_dir()
var engine := LocalAuthority.new()
var checks := 0
var errors := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("ÉCHEC · ", label)


func choose(pid: int, id: String) -> GameCommand:
	return GameCommand.make("ChooseSkin", engine.state.skin_request(pid, id))


func _initialize() -> void:
	var world := ParcelAtlas.world(2026)
	var path := "user://skins-" + GameCommand.new_id() + ".json"
	engine.setup(rs, 2026, path, world)
	engine.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	var st := engine.state
	st.empire_tokens = 500
	var ids := []
	for climate in ["temperate", "desert", "ice", "rainforest"]:
		for parcel: Dictionary in engine._parcels.values():
			if str(parcel.get("biome_key", "")) == climate:
				ids.append(int(parcel.id))
				break
	check(ids.size() == 4, "quatre climats")
	if ids.size() != 4:
		quit(1)
		return
	for pid: int in ids.slice(0, 3):
		engine._grant_plot(pid, {"enterprise_id":st.company_id()}, 0)
	var offer: Dictionary = rs.premium_offers.filter(func(o: Dictionary) -> bool: return o.id == "skin_hiver")[0]
	var buy := GameCommand.make("BuyPremiumOffer", {"offer_id":offer.id,"price":offer.price,"weights":{},
		"rewards":offer.rewards,"after_tokens":300,"after_cash":st.cash()})
	check(engine.submit(buy).accepted and st.empire_tokens == 300, "S01 · achat unique")
	check(engine.submit(GameCommand.make(buy.type,buy.payload)).reason_code == "skin_owned" and st.empire_tokens == 300, "S03 · achat concurrent")
	check(st.public_plots().values().all(func(p): return not p.has("skin")), "achat sans pose")
	var before := st.to_dict()
	var first := choose(ids[1], "hiver")
	check(engine.submit(first).accepted and st.parcel_skin(ids[1]) == "hiver", "S01 · une parcelle")
	check(st.parcel_skin(ids[0]) == "" and st.parcel_skin(ids[2]) == "", "indépendance")
	check(before.society == st.society and before.buildings == st.buildings and before.cash_entries == st.cash_entries, "aucun effet économique")
	var scope := choose(-1, "hiver")
	engine._grant_plot(ids[3], {"enterprise_id":st.company_id()}, 0)
	before = st.to_dict()
	check(engine.submit(scope).reason_code == "skin_scope_changed" and st.to_dict() == before, "S02 · cible collective modifiée")
	check(engine.submit(choose(-1,"hiver")).accepted and st.public_plots().values().all(func(p): return p.skin == "hiver"), "application groupée")
	check(engine.submit(choose(ids[1],"")).accepted and not st.public_plots()[ids[1]].has("skin"), "retour individuel à Original")
	var reopened := LocalAuthority.new()
	reopened.setup(rs, 2026, path, world)
	engine = reopened
	st = engine.state
	check(st.parcel_skin(ids[1]) == "" and st.parcel_skin(ids[0]) == "hiver", "S02 · rechargement du fichier")
	check(engine.submit(first).replayed and st.parcel_skin(ids[1]) == "", "un ancien reçu ne change plus le terrain")
	check(Codec.from_rows(Codec.to_rows(9001, st)).public_plots() == st.public_plots(), "aller-retour lignes de l’hôte")
	before = st.to_dict()
	for bad: String in ["aucun", "cerisiers"]:
		check(engine.submit(choose(ids[0],bad)).reason_code == "skin_missing", "S03 · " + bad)
	check(engine.submit(GameCommand.make("ChooseSkin", {"skin":"hiver","parcel_id":999999})).reason_code == "not_owner", "parcelle étrangère")
	check(engine.submit(GameCommand.make("ChooseSkin", {"skin":"hiver"})).reason_code == "skin_scope_changed", "jamais de pose globale implicite")
	check(st.to_dict() == before, "aucune écriture refusée")
	var invalid := choose(ids[0],"")
	engine.save_path = "user://inexistant-" + GameCommand.new_id() + "/test.json"
	check(engine.submit(invalid).reason_code == "save_failed" and st.to_dict() == before, "sauvegarde en échec")
	engine.save_path = ""
	check(engine.submit(invalid).accepted, "nouvel essai autorisé")
	var transferred := LocalAuthority.new()
	transferred.setup(rs, 2026, "", world)
	transferred.submit(GameCommand.make("FoundSociety", {"name":"Second", "family":"agriculture"}))
	transferred.state.owned_skins = ["cerisiers"]
	var stale := choose(ids[2],"")
	check(engine.submit(GameCommand.make("BuildBuilding", {"parcel_id":ids[2],"slot":0,"building_id":EnergyRules.PLANT})).accepted, "S03 · centrale sur terrain habillé")
	engine.advance(4)
	check(st.solar_pool > 0 and st.parcel_skin(ids[2]) == "hiver", "S03 · réserve solaire et apparence avant la vente")
	var sale := {"pid":ids[2],"id":"test","lot":Exchange.Rules.lot(st,ids[2])}
	Exchange.transfer(rs, st, transferred, sale)
	check(transferred.state.solar_pool == 0 and transferred.state.energy_pool == 0 and EnergyRules.total_cap_milli(rs,transferred.state) == 100000, "S03 · centrale transférée sans les réserves du vendeur")
	check(transferred.state.parcel_skin(ids[2]) == "" and transferred.state.owned_skins == ["cerisiers"] and st.owned_skins == ["hiver"], "S03 · cession sans équipement ni transfert de droit")
	engine._grant_plot(ids[2], {"enterprise_id":st.company_id()}, 0)
	check(st.parcel_skin(ids[2]) == "" and engine.submit(stale).reason_code == "skin_scope_changed", "nouveau titre, ancien devis refusé")
	_migration(st.to_dict(), ids)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("EW-072 S01–S04 · %d vérifications · %d échec(s)" % [checks, errors])
	quit(1 if errors else 0)


func _migration(data: Dictionary, ids: Array) -> void:
	data.erase("appearance_schema")
	data.society.parcel_skin = "hiver"
	data.owned_skins = ["cerisiers", "hiver"]
	for plot: Dictionary in data.parcel_development.values():
		plot.erase("skin")
	data.parcel_development[str(ids[1])].skin = ""
	data.parcel_development[str(ids[2])].skin = "cerisiers"
	var restored := GameState.from_dict(data)
	check(not restored.society.has("parcel_skin") and restored.parcel_skin(ids[0]) == "hiver", "S04 · choix global matérialisé")
	check(restored.parcel_skin(ids[1]) == "" and restored.parcel_skin(ids[2]) == "cerisiers", "S04 · Original et choix individuel conservés")
	check(restored.to_dict() == GameState.from_dict(restored.to_dict()).to_dict(), "deux chargements identiques")
	var partial := data.duplicate(true)
	partial.erase("owned_skins")
	var waiting := GameState.from_dict(partial)
	check(waiting.skin_rights_pending and waiting.parcel_skin(ids[0]) == "", "droits absents, aucune attribution")
	var resumed := GameState.from_dict(waiting.to_dict()).to_dict()
	resumed.owned_skins = data.owned_skins
	check(GameState.from_dict(resumed).public_plots() == restored.public_plots(), "reprise après rétablissement des droits")
	data.owned_skins = ["cerisiers"]
	check(GameState.from_dict(data).parcel_skin(ids[0]) == "", "ancien choix non détenu")
	data.appearance_schema = 2
	check(not GameState.from_dict(data).migration_error.is_empty(), "version future refusée")
