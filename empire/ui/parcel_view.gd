class_name ParcelView
extends Control
## Vue de la parcelle (remplace la carte du monde) : le terrain autour de l'entreprise avec le bâtiment au
## centre (ParcelScene), et à droite le panneau du menu choisi en bas :
## Production · Employés · Améliorations · Entreprise (stats) · Parcelles · (Construire / Terrain).
## Affichage pur : main.gd fournit les données (refresh, voir `_parcel_view_info`) et traite les signaux.

signal sell_pressed(product_id: String)
signal build_pressed(building_id: String)
signal upgrade_pressed()
signal assign_pressed(employee_id: int, line: int)
signal unassign_pressed(employee_id: int)
signal queue_pressed(line: int, recipe: int, count: int)
signal remove_order_pressed(line: int, index: int)
signal parcel_picked(parcel_id: int)
signal market_pressed()
signal action_pressed(kind: String)   # acquire / bid (parcelle libre)
signal section_changed()
signal hq_build_pressed(slot: int, kind: String)
signal hq_upgrade_pressed(kind: String)
signal sale_start_pressed(line: int)
signal sale_cancel_pressed(line: int)

var section: String = "production"
var hq_slot: int = -1               # emplacement d'entreprise sélectionné (sections hq / hqbuild)
var _info: Dictionary = {}
var _filter: String = ""
var _count_sel: int = 5            # cycles par commande ajoutée (0 = en continu)
var _left: VBoxContainer
var _right: VBoxContainer
var _section_title: Label
var _scene: ParcelScene
var _head: HBoxContainer
var _status_box: VBoxContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.12, 0.24)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_top", 120)
	margin.add_theme_constant_override("margin_bottom", 178)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	margin.add_child(cols)
	_left = VBoxContainer.new()
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 8)
	cols.add_child(_left)
	_head = HBoxContainer.new()
	_head.add_theme_constant_override("separation", 12)
	_left.add_child(_head)
	_scene = ParcelScene.new()
	_scene.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene.custom_minimum_size = Vector2(560, 300)
	_scene.spot_pressed.connect(_on_spot)
	_left.add_child(_scene)
	_status_box = VBoxContainer.new()
	_status_box.add_theme_constant_override("separation", 4)
	_left.add_child(_status_box)
	var rpanel := PanelContainer.new()
	rpanel.custom_minimum_size = Vector2(660, 0)
	rpanel.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 26))
	cols.add_child(rpanel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rpanel.add_child(rv)
	_section_title = UiTheme.label("", 34, UiTheme.GOLD, 7)
	rv.add_child(_section_title)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	scroll.add_child(_right)


## Sections : production, team, upgrade, stats, parcels (bâtiment construit) ; build, stats, parcels (terrain nu
## possédé) ; zone, parcels (parcelle libre).
func set_section(id: String) -> void:
	section = id
	_render()
	section_changed.emit()


func refresh(info: Dictionary) -> void:
	_info = info
	_render()


func _on_spot(id: String) -> void:
	if id.begins_with("hq:"):
		hq_slot = int(id.substr(3))
		var pads: Array = _info.get("hq_pads", [])
		var empty: bool = hq_slot >= pads.size() or (pads[hq_slot] as Dictionary).is_empty()
		set_section("hqbuild" if empty else "hq")
		return
	if bool(_info.get("built", false)):
		set_section("upgrade")
	elif bool(_info.get("owned", true)):
		set_section("build")
	else:
		set_section("zone")


func _clear(box: Control) -> void:
	for c in box.get_children():
		c.queue_free()


func _btn(text: String, color: Color, w: float, h: float, cb: Callable, fs: int = 20) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, h)
	UiTheme.style_button(b, color, 16)
	b.text = text
	b.add_theme_font_size_override("font_size", fs)
	b.pressed.connect(cb)
	return b


func _card(color: Color = UiTheme.NAVY_DARK) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.box(color, 20, 5, UiTheme.OUTLINE, false))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


func _line(parent: Control, text: String, size: int = 20, color: Color = UiTheme.TEXT_SOFT) -> void:
	var l: Label = UiTheme.label(text, size, color, 3)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)


