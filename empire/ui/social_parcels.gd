extends RefCounted

const S := preload("res://empire/ui/management_style.gd")
const V := preload("res://empire/ui/economy_detail.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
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
	return {"sites":sites,"hq_pads":pads,"buildings":buildings}

static func describe(rs: Ruleset, p: Dictionary, region: String, coords: String, display: Dictionary) -> Dictionary:
	var town := layout(rs, display)
	var specialty := rs.family_name(str(p.family))
	if not str(p.get("family2","")).is_empty():
		specialty += " · " + rs.family_name(str(p.family2))
	return {"id":int(p.id),"title":str(p.name),"region":region,"coords":coords,"biome":rs.biome_name(int(p.biome)),
		"biome_key":p.biome_key,"rarity":p.rarity,"specialty":specialty,"level":int(display.get("level",0)),
		"built":false,"building":town.sites[0]}.merged(town)

static func _text(caption: String, mobile: int, desktop: int, color: Color, font: Font = M.POPPINS) -> Label:
	var label := V.clipped(V.text(caption,mobile,desktop,color,font))
	S.expand(label)
	return label

static func _back(caption: String, cb: Callable) -> Button:
	var b := S.button(caption,cb)
	b.icon = preload("res://empire/atlas/pictogrammes/left.svg")
	b.add_theme_constant_override("icon_max_width",15*D)
	b.custom_minimum_size.y = (35 if V.compact() else 40)*D
	return b

static func draw(parent: Control, profile: Dictionary, idx: int, full: bool, go: Callable, auction := Callable()) -> ScrollContainer:
	var mobile := V.compact()
	var plots: Array = profile.land
	var p: Dictionary = plots[idx]
	var bar := S.row(8 if mobile else 14)
	parent.add_child(bar)
	bar.add_child(_back("Parcelles" if full else "Profil",go.bind(int(p.id) if full else -1,false)))
	bar.add_child(_text(("Visite · " if full else "Parcelles de ") + str(profile.title),14,19,M.TEXT,M.POPPINS_SEMI))
	if auction.is_valid() and p.get("sale_id","") != "":
		bar.add_child(S.button("Aux enchères",auction.bind("auction:" + str(p.sale_id)),"gold"))
	if full:
		bar.add_child(V.text("Lecture seule",11,13,M.GOLD))
	else:
		bar.add_child(V.text("%d parcelle%s" % [plots.size(),"s" if plots.size()>1 else ""],11,13,M.SOFT))
	var gap := Control.new()
	gap.custom_minimum_size.y = (6 if mobile else 12)*D
	parent.add_child(gap)
	if full:
		return _visit(parent,p)
	var parts := V.split(parent)
	parts.scroll.size_flags_stretch_ratio = 0.84
	for q: Dictionary in plots:
		var pair := V.item(parts.list,int(q.id)==int(p.id),57 if mobile else 73,go.bind(int(q.id),false))
		var b: Button = pair[0]
		var row: HBoxContainer = pair[1]
		b.name = "Parcel_%d" % int(q.id)
		b.accessibility_name = "%s · n° %d · %s · Rang %s" % [q.title,q.id,q.region,q.rarity]
		b.tooltip_text = b.accessibility_name
		var art := S.picture(load("res://empire/atlas/paysages/%s_%02d.svg" % [q.biome_key,int(q.id)%3+1]),1)
		art.custom_minimum_size = Vector2(57,36)*D if mobile else Vector2(81,45)*D
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		row.add_child(art)
		var labels := S.col(0)
		S.expand(labels)
		labels.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(labels)
		labels.add_child(_text(str(q.title).get_slice(" · ",0),13,16,M.TEXT,M.POPPINS_SEMI))
		labels.add_child(_text("N° %d · %s" % [q.id,q.region],10,12,M.SOFT))
		row.add_child(V.text("Rang " + str(q.rarity),11,13,M.GOLD,M.POPPINS_MEDIUM))
	var box: VBoxContainer = parts.right
	var heading := S.row(6)
	box.add_child(heading)
	heading.add_child(_text(str(p.title).get_slice(" · ",0),18,25,M.TEXT,M.PLAYFAIR))
	if int(p.level)>0:
		heading.add_child(V.text("Niv. %d"%p.level,12,15,M.GOLD,M.POPPINS_SEMI))
	var board := _board(p)
	box.add_child(board)
	box.add_child(_text(p.specialty + "   ·   " + p.biome,12,14,M.TEXT,M.POPPINS_MEDIUM))
	var visit := S.button("Visiter la parcelle",go.bind(int(p.id),true),"gold")
	visit.custom_minimum_size.y = (36 if mobile else 41)*D
	box.add_child(visit)
	return parts.scroll

static func _board(p: Dictionary) -> Control:
	var scene := ParcelScene.new()
	scene.visit_only = true
	scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.focus_mode = Control.FOCUS_NONE
	V.stretch(scene)
	scene.configure(p,0)
	return scene

static func _visit(parent: Control, p: Dictionary) -> ScrollContainer:
	var panel := S.row(12)
	V.stretch(panel)
	parent.add_child(panel)
	var board := _board(p)
	S.expand(board,1.55)
	panel.add_child(board)
	var sc := S.scroll()
	S.expand(sc)
	panel.add_child(sc)
	var info := S.col(4 if V.compact() else 7)
	S.expand(info)
	var margin := MarginContainer.new()
	S.expand(margin)
	margin.add_theme_constant_override("margin_right",9*D)
	sc.add_child(margin)
	margin.add_child(info)
	info.add_child(S.label("%s · N° %d"%[p.region,p.id],12 if V.compact() else 14,M.GOLD,M.POPPINS_MEDIUM,true))
	info.add_child(S.label(str(p.title).split(" (")[0],18 if V.compact() else 24,M.TEXT,M.PLAYFAIR,true))
	info.add_child(_text(p.coords,11,13,M.SOFT))
	V.rule(info)
	var pairs := [["Rang",p.rarity],["Spécialité",p.specialty],["Biome",p.biome]]
	if int(p.level) > 0:
		pairs.insert(1,["Niveau",str(p.level)])
	for pair: Array in pairs:
		var line := S.row(8)
		info.add_child(line)
		line.add_child(V.text(str(pair[0]),11,13,M.SOFT))
		var value := S.label(str(pair[1]),12 if V.compact() else 14,M.TEXT,M.POPPINS_MEDIUM,true)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(value)
	V.rule(info)
	info.add_child(V.text("Bâtiments",13,16,M.GOLD,M.POPPINS_SEMI))
	if p.buildings.is_empty():
		info.add_child(_text("Aucun bâtiment" if int(p.level)>0 else "Détail indisponible",11,13,M.SOFT))
	for structure: Array in p.buildings:
		var line := S.row(6)
		info.add_child(line)
		line.add_child(S.label(str(structure[0]),11 if V.compact() else 13,M.TEXT,M.POPPINS,true))
		line.add_child(V.text("Niv. %d"%structure[1],11,13,M.SOFT))
	return sc
