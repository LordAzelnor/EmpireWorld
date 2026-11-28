class_name ParcelView
extends Control
## Vue de la parcelle (remplace la carte du monde) : le terrain autour de l'entreprise avec le bâtiment au
## centre (ParcelScene), et à droite le panneau du menu choisi en bas :
## Production · Employés · Améliorations · Entreprise (stats) · Parcelles · (Construire / Terrain).
## Affichage pur : main.gd fournit les données (refresh, voir `_parcel_view_info`) et traite les signaux.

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
signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, line: int)
signal return_pressed()

var section: String = "production"
var hq_slot: int = -1               # emplacement d'entreprise sélectionné (sections hq / hqbuild)
var _info: Dictionary = {}
var _filter: String = ""
var _qty_text: String = "100"      # quantité saisie pour la commande ajoutée (unités du produit)
var _add_cont: bool = false        # commande « en continu »
var _qty_edit: LineEdit = null
var _prev_box: VBoxContainer = null  # contreparties affichées sous la quantité (reconstruites à chaque frappe)
var _add_btn: Button = null
var _add_focus: bool = false
var _add_caret: int = 0
var _left: VBoxContainer
var _right: VBoxContainer
var _section_title: Label
var _scene: ParcelScene
var _head: HBoxContainer
var _status_box: VBoxContainer
var _k: float = 1.0                 # 1 sur grand écran, 1/échelle sur écran compact
var _compact: bool = false
var _sel_line: int = 0              # ligne résumée dans le panneau de production
var _view: String = "prod"          # prod | sale | flow : les trois vues de l'exploitation
var _prod: String = ""              # produit ouvert dans « Stock et ventes »
var _lock: Dictionary = {}          # rayon imposé (arrivée depuis un emplacement précis) : {parcel_id, line}
var _flow_sel: Dictionary = {"prod": "", "line": -1, "target": ""}
var _hist: Array = []               # contextes précédents pour « Retour »
var _can_return: bool = false       # ouvert depuis le flux d'une autre parcelle
var _return_line: int = -1          # ligne à retrouver après l'affectation d'un employé
var _add_open: bool = false
var _add_recipe: int = 0
var _focus_rack: int = -1
var _scroll_top: bool = false
var _sel_head: Control = null       # en-tête de la ligne dépliée (pour l'amener à l'écran)
var _sale_drafts: Dictionary = {}   # produit → saisie (quantité, prix, canal) conservée entre deux ticks
var _sheet: ProductSheet = null
var _scroll: ScrollContainer
var _help_slot: VBoxContainer


## Emplacement réel de l'aide du tutoriel dans le panneau de droite (jamais par-dessus le menu du bas).
func help_slot() -> VBoxContainer:
	return _help_slot


func _s(px: float) -> int:
	return int(round(px * _k))