func _bar(value: float, color: Color, h: float = 18.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, h)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = value
	var bg := StyleBoxFlat.new()
	bg.bg_color = UiTheme.NAVY_DARK
	bg.set_corner_radius_all(int(h / 2.0))
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(int(h / 2.0))
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _render() -> void:
	_clear(_head)
	_clear(_status_box)
	_clear(_right)
	var i: Dictionary = _info
	var built: bool = bool(i["built"])
	var owned: bool = bool(i.get("owned", true))
	var allowed: Array
	if not owned:
		allowed = ["zone", "parcels"]
	elif not built:
		allowed = ["build", "stats", "parcels"]
	else:
		allowed = ["production", "team", "upgrade", "stats", "parcels", "hq", "hqbuild"]
	if not allowed.has(section):
		section = allowed[0]
	# en-tête
	_head.add_child(UiIcon.badge(str(i["rarity"]), i["rarity_color"], 50))
	var t: Label = UiTheme.label(str(i["title"]), 34, UiTheme.GOLD, 8)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head.add_child(t)
	_head.add_child(UiTheme.chip(str(i["family"]), i["family_color"]))
	if str(i["family2"]) != "":
		_head.add_child(UiTheme.chip(str(i["family2"]), i["family2_color"]))
	_head.add_child(UiTheme.chip(str(i["biome"]), i["biome_color"]))
	_head.add_child(UiTheme.chip(str(i["region"]), UiTheme.NAVY_LIGHT))
	_push_scene()
	# état sous le terrain
	if built:
		var b: Dictionary = i["building"]
		_status_box.add_child(UiTheme.label("%s · niveau %d/%d" % [str(b["name"]), int(b["level"]), int(b["max_level"])], 26, UiTheme.TEXT, 5))
		var upg: bool = bool(b["upgrading"])
		_status_box.add_child(UiTheme.label(str(b["status"]), 20, UiTheme.GOLD if upg else (UiTheme.GREEN if bool(b["running"]) else UiTheme.ORANGE), 4))
		_status_box.add_child(_bar(float(b["up_ratio"]) if upg else float(b["ratio"]), UiTheme.GOLD if upg else UiTheme.GREEN, 14.0))
		_status_box.add_child(UiTheme.label("⚡ %s" % str(i.get("energy_text", "")), 18, UiTheme.TEXT_SOFT, 3))
		_status_box.add_child(_bar(float(i.get("energy_ratio", 0.0)), UiTheme.TEAL, 10.0))
	elif owned:
		_status_box.add_child(UiTheme.label("Terrain nu · %s" % str(i["owner_text"]), 22, UiTheme.TEXT_SOFT, 3))
	else:
		_status_box.add_child(UiTheme.label("Terrain libre · aucune entreprise", 22, UiTheme.TEXT_SOFT, 3))
	match section:
		"zone":
			_section_title.text = "TERRAIN"
			_sec_zone()
		"build":
			_section_title.text = "CONSTRUCTION"
			_sec_build()
		"team":
			_section_title.text = "EMPLOYÉS · %s" % str(i["building"]["team_text"])
			_sec_team(i["building"])
		"upgrade":
			_section_title.text = "AMÉLIORATIONS"
			_sec_upgrade(i["building"])
		"hqbuild":
			_section_title.text = "EMPLACEMENT %d" % (hq_slot + 1)
			_sec_hqbuild()
		"hq":
			_section_title.text = "BÂTIMENT D'ENTREPRISE"
			_sec_hq()
		"stats":
			_section_title.text = "L'ENTREPRISE"
			_sec_stats()
		"parcels":
			_section_title.text = "MES PARCELLES"
			_sec_parcels()
		_:
			_section_title.text = "VENTES AUX PNJ" if i.has("sales_lines") else "PRODUCTION"
			_sec_production(i["building"])


func _push_scene() -> void:
	var i: Dictionary = _info
	var built: bool = bool(i["built"])
	_scene.ground = i["biome_color"]
	_scene.accent = i["family_color"]
	_scene.family = str(i.get("family_id", "agriculture"))
	_scene.seed_value = int(i["id"])
	_scene.built = built
	if not built:
		_scene.level = 1
		return
	var b: Dictionary = i["building"]
	_scene.hq_pads = i.get("hq_pads", [])
	_scene.contract_truck = bool(i.get("contract_truck", false))
	_scene.level = int(b["level"])
	_scene.running = bool(b["running"])
	_scene.blocked = not bool(b["running"])
	_scene.upgrading = bool(b["upgrading"])
	_scene.up_to = int(b["upgrade_to"])
	_scene.up_ratio = float(b["up_ratio"])
	_scene.up_text = "Travaux · niveau %d · %s" % [int(b["upgrade_to"]), str(b["upgrade_left_text"])] if bool(b["upgrading"]) else ""
	_scene.stock_fill = clampf(float(i.get("stock_total", 0)) / 600.0, 0.0, 1.0)
	var cols: Array = []
	for p in b["posts"]:
		if not (p as Dictionary).is_empty():
			cols.append(p["rarity_color"])
	_scene.workers = cols


