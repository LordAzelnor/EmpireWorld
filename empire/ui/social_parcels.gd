extends RefCounted
## Parcelles d'un joueur dans la fenêtre Social : la liste avec un aperçu, puis la visite en lecture seule.

const SERVICES := {"management":"Gestion","warehouse":"Entrepôt","logistics":"Logistique"}


## Bâtiments publics d'une parcelle, sur leurs emplacements.
static func layout(rs: Ruleset, display: Dictionary) -> Dictionary:
	var sites := [{"open":false},{"open":false},{"open":false}]
	var pads := [{},{},{}]
	var buildings := []
	for row: Array in display.get("sites",[]):
		var def := rs.building(str(row[0]))
		var slot := int(row[1])
		if def.is_empty() or slot < 0 or slot >= sites.size():
			continue
		sites[slot] = {"id":slot,"open":true,"type":str(row[0]),"name":str(def.name),"family":def.family,"level":int(row[2])}
		buildings.append([str(def.name),int(row[2])])
	for row: Array in display.get("pads",[]):
		var slot := int(row[1])
		var kind := str(row[0])
		if not SERVICES.has(kind) or slot < 0 or slot >= pads.size():
			continue
		pads[slot] = {"kind":kind,"level":int(row[2])}
		buildings.append([SERVICES[kind],int(row[2])])
	return {"plot_level":maxi(1,int(display.get("level",1))),"sites":sites,"hq_pads":pads,"buildings":buildings,"skin":str(display.get("skin",""))}


static func describe(rs: Ruleset, p: Dictionary, region: String, coords: String, display: Dictionary) -> Dictionary:
	var town := layout(rs, display)
	var specialty := rs.family_name(str(p.family))
	if not str(p.get("family2","")).is_empty():
		specialty += ", " + rs.family_name(str(p.family2))
	return {"id":int(p.id),"title":str(p.name),"region":region,"coords":coords,"biome":rs.biome_name(int(p.biome)),
		"biome_key":p.biome_key,"rarity":p.rarity,"specialty":specialty,"level":int(display.get("level",0)),
		"built":false,"building":town.sites[0]}.merged(town)


static func _place(p: Dictionary) -> String:
	return str(p.title).get_slice(" · ", 0).get_slice(" (", 0)


static func _head(w: NightWindow, caption: String, back: Callable, title: String, note: String) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(16.0, 10.0) * w.k))
	w.left.add_child(bar)
	bar.add_child(NightKit.small_button(w.k, caption, "left", back))
	bar.add_child(NightKit.heading(w.k, title, note))
	bar.get_child(1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * w.k))


static func _auction(w: NightWindow, p: Dictionary, role: String, act: Callable) -> void:
	if str(p.get("sale_id", "")) != "":
		w.foot.add_child(UiNight.button("Voir l’enchère", role, w.k, act.bind("auction:" + str(p.sale_id))))


## Liste à gauche, aperçu à droite. `go(id, visite)` change de parcelle ; -1 revient à la fiche du joueur.
static func show_list(w: NightWindow, profile: Dictionary, idx: int, go: Callable, act: Callable) -> void:
	var k := w.k
	var plots: Array = profile.land
	_head(w, "Profil", go.bind(-1, false), "Parcelles de " + str(profile.title), ActivityFeed.unit(plots.size(), "parcelle", "parcelles"))
	var rows := NightKit.Rows.new(k)
	w.left.add_child(rows)
	for q: Dictionary in plots:
		var art := NightKit.Shot.new(load("res://empire/atlas/paysages/%s_%02d.svg" % [q.biome_key, int(q.id) % 3 + 1]), Vector2(NightKit.px(84.0, 62.0), NightKit.px(52.0, 40.0)) * k, NightKit.px(10.0, 8.0) * k)
		if q.get("skin","") != "" or int(q.level) > 1:
			var preview := preload("res://empire/ui/parcel_visuals.gd").thumbnail(q.biome_key,q.get("skin",""),int(q.level))
			if preview != null:
				art.image = preview
		var row := NightKit.Row.new(k, art, _place(q), "N° %d, %s" % [int(q.id), str(q.region).replace(" · ", ", ")])
		row.button.name = "Parcel_%d" % int(q.id)
		row.show_value("Rang " + str(q.rarity), "niveau %d" % int(q.level) if int(q.level) > 0 else "")
		row.button.tooltip_text = "%s, n° %d" % [q.title, int(q.id)]
		rows.add_child(row)
		row.pick(int(q.id) == int(plots[idx].id))
		row.pressed.connect(go.bind(int(q.id), false))
	var p: Dictionary = plots[idx]
	w.side.add_child(_board(p, NightKit.px(230.0, 128.0) * k))
	w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	w.side.add_child(NightKit.line(_place(p), NightKit.px(26.0, 19.0) * k, UiNight.TEXT, UiNight.PLAYFAIR))
	var facts := NightKit.Facts.new(k)
	w.side.add_child(facts)
	if int(p.level) > 0:
		facts.add("Niveau", str(p.level))
	facts.add("Spécialité", str(p.specialty))
	facts.add("Biome", str(p.biome))
	_auction(w, p, "neutral", act)
	w.foot.add_child(UiNight.button("Visiter la parcelle", "gold", k, go.bind(int(p.id), true)))


## La parcelle en grand, sans aucun geste possible ; ses bâtiments à droite.
static func show_visit(w: NightWindow, profile: Dictionary, idx: int, go: Callable, act: Callable) -> void:
	var k := w.k
	var p: Dictionary = profile.land[idx]
	_head(w, "Parcelles", go.bind(int(p.id), false), "Visite chez " + str(profile.title), "Lecture seule")
	w.left.add_child(_board(p, 0.0))
	w.side.add_child(NightKit.paragraph(_place(p), NightKit.px(28.0, 20.0) * k, UiNight.TEXT, UiNight.PLAYFAIR))
	w.side.add_child(NightKit.paragraph("N° %d, %s" % [int(p.id), str(p.region).replace(" · ", ", ")], NightKit.px(15.0, 13.0) * k))
	w.side.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var facts := NightKit.Facts.new(k)
	w.side.add_child(facts)
	facts.add("Rang", str(p.rarity))
	if int(p.level) > 0:
		facts.add("Niveau", str(p.level))
	facts.add("Spécialité", str(p.specialty))
	facts.add("Biome", str(p.biome))
	facts.add("Position", str(p.coords).replace(" · ", ", "))
	w.side.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	w.side.add_child(NightKit.heading(k, "Bâtiments", "" if p.buildings.is_empty() else str(p.buildings.size())))
	if p.buildings.is_empty():
		w.side.add_child(NightKit.paragraph("Aucun bâtiment pour l’instant." if int(p.level) > 0 else "Détail indisponible.", NightKit.px(15.0, 13.0) * k))
	else:
		var list := NightKit.Facts.new(k)
		w.side.add_child(list)
		for structure: Array in p.buildings:
			list.add(str(structure[0]), "Niveau %d" % int(structure[1]))
	_auction(w, p, "gold", act)


## La vue du bourg, telle quelle, dans un cadre arrondi.
static func _board(p: Dictionary, height: float) -> Control:
	var scene := ParcelScene.new()
	scene.visit_only = true
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.focus_mode = Control.FOCUS_NONE
	scene.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scene.custom_minimum_size.y = height
	if height <= 0.0:
		scene.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scene.configure(p, 0)
	return scene
