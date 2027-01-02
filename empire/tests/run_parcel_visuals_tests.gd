extends "res://empire/tests/gameplay_ui_test.gd"
## Recette graphique locale. --demo et --reference lisent des fichiers externes facultatifs.
const Art = preload("res://empire/ui/parcel_visuals.gd")
const Social = preload("res://empire/ui/social_parcels.gd")
var scene: ParcelScene
var rs: Ruleset
var plot: Dictionary
var actions := []


func _initialize() -> void:
	run.call_deferred()


func _arg(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func catalogue() -> void:
	Art.prepare()
	var ids := {}
	for item: Dictionary in DataLoader.load_json("res://empire/data/buildings.json").buildings + DataLoader.load_json("res://empire/data/hq.json").kinds:
		ids[item.id] = true
		check(Art._levels.has(item.id), "type " + item.id)
		for level in range(1,2 if item.id == "solar_plant" else 11):
			var record: Dictionary = Art._levels[item.id][level]
			check(ResourceLoader.exists(Art.ROOT + record.texture), "import " + record.texture)
			for key: String in Art.order:
				var entry: Dictionary = record.by_size[Art.slots[key].size]
				var extent := Vector2(entry.width,entry.height)
				var rect := Rect2(Art.center(key)+Vector2(-extent.x/2,entry.anchor_dy-extent.y),extent)
				check(Art.BOARD.encloses(rect) and absf(extent.aspect()-float(record.pixel_width)/record.pixel_height)<0.001, "géométrie " + record.texture)
	check(ids.size()==70 and ids.size()==Art._levels.size(), "catalogue complet")
	var count := 0
	for climate: Dictionary in DataLoader.load_json("res://empire/data/biomes.json").biomes:
		if int(climate.id)==0:
			continue
		var art := Art.terrain(climate.key)
		check(art.soil.get_size()==Art.BOARD.size and art.roads.get_size()==Art.BOARD.size, "sol et chemins " + climate.key)
		count += 1
	check(count==11, "climats terrestres")


## EW-072 : un seul sol et un seul décor dans tous les climats.
func check_skins(view: Vector2) -> void:
	var town := display(5)
	configure(town, false)
	var ground := scene._ground
	var spots := scene._layers.map(func(layer: Dictionary) -> Rect2: return layer.rect)
	for skin: Dictionary in rs.skins.skins:
		var worn := town.merged({"skin": skin.id})
		for read_only: bool in [false, true]:
			configure(worn, read_only)
			check(scene._soil.texture.resource_path.ends_with("/%s/sol.webp" % skin.id) and scene._roads == null and scene._park != null, "sol et décors · " + skin.id)
			check(scene._soil.texture.get_size() == Art.BOARD.size and scene._soil.material == null, "calque entier · " + skin.id)
			check(scene._sky.visible and not scene._paper.visible, "ciel à la place du fond · " + skin.id)
			check(Rect2(scene._sky.position, scene._sky.size).grow(0.5).encloses(Rect2(Vector2.ZERO, scene.size)), "ciel sur toute la vue · " + skin.id)
			check(scene._skin.tint == Color(skin.tint[0], skin.tint[1], skin.tint[2]), "teinte · " + skin.id)
			check(scene._layers.map(func(layer: Dictionary) -> Rect2: return layer.rect) == spots, "bâtiments à leur place · " + skin.id)
			await snap("skin-%s%s" % [skin.id, "-visite" if read_only else ""])
	scene.place(Rect2(view * 0.1, Art.BOARD.size * (view.y * 0.6 / Art.BOARD.size.y)))
	check(Rect2(scene._sky.position, scene._sky.size).grow(0.5).encloses(Rect2(Vector2.ZERO, scene.size)), "ciel quand la vue place le plateau")
	scene.place(Rect2())
	for biome: String in ["ice", "desert", "rainforest"]:
		configure(town.merged({"skin": "hiver"}), false, biome)
		check(not scene._skin.is_empty() and scene._sky.visible and scene._soil.material == null, "tous les climats · " + biome)
	configure(town.merged({"skin": "inconnu"}), false)
	check(scene._ground == ground and not scene._sky.visible, "skin inconnu : décor d’origine")
	configure(town, true)
	check(scene._ground == ground and scene._paper.visible, "retour à l’original")


## V01 et V03 · les états se chargent à la demande, sans empilement.
func check_decor() -> void:
	var started := Time.get_ticks_msec()
	var seen := {}
	var count := 0
	var looks := ["", "cerisiers", "hiver", "palais_dore", "station_orbitale"]
	for climate: Dictionary in DataLoader.load_json("res://empire/data/biomes.json").biomes:
		if int(climate.id) == 0:
			continue
		for look: String in looks:
			var data := display(10)
			data.skin = look
			for level in range(1,11):
				data.level = level
				configure(data,true,climate.key)
				count += 1
				var key := Art.decor_key(climate.key,look,level)
				var label := "%s %s %d" % [climate.key,look,level]
				check(scene._sky.visible == (look != "") and (scene._roads == null) == (look != ""), "chemin unique · " + label)
				check(scene._ground.get_size() == Art.BOARD.size and scene._plot_level == level, "cadrage · " + label)
				check(scene._layers.size() == 6 and scene._layers.all(func(x): return x.center == Art.center(x.key) and x.tex != null and x.level == 10), "six ancres et niveaux distincts · " + label)
				if level == 1:
					check(key.is_empty() and scene._park == null,"sol naturel · " + label)
				else:
					seen[key] = true
					check(key.begins_with("n%02d_" % level) and scene._park != null and scene._park.get_size() == Art.BOARD.size and scene._park.resource_path.ends_with(key+".png"), "palier exact · " + label)
				check(Art._decor_textures.size() <= Art.DECOR_LIMIT and Art._textures.size() <= Art.CACHE_LIMIT,"caches bornés")
				if climate.key == "temperate" and look == "" and level in [1,4,6,9,10]:
					await snap("original-%02d" % level)
				if level == 10 and [climate.key,look] in [["desert",""],["rainforest","cerisiers"],["mountain","hiver"],["semiarid","palais_dore"],["ice","station_orbitale"]]:
					await snap("visite-%s-%s" % [climate.key,look])
	check(count == 550 and seen.size() == 297, "550 variantes et 297 PNG mutualisés")
	check(Art.decor_key("temperate","",10) == "n10_1a300360102e89e6","statue de référence")
	check(Art.decor_key("semiarid","",3) == Art.decor_key("semi_arid","",3),"alias climat")
	if output != "":
		await reference_scenes()
	var sample := {"level":10,"sites":[["solar_plant",1,1]],"pads":[["warehouse",0,10]]}
	for i in 30:
		plot.id += 1
		sample.skin = looks[i % 5]
		var climate := str(["rainforest","ice","temperate"][i%3])
		configure(sample,false,climate)
		check(scene._sites[1].tex.resource_path.ends_with("centrale_solaire.png") and not scene._sites[1].legacy, "illustration de la centrale")
		check(scene._park.resource_path.ends_with(Art.decor_key(climate,sample.skin,10) + ".png"), "pas de réponse tardive")
		if i % 5 == 0:
			await process_frame
	await snap("centrale-partielle")
	check(Art._decor_textures.size() <= Art.DECOR_LIMIT and Art._textures.size() <= Art.CACHE_LIMIT,"cache après 30 changements")
	print("EW-072 V01/V03 · ",count," variantes · ",seen.size()," PNG · 30 changements · cache décor ",Art._decor_textures.size()," · ",Time.get_ticks_msec()-started," ms")


## Même occupation que sur le comparatif de la V2, en respectant les déblocages.
func reference_scenes() -> void:
	for pair: Array in [["temperate",""],["desert",""],["rainforest","cerisiers"],["mountain","hiver"]]:
		for tier in [1,4,6,9,10]:
			var sample := {"level":tier, "skin":pair[1],"sites":[["field_wheat",0,4]],"pads":[]}
			if GameState.Land.sites(tier) >= 2:
				sample.sites.append(["orchard",1,4])
			for slot in Art.SERVICES.size():
				var kind: String = Art.SERVICES[slot]
				if int(GameState.Land.rules.service_levels[kind]) <= tier:
					sample.pads.append([kind,slot,4])
			configure(sample,true,pair[0])
			await snap("comparatif-%s-%02d" % [pair[0],tier])


func display(level: int) -> Dictionary:
	return {"level":7,"sites":[["refinery",0,level],["office",1,level],["concrete_plant",2,level]],
		"pads":[["warehouse",0,level],["logistics",1,level],["management",2,level]]}


func configure(data: Dictionary, read_only: bool, biome := "temperate") -> void:
	var info := Social.describe(rs,plot,"Région","",data)
	info.biome_key = biome
	info.owned = not read_only
	info.built = info.building.has("id")
	scene.visit_only = read_only
	scene.configure(info,0)


func point(p: Vector2) -> Vector2:
	return scene._origin() + p * scene._scale_factor()


func tap(p: Vector2) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point(p)
		click.pressed = down
		scene._gui_input(click)


func check_layout(measured: Array) -> void:
	var transform := root.get_final_transform() * scene._board.get_global_transform_with_canvas()
	var boxes := [Art.BOARD]
	for data: Dictionary in scene._layers:
		boxes.append(data.rect)
	var error := 0.0
	for i in boxes.size():
		var ref: Dictionary = measured[i+1][1]
		var rect: Rect2 = transform * boxes[i]
		var diff := (rect.position - Vector2(ref.x, ref.y)).abs()
		var dims := (rect.size - Vector2(ref.width, ref.height)).abs()
		error = maxf(error, maxf(maxf(diff.x,diff.y),maxf(dims.x,dims.y)))
	print("Écart HTML · ", scene._biome, " · ", snappedf(error,0.001), " px")
	check(error < 1.0, "position et taille du sol et des six bâtiments")


func check_hits() -> void:
	var roofs := 0
	var corners := 0
	var through := 0
	for data: Dictionary in scene._layers:
		check(scene._spot(point(data.center))==data.spot, "base "+data.key)
		var box: Rect2 = data.rect
		var roof := box.get_center() - Vector2(0,box.size.y*0.15)
		if scene._opaque(data,roof):
			roofs += 1
			check(scene._spot(point(roof))==data.spot,"toit "+data.key)
		var corner := box.position + Vector2.ONE
		if not scene._opaque(data,corner):
			corners += 1
			check(scene._spot(point(corner))!=data.spot,"coin transparent "+data.key)
		# Chercher un morceau visible du voisin derrière une marge transparente.
		for behind: Dictionary in scene._layers:
			if behind.key == data.key:
				break
			var overlap := box.intersection(behind.rect)
			for y in range(ceili(overlap.position.y),floori(overlap.end.y),3):
				for x in range(ceili(overlap.position.x),floori(overlap.end.x),3):
					var p := Vector2(x,y) + Vector2(0.25,0.25)
					if not scene._opaque(data,p) and scene._opaque(behind,p):
						check(scene._spot(point(p))==behind.spot,"traversée du coin vers "+behind.key)
						through += 1
						break
	print("Silhouettes · ",roofs," toits, ",corners," coins, ",through," points vers le voisin")
	check(roofs >= 4 and corners == 6 and through > 0,"masques des silhouettes")


func run() -> void:
	output = _arg("--capture-dir")
	var auth := root.get_node("Authority")
	auth.online_default = false
	rs = Ruleset.load_from_dir()
	plot = ParcelAtlas.world(2026).parcels[0]
	catalogue()
	var view := root.get_visible_rect().size
	scene = ParcelScene.new()
	root.add_child(scene)
	scene.size = view
	scene.spot_pressed.connect(func(id): actions.append(id))
	var reference := {}
	if _arg("--reference") != "":
		reference = DataLoader.load_json(_arg("--reference"))
		var bounds: Dictionary = reference["ref-%d-temperate" % root.size.x][0][1]
		scene.position.y = view.y * float(bounds.top) / root.size.y
		scene.size.y = view.y - scene.position.y
	if _arg("--demo") != "":
		var demo := {"level":7, "sites":[], "pads":[]}
		for row: Dictionary in DataLoader.load_json(_arg("--demo")).slots:
			var activity := Art.ACTIVITIES.find(row.slot)
			if activity >= 0:
				demo.sites.append([row.building_id, activity, row.level])
			else:
				demo.pads.append([row.building_id, Art.SERVICES.find(row.slot), row.level])
		for biome: String in ["temperate","desert","ice","rainforest"]:
			configure(demo,true,biome)
			await snap("vue-"+biome)
			if not reference.is_empty():
				check_layout(reference["ref-%d-%s" % [root.size.x, Art.BIOMES.get(biome,biome)]])
			tap(scene.site_center(0))
			check(actions.is_empty(), "visite sans action")
			check(scene._layers.map(func(l):return l.key)==Art.order,"ordre de peinture")
			check(Rect2(Vector2.ZERO,scene.size).encloses(Rect2(scene._origin(),Art.BOARD.size*scene._scale_factor())),"quatre coins")
	scene.position = Vector2.ZERO
	scene.size = view
	var data := display(1)
	configure(data,false)
	var ground := scene._ground
	var other: Texture2D = scene._sites[2].tex
	for level in [1,4,5,6,9,10]:
		data.sites[0][2] = level
		configure(data,false)
		check(scene._ground == ground and scene._sites[2].tex==other,"mise à jour ciblée")
		check(scene._sites[0].tex.resource_path.ends_with("/refinery/%02d.webp" % level),"niveau exact")
		if level in [1,5,10]:
			await snap("niveau-%02d" % level)
	configure(display(10),false)
	await settle()
	check_hits()
	check(scene.pad_center(0)==Art.center("warehouse") and scene.pad_center(2)==Art.center("management"),"services hors ordre")
	tap(scene.pad_center(0))
	check(actions==["hq:0"], "identité réelle de l’entrepôt")
	tap(scene.site_center(0))
	check(actions.back()=="activity:0","sélection de la raffinerie")
	var n := actions.size()
	var from := point(scene.site_center(0))
	for step in [[from, true], [from + Vector2(70,20), false]]:
		var finger := InputEventScreenTouch.new()
		finger.position = step[0]
		finger.pressed = step[1]
		scene._gui_input(finger)
	check(actions.size()==n, "glisser sans ouvrir")
	scene.place(Rect2(view * 0.1, Art.BOARD.size * (view.y * 0.6 / Art.BOARD.size.y)))
	check(scene._origin().is_equal_approx(view * 0.1), "place imposée par la vue")
	check_hits()
	await snap("place")
	scene.place(Rect2())
	var empty := Social.describe(rs,plot,"Région","",{})
	empty.owned = true
	empty.id = 9001
	empty.sites[0].open = true
	empty.hq_list = [{"kind":"warehouse","open":true},{"kind":"management","open":false},{"kind":"logistics","open":false}]
	scene.configure(empty,0)
	check(scene._layers.all(func(x):return x.tex==null), "terrain vide")
	check(not scene._pads[0].open and scene._pads[1].open and not scene._pads[2].open, "disponibilité des services par clé")
	await snap("vide")
	empty.hq_pads[1] = {"kind":"management","level":0,"building":true,"ratio":0.4}
	scene.configure(empty,0)
	check(scene._pads[1].tex==null and scene._pads[1].occupied,"chantier initial sans niveau inventé")
	await snap("chantier")
	configure(display(10),false)
	tap(scene.site_center(0))
	configure(display(10),true)
	n = actions.size()
	tap(scene.pad_center(1))
	check(n==actions.size(), "aucune interaction en lecture seule")
	await check_skins(view)
	await check_decor()
	for i in 45:
		plot.id += 1
		configure(display(i%10+1),true,["temperate","ice","rainforest","desert"][i%4])
		check(Art._textures.size()<=Art.CACHE_LIMIT,"cache borné")
		if i%5==0:
			await process_frame
	print("EW-065 · ",root.size," · 70 types, 691 niveaux, 11 climats, 45 changements · cache ",Art._textures.size()," · ",errors," échec(s)")
	quit(1 if errors else 0)