# --- Production --------------------------------------------------------------------------------

func _needs_text(inputs: Array) -> String:
	if inputs.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for i in inputs:
		parts.append("%d %s" % [int((i as Dictionary)["need"]), str((i as Dictionary)["name"])])
	return ", ".join(parts)


func _stock_lines(parent: Control, inputs: Array) -> void:
	for line in inputs:
		var d: Dictionary = line
		var ok: bool = int(d["have"]) >= int(d["need"])
		_line(parent, "%d %s requis par cycle · stock %d" % [int(d["need"]), str(d["name"]), int(d["have"])], 17, UiTheme.GREEN if ok else UiTheme.RED)


## Bâtiment de vente : un emplacement par ligne ; chacun écoule un lot de produit fini, au prix choisi.
func _sec_sales(b: Dictionary) -> void:
	var head: PanelContainer = _card()
	var hv := VBoxContainer.new()
	head.add_child(hv)
	hv.add_child(UiTheme.label("Ventes aux clients PNJ", 24, UiTheme.GOLD, 5))
	_line(hv, "Mets en vente des produits finis au prix que tu veux : plus le prix est bas et la qualité haute, plus ils partent vite. L'argent rentre au fil de l'écoulement.", 18)
	_line(hv, str(b["yield_text"]), 17)
	_right.add_child(head)
	var sellable: Array = _info.get("sellable", [])
	for e in _info["sales_lines"]:
		var ed: Dictionary = e
		var c: PanelContainer = _card()
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		c.add_child(v)
		var li: int = int(ed["index"])
		if bool(ed["busy"]):
			v.add_child(UiTheme.label("Emplacement %d · %s" % [li + 1, str(ed["product"])], 22, UiTheme.TEXT, 4))
			v.add_child(_bar(float(ed["ratio"]), UiTheme.GREEN, 16.0))
			_line(v, "%d / %d vendus · reste %d" % [int(ed["qty"]) - int(ed["left"]), int(ed["qty"]), int(ed["left"])], 19, UiTheme.TEXT)
			_line(v, "Prix : %s" % str(ed["price_text"]), 18)
			_line(v, str(ed["speed_text"]), 18, UiTheme.TEXT_SOFT if bool(ed["speed_ok"]) else UiTheme.ORANGE)
			_line(v, "Encaissé : %s" % str(ed["earned_text"]), 18, UiTheme.GREEN)
			v.add_child(_btn("ARRÊTER LA VENTE", UiTheme.GREY, 0, 52, func() -> void: sale_cancel_pressed.emit(li), 18))
		else:
			v.add_child(UiTheme.label("Emplacement %d · libre" % (li + 1), 22, UiTheme.TEXT, 4))
			if sellable.is_empty():
				_line(v, "Aucun produit vendable ici en stock. Fabrique-en ou achète-en au Marché.", 18, UiTheme.ORANGE)
			else:
				v.add_child(_btn("METTRE EN VENTE", UiTheme.GREEN, 0, 52, func() -> void: sale_start_pressed.emit(li), 18))
		_right.add_child(c)


