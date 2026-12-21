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
	scene.blueprint_background = true
	root.add_child(scene)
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
		scene.mobile_landscape = UiTheme.preview_phone
		scene.size = root.get_visible_rect().size * Vector2(0.7,0.60)
		for level in [1,5,10]:
			var data := {"level":7,"sites":[],"pads":[["warehouse",0,level],["logistics",1,level],["management",2,level]]}
			var info := Social.describe(rs,plot,"Région","",data)
			info.biome_key = "desert"
			info.owned = true
			info.built = false
			info.hq_pads[0].building = true
			info.hq_pads[0].ratio = 0.4
			scene.visit_only = false
			scene.configure(info,0)
			await settle()
			for i in 3:
				var label := scene._service_labels[i]
				if UiTheme.preview_phone:
					check(not label.visible,tag+" raccourcis mobiles préservés")
					continue
				check(label.visible,tag+" étiquette "+str(i))
				var bounds := label.get_rect()
				var model: Rect2 = scene._pads[i].rect
				var roof := scene._origin() + Vector2(model.get_center().x,model.position.y)*scene._scale_factor()
				check(absf(bounds.get_center().x-roof.x)<=1.0,tag+" centré "+str(i))
				check(bounds.end.y < roof.y,tag+" au-dessus "+str(i))
				check(not bounds.intersects(scene._work_bars["hq:0"].get_rect()),tag+" progression dégagée")
				for j in i:
					check(not bounds.intersects(scene._service_labels[j].get_rect()),tag+" libellés séparés")
			if not UiTheme.preview_phone:
				scene._service_labels[0].pressed.emit()
				check(scene._inspected_pad==0,tag+" clic sur le bon bâtiment")
				var roof_center: Vector2 = scene._pads[0].rect.get_center()
				var p := scene._origin()+roof_center*scene._scale_factor()
				scene._zoom_at(p,p+Vector2(12,10),1.25)
				var bounds := scene._service_labels[0].get_rect()
				check(scene._service_labels[0].visible and absf(bounds.get_center().x - (p.x + 12)) <= 1,tag+" suivi du zoom et du déplacement")
				scene._zoom_at(p+Vector2(12,10),p,0.8)
			scene.visit_only = true
			scene.configure(info,0)
			check(scene._service_labels.all(func(l):return not l.visible), tag+" visite inchangée")
	UiTheme.preview_phone = false
	scene.free()
	dock.free()
	hud.free()
	await settle()
	print("EW-067 · ",errors," échec(s)")
	quit(1 if errors else 0)
