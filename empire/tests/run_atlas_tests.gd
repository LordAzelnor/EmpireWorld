extends SceneTree
var failures := PackedStringArray()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr(label)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var authority := root.get_node("Authority")
	authority.online_default = false
	var game := load("res://main.tscn").instantiate() as Node
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var engine: LocalAuthority = authority.current
	engine.save_path = ""
	engine.submit(GameCommand.make("ResetGame", {}))
	var world := engine.world()
	var p: Dictionary = engine._parcels[570]
	var ids := {}
	var continents := {}
	var region_continents := {}   # région → continents de ses parcelles (une région ne mélange pas deux continents)
	var names := DataLoader.load_json(ParcelAtlas.ROOT + "noms.json")
	var shapes := DataLoader.load_json(ParcelAtlas.ROOT + "parcelles.json")
	var ink: AtlasInk = game._map._ink
	check(ink != null and ink.chunks_to_load() == 0 and ink._geometry == null, "atlas intégral en mémoire avant le premier zoom")
	var geometry := FileAccess.open_compressed(ParcelAtlas.ROOT + "geometrie.bin", FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	geometry.seek(geometry.get_32())
	var header: Dictionary = geometry.get_var()
	for file: String in ["parcelles.json", "tuiles.json", "fills.json", "fills.bin"]:
		check(header.sources.get(file) == FileAccess.get_sha256(ParcelAtlas.ROOT + file), "géométrie précalculée à jour pour " + file)
	var biomes := BiomeMap.load_default()
	for i in world.parcels.size():
		var plot: Dictionary = world.parcels[i]
		ids[plot.id] = true
		continents[plot.continent] = true
		if not region_continents.has(plot.region):
			region_continents[plot.region] = {}
		region_continents[plot.region][plot.continent] = true
		check(plot.name != "" and names.has(str(plot.id)) and shapes.has(str(plot.id)), "données de la parcelle %d" % plot.id)
		var point := Vector2(plot.x, plot.y)
		check(plot.biome > 0 and plot.biome == biomes.biome_at(point.x, -point.y), "terrain réel %d" % plot.id)
		check(ink.cell_at(point, world.parcels, PackedInt32Array([i])) == i, "cadastre au point de sélection %d" % plot.id)
	check(ids.size() == 4200 and names.size() == 5250 and shapes.size() == 5250 and world.regions.size() == 32, "compte atlas client")
	var reserve := DataLoader.load_json(ParcelAtlas.ROOT + "retrait.json")
	for region: Dictionary in world.regions:
		var original: int = reserve[region.id].retire_first.size()
		check(absf(region.parcel_count - 0.8 * original) < 1 and region.parcel_count == region.quota, "quota régional " + str(region.id))
	check(continents.size() == 6 and continents.has_all(["Afrique", "Amérique du Nord", "Amérique du Sud", "Asie", "Europe", "Océanie"]), "les six continents de l’atlas")
	var mixed: Array = []
	for region: int in region_continents:
		if (region_continents[region] as Dictionary).size() != 1:
			mixed.append(world.regions[region].id)
	check(mixed.is_empty(), "chaque région ne contient que des parcelles de son continent " + str(mixed))
	# Terres auparavant peu couvertes, dans le repère du planisphère (latitude inversée).
	var map: WorldMapView = game._map
	for sample: Array in [[Vector2(-42, -74), "Amérique du Nord"], [Vector2(47, 19), "Afrique"],
			[Vector2(-174, -66), "Asie"], [Vector2(-8, -53), "Europe"],
			[Vector2(-68, 54), "Amérique du Sud"], [Vector2(-155.5, -19.5), "Océanie"]]:
		var parcel := map._atlas_plot_at(sample[0])
		check(parcel.get("continent") == sample[1], "continent du cadastre à %s" % sample[0])
		check(map._region_at_focus(Vector2(-1000, -1000), sample[0]) == int(parcel.get("region", -2)),
				"zoom vers la région cadastrale à %s" % sample[0])
	check(p.continent == "Amérique du Sud" and p.family == "agriculture", "classement géographique de Fonte Boa")
	check(p.id == 570 and p.name == "Fonte Boa · Forêt du nord-ouest" and world.regions[p.region].id == "amazonie", "jointure Fonte Boa")
	var rs: Ruleset = root.get_node("DataRegistry").ruleset
	var index := SearchRules.build_parcel_index(rs, world)
	var retired_id := int(world.retired[0])
	var absent: Array = SearchRules.run(rs, engine.state, index, [], str(retired_id)).groups.parcels.items
	check(absent.is_empty() and not engine._parcels.has(retired_id), "terrain retiré absent du jeu")
	var former := ParcelAtlas.historical_plot(retired_id)
	var focus := Vector2(former.x, former.y)
	check(map._region_at_focus(Vector2(-1000, -1000), focus) == former.region, "navigation depuis un terrain retiré")
	for query in ["570", "fonte boa", "Amazonie", "1", str(world.parcels.back().id)]:
		var results: Array = SearchRules.run(rs, engine.state, index, [], query).groups.parcels.items
		check(not results.is_empty(), "recherche " + query)
		if query.is_valid_int():
			check(results.size() == 1 and int(results[0].id) == int(query), "numéro exact " + query)
	engine.submit(GameCommand.make("FoundSociety", {"name":"Recette", "family":"agriculture"}))
	check(engine.submit(GameCommand.make("AcquireParcel", {"parcel_id":retired_id})).reason_code == "unknown_parcel", "terrain retiré indisponible à l’achat")
	var info: Dictionary = game._parcel_view_info(engine.state, 570)
	var view := ParcelScene.new()
	root.add_child(view)
	view.configure(info, 0, "field_wheat")
	check(not view._built and view._model != null and not engine.state.owners.has(570), "aperçu sans achat")
	check(engine.submit(GameCommand.make("AcquireParcel", {"parcel_id":570,"price_cents":rs.purchase_price(engine._parcels[570],0)})).accepted, "achat 570")
	check(engine.submit(GameCommand.make("BuildBuilding", {"parcel_id":570, "building_id":"field_wheat"})).accepted, "construction 570")
	info = game._parcel_view_info(engine.state, 570)
	view.configure(info, 0)
	check(not view.is_processing() and view._workers == 0, "arrêt sans employé")
	var building: Dictionary = engine.state.building_on(570)
	check(engine.submit(GameCommand.make("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":building.id})).accepted, "affectation")
	check(engine.submit(GameCommand.make("StartProduction", {"parcel_id":570,"line":0,"recipe":0,"count":200})).accepted, "commande de blé")
	var stages := {}
	for tick in 80:
		info = game._parcel_view_info(engine.state, 570)
		view.configure(info, 0)
		if not view._active:
			if engine.state.stock("wheat") >= 200:
				break
		else:
			check(view._workers == 1 and not view._smoke.is_finite(), "activité agricole")
			stages[int(view._frame.position.x / 384)] = true
		engine.advance(1)
	check(stages.size() == 4 and engine.state.stock("wheat") >= 200, "quatre stades de la commande livrée en stock")
	var before := ParcelScene.level_frame(1)
	# Préconditions de progression d'une société établie, puis vraie commande et durée de chantier.
	engine.state.society.level = 10
	engine.state.society.cash = 900000000
	check(engine.submit(GameCommand.make("UpgradeBuilding", {"parcel_id":570, "building_id":building.id, "target":2})).accepted, "amélioration")
	engine.advance(rs.upgrade_hours(2))
	view.configure(game._parcel_view_info(engine.state, 570), 0)
	check(int(building.level) == 2 and view._frame != before, "nouvelle silhouette après travaux")
	# Mêmes données de présentation que le serveur ; changer de ligne ne touche pas à la file.
	info.building.type = "brickworks"
	info.building.upgrading = false
	info.building.lines = [{"staff": [{"suspended":false}], "running":true, "queue":[]}, {"staff":[], "running":false, "queue":[]}]
	view.configure(info, 0)
	check(view.is_processing() and view._smoke.is_finite(), "cheminée active")
	view.hide()
	check(not view.is_processing(), "effets hors écran")
	view.show()
	view._set_motion(true)
	check(not view.is_processing(), "mouvement réduit")
	view._set_motion(false)
	view.configure(info, 1)
	check(not view.is_processing() and view._workers == 0, "ligne affichée à l'arrêt")
	for level in range(1,11):
		info.building.level = level
		info.hq_pads = [{"kind":"management","level":level},{"kind":"warehouse","level":level},{"kind":"logistics","level":level}]
		view.configure(info, 0)
		check(view._model != null and view._frame == ParcelScene.level_frame(level), "silhouette industrielle %d" % level)
		for pad: Dictionary in view._pads:
			check(pad.tex != null and pad.frame == ParcelScene.level_frame(level), "bâtiment d'entreprise niveau %d" % level)
	print("ATLAS 4200 · 32 régions · 570 · stades ", stages.keys(), " · ", failures.size(), " échec(s)")
	quit(0 if failures.is_empty() else 1)