func _sec_production(b: Dictionary) -> void:
	if _info.has("sales_lines"):
		_sec_sales(b)
		return
	var sc: PanelContainer = _card()
	var sv := VBoxContainer.new()
	sc.add_child(sv)
	sv.add_child(UiTheme.label("Recettes du bâtiment (par cycle)", 24, UiTheme.GOLD, 5))
	for r in b["recipes"]:
		var rd: Dictionary = r
		var ok: bool = true
		for i in rd["inputs"]:
			if int((i as Dictionary)["have"]) < int((i as Dictionary)["need"]):
				ok = false
		_line(sv, str(rd["title"]) + (" — " + _needs_text(rd["inputs"]) if not (rd["inputs"] as Array).is_empty() else ""), 19, UiTheme.TEXT if ok else UiTheme.ORANGE)
	_line(sv, str(b["yield_text"]), 17)
	_right.add_child(sc)
	var blockers: Array = _info.get("blockers", [])
	if not blockers.is_empty():
		var bc: PanelContainer = _card(Color(0.3, 0.16, 0.08))
		var bv := VBoxContainer.new()
		bc.add_child(bv)
		bv.add_child(UiTheme.label("Ce qui bloque", 22, UiTheme.ORANGE, 5))
		for tx in blockers:
			_line(bv, "• %s" % str(tx), 19, UiTheme.TEXT)
		_right.add_child(bc)
	var cc := HFlowContainer.new()
	cc.add_theme_constant_override("h_separation", 8)
	_right.add_child(cc)
	cc.add_child(UiTheme.label("Cycles par commande :", 20, UiTheme.TEXT_SOFT, 3))
	for opt in [1, 5, 10, 0]:
		var o: int = opt
		cc.add_child(_btn("∞" if o == 0 else str(o), UiTheme.GOLD if _count_sel == o else UiTheme.NAVY_LIGHT, 64, 44, func() -> void:
			_count_sel = o
			_render(), 20))
	for ln in b["lines"]:
		var d: Dictionary = ln
		var li: int = int(d["index"])
		var card: PanelContainer = _card(UiTheme.NAVY_LIGHT.darkened(0.35) if bool(d["running"]) else UiTheme.NAVY_DARK)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		card.add_child(v)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		v.add_child(head)
		var title: Label = UiTheme.label("Ligne %d" % (li + 1), 26, UiTheme.GOLD, 5)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		head.add_child(_btn("ÉQUIPE", UiTheme.TEAL, 130, 44, func() -> void: set_section("team"), 18))
		if (d["staff"] as Array).is_empty():
			_line(v, "Aucun employé sur cette ligne : elle ne produit pas.", 18, UiTheme.ORANGE)
		else:
			var names: PackedStringArray = PackedStringArray()
			for st in d["staff"]:
				names.append("%s (%s)" % [str((st as Dictionary)["name"]), str((st as Dictionary)["yield_text"])])
			_line(v, "Équipe : " + ", ".join(names), 18, UiTheme.TEXT)
		_line(v, str(d["status"]), 18, UiTheme.GREEN if bool(d["running"]) else UiTheme.ORANGE)
		if bool(d["running"]):
			v.add_child(_bar(float(d["ratio"]), UiTheme.GREEN, 12.0))
		if str(d["output_text"]) != "":
			_line(v, str(d["output_text"]), 17)
		var qi: int = 0
		for oq in d["queue"]:
			var od: Dictionary = oq
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var rv := VBoxContainer.new()
			rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(rv)
			rv.add_child(UiTheme.label("%s%s · %s" % ["▶ " if bool(od["current"]) else "%d. " % (qi + 1), str(od["title"]), str(od["count_text"])], 20, UiTheme.TEXT, 4))
			_stock_lines(rv, od["inputs"])
			var idx: int = int(od["index"])
			row.add_child(_btn("✕", UiTheme.RED, 56, 48, func() -> void: remove_order_pressed.emit(li, idx), 20))
			v.add_child(row)
			qi += 1
		if bool(d["can_add"]):
			v.add_child(UiTheme.label("Ajouter à la file (%s) :" % ("en continu" if _count_sel == 0 else "%d cycle%s" % [_count_sel, "s" if _count_sel > 1 else ""]), 18, UiTheme.TEXT_SOFT, 3))
			for r2 in b["recipes"]:
				var rd2: Dictionary = r2
				var ridx: int = int(rd2["idx"])
				var rb: Button = _btn("+ %s%s" % [str(rd2["short"]), "  (%s)" % _needs_text(rd2["inputs"]) if not (rd2["inputs"] as Array).is_empty() else ""], UiTheme.BLUE, 0, 48, func() -> void: queue_pressed.emit(li, ridx, _count_sel), 17)
				v.add_child(rb)
		else:
			_line(v, "File pleine : retire une commande (✕) pour en ajouter.", 16, UiTheme.TEXT_SOFT)
		_right.add_child(card)
	_right.add_child(UiTheme.label("Stock de la société", 24, UiTheme.GOLD, 4))
	_stock_rows()


