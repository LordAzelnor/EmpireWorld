extends SceneTree
## EW-016. -- --capture enregistre la fiche de la carte au niveau 2.

var failures := PackedStringArray()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr("ÉCHEC · ", message)


func submit(a: LocalAuthority, kind: String, data: Dictionary) -> void:
	var result := a.submit(GameCommand.make(kind, data))
	check(result.accepted, kind + " · " + result.reason_code)


func _initialize() -> void:
	run.call_deferred()


func sector_performance(a: LocalAuthority, mixed: Dictionary) -> void:
	var rs := a._rs
	var neutral := {"id": 91, "parcel_id": 1629, "type":"supermarket", "enterprise_id":1, "level":1}
	var sale := {"product":"fruit", "unit_cents":80}
	var ordinary := a.sale_rate_milli(neutral, sale)
	var shop := neutral.duplicate()
	shop.effects = rs.site_effects({"rarity":"F", "family":"commerce"}, "commerce")
	check(ordinary > 0 and a.sale_rate_milli(shop, sale) == ordinary * 1100 / 1000, "débit des ventes +10 %")
	shop.effects = rs.site_effects(a._parcels[1629], "commerce")
	check(a.sale_rate_milli(shop, sale) == ordinary, "débit habituel hors spécialité")
	for kind: String in ["bakery", "workshop"]:
		var def := rs.building(kind)
		var site := {"rarity":"F", "family":def.family}
		var b := {"type":kind, "effects":rs.site_effects(site, def.family)}
		var recipe := ProductionRules.recipe_at(rs, b, 0)
		var units := ProductionRules.batch_units(def.recipe) * 100
		var base := ProductionRules.inputs_for(def.recipe, units)
		var needs := ProductionRules.inputs_for(recipe, units)
		for i in needs.size():
			check(needs[i].qty * 100 == base[i].qty * 90, "économie de matières · " + kind)
	for fam: String in ["agriculture", "services_tech"]:
		check(ProductionRules.site_multiplier(rs, {"effects":rs.site_effects({"rarity":"G","family":fam}, fam)}) == 1050, "cadence +5 % · " + fam)
	var bonus := rs.site_effects(mixed, "agriculture")
	check(ProductionRules.site_multiplier(rs, {"effects":bonus}) == 1000 + int(rs.atelier.grade_rate_permille[mixed.rarity]), "cadence de la spécialité secondaire")


func quarry(rs: Ruleset, world: Dictionary, plot: Dictionary, expected: int) -> void:
	var a := LocalAuthority.new()
	a.setup(rs, 2026, "", world)
	submit(a, "FoundSociety", {"name":"Recette", "family":"agriculture"})
	a.state.society.level = 32
	a.state.owners[int(plot.id)] = 1
	submit(a, "BuildBuilding", {"parcel_id":plot.id, "building_id":"quarry"})
	var b := a.state.building_on(plot.id)
	b.level = 3
	a.state.energy_pool = EnergyRules.total_cap_milli(rs, a.state)
	var employee := a.state.employee(LocalAuthority.STARTER_ID)
	employee.skills.extraction = 100
	submit(a, "AssignEmployee", {"employee_id":employee.id, "building_id":b.id})
	var raw := rs.recipe_at(rs.building("quarry"), 1)
	var recipe := ProductionRules.recipe_at(rs, b, 1)
	var work := int(raw.cycle_hours) * 1000000 * 100 / ProductionRules.batch_units(raw)
	var quantity := work / ProductionRules.unit_work(recipe)
	check(quantity == expected, "%s · 100 unités de référence donnent %d" % [plot.rarity, quantity])
	# Vérifier aussi les unités réellement livrées en entrepôt et une reprise en cours d'ordre.
	submit(a, "StartProduction", {"parcel_id":plot.id, "recipe":1, "line":0, "count":quantity})
	a.advance(3)
	var save := "user://ew016_%s_%d.json" % [plot.rarity, Time.get_ticks_usec()]
	a.save_path = save
	b.effects = {}  # état ancien conservé avant le nouveau barème
	a.touch(1.0e9)
	var reloaded := LocalAuthority.new()
	reloaded.start(rs, 2026, save)
	var restored := reloaded.state.building_on(plot.id)
	check(restored.effects == rs.site_effects(plot, "extraction"), "ancien bâtiment recalculé")
	reloaded.restore_activity_sites()
	check(ProductionRules.recipe_at(rs, restored, 1) == recipe, "rechargements idempotents")
	check(ProductionRules.site_multiplier(rs, restored) == (1050 if plot.rarity == "S" else 1000), "cadence complémentaire")
	var resumed := LocalAuthority.new()
	resumed.setup(rs, 2026, "", world)
	resumed.state = GameState.from_dict(reloaded.snapshot().duplicate(true))
	reloaded.advance(24)
	for hour in 24:
		resumed.advance(1)
	check(reloaded.state.stock("iron_ore") == expected and resumed.state.stock("iron_ore") == expected,
		"stock après rattrapage et heure par heure · %d" % expected)
	print("Carrière %s · %d unités sur la base de 100 · %d en stock" % [plot.rarity, quantity, reloaded.state.stock("iron_ore")])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(save))


