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
		for level in range(1,11):
			var record: Dictionary = Art._levels[item.id][level]
			check(ResourceLoader.exists(Art.ROOT + record.texture), "import " + record.texture)
			for key: String in Art.order:
				var entry: Dictionary = record.by_size[Art.slots[key].size]
				var extent := Vector2(entry.width,entry.height)
				var rect := Rect2(Art.center(key)+Vector2(-extent.x/2,entry.anchor_dy-extent.y),extent)
				check(Art.BOARD.encloses(rect) and absf(extent.aspect()-float(record.pixel_width)/record.pixel_height)<0.001, "géométrie " + record.texture)
	check(ids.size()==69 and ids.size()==Art._levels.size(), "catalogue complet")
	var count := 0
	for climate: Dictionary in DataLoader.load_json("res://empire/data/biomes.json").biomes:
		if int(climate.id)==0:
			continue
		var art := Art.terrain(climate.key)
		check(art.soil.get_size()==Art.BOARD.size and art.roads.get_size()==Art.BOARD.size, "sol et chemins " + climate.key)
		count += 1
	check(count==11, "climats terrestres")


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
	scene.site_selected.connect(func(slot): actions.append("activity:%d" % slot))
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
			scene._tap_at(point(scene.site_center(0)))
			check(actions.is_empty() and not scene._outline.visible, "visite sans action")
			check(scene._layers.map(func(l):return l.key)==Art.order,"ordre de peinture")
			check(Rect2(Vector2.ZERO,scene.size).encloses(Rect2(scene._origin(),Art.BOARD.size*scene._scale_factor())),"quatre coins")
	scene.position = Vector2.ZERO
	scene.size = view
	scene.mobile_landscape = root.size.x <= 932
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
	scene._tap_at(point(scene.pad_center(0)))
	check(actions==["hq:0"], "identité réelle de l’entrepôt")
	scene._tap_at(point(scene.site_center(0)))
	check(actions.back()=="activity:0" and scene._outline.visible,"sélection de la raffinerie")
	await snap("selection")
	var anchor := point(scene.site_center(0))
	var n := actions.size()
	scene._zoom_at(anchor,anchor,1.45)
	check(point(scene.site_center(0)).distance_to(anchor)<1.0, "zoom ancré")
	scene._contact(0,anchor,true,false)
	scene._move_contact(0,anchor+Vector2(70,20))
	scene._contact(0,anchor+Vector2(70,20),false,false)
	check(actions.size()==n and scene._inspected_slot==0, "glisser sans ouvrir")
	check_hits()
	await snap("zoom")
	var empty := Social.describe(rs,plot,"Région","",{})
	empty.owned = true
	empty.id = 9001
	empty.sites[0].open = true
	empty.hq_list = [{"kind":"warehouse","can":true},{"kind":"management","can":false},{"kind":"logistics","can":false}]
	scene.configure(empty,0)
	check(scene._zoom==1 and scene._pan==Vector2.ZERO and not scene._outline.visible,"changement de terrain")
	check(scene._layers.all(func(x):return x.tex==null), "terrain vide")
	check(not scene._pads[0].open and scene._pads[1].open and not scene._pads[2].open, "disponibilité des services par clé")
	await snap("vide")
	empty.hq_pads[1] = {"kind":"management","level":0,"building":true,"ratio":0.4}
	scene.configure(empty,0)
	check(scene._pads[1].tex==null and scene._work_bars["hq:1"].visible,"chantier initial sans niveau inventé")
	await snap("chantier")
	configure(display(10),false)
	scene._tap_at(point(scene.site_center(0)))
	configure(display(10),true)
	n = actions.size()
	scene._tap_at(point(scene.pad_center(1)))
	check(not scene._outline.visible and n==actions.size(), "aucune interaction en lecture seule")
	for i in 45:
		plot.id += 1
		configure(display(i%10+1),true,["temperate","ice","rainforest","desert"][i%4])
		check(Art._textures.size()<=Art.CACHE_LIMIT,"cache borné")
		if i%5==0:
			await process_frame
	print("EW-065 · ",root.size," · 69 types, 690 niveaux, 11 climats, 45 changements · cache ",Art._textures.size()," · ",errors," échec(s)")
	quit(1 if errors else 0)