func _stock_rows() -> void:
	var list: Array = _info.get("stock", [])
	if list.is_empty():
		_right.add_child(UiTheme.label("Aucun produit en stock.", 20, UiTheme.TEXT_SOFT, 3))
	for e in list:
		var d: Dictionary = e
		var card: PanelContainer = _card()
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label("%s  × %d" % [str(d["name"]), int(d["qty"])], 24, UiTheme.TEXT, 5))
		var rel: String = str(d["relation"])
		v.add_child(UiTheme.label(("%s · " % rel if rel != "" else "") + "cours %s" % str(d["price_text"]), 17, UiTheme.GOLD if rel != "" else UiTheme.TEXT_SOFT, 3))
		var pid: String = str(d["id"])
		var sell: Button = _btn("VENDRE", UiTheme.ORANGE, 150, 52, func() -> void: sell_pressed.emit(pid), 19)
		sell.disabled = int(d["qty"]) <= 0
		sell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(sell)
		_right.add_child(card)


# --- Améliorations -----------------------------------------------------------------------------

func _sec_upgrade(b: Dictionary) -> void:
	if bool(b["upgrading"]):
		var wc: PanelContainer = _card(Color(0.3, 0.24, 0.08))
		var wv := VBoxContainer.new()
		wc.add_child(wv)
		wv.add_child(UiTheme.label("Travaux en cours · niveau %d" % int(b["upgrade_to"]), 26, UiTheme.GOLD, 5))
		_line(wv, "%s · la production est à l'arrêt pendant les travaux." % str(b["upgrade_left_text"]), 19, UiTheme.TEXT)
		wv.add_child(_bar(float(b["up_ratio"]), UiTheme.GOLD, 16.0))
		_right.add_child(wc)
	for l in b["levels"]:
		var d: Dictionary = l
		var card: PanelContainer = _card(UiTheme.NAVY_LIGHT.darkened(0.3) if bool(d["current"]) else UiTheme.NAVY_DARK)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		card.add_child(h)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label("Niveau %d%s" % [int(d["level"]), "  ·  ACTUEL" if bool(d["current"]) else ""], 26, UiTheme.GOLD if bool(d["current"]) else UiTheme.TEXT, 5))
		var extra: String = "" if int(d["level"]) == 1 else " · société niveau %d · travaux %s" % [int(d["min_level"]), str(d["hours_text"])]
		_line(v, "Production ×%s%s" % [str(d["mult_text"]), extra], 18)
		_line(v, str(d["look"]), 17, UiTheme.TEXT_SOFT)
		if bool(d["reached"]):
			h.add_child(UiTheme.chip("ATTEINT", UiTheme.GREEN, 20))
		elif bool(d["building"]):
			h.add_child(UiTheme.chip("EN TRAVAUX", UiTheme.GOLD, 20))
		elif bool(d["next"]):
			var btn: Button = _btn("AMÉLIORER · %s" % str(d["cost_text"]), UiTheme.GREEN if bool(d["ok"]) else UiTheme.GREY, 270, 60, func() -> void: upgrade_pressed.emit(), 20)
			btn.disabled = not bool(d["ok"])
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(btn)
		elif not bool(d["current"]):
			h.add_child(UiTheme.chip(str(d["cost_text"]), UiTheme.GREY, 20))
		_right.add_child(card)
	var up: Dictionary = b["upgrade"]
	if not up.is_empty():
		_right.add_child(UiTheme.label(str(up["note"]), 19, UiTheme.TEXT_SOFT if bool(up["ok"]) else UiTheme.ORANGE, 3))


# --- Entreprise (stats) ------------------------------------------------------------------------

func _sec_stats() -> void:
	for sec in _info.get("stats", []):
		var d: Dictionary = sec
		var card: PanelContainer = _card()
		var v := VBoxContainer.new()
		card.add_child(v)
		v.add_child(UiTheme.label(str(d["title"]), 24, UiTheme.GOLD, 5))
		for r in d["rows"]:
			var row := HBoxContainer.new()
			v.add_child(row)
			var k: Label = UiTheme.label(str((r as Array)[0]), 20, UiTheme.TEXT_SOFT, 3)
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(k)
			row.add_child(UiTheme.label(str((r as Array)[1]), 20, UiTheme.TEXT, 4))
		_right.add_child(card)


# --- Parcelles ---------------------------------------------------------------------------------