func run() -> void:
	root.get_node("Authority").online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var a: LocalAuthority = root.get_node("Authority").current
	a.save_path = ""
	submit(a, "ResetGame", {})
	submit(a, "FoundSociety", {"name":"Atlas", "family":"agriculture"})
	var plot: Dictionary = a._parcels[1629]
	var rs := a._rs
	# Une première propriété permet de créer l'entreprise d'extraction au niveau 5.
	submit(a, "AcquireParcel", {"parcel_id":46, "price_cents":rs.purchase_price(a._parcels[46], 0)})
	for level in [2, 5]:
		a.state.society.level = level
		game._refresh_all()
		game._map.focus_parcel_by_id(1629)
		game._on_parcel_selected(plot)
		var info: Dictionary = game._parcel_view_info(a.state, 1629)
		var caption := "Carrière · dès le niveau 5" if level == 2 else "Carrière · accessible"
		check(info.recommendation == caption, "recommandation au niveau %d" % level)
		check(info.bonuses == PackedStringArray(["Rang H · Extraction · Rendement +2 %"]), "effet avant achat")
		check(info.adapted.all(func(d: Dictionary) -> bool: return d.family == "Extraction"), "seule la spécialité est mise en avant")
		check(info.others.any(func(d: Dictionary) -> bool: return d.id == "field_wheat"), "champ autorisé dans les autres activités")
		var card: Control = game._hud._card
		for frame in 4:
			await process_frame
		if UiTheme.compact_mode() and UiTheme.window_size().aspect() > 1:
			for button: Button in card.find_children("*", "Button", true, false):
				if button.text.begins_with("Détails du terrain"):
					button.pressed.emit()
					break
			await process_frame
		var scroll: ScrollContainer = game._hud._terrain_scroll
		check(card.find_children("*", "Label", true, false).any(func(l: Label) -> bool:
			return l.text == caption and l.is_visible_in_tree() and (UiTheme.compact_mode() or scroll.get_global_rect().encloses(l.get_global_rect()))), "recommandation accessible dans la fiche")
		if level == 2 and "--capture" in OS.get_cmdline_user_args():
			await create_timer(0.5).timeout
			await RenderingServer.frame_post_draw
			var dir := ProjectSettings.globalize_path("res://captures/ew-016")
			DirAccess.make_dir_recursive_absolute(dir)
			check(root.get_texture().get_image().save_png(dir + "/tombouctou-%dx%d.png" % [root.size.x,root.size.y]) == OK, "capture Godot")
		game._open_land_project(1629)
		var choice := game._info_panel.find_child("ProjectBuilding", true, false) as OptionButton
		check(choice.get_item_metadata(choice.selected) == "quarry" and choice.item_count == info.adapted.size(), "devis spécialisé")
		game._close_info()
	var terms := {"parcel_id":1629, "price_cents":rs.purchase_price(plot, a.state.owned_count())}
	submit(a, "AcquireParcel", terms)
	submit(a, "CedeParcel", {"parcel_id":1629, "price_cents":rs.parcel_price_cents("H")})
	submit(a, "AcquireParcel", terms)
	game._open_parcel_view(1629)
	var view: ParcelView = game._parcel_view
	view.set_section("build")
	check(not view._show_other_activities, "autres activités repliées sur le terrain acheté")
	var other := view._right.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Autres activités autorisées")
	check(other.size() == 1, "accès aux autres constructions")
	if not other.is_empty():
		other[0].pressed.emit()
	check(view._show_other_activities, "ouverture des autres constructions")
	a.state.society.level = 2
	check(a.submit(GameCommand.make("BuildBuilding", {"parcel_id":1629, "building_id":"quarry"})).reason_code == "family_locked", "carrière refusée au niveau 2")
	a.state.society.level = 5
	submit(a, "BuildBuilding", {"parcel_id":1629, "building_id":"quarry"})
	var owned: Dictionary = game._parcel_view_info(a.state, 1629)
	check(owned.sites[0].bonus_text == "Rang H · Extraction · Rendement +2 %", "bonus identique après cession, rachat et construction")
	var mixed := {}
	var rare := {}
	for p: Dictionary in a.world().parcels:
		if p.rarity == "S" and p.family == "extraction":
			rare = p
		if p.family2 != "" and p.family != "agriculture" and p.family2 == "agriculture":
			mixed = p
	var catalogue := rs.parcel_catalogue(mixed, 1)
	check(catalogue.adapted.front().family == mixed.family and catalogue.adapted.back().family == mixed.family2, "ordre des deux spécialités")
	check(catalogue.recommended.family == "agriculture" and rs.building_required_level(catalogue.recommended) == 1, "recommandation secondaire accessible")
	check(not rs.site_effects(mixed, mixed.family2).is_empty(), "bonus sur la spécialité secondaire")
	check(rs.site_effects(plot, "agriculture").is_empty(), "champ hors spécialité sans avantage")
	sector_performance(a, mixed)
	for family: String in rs.family_ids():
		var site := {"family":family, "family2":"", "rarity":"H"}
		var effects := rs.site_effects(site, family)
		check(effects.size() == 1 and int(effects.get(rs.atelier.effect_by_sector[family], 0)) == 20, "type de bonus · " + family)
	quarry(rs, a.world(), plot, 102)
	quarry(rs, a.world(), rare, 120)
	print("EW-016 · ", failures.size(), " échec(s)")
	quit(0 if failures.is_empty() else 1)