func _init() -> void:
	var win: Vector2 = UiTheme.window_size()
	if win.x > 0.0:
		_compact = win.x < 1100.0
		_k = (1.0 / maxf(minf(win.x / 1920.0, win.y / 1080.0), 0.1)) if _compact else 1.0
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
	rpanel.custom_minimum_size = Vector2(360.0 * _k if _compact else 660.0, 0)
	rpanel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, _s(16)))
	cols.add_child(rpanel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rpanel.add_child(rv)
	_section_title = UiTheme.a_label("", _s(11 if _compact else 20), UiTheme.A_ACTION, true)
	rv.add_child(_section_title)
	var scroll := ScrollContainer.new()
	_scroll = scroll
	UiTheme.touch_scroll(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	var rpad := MarginContainer.new()
	rpad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rpad.add_theme_constant_override("margin_right", _s(12 if _compact else 20))
	scroll.add_child(rpad)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	rpad.add_child(_right)
	_help_slot = VBoxContainer.new()
	rv.add_child(_help_slot)


## Sections : production, team, upgrade, stats, parcels (bâtiment construit) ; build, stats, parcels (terrain nu
## possédé) ; zone, parcels (parcelle libre).
func set_section(id: String) -> void:
	_hist.clear()
	_return_line = -1
	_lock = {}
	_scroll_top = true
	section = id
	_render()
	section_changed.emit()


func refresh(info: Dictionary) -> void:
	_info = info
	# Après « Affecter un employé » : retour automatique à la ligne concernée dès que l'affectation a eu lieu.
	if _return_line >= 0 and section == "team" and info.has("building"):
		var lines: Array = (info["building"] as Dictionary).get("lines", [])
		if _return_line < lines.size() and not ((lines[_return_line] as Dictionary)["staff"] as Array).is_empty() and not _hist.is_empty():
			go_back()
			return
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
	var keep_scroll: int = _scroll.scroll_vertical if _scroll != null and not _scroll_top else 0
	_scroll_top = false
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.capture_focus()
	_sheet = null
	_add_focus = _qty_edit != null and is_instance_valid(_qty_edit) and _qty_edit.has_focus()
	_add_caret = _qty_edit.caret_column if _add_focus else 0
	_qty_edit = null
	_prev_box = null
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
	if section == "production" or section == "team":
		_back_bar()
	match section:
		"zone":
			_section_title.text = "Terrain"
			_sec_zone()
		"build":
			_section_title.text = "Construction"
			_sec_build()
		"team":
			_section_title.text = "Employés · %s" % str(i["building"]["team_text"])
			_sec_team(i["building"])
		"upgrade":
			_section_title.text = "Améliorations"
			_sec_upgrade(i["building"])
		"hqbuild":
			_section_title.text = "Emplacement %d" % (hq_slot + 1)
			_sec_hqbuild()
		"hq":
			_section_title.text = "Bâtiment d'entreprise"
			_sec_hq()
		"stats":
			_section_title.text = "L'entreprise"
			_sec_stats()
		"parcels":
			_section_title.text = "Mes parcelles"
			_sec_parcels()
		_:
			_section_title.text = {"sale": "Stock et ventes", "flow": "Vue des flux"}.get(_view, "Rayons" if i.has("sales_lines") else "Production")
			_sec_production(i["building"])
	if str(_section_title.text) != "":
		_section_title.text = "%s  /  %s" % [str(_section_title.text).to_upper(), str(i["title"]).to_upper()]
	if keep_scroll > 0 and _scroll != null:
		_scroll.set_deferred("scroll_vertical", keep_scroll)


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

# --- Production · Stock et ventes · Vue des flux ---------------------------------------------------
# Trois vues reliées d'une même exploitation. Le contexte (ligne, produit, rayon) se garde d'une vue à l'autre ;
# « Retour » (ou Échap / retour Android) retrouve la vue précédente.

func _lbl(text: String, d: int, c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l: Label = UiTheme.a_label(text, UiTheme.fs(d, c), color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _abtn(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UiTheme.tap())
	UiTheme.atlas_button(b, role, UiTheme.tap(), UiTheme.fs(22, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _acard(accent: Color = UiTheme.A_BORDER) -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_BG, accent, 0, 4, UiTheme.sp(8) if _compact else 14))
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _vbox(parent: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(4) if _compact else 8)
	parent.add_child(v)
	return v


func _section_head(parent: Control, text: String) -> void:
	parent.add_child(_lbl(text.to_upper(), 20, 11, UiTheme.A_ACTION, true))


func _kv2(parent: Control, key: String, value: String, color: Color = UiTheme.A_TEXT) -> void:
	var r := HBoxContainer.new()
	var kl: Label = _lbl(key, 20, 11, UiTheme.A_SOFT)
	kl.size_flags_stretch_ratio = 1.0
	r.add_child(kl)
	var vl: Label = _lbl(value, 20, 11, color, true)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r.add_child(vl)
	parent.add_child(r)


## Contexte courant (pour « Retour » et le retour depuis un rayon d'une autre parcelle).
func context() -> Dictionary:
	return {"section": section, "view": _view, "prod": _prod, "line": _sel_line, "flow": _flow_sel.duplicate(), "lock": _lock.duplicate(), "rack": _focus_rack}


func _apply_ctx(c: Dictionary) -> void:
	section = str(c["section"])
	_view = str(c["view"])
	_prod = str(c["prod"])
	_sel_line = int(c["line"])
	_flow_sel = (c["flow"] as Dictionary).duplicate()
	_lock = (c["lock"] as Dictionary).duplicate()
	_focus_rack = int(c.get("rack", -1))
	_add_open = false
	_scroll_top = true


func restore(c: Dictionary) -> void:
	_apply_ctx(c)
	_hist.clear()
	_render()
	section_changed.emit()


func _push() -> void:
	_hist.append(context())


## Retour à la vue précédente (ligne, produit, flux) ; faux s'il n'y en a pas.
func go_back() -> bool:
	if _hist.is_empty():
		return false
	_return_line = -1
	_apply_ctx(_hist.pop_back())
	_render()
	section_changed.emit()
	return true


func set_can_return(v: bool) -> void:
	_can_return = v
	_render()


## Arrivée depuis « Voir le rayon » : ouvre la vue des emplacements en mettant l'emplacement en évidence.
## Ouvre la production sur une ligne précise et l'amène à l'écran (recherche « Voir la ligne »).
func focus_line(line: int) -> void:
	section = "production"
	_view = "prod"
	_hist.clear()
	_lock = {}
	_sel_line = line
	_add_open = false
	_scroll_top = true
	_render()
	section_changed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	if _sel_head != null and is_instance_valid(_sel_head) and _scroll != null:
		_scroll.ensure_control_visible(_sel_head)


func selected_line() -> int:
	return _sel_line


func focus_rack(line: int) -> void:
	section = "production"
	_view = "prod"
	_focus_rack = line
	_scroll_top = true
	_render()
	section_changed.emit()


func reset_qty(pid: String) -> void:
	(_sale_drafts.get(pid, {}) as Dictionary).erase("qty")


func _back_bar() -> void:
	if not _hist.is_empty():
		_right.add_child(_abtn("← Retour", "secondary", func() -> void: go_back()))
	elif _can_return and section == "production":
		_right.add_child(_abtn("← Retour à la vue précédente", "secondary", func() -> void: return_pressed.emit()))


func _tabs(_b: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.sp(4) if _compact else 8)
	_right.add_child(row)
	for e in [["prod", "Rayons" if _info.has("sales_lines") else "Production"], ["sale", "Stock et ventes"], ["flow", "Vue des flux"]]:
		var id: String = str((e as Array)[0])
		var btn := Button.new()
		btn.text = str((e as Array)[1])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, UiTheme.tap())
		UiTheme.atlas_button(btn, "primary" if _view == id else "secondary", UiTheme.tap(), UiTheme.fs(20, 11))
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.clip_text = true
		btn.pressed.connect(func() -> void:
			_view = id
			_hist.clear()
			_lock = {}
			_return_line = -1
			if id == "flow" and _prod != "":
				_flow_sel["prod"] = _prod
			_scroll_top = true
			_render())
		row.add_child(btn)


func _sec_production(b: Dictionary) -> void:
	_tabs(b)
	match _view:
		"sale":
			_view_sale()
		"flow":
			_view_flow()
		_:
			if _info.has("sales_lines"):
				_view_racks(b)
			else:
				_view_prod(b)


# --- Production : une file par ligne ---------------------------------------------------------------

func _state_text(d: Dictionary) -> String:
	match str(d["state"]):
		"running":
			return "En production · %d %%" % int(d["unit_pct"])
		"no_staff":
			return "En pause · aucun employé"
		"missing_input":
			return "En pause · %s manquant" % str(d["missing_name"])
		"storage_full":
			return "En pause · entrepôt plein"
		"energy":
			return "En attente d'énergie"
	return "File vide"


## « En continu », « 100 unités », ou « 42 / 100 unités » pour la commande en cours.
func _order_text(od: Dictionary, with_progress: bool = false) -> String:
	if int(od["left"]) < 0:
		return "En continu" + (" · %d produites" % int(od["made"]) if with_progress and int(od["made"]) > 0 else "")
	var total: int = int(od["total"])
	if with_progress:
		return "%d / %d unité%s" % [int(od["made"]), total, "s" if total > 1 else ""]
	return "%d unité%s" % [total, "s" if total > 1 else ""]


func _view_prod(b: Dictionary) -> void:
	var lines: Array = b["lines"]
	if lines.is_empty():
		return
	_sel_line = clampi(_sel_line, 0, lines.size() - 1)
	_right.add_child(_lbl("%s · %d ligne%s débloquée%s" % [str(b["name"]), lines.size(), "s" if lines.size() > 1 else "", "s" if lines.size() > 1 else ""], 20, 11, UiTheme.A_SOFT))
	for ln in lines:
		_line_card(b, ln)


func _line_card(b: Dictionary, d: Dictionary) -> void:
	var li: int = int(d["index"])
	var sel: bool = li == _sel_line
	var head: Button = _abtn("Ligne %d · %s" % [li + 1, _state_text(d)], "primary" if sel else "secondary", func() -> void:
		_sel_line = li
		_add_open = false
		_render())
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.clip_text = true
	_right.add_child(head)
	if sel:
		_sel_head = head
	if not sel:
		return
	var card: PanelContainer = _acard()
	_right.add_child(card)
	var v: VBoxContainer = _vbox(card)
	var queue: Array = d["queue"]
	var state: String = str(d["state"])
	var staff_names: PackedStringArray = PackedStringArray()
	for st in d["staff"]:
		staff_names.append(str((st as Dictionary)["name"]))
	# 1. En cours
	_section_head(v, "En cours")
	if queue.is_empty():
		v.add_child(_lbl("Aucune production : la file est vide, la ligne reste à l'arrêt tant que tu n'ajoutes pas de commande.", 21, 12, UiTheme.A_WARN))
	else:
		var cur: Dictionary = queue[0]
		v.add_child(_lbl("%s · %s" % [str(cur["product"]), _order_text(cur, true)], 26, 14, UiTheme.A_TEXT, true))
		if int(d["rate_milli"]) > 0:
			_kv2(v, "Vitesse", "1 %s toutes les %s" % [str(d["amount_name"]), ProductionRules.real_text(float(d["unit_secs"]))])
			v.add_child(_lbl(str(d["output_text"]), 19, 11, UiTheme.A_SOFT))
			_kv2(v, "Bonus de production", "×%s" % str(snappedf(float(int(d["mult"])) / 1000.0, 0.01)).replace(".", ","))
			v.add_child(_lbl("Équipe, manager, siège et niveau du bâtiment : ils accélèrent la production.", 18, 10, UiTheme.A_SOFT))
		else:
			_kv2(v, "Vitesse", "aucune équipe : production en pause")
		var bar_col: Color = UiTheme.A_ACTION if state == "running" else UiTheme.A_LOCKED
		var bh: float = float(UiTheme.sp(6) if _compact else 12)
		_kv2(v, "Unité en cours", "%d %%" % int(d["unit_pct"]))
		v.add_child(_bar(float(int(d["unit_pct"])) / 100.0, bar_col, bh))
		if int(cur["left"]) > 0:
			_kv2(v, "Commande", "%d / %d unités (%d %%)" % [int(cur["made"]), int(cur["total"]), int(float(d["order_ratio"]) * 100.0)])
			v.add_child(_bar(float(d["order_ratio"]), bar_col, bh))
			if float(d["unit_secs"]) > 0.0:
				var rest_u: float = float(int(cur["left"])) - float(int(d["unit_pct"])) / 100.0
				_kv2(v, "Temps restant", "≈ %s" % ProductionRules.real_text(rest_u * float(d["unit_secs"])))
		_kv2(v, "Équipe", ", ".join(staff_names) if not staff_names.is_empty() else "Aucun employé")
		_pause_banner(v, d, li)
		v.add_child(_abtn("Arrêter l'ordre en cours", "secondary", func() -> void: remove_order_pressed.emit(li, 0)))
		v.add_child(_lbl("Les unités déjà produites restent en stock ; seuls les intrants de l'unité en cours sont rendus.", 18, 10, UiTheme.A_SOFT))
	# 2. À suivre
	_section_head(v, "À suivre")
	if queue.size() <= 1:
		if queue.is_empty():
			v.add_child(_lbl("Rien : la ligne ne fera rien tant que la file est vide.", 20, 11, UiTheme.A_SOFT))
		elif int((queue[0] as Dictionary)["left"]) < 0:
			v.add_child(_lbl("Rien après : « %s » continue en boucle jusqu'à ce que tu ajoutes une commande." % str((queue[0] as Dictionary)["product"]), 20, 11, UiTheme.A_SOFT))
		else:
			v.add_child(_lbl("Rien après : la ligne s'arrêtera quand les %d unités seront produites (file vide)." % int((queue[0] as Dictionary)["total"]), 20, 11, UiTheme.A_SOFT))
	else:
		for k in range(1, queue.size()):
			var od: Dictionary = queue[k]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", UiTheme.sp(6) if _compact else 10)
			v.add_child(row)
			var tl: Label = _lbl("%d. %s · %s" % [k, str(od["product"]), _order_text(od)], 21, 12, UiTheme.A_TEXT, true)
			row.add_child(tl)
			var oi: int = int(od["index"])
			var rm: Button = _abtn("Retirer", "secondary", func() -> void: remove_order_pressed.emit(li, oi))
			row.add_child(rm)
		if int((queue[0] as Dictionary)["left"]) < 0:
			v.add_child(_lbl("« %s » en continu cède la place à la commande suivante dès que son unité en cours est terminée." % str((queue[0] as Dictionary)["product"]), 18, 10, UiTheme.A_SOFT))
	# 3. Ajouter une commande
	_section_head(v, "Ajouter une commande")
	if not bool(d["can_add"]):
		v.add_child(_lbl("File pleine : %d commandes sur %d. Retire une commande en attente pour en ajouter. Ce n'est pas un blocage de la production." % [queue.size(), int(d["max_queue"])], 20, 11, UiTheme.A_WARN))
	elif not _add_open:
		var add_btn: Button = _abtn("Ajouter une commande (%d/%d)" % [queue.size(), int(d["max_queue"])], "primary", func() -> void:
			_add_open = true
			_render())
		add_btn.set_meta("tut", "add_order")
		v.add_child(add_btn)
	else:
		_add_form(v, b, d)


func _pause_banner(parent: Control, d: Dictionary, li: int) -> void:
	var state: String = str(d["state"])
	if state == "running":
		return
	var cause: String = ""
	var act: String = ""
	var cb: Callable
	match state:
		"no_staff":
			cause = "Aucun employé affecté à cette ligne."
			act = "Affecter un employé"
			cb = func() -> void:
				_push()
				_return_line = li
				_goto_section("team")
		"missing_input":
			cause = "%s manquant : il en manque %d pour la recette en cours." % [str(d["missing_name"]), int(d["missing_qty"])]
			act = "Voir le stock"
			var mid: String = str(d["missing_id"])
			cb = func() -> void:
				_push()
				_view = "sale"
				_prod = mid
				_lock = {}
				_scroll_top = true
				_render()
		"storage_full":
			cause = "Entrepôt plein : aucune place pour le prochain lot."
			act = "Voir le stock"
			cb = func() -> void:
				_push()
				_view = "sale"
				_prod = ""
				_lock = {}
				_scroll_top = true
				_render()
		"energy":
			cause = str(d["status"])
	if cause == "":
		return
	var card: PanelContainer = _acard(UiTheme.A_WARN)
	parent.add_child(card)
	var v: VBoxContainer = _vbox(card)
	v.add_child(_lbl("En pause · " + cause, 21, 12, UiTheme.A_WARN, true))
	if act != "":
		var act_btn: Button = _abtn(act, "primary", cb)
		if state == "no_staff":
			act_btn.set_meta("tut", "goto_team")
		v.add_child(act_btn)


func _goto_section(id: String) -> void:
	section = id
	_scroll_top = true
	_render()
	section_changed.emit()


func _effect_text(d: Dictionary, recipe_name: String, count: int) -> String:
	var queue: Array = d["queue"]
	var cond: String = " (sous réserve des intrants, de l'énergie et de la place en entrepôt)"
	if queue.is_empty():
		if (d["staff"] as Array).is_empty():
			return "« %s » attendra qu'un employé soit affecté à cette ligne." % recipe_name
		return "« %s » démarre tout de suite sur cette ligne%s." % [recipe_name, cond]
	var head: Dictionary = queue[0]
	if int(head["left"]) < 0 and queue.size() == 1:
		return "« %s » démarrera dès que l'unité de « %s » en cours sera terminée%s. La production continue de « %s » s'arrête alors." % [recipe_name, str(head["product"]), cond, str(head["product"])]
	var last: Dictionary = queue[queue.size() - 1]
	var tail: String = ""
	if count == 0:
		tail = " Une fois en tête, elle tournera en continu."
	return "« %s » sera en position %d de la file, après « %s ».%s" % [recipe_name, queue.size(), str(last["product"]), tail]


## Quantité saisie : entier de 1 à MAX_ORDER_UNITS, sinon -1.
func _parsed_qty() -> int:
	var t: String = _qty_text.strip_edges()
	if not t.is_valid_int():
		return -1
	var n: int = int(t)
	return n if n >= 1 and n <= ProductionRules.MAX_ORDER_UNITS else -1


func _qedit(text: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.custom_minimum_size = Vector2(0, UiTheme.tap())
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	e.select_all_on_focus = false
	e.add_theme_font_size_override("font_size", UiTheme.fs(24, 13))
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	e.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	e.add_theme_stylebox_override("normal", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, 10))
	var f: StyleBoxFlat = UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_FOCUS, 0, 4, 10)
	f.set_border_width_all(2)
	e.add_theme_stylebox_override("focus", f)
	return e


func _energy_txt(milli: int) -> String:
	return str(snappedf(float(milli) / 1000.0, 0.1)).replace(".", ",")


## Contreparties de la quantité saisie, juste sous le champ : intrants, énergie, produits obtenus, durée.
func _fill_preview(d: Dictionary, rec: Dictionary) -> void:
	if _prev_box == null or not is_instance_valid(_prev_box):
		return
	for c in _prev_box.get_children():
		c.queue_free()
	var raw: Dictionary = rec["raw"]
	var q_u: int = int(rec["batch"])
	var mult: int = int(d["mult"])
	var tick_s: float = float(_info.get("tick_s", 150.0))
	var n: int = _parsed_qty()
	if not _add_cont and n < 0:
		_prev_box.add_child(_lbl("Saisis un nombre entier d'unités, de 1 à %d." % ProductionRules.MAX_ORDER_UNITS, 20, 11, UiTheme.A_WARN))
		return
	var eff_mult: int = mult if mult > 0 else 1000
	var outs: Array = rec["outputs"]
	var out_name: String = str((outs[0] as Dictionary)["name"]) if not outs.is_empty() else str(rec["short"])
	if _add_cont:
		var per_h: int = ProductionRules.units_per_hour_milli(raw, eff_mult)   # unités / heure de jeu, en millièmes
		_prev_box.add_child(_lbl("Contreparties par heure de jeu", 20, 11, UiTheme.A_ACTION, true))
		for i in raw.get("inputs", []):
			var need_h: float = float(int((i as Dictionary)["qty"])) * float(per_h) / 1000.0 / float(q_u)
			_prev_box.add_child(_lbl("− %s %s" % [str(snappedf(need_h, 0.1)).replace(".", ","), _pname(rec, str((i as Dictionary)["product"]))], 20, 11, UiTheme.A_TEXT))
		_prev_box.add_child(_lbl("+ %s %s" % [str(snappedf(float(per_h) / 1000.0, 0.1)).replace(".", ","), out_name], 20, 11, UiTheme.A_TEXT, true))
		var e_h: float = float(int(rec["energy_cycle"])) * float(per_h) / 1000.0 / float(q_u)
		_prev_box.add_child(_lbl("⚡ %s d'énergie commune" % str(snappedf(e_h, 0.1)).replace(".", ","), 20, 11, UiTheme.A_SOFT))
		_prev_box.add_child(_lbl("1 %s toutes les %s" % [out_name, ProductionRules.real_text(float(ProductionRules.unit_milli_hours(raw, eff_mult)) / 1000.0 * tick_s)], 20, 11, UiTheme.A_SOFT))
	else:
		_prev_box.add_child(_lbl("Contreparties pour %d × %s" % [n, out_name], 20, 11, UiTheme.A_ACTION, true))
		for i in ProductionRules.inputs_for(raw, n, 0):
			var pid: String = str((i as Dictionary)["product"])
			var have: int = 0
			for ri in rec["inputs"]:
				if str((ri as Dictionary)["id"]) == pid:
					have = int((ri as Dictionary)["have"])
			var ok: bool = have >= int((i as Dictionary)["qty"])
			_prev_box.add_child(_lbl("− %d %s · stock %d%s" % [int((i as Dictionary)["qty"]), _pname(rec, pid), have, "" if ok else " (la production attendra le reste)"], 20, 11, UiTheme.A_TEXT if ok else UiTheme.A_WARN))
		var e_tot: int = (n * int(rec["energy_cycle"]) * 1000 + q_u - 1) / q_u
		_prev_box.add_child(_lbl("⚡ %s d'énergie commune (prélevée unité par unité)" % _energy_txt(e_tot), 20, 11, UiTheme.A_SOFT))
		for o in raw["outputs"]:
			var got: int = n * int((o as Dictionary)["qty"]) / q_u
			if got > 0:
				_prev_box.add_child(_lbl("+ %d %s" % [got, _pname(rec, str((o as Dictionary)["product"]))], 21, 12, UiTheme.A_TEXT, true))
		var mh: int = ProductionRules.unit_milli_hours(raw, eff_mult) * n
		_prev_box.add_child(_lbl("Durée ≈ %s de jeu · ≈ %s réel" % [ProductionRules.duration_text(mh), ProductionRules.real_text(ProductionRules.real_seconds(mh, tick_s))], 20, 11, UiTheme.A_TEXT))
		_prev_box.add_child(_lbl("1 %s toutes les %s" % [out_name, ProductionRules.real_text(float(ProductionRules.unit_milli_hours(raw, eff_mult)) / 1000.0 * tick_s)], 19, 10, UiTheme.A_SOFT))
	if mult > 0:
		_prev_box.add_child(_lbl("Bonus d'équipe, de manager, de siège et de niveau : ×%s (déjà compté, il accélère la production)." % str(snappedf(float(mult) / 1000.0, 0.01)).replace(".", ","), 18, 10, UiTheme.A_SOFT))
	else:
		_prev_box.add_child(_lbl("Aucun employé sur la ligne : durée calculée sans bonus, la production démarrera avec l'équipe.", 18, 10, UiTheme.A_WARN))


## Nom d'un produit d'après la fiche de recette (intrants et sorties).
func _pname(rec: Dictionary, pid: String) -> String:
	for i in rec["inputs"]:
		if str((i as Dictionary)["id"]) == pid:
			return str((i as Dictionary)["name"])
	for o in rec["outputs"]:
		if str((o as Dictionary)["id"]) == pid:
			return str((o as Dictionary)["name"])
	return pid


func _add_form(parent: Control, b: Dictionary, d: Dictionary) -> void:
	var li: int = int(d["index"])
	var recipes: Array = b["recipes"]
	_add_recipe = clampi(_add_recipe, 0, recipes.size() - 1)
	parent.add_child(_lbl("Produit", 20, 11, UiTheme.A_SOFT, true))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", UiTheme.sp(6) if _compact else 10)
	chips.add_theme_constant_override("v_separation", UiTheme.sp(6) if _compact else 10)
	parent.add_child(chips)
	for r in recipes:
		var ri: int = int((r as Dictionary)["idx"])
		chips.add_child(_abtn(str(((r as Dictionary)["outputs"] as Array)[0]["name"]), "primary" if ri == _add_recipe else "secondary", func() -> void:
			_add_recipe = ri
			_render()))
	var rec: Dictionary = recipes[_add_recipe]
	var outs: Array = rec["outputs"]
	var out_name: String = str((outs[0] as Dictionary)["name"]) if not outs.is_empty() else str(rec["short"])
	parent.add_child(_lbl("Quantité à produire", 20, 11, UiTheme.A_SOFT, true))
	_qty_edit = _qedit("" if _add_cont else _qty_text)
	_qty_edit.placeholder_text = "En continu" if _add_cont else "ex. 100"
	_qty_edit.editable = true
	_qty_edit.set_meta("tut", "order_qty")
	_qty_edit.text_changed.connect(func(t: String) -> void:
		_qty_text = t
		_add_cont = false
		_fill_preview(d, rec)
		_update_add_button())
	parent.add_child(_qty_edit)
	var cc := HFlowContainer.new()
	cc.add_theme_constant_override("h_separation", UiTheme.sp(6) if _compact else 10)
	parent.add_child(cc)
	for opt in [10, 50, 100, 0]:
		var o: int = opt
		var sel: bool = _add_cont if o == 0 else (not _add_cont and _qty_text == str(o))
		cc.add_child(_abtn("En continu" if o == 0 else str(o), "primary" if sel else "secondary", func() -> void:
			_add_cont = o == 0
			if o > 0:
				_qty_text = str(o)
			_add_focus = false
			_render()))
	# contreparties : directement sous la quantité
	var prev_card: PanelContainer = _acard(UiTheme.A_ACTION)
	parent.add_child(prev_card)
	_prev_box = _vbox(prev_card)
	_fill_preview(d, rec)
	var fx: PanelContainer = _acard()
	parent.add_child(fx)
	fx.add_child(_lbl(_effect_text(d, out_name, 0 if _add_cont else 1), 20, 11, UiTheme.A_SOFT))
	var add_line_btn: Button = _abtn("Ajouter à la ligne %d" % (li + 1), "primary", func() -> void:
		var n: int = _parsed_qty()
		if not _add_cont and n < 0:
			return
		_add_open = false
		queue_pressed.emit(li, _add_recipe, 0 if _add_cont else n))
	add_line_btn.set_meta("tut", "add_line")
	add_line_btn.disabled = not _add_cont and _parsed_qty() < 0
	_add_btn = add_line_btn
	parent.add_child(add_line_btn)
	parent.add_child(_abtn("Annuler", "secondary", func() -> void:
		_add_open = false
		_render()))
	if _add_focus:
		_qty_edit.grab_focus.call_deferred()
		_qty_edit.set_caret_column.call_deferred(_add_caret)


func _update_add_button() -> void:
	if _add_btn != null and is_instance_valid(_add_btn):
		_add_btn.disabled = not _add_cont and _parsed_qty() < 0


# --- Rayons (bâtiment de vente) ---------------------------------------------------------------------

func _view_racks(b: Dictionary) -> void:
	_right.add_child(_lbl(str(b["yield_text"]), 19, 11, UiTheme.A_SOFT))
	var sellable: Array = _info.get("sellable", [])
	for e in _info["sales_lines"]:
		var ed: Dictionary = e
		var li: int = int(ed["index"])
		var card: PanelContainer = _acard(UiTheme.A_FOCUS if li == _focus_rack else UiTheme.A_BORDER)
		_right.add_child(card)
		var v: VBoxContainer = _vbox(card)
		if bool(ed["busy"]):
			v.add_child(_lbl("Emplacement %d · %s" % [li + 1, str(ed["product"])], 24, 13, UiTheme.A_TEXT, true))
			v.add_child(_bar(float(ed["ratio"]), UiTheme.A_ACTION, float(UiTheme.sp(6) if _compact else 12)))
			_kv2(v, "Vendu", "%d sur %d · reste %d" % [int(ed["sold"]), int(ed["qty"]), int(ed["left"])])
			_kv2(v, "Prix", str(ed["price_text"]))
			_kv2(v, "Encaissé (bonus compris)", str(ed["earned_text"]), UiTheme.A_ACTION)
			v.add_child(_lbl(str(ed["speed_text"]), 20, 11, UiTheme.A_SOFT if bool(ed["speed_ok"]) else UiTheme.A_WARN))
			var pid: String = str(ed["product_id"])
			v.add_child(_abtn("Retirer du rayon", "secondary", func() -> void: cancel_sale_pressed.emit(int(_info["id"]), li)))
			v.add_child(_abtn("Voir le produit", "secondary", func() -> void:
				_push()
				_view = "sale"
				_prod = pid
				_lock = {}
				_scroll_top = true
				_render()))
		else:
			v.add_child(_lbl("Emplacement %d · libre" % (li + 1), 24, 13, UiTheme.A_TEXT, true))
			if sellable.is_empty():
				v.add_child(_lbl("Aucun produit compatible en stock : fabrique-en ou achète-en au Marché.", 20, 11, UiTheme.A_WARN))
			else:
				v.add_child(_abtn("Mettre en rayon", "primary", func() -> void:
					_push()
					_view = "sale"
					_prod = ""
					_lock = {"parcel_id": int(_info["id"]), "line": li}
					_scroll_top = true
					_render()))


# --- Stock et ventes -------------------------------------------------------------------------------

func _sale_draft(pid: String) -> Dictionary:
	if not _sale_drafts.has(pid):
		_sale_drafts[pid] = {}
	return _sale_drafts[pid]


func _view_sale() -> void:
	var sale: Dictionary = _info["sale"]
	var sheets: Dictionary = sale["sheets"]
	if _prod != "" and not sheets.has(_prod):
		_prod = ""
	if _prod == "":
		if not _lock.is_empty():
			var lk: PanelContainer = _acard(UiTheme.A_FOCUS)
			_right.add_child(lk)
			var lv: VBoxContainer = _vbox(lk)
			lv.add_child(_lbl("Rayon choisi : emplacement %d. Seuls les produits compatibles sont proposés." % (int(_lock["line"]) + 1), 20, 11, UiTheme.A_TEXT, true))
			lv.add_child(_abtn("Choisir un autre rayon", "secondary", func() -> void:
				_lock = {}
				_render()))
		_section_head(_right, "Produits disponibles")
		var shown: int = 0
		for r in sale["products"]:
			var rd: Dictionary = r
			if not _lock.is_empty() and not bool(rd["sellable_here"]):
				continue
			shown += 1
			var pid: String = str(rd["id"])
			var txt: String = "%s · %d en stock\n%s" % [str(rd["name"]), int(rd["stock"]), str(rd["channels_text"])]
			if int(rd["reserved"]) > 0:
				txt += " · %d réservés" % int(rd["reserved"])
			var rb: Button = _abtn(txt, "secondary", func() -> void:
				_prod = pid
				_scroll_top = true
				_render())
			rb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			rb.custom_minimum_size.y = UiTheme.tap() * 1.4
			_right.add_child(rb)
		if shown == 0:
			_right.add_child(_lbl("Aucun produit en stock%s." % (" compatible avec cet emplacement" if not _lock.is_empty() else ""), 20, 11, UiTheme.A_WARN))
		var tr: ProductSheet = ProductSheet.new()
		_right.add_child(tr)
		tr.setup_tracking((sale["tracking"] as Dictionary)["listings"], (sale["tracking"] as Dictionary)["sales"])
		_wire_sheet(tr)
		return
	_right.add_child(_abtn("← Produits", "secondary", func() -> void:
		_prod = ""
		_scroll_top = true
		_render()))
	var sh: ProductSheet = ProductSheet.new()
	_right.add_child(sh)
	_sheet = sh
	sh.setup(sheets[_prod], _sale_draft(_prod), _lock)
	sh.flow_pressed.connect(func(pid2: String) -> void:
		_push()
		_view = "flow"
		_flow_sel["prod"] = pid2
		_scroll_top = true
		_render())
	_wire_sheet(sh)


func _wire_sheet(sh: ProductSheet) -> void:
	sh.publish_pressed.connect(func(p: String, q: int, u: int) -> void: publish_pressed.emit(p, q, u))
	sh.shelve_pressed.connect(func(p: String, pa: int, l: int, q: int, u: int) -> void: shelve_pressed.emit(p, pa, l, q, u))
	sh.cancel_listing_pressed.connect(func(i: int) -> void: cancel_listing_pressed.emit(i))
	sh.relist_pressed.connect(func(i: int) -> void: relist_pressed.emit(i))
	sh.cancel_sale_pressed.connect(func(pa: int, l: int) -> void: cancel_sale_pressed.emit(pa, l))
	sh.open_shelf_pressed.connect(func(pa: int, l: int) -> void: open_shelf_pressed.emit(pa, l))


# --- Vue des flux ----------------------------------------------------------------------------------

func _view_flow() -> void:
	var flow: Dictionary = (_info["sale"] as Dictionary)["flow"]
	var fv := FlowView.new()
	_right.add_child(fv)
	if str(_flow_sel.get("prod", "")) == "" and not (flow["products"] as Array).is_empty():
		_flow_sel["prod"] = str(((flow["products"] as Array)[0] as Dictionary)["id"])
	fv.setup(flow, _flow_sel)
	fv.step_pressed.connect(_on_flow_step)


func _on_flow_step(kind: String, data: Dictionary) -> void:
	var flow: Dictionary = (_info["sale"] as Dictionary)["flow"]
	match kind:
		"product":
			_flow_sel = {"prod": str(data["id"]), "line": -1, "target": ""}
			_render()
		"line_pick":
			_flow_sel["line"] = int(data["line"])
			_render()
		"target_pick":
			_flow_sel["target"] = str(data["target"])
			_render()
		"line":
			_push()
			_view = "prod"
			_sel_line = int(data.get("line", 0)) if int(data.get("line", -1)) >= 0 else 0
			var fvw: Dictionary = (flow["views"] as Dictionary).get(str(data["id"]), {})
			if int(fvw.get("recipe", -1)) >= 0:
				_add_recipe = int(fvw["recipe"])
			_add_open = false
			_scroll_top = true
			_render()
		"stock":
			_push()
			_view = "sale"
			_prod = str(data["id"])
			_lock = {}
			_scroll_top = true
			_render()
		"market", "shelf":
			_push()
			_view = "sale"
			_prod = str(data["id"])
			_lock = {}
			var dr: Dictionary = _sale_draft(_prod)
			dr["chan"] = kind
			if kind == "shelf" and str(data.get("target", "")) != "":
				dr["target"] = str(data["target"])
			_scroll_top = true
			_render()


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
		v.add_child(UiTheme.label("Niveau %d%s" % [int(d["level"]), "  ·  Actuel" if bool(d["current"]) else ""], 26, UiTheme.GOLD if bool(d["current"]) else UiTheme.TEXT, 5))
		var extra: String = "" if int(d["level"]) == 1 else " · société niveau %d · travaux %s" % [int(d["min_level"]), str(d["hours_text"])]
		_line(v, "Production ×%s%s" % [str(d["mult_text"]), extra], 18)
		_line(v, str(d["look"]), 17, UiTheme.TEXT_SOFT)
		if bool(d["reached"]):
			h.add_child(UiTheme.chip("Atteint", UiTheme.GREEN, 20))
		elif bool(d["building"]):
			h.add_child(UiTheme.chip("En travaux", UiTheme.GOLD, 20))
		elif bool(d["next"]):
			var btn: Button = _btn("Améliorer · %s" % str(d["cost_text"]), UiTheme.GREEN if bool(d["ok"]) else UiTheme.GREY, 270, 60, func() -> void: upgrade_pressed.emit(), 20)
			btn.set_meta("tut", "upgrade")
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
			var ob: Button = _btn("Ouvrir", UiTheme.BLUE, 150, 52, func() -> void: parcel_picked.emit(pid), 19)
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
		_right.add_child(_btn("Acheter · %s" % str(i["price_text"]), UiTheme.GREEN, 0, 64, func() -> void: action_pressed.emit("acquire"), 22))
	elif act == "bid":
		_right.add_child(_btn("Enchérir · %s" % str(i["price_text"]), UiTheme.ORANGE, 0, 64, func() -> void: action_pressed.emit("bid"), 22))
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
			label = "Bientôt"
		elif not bool(d["level_ok"]):
			label = "Niveau %d requis" % int(d["level"])
		else:
			label = "Construire · %s" % str(d["cost_text"])
		var b: Button = _btn(label, UiTheme.GREEN if can else UiTheme.GREY, 280, 60, func() -> void: build_pressed.emit(bid), 20)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.disabled = not can
		if can:
			b.set_meta("tut", "build")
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
		var b: Button = _btn("Construire · %s · %s" % [str(d["cost_text"]), str(d["hours_text"])], UiTheme.GREEN if bool(d["can"]) else UiTheme.GREY, 280, 64, func() -> void: hq_build_pressed.emit(slot, kind), 19)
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
		var up: Button = _btn("Améliorer · %s · %s" % [str(d["cost_text"]), str(d["hours_text"])], UiTheme.GREEN if bool(d["can"]) else UiTheme.GREY, 0, 64, func() -> void: hq_upgrade_pressed.emit(kind), 22)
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
	if _return_line >= 0:
		_right.add_child(_lbl("Affecte un employé à la ligne %d : tu retrouveras cette ligne ensuite." % (_return_line + 1), 21, 12, UiTheme.A_WARN, true))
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
		col.add_child(_btn("Libérer", UiTheme.ORANGE, 140, 48, func() -> void: unassign_pressed.emit(eid), 19))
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
			var assign: Button = _btn("Affecter", UiTheme.GREEN, 150, 52, func() -> void: assign_pressed.emit(eid2, 0), 19)
			assign.disabled = full
			if not full:
				assign.set_meta("tut", "assign")
			h2.add_child(assign)
		else:
			var lb := HBoxContainer.new()
			lb.add_theme_constant_override("separation", 6)
			h2.add_child(lb)
			for li2 in n_lines:
				var l3: int = li2
				var ab: Button = _btn("L%d" % (l3 + 1), UiTheme.GREEN, 62, 52, func() -> void: assign_pressed.emit(eid2, l3), 19)
				ab.disabled = full
				if not full and (_return_line < 0 or l3 == _return_line):
					ab.set_meta("tut", "assign")
				lb.add_child(ab)
		_right.add_child(row)
	if n == 0:
		_right.add_child(UiTheme.label("Aucun employé disponible dans cette catégorie.", 20, UiTheme.TEXT_SOFT, 3))
		_right.add_child(_btn("Aller au marché pour recruter", UiTheme.TEAL, 0, 56, func() -> void: market_pressed.emit(), 20))