func _sec_parcels() -> void:
	for e in _info.get("parcels", []):
		var d: Dictionary = e
		var card: PanelContainer = _card(UiTheme.NAVY_LIGHT.darkened(0.3) if bool(d["current"]) else UiTheme.NAVY_DARK)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)
		h.add_child(UiIcon.badge(str(d["rarity"]), d["rarity_color"], 54))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label(str(d["title"]), 24, UiTheme.TEXT, 5))
		_line(v, "%s · %s" % [str(d["region"]), str(d["summary"])], 17)
		var pid: int = int(d["id"])
		if bool(d["current"]):
			h.add_child(UiTheme.chip("ICI", UiTheme.GOLD, 20))
		else:
			var ob: Button = _btn("OUVRIR", UiTheme.BLUE, 150, 52, func() -> void: parcel_picked.emit(pid), 19)
			ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(ob)
		_right.add_child(card)
	if (_info.get("parcels", []) as Array).is_empty():
		_right.add_child(UiTheme.label("Tu ne possèdes aucune parcelle.", 20, UiTheme.TEXT_SOFT, 3))


# --- Terrain nu / libre ------------------------------------------------------------------------

func _sec_zone() -> void:
	var i: Dictionary = _info
	var c: PanelContainer = _card()
	var v := VBoxContainer.new()
	c.add_child(v)
	v.add_child(UiTheme.label("Terrain libre", 26, UiTheme.GOLD, 5))
	for r in i.get("rows", []):
		_line(v, "%s : %s" % [str((r as Array)[1]), str((r as Array)[2])], 20, UiTheme.TEXT)
	_right.add_child(c)
	var act: String = str(i.get("action", "blocked"))
	if act == "acquire":
		_right.add_child(_btn("ACHETER · %s" % str(i["price_text"]), UiTheme.GREEN, 0, 64, func() -> void: action_pressed.emit("acquire"), 22))
	elif act == "bid":
		_right.add_child(_btn("ENCHÉRIR · %s" % str(i["price_text"]), UiTheme.ORANGE, 0, 64, func() -> void: action_pressed.emit("bid"), 22))
	else:
		_right.add_child(UiTheme.label(str(i.get("blocked_text", "")), 20, UiTheme.ORANGE, 3))
	_right.add_child(UiTheme.label("Possibilités après acquisition", 22, UiTheme.GOLD, 4))
	for e in i.get("buildable", []):
		var d: Dictionary = e
		var card: PanelContainer = _card()
		var bv := VBoxContainer.new()
		card.add_child(bv)
		bv.add_child(UiTheme.label("%s · %s" % [str(d["name"]), str(d["cost_text"])], 24, UiTheme.TEXT, 4))
		_line(bv, str(d["recipe_text"]), 18)
		_right.add_child(card)


func _sec_build() -> void:
	var list: Array = _info["buildable"]
	if list.is_empty():
		_right.add_child(UiTheme.label("Aucun bâtiment constructible ici.", 22, UiTheme.TEXT_SOFT, 3))
	for e in list:
		var d: Dictionary = e
		var card: PanelContainer = _card()
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label(str(d["name"]), 26, UiTheme.TEXT, 5))
		_line(v, str(d["recipe_text"]), 18)
		var bid: String = str(d["id"])
		var can: bool = bool(d["available"]) and bool(d["level_ok"]) and bool(d["affordable"])
		var label: String
		if not bool(d["available"]):
			label = "BIENTÔT"
		elif not bool(d["level_ok"]):
			label = "NIVEAU %d REQUIS" % int(d["level"])
		else:
			label = "CONSTRUIRE · %s" % str(d["cost_text"])
		var b: Button = _btn(label, UiTheme.GREEN if can else UiTheme.GREY, 280, 60, func() -> void: build_pressed.emit(bid), 20)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = not can
		h.add_child(b)
		_right.add_child(card)


# --- Bâtiments d'entreprise (emplacements de la parcelle) ----------------------------------------

func _hq_entry(kind: String) -> Dictionary:
	for h in _info.get("hq_list", []):
		if str((h as Dictionary)["kind"]) == kind:
			return h
	return {}


