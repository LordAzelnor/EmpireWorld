extends "res://empire/tests/gameplay_ui_test.gd"
## EW-067 • Test sans serveur, dans une fenêtre de dimensions explicites.
const Social = preload("res://empire/ui/social_parcels.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.get_node("Authority").online_default = false
	var rs := Ruleset.load_from_dir()
	var plot: Dictionary = ParcelAtlas.world(2026).parcels[0]
	var hud: Variant
	var dock: Variant
	var scene := ParcelScene.new()
	root.add_child(scene)
	var town := preload("res://empire/ui/parcel_town.gd").new()   # étiquettes du bourg (EW-068)
	scene.add_child(town)
	for wh: Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3840,2160),Vector2i(1366,768),Vector2i(844,390),Vector2i(740,360),Vector2i(667,375)]:
		root.size = wh
		UiTheme.preview_phone = wh.x < 1000
		await settle()
		if hud == null or wh.x == 844:
			if hud != null:
				dock.free()
				hud.free()
			hud = load("res://empire/ui/hud.gd").new()
			root.add_child(hud)
			dock = load("res://empire/ui/missions_dock.gd").new(hud)
			root.add_child(dock)
			dock.refresh([],1,true)
		await settle()
		var tag := str(wh)
		var unit := root.get_visible_rect().size.x / wh.x
		var gap: float = (dock._tab.get_global_rect().position.y - hud.status_bottom()) / unit
		check(absf(gap-12.0) < 1.1,tag+" écart calendrier "+str(gap))
		var badge: Label = hud._unread_badge
		var mail := badge.get_parent() as Button
		for n in [0,5,12,99,124,1,0]:
			hud.set_unread(n)
			await settle()
			check(badge.visible == (n>0),tag+" visibilité")
			if not n:
				continue
			var rect := badge.get_global_rect()
			check(badge.text == ("99+" if n>99 else str(n)),tag+" valeur")
			check(mail.get_global_rect().grow(-1).encloses(rect),tag+" pastille contenue "+str(n)+" "+str(rect)+" "+str(mail.get_global_rect()))
			check(rect.get_center().y < mail.get_global_rect().get_center().y,tag+" pastille en haut")
			check(badge.mouse_filter==Control.MOUSE_FILTER_IGNORE,tag+" clic cloche")
		print("EW-067 ",tag," calendrier ",snappedf(gap,0.1)," px")
		scene.size = root.get_visible_rect().size * Vector2(0.7,0.60)
		for level in [1,5,10]:
			var data := {"level":7,"sites":[],"pads":[["warehouse",0,level],["logistics",1,level],["management",2,level]]}
			var info := Social.describe(rs,plot,"Région","",data)
			info.biome_key = "desert"
			info.owned = true
			info.built = false
			scene.configure(info,0)
			var spots := []
			for i in 3:
				var title := str(["Entrepôt","Pôle logistique","Bureau de gestion"][i])
				var sub := "Niveau %d/10" % level
				spots.append({"id":"hq:%d" % i,"title":title,"short":title,"sub":sub,"short_sub":sub,"state":"built","ratio":0.4 if i==0 else -1.0})
			town.show_spots(spots)
			town.arrange(scene,Rect2(0,-UiTheme.sp(60),scene.size.x,scene.size.y))   # bandeau du haut hors du terrain
			await settle()
			for i in 3:
				var label = town.banner("hq:%d" % i)
				check(label.visible,tag+" étiquette "+str(i))
				var bounds := Rect2(label.position,label._box.size)
				var model: Rect2 = scene._pads[i].rect
				var roof := scene.on_screen(Vector2(model.get_center().x,model.position.y))
				check(absf(bounds.get_center().x-roof.x)<=1.5,tag+" centré "+str(i))
				check(bounds.get_center().y < scene.on_screen(model.get_center()).y,tag+" au-dessus "+str(i))
				check(label._bar.visible==(i==0) and (i>0 or Rect2(Vector2.ZERO,bounds.size).encloses(label._bar.get_rect())),tag+" progression dans l’étiquette")
				if not UiTheme.preview_phone:
					for j in i:
						var other = town.banner("hq:%d" % j)
						check(not bounds.intersects(Rect2(other.position,other._box.size)),tag+" libellés séparés")
			var hits := []
			town.picked.connect(func(id): hits.append(id),CONNECT_ONE_SHOT)
			town.banner("hq:0").pressed.emit()
			check(hits==["hq:0"],tag+" clic sur le bon bâtiment")
	UiTheme.preview_phone = false
	scene.free()
	dock.free()
	hud.free()
	await settle()
	print("EW-067 · ",errors," échec(s)")
	quit(1 if errors else 0)