## Emplacement libre : choix du bâtiment d'entreprise à y construire (un exemplaire de chaque par entreprise).
func _sec_hqbuild() -> void:
	_line(_right, "Construis un bâtiment d'entreprise ici. Ses bonus profitent à toutes les parcelles de l'entreprise.", 19)
	var any: bool = false
	for h in _info.get("hq_list", []):
		var d: Dictionary = h
		if bool(d["placed"]):
			continue
		any = true
		var card: PanelContainer = _card()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UiTheme.label(str(d["name"]), 26, UiTheme.TEXT, 5))
		_line(v, str(d["desc"]), 17)
		_line(v, "Niveau 1 : %s" % str(d["bonus_next"]), 17, UiTheme.GREEN)
		if str(d["note"]) != "":
			_line(v, str(d["note"]), 17, UiTheme.ORANGE)
		var kind: String = str(d["kind"])
		var slot: int = hq_slot
		var b: Button = _btn("CONSTRUIRE · %s · %s" % [str(d["cost_text"]), str(d["hours_text"])], UiTheme.GREEN if bool(d["can"]) else UiTheme.GREY, 280, 64, func() -> void: hq_build_pressed.emit(slot, kind), 19)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = not bool(d["can"])
		row.add_child(b)
		_right.add_child(card)
	if not any:
		_right.add_child(UiTheme.label("Les trois bâtiments d'entreprise sont déjà construits.", 22, UiTheme.TEXT_SOFT, 3))


## Fiche d'un bâtiment d'entreprise posé sur l'emplacement : état, bonus, table des niveaux et amélioration.
func _sec_hq() -> void:
	var pads: Array = _info.get("hq_pads", [])
	if hq_slot < 0 or hq_slot >= pads.size() or (pads[hq_slot] as Dictionary).is_empty():
		return
	var d: Dictionary = _hq_entry(str((pads[hq_slot] as Dictionary)["kind"]))
	if d.is_empty():
		return
	var card: PanelContainer = _card()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	v.add_child(UiTheme.label("%s · niveau %d/%d" % [str(d["name"]), int(d["level"]), int(d["max"])], 28, UiTheme.GOLD, 5))
	_line(v, str(d["desc"]), 18)
	_line(v, "Effet actuel : %s" % str(d["bonus_now"]), 20, UiTheme.TEXT)
	if str(d["bonus_next"]) != "":
		_line(v, "Niveau suivant : %s" % str(d["bonus_next"]), 20, UiTheme.GREEN)
	if bool(d["building"]):
		v.add_child(_bar(float(d["ratio"]), UiTheme.GOLD, 16.0))
	if str(d["note"]) != "":
		_line(v, str(d["note"]), 19, UiTheme.GOLD if bool(d["building"]) else UiTheme.ORANGE)
	_right.add_child(card)
	if str(d["cost_text"]) != "" and not bool(d["building"]):
		var kind: String = str(d["kind"])
		var up: Button = _btn("AMÉLIORER · %s · %s" % [str(d["cost_text"]), str(d["hours_text"])], UiTheme.GREEN if bool(d["can"]) else UiTheme.GREY, 0, 64, func() -> void: hq_upgrade_pressed.emit(kind), 22)
		up.disabled = not bool(d["can"])
		_right.add_child(up)
	var lc: PanelContainer = _card()
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	lc.add_child(lv)
	lv.add_child(UiTheme.label("Niveaux", 22, UiTheme.GOLD, 4))
	for l in d["levels"]:
		var ld: Dictionary = l
		var col: Color = UiTheme.GREEN if bool(ld["reached"]) else (UiTheme.GOLD if bool(ld["next"]) else UiTheme.TEXT_SOFT)
		_line(lv, "%s Niv. %d — %s" % ["✔" if bool(ld["reached"]) else "•", int(ld["lv"]), str(ld["text"])], 17, col)
	_right.add_child(lc)


# --- Employés ----------------------------------------------------------------------------------

func _sec_team(b: Dictionary) -> void:
	var n_lines: int = (b["lines"] as Array).size()
	var free_posts: int = 0
	for post in b["posts"]:
		var p: Dictionary = post
		if p.is_empty():
			free_posts += 1
			continue
		var card: PanelContainer = _card()
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		card.add_child(h)
		h.add_child(UiIcon.badge(str(p["rarity"]), p["rarity_color"], 60))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		v.add_child(line)
		line.add_child(UiTheme.label(str(p["name"]), 26, UiTheme.TEXT, 5))
		line.add_child(UiTheme.chip(str(p["spec_name"]), p["spec_color"], 16))
		line.add_child(UiTheme.chip("Ligne %d" % (int(p["line"]) + 1), UiTheme.GOLD, 16))
		v.add_child(UiTheme.label("%s · salaire %s" % [str(p["yield_text"]), str(p["wage_text"])], 18, UiTheme.GREEN if not bool(p["suspended"]) else UiTheme.RED, 3))
		_line(v, "Compétences : %s" % str(p.get("skills_text", "")), 16)
		var eid: int = int(p["id"])
		var col := VBoxContainer.new()
		h.add_child(col)
		if n_lines > 1:
			var mv := HBoxContainer.new()
			mv.add_theme_constant_override("separation", 6)
			col.add_child(mv)
			for li in n_lines:
				if li == int(p["line"]):
					continue
				var l2: int = li
				mv.add_child(_btn("→ L%d" % (l2 + 1), UiTheme.BLUE, 76, 44, func() -> void: assign_pressed.emit(eid, l2), 17))
		col.add_child(_btn("LIBÉRER", UiTheme.ORANGE, 140, 48, func() -> void: unassign_pressed.emit(eid), 19))
		_right.add_child(card)
	if free_posts > 0:
		var empty: PanelContainer = _card(Color(0.1, 0.16, 0.3))
		empty.add_child(UiTheme.label("%d poste%s libre%s : choisis un employé ci-dessous (et sa ligne)." % [free_posts, "s" if free_posts > 1 else "", "s" if free_posts > 1 else ""], 20, UiTheme.TEXT_SOFT, 3))
		_right.add_child(empty)
	_line(_right, "Tous les employés sur une même ligne la rendent plus rapide (rendements dégressifs) ; un par ligne permet de lancer plusieurs productions. Plus de niveaux = plus de postes et de lignes.", 16)
	_right.add_child(UiTheme.label("Employés disponibles · classés par rendement ici (★ = spécialiste)", 22, UiTheme.GOLD, 4))
	_right.add_child(FilterBar.build(_info.get("filters", []), _filter, func(id: String) -> void:
		_filter = id
		_render()))
	var n: int = 0
	for e in _info.get("pool", []):
		var d: Dictionary = e
		if _filter != "" and str(d["family"]) != _filter:
			continue
		n += 1
		var row: PanelContainer = _card()
		var h2 := HBoxContainer.new()
		h2.add_theme_constant_override("separation", 12)
		row.add_child(h2)
		h2.add_child(UiIcon.badge(str(d["rarity"]), d["rarity_color"], 50))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h2.add_child(info)
		var line2 := HBoxContainer.new()
		line2.add_theme_constant_override("separation", 10)
		info.add_child(line2)
		line2.add_child(UiTheme.label(("★ " if bool(d["star"]) else "") + str(d["name"]), 24, UiTheme.TEXT, 5))
		line2.add_child(UiTheme.chip(str(d["spec_name"]), d["spec_color"], 15))
		info.add_child(UiTheme.label("%s · %s" % [str(d["where"]), str(d["wage_text"])], 17, UiTheme.TEXT_SOFT, 3))
		h2.add_child(UiTheme.label("%d %%" % int(d["yield_pct"]), 30, UiTheme.GOLD, 6))
		var eid2: int = int(d["id"])
		var full: bool = int(b["free_slots"]) <= 0
		if n_lines == 1:
			var assign: Button = _btn("AFFECTER", UiTheme.GREEN, 150, 52, func() -> void: assign_pressed.emit(eid2, 0), 19)
			assign.disabled = full
			h2.add_child(assign)
		else:
			var lb := HBoxContainer.new()
			lb.add_theme_constant_override("separation", 6)
			h2.add_child(lb)
			for li2 in n_lines:
				var l3: int = li2
				var ab: Button = _btn("L%d" % (l3 + 1), UiTheme.GREEN, 62, 52, func() -> void: assign_pressed.emit(eid2, l3), 19)
				ab.disabled = full
				lb.add_child(ab)
		_right.add_child(row)
	if n == 0:
		_right.add_child(UiTheme.label("Aucun employé disponible dans cette catégorie.", 20, UiTheme.TEXT_SOFT, 3))
		_right.add_child(_btn("ALLER AU MARCHÉ POUR RECRUTER", UiTheme.TEAL, 0, 56, func() -> void: market_pressed.emit(), 20))
