class_name ParcelView
extends Control
## Vue de la parcelle en bourg (maquette EW-068) : le terrain et ses bâtiments devant la région floutée, une étiquette
## par emplacement et une fiche au clic. Production et employés s'ouvrent dans une grande fenêtre (ScreenModal).
## Affichage pur : main.gd fournit les données (refresh, voir `_parcel_view_info`) et traite les signaux.

signal activity_selected(slot: int)
signal build_pressed(building_id: String)
signal upgrade_pressed()
signal parcel_upgrade_pressed()
signal assign_pressed(employee_id: int, line: int)
signal unassign_pressed(employee_id: int)
signal boost_requested(target: Dictionary)
signal queue_pressed(line: int, recipe: int, count: int)
signal remove_order_pressed(line: int, index: int)
signal inventory_requested(product: String)
signal market_pressed()
signal action_pressed(kind: String)
signal purchase_requested(parcel_id: int, price_cents: int, rank: int)
signal section_changed()
signal hq_build_pressed(slot: int, kind: String)
signal hq_upgrade_pressed(kind: String)
signal publish_pressed(product: String, qty: int, unit_cents: int)
signal shelve_pressed(product: String, parcel_id: int, building_id: int, line: int, qty: int, unit_cents: int)
signal cancel_listing_pressed(listing_id: int)
signal relist_pressed(listing_id: int)
signal cancel_sale_pressed(parcel_id: int, building_id: int, line: int)
signal open_shelf_pressed(parcel_id: int, building_id: int, line: int)
signal return_pressed()
signal neighbour_pressed(direction: int)
signal continent_pressed()

const Town := preload("res://empire/ui/parcel_town.gd")
const Backdrop := preload("res://empire/ui/parcel_backdrop.gd")
const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const BOARD_TOP := 86.0                      # unités de la maquette, comme la hauteur du terrain
const BOARD_ROOM := 172.0                    # hauteur prise par les barres du haut et du bas
const COMPACT_ROOM := Rect2(250, 167, 1180, 523)   # emplacements à garder entre le titre et la barre du bas

var section := ""                   # fiche ou fenêtre ouverte ; vide : le bourg seul
var hq_slot := -1                   # emplacement de service choisi (sections hq, hqbuild et locked)
var band: Callable                  # → bas de la barre du haut et haut de celle du bas, donnés par main.gd
var _info: Dictionary = {}
var _filter: String = ""
var _preview := ""                  # bâtiment montré sur le terrain avant de construire
var _locked_spot := ""              # emplacement verrouillé dont la fiche est ouverte
var _decor := Backdrop.new()
var _scene := ParcelScene.new()
var _town := Town.new()
var _plot_sheet := PlotSheet.new()
var _laid := []
var _compact: bool = false
var _sel_line: int = 0              # ligne résumée dans la fenêtre de production
var _view: String = "prod"          # prod | sale | flow : les trois vues de l'exploitation
var _prod: String = ""              # produit ouvert dans « Stock et ventes »
var _lock: Dictionary = {}          # rayon imposé (arrivée depuis un emplacement précis) : {parcel_id, line}
var _flow_sel: Dictionary = {"prod": "", "line": -1, "target": ""}
var _hist: Array = []               # contextes précédents pour « Retour »
var _can_return: bool = false       # ouvert depuis le flux d'une autre parcelle
var _return_line: int = -1          # ligne à retrouver après l'affectation d'un employé
var _add_recipe: int = 0              # recette proposée en premier dans la modale de démarrage
var _focus_rack: int = -1
var _product_list_scroll := 0
var _scroll_top: bool = false
var _sale_drafts: Dictionary = {}   # produit → saisie (quantité, prix, canal) conservée entre deux ticks
var _sheet: ProductSheet = null
var _estimate_units := 100
var _from_building_card := false
var _show_other_activities := false
var _show_service := false              # détail déplié sous la fiche d'un service
var _screen: ScreenModal = null         # production et employés, en fenêtre quasi plein écran
var _order_dialog: OrderDialog
var _screen_layer: CanvasLayer = null
var _right := VBoxContainer.new()       # contenu défilant de cette fenêtre
var _scroll := ScrollContainer.new()
var _holder := Control.new()            # la zone défilante y attend quand la fenêtre est fermée


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	add_child(_decor)
	_scene.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_scene.spot_pressed.connect(_pick)
	add_child(_scene)
	_town.picked.connect(_pick)
	_town.title_pressed.connect(func() -> void: set_section("details" if _info.owned else "zone"))
	_town.stepped.connect(neighbour_pressed.emit)
	_town.left.connect(continent_pressed.emit)
	add_child(_town)
	_plot_sheet.chosen.connect(_act)
	_plot_sheet.closed.connect(func() -> void: set_section(""))
	add_child(_plot_sheet)
	_holder.hide()
	add_child(_holder)
	UiTheme.touch_scroll(_scroll)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_holder.add_child(_scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", UiTheme.fs(20, 12))
	_scroll.add_child(pad)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	pad.add_child(_right)


# --- Mise en place -----------------------------------------------------------------------------

func _process(_delta: float) -> void:
	_layout()


## Suit la fenêtre, les encoches et les barres du jeu ; ne refait rien tant que rien ne change.
func _layout() -> void:
	if _info.is_empty():
		return
	var bars := _bars()
	var state := [size, bars, UiTheme.compact_mode(), UiTheme.sp(100), UiTheme.available_rect(size)]
	if state != _laid:
		var first := _laid.is_empty()
		_laid = state
		_compact = UiTheme.compact_mode()
		if first:
			_arrange()
		else:
			_render()
	_plot_sheet.fit_center(size, bars.x, bars.y)


func _bars() -> Vector2:
	if band.is_valid():
		return band.call()
	return Vector2(UiTheme.sp(50), size.y - UiTheme.sp(54)) if UiTheme.compact_mode() else Vector2(82, size.y - 85)


func _arrange() -> void:
	var bars := _bars()
	var safe := UiTheme.available_rect(size)
	safe = Rect2(safe.position.x, bars.x, safe.size.x, bars.y - bars.x)
	var board := ParcelScene.BOARD.size
	if UiTheme.compact_mode():
		# Le titre et les étiquettes gardent leur taille lisible : le bas du terrain passe sous la barre.
		var head := float(UiTheme.sp(84))
		var room := Rect2(safe.position.x, safe.position.y + head, safe.size.x, safe.size.y - head - UiTheme.sp(4))
		var scale_factor := minf(room.size.x / COMPACT_ROOM.size.x, room.size.y / COMPACT_ROOM.size.y)
		# En portrait, le terrain se pose en bas : la languette du tchat et les fiches restent au-dessus.
		var top := maxf(room.position.y - COMPACT_ROOM.position.y * scale_factor, room.end.y - board.y * scale_factor)
		_scene.place(Rect2(Vector2(room.get_center().x - COMPACT_ROOM.get_center().x * scale_factor, top), board * scale_factor))
	else:
		var scale_factor := minf(size.x / board.x, (size.y - BOARD_ROOM) / board.y)
		_scene.place(Rect2(Vector2((size.x - board.x * scale_factor) * 0.5, BOARD_TOP), board * scale_factor))
	_town.arrange(_scene, safe)


func mobile_landscape() -> bool:
	return UiTheme.narrow_layout() and UiTheme.window_size().aspect() > 1


## Vrai quand une fiche ou une fenêtre recouvre le bourg.
func is_open() -> bool:
	return section != ""


## Production et employés : grande fenêtre au-dessus de tout le jeu.
func _use_screen() -> bool:
	return section in ["production", "team"] and bool(_info.get("built", false)) and bool(_info.get("owned", false))


## Vrai quand cette fenêtre est affichée (couche 38).
func screen_visible() -> bool:
	return _screen_layer != null and is_instance_valid(_screen_layer) and _screen_layer.visible


func _sync_screen() -> void:
	var screen := _use_screen()
	if _screen_layer != null:
		_screen_layer.visible = screen and not is_instance_valid(_order_dialog)
	if not screen:
		_attach_scroll(_holder)


func _ensure_screen() -> void:
	if _screen == null:
		_screen_layer = CanvasLayer.new()
		_screen_layer.layer = 38   # comme la boutique : recouvre la barre du haut, le tchat et la recherche
		add_child(_screen_layer)
		_screen = ScreenModal.new()
		_screen.closed.connect(_close_screen)
		_screen.tab_picked.connect(_pick_view)
		_screen_layer.add_child(_screen)
	_screen_layer.visible = not is_instance_valid(_order_dialog)


## Une même zone défilante sert aux rayons, au stock, aux flux et aux employés : on la déplace sans la reconstruire.
func _attach_scroll(parent: Control) -> void:
	if _scroll.get_parent() != parent:
		_scroll.reparent(parent, false)


## Croix de la grande fenêtre : retour à la fiche du bâtiment si elle l'a ouverte, sinon au bourg.
func _close_screen() -> void:
	set_section("building_card" if _from_building_card else "")


# --- Navigation --------------------------------------------------------------------------------

## Bouton allumé dans la barre du bas.
func nav_section() -> String:
	return section if section in ["production", "team", "upgrade", "stats", "zone"] else ""


func open_service_pad(slot: int) -> void:
	_pick("hq:%d" % slot)


func open_activity() -> void:
	_view = "prod"
	set_section("production" if _info.built else "build")


func set_section(id: String) -> void:
	_from_building_card = false
	_hist.clear()
	_return_line = -1
	_lock = {}
	_scroll_top = true
	_show_service = false
	section = id
	_render()
	section_changed.emit()


func refresh(info: Dictionary) -> void:
	var before := _info
	if info.id != before.get("id", -1) or info.activity_slot != before.get("activity_slot", -1):
		_show_other_activities = false
	if info.id != before.get("id", -1) or info.built:
		_preview = ""
	if info.id != before.get("id", -1):
		section = "" if not before.is_empty() else section
		_decor.look_at_point(info.get("longitude", 0.0), info.get("latitude", 0.0))
	# Un rafraîchissement identique garde le champ et le clavier natif en place.
	if is_instance_valid(_sheet) and info == before and _sheet._draft.has("qty"):
		return
	_info = info
	# Après « Affecter un employé » : retour automatique à la ligne concernée dès que l'affectation a eu lieu.
	if _return_line >= 0 and section == "team" and info.has("building"):
		var lines: Array = (info["building"] as Dictionary).get("lines", [])
		if _return_line < lines.size() and not ((lines[_return_line] as Dictionary)["staff"] as Array).is_empty() and not _hist.is_empty():
			_back_context()
			return
	_render()


## Étiquette, bâtiment ou emplacement touché.
func _pick(spot: String) -> void:
	if spot == "zone":
		set_section("zone")
	if not _info.owned or not spot.contains(":"):
		return
	var index := int(spot.get_slice(":", 1))
	if spot.begins_with("hq:"):
		hq_slot = index
		var pad: Dictionary = _info.hq_pads[index]
		if not pad.is_empty():
			set_section("hq")
		elif _hq_entry(Visuals.service_keys(_info.hq_pads)[index]).open:
			set_section("hqbuild")
		else:
			_locked_spot = spot
			set_section("locked")
		return
	var site: Dictionary = _info.sites[index]
	if not site.open:
		_locked_spot = spot
		set_section("locked")
		return
	if index != int(_info.activity_slot):
		_sel_line = 0
		_view = "prod"
		_prod = ""
		_preview = ""
		activity_selected.emit(index)
	set_section("building_card" if site.has("id") else "build")


## Fiche permise par l'état de la parcelle ; une construction terminée ou un achat referme la sienne.
func _allowed(id: String) -> String:
	if not _info.owned:
		return id if id == "zone" else ""
	var site: Dictionary = _info.sites[_info.activity_slot]
	match id:
		"production", "team", "building_card", "building_upgrade":
			if _info.built:
				return id
			return "build" if id == "production" and site.open else ""
		"build":
			return "" if _info.built or not site.open else id
		"hq", "hqbuild":
			var empty: bool = hq_slot < 0 or hq_slot >= _info.hq_pads.size() or _info.hq_pads[hq_slot].is_empty()
			return id if empty == (id == "hqbuild") else ""
		"locked":
			return id if _locked_need() > int(_info.plot_level) else ""
		"zone":
			return ""
	return id


func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _render() -> void:
	if _info.is_empty():
		return
	var keep_scroll: int = _scroll.scroll_vertical if not _scroll_top else 0
	_scroll_top = false
	if _sheet != null and is_instance_valid(_sheet):
		_sheet.capture_focus()
	_sheet = null
	_clear(_right)
	section = _allowed(section)
	_scene.configure(_info, _sel_line, _preview)
	_town.show_title(str(_info.place_name), _place_text(), str(_info.continent), bool(_info.neighbours))
	_town.show_spots(_spots())
	_arrange()
	_sync_screen()
	if _use_screen():
		_plot_sheet.hide()
		if section == "team":
			_team_screen()
		else:
			_sec_production(_info.building)
		if keep_scroll > 0:
			_scroll.set_deferred("scroll_vertical", keep_scroll)
		else:
			_scroll.scroll_vertical = 0
	elif section == "":
		_plot_sheet.hide()
	else:
		var page: Array = call("_page_" + section)
		_plot_sheet.open(hash([_info.id, section, _info.activity_slot, hq_slot]), page[0], page[1], true)


# --- Bourg -------------------------------------------------------------------------------------

func _place_text() -> String:
	var state := "Parcelle niveau %d/%d" % [_info.plot_level, _info.plot_work.max] if _info.owned else ("Terrain occupé" if _info.foreign_owner else "Terrain libre")
	if _info.get("sale_id", "") != "":
		state += " · Aux enchères"
	var parts := [_info.region, _info.biome, "Rang " + str(_info.rarity), state]
	return " · ".join(parts.slice(1) if UiTheme.compact_mode() else parts)


## Une étiquette par emplacement, de l'arrière vers l'avant du terrain.
func _spots() -> Array:
	var rows := []
	var owned := bool(_info.owned)
	if not owned and _preview != "":
		rows.append(_ghost("zone"))
	if not owned and not _info.foreign_owner:
		return rows
	var best := _ruleset().building_max_level()
	var free_target := "site_free"
	var built_target := "site_built"
	for i in _info.sites.size():
		var site: Dictionary = _info.sites[i]
		var spot := "activity:%d" % i
		if site.has("id"):
			rows.append(_built_spot(spot, str(site.name), int(site.level), best, float(site.get("work_ratio", -1.0)), str(site.get("idle", "")), built_target))
			built_target = ""
		elif owned and _preview != "" and i == int(_info.activity_slot):
			rows.append(_ghost(spot))
		elif owned and site.open:
			rows.append(_empty_spot(spot, "free", "Construire", "Activité %d" % (i + 1), "Construire", "Activité %d" % (i + 1), free_target))
			free_target = ""
		elif owned:
			var need := int(GameState.Land.rules.activity_levels[i])
			rows.append(_empty_spot(spot, "lock", "Activité %d" % (i + 1), "Parcelle niveau %d requis" % need, "Activité %d" % (i + 1), "Parcelle niv. %d" % need))
	var pads: Array = _info.get("hq_pads", [])
	var keys := Visuals.service_keys(pads)
	for i in pads.size():
		var pad: Dictionary = pads[i]
		var title := str(_ruleset().hq_kind(keys[i]).name)
		if not pad.is_empty():
			rows.append(_built_spot("hq:%d" % i, title, int(pad.level), _ruleset().hq_max_level(), float(pad.ratio) if pad.get("building", false) else -1.0))
			continue
		if not owned:
			continue
		var entry := _hq_entry(keys[i])
		if entry.open:
			rows.append(_empty_spot("hq:%d" % i, "free", "Construire : " + title, "Emplacement libre", "Construire", title))
		else:
			rows.append(_empty_spot("hq:%d" % i, "lock", title, "Parcelle niveau %d requis" % entry.required, title, "Parcelle niv. %d" % entry.required))
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _depth(a.id) < _depth(b.id))
	if section != "":   # la fiche ouverte porte elle-même la cible du tutoriel
		for row: Dictionary in rows:
			row.target = ""
	return rows


func _depth(spot: String) -> float:
	var data := _scene.spot_data(spot)
	return data.center.y * 10000.0 + data.center.x if not data.is_empty() else 0.0


func _built_spot(id: String, title: String, level: int, best: int, ratio: float, idle := "", target := "") -> Dictionary:
	var raised := level > 0
	return {"id": id, "title": title, "short": title, "state": "built" if raised else "work", "ratio": ratio, "idle": idle, "target": target, "active": _info.owned,
		"sub": "Niveau %d/%d" % [level, best] if raised else "En construction", "short_sub": "Niv. %d/%d" % [level, best] if raised else "En construction"}


func _empty_spot(id: String, state: String, title: String, sub: String, short: String, short_sub: String, target := "") -> Dictionary:
	return {"id": id, "title": title, "sub": sub, "short": short, "short_sub": short_sub, "state": state, "ratio": -1.0, "target": target}


func _ghost(id: String) -> Dictionary:
	var title := str(_ruleset().building(_preview).name)
	return _empty_spot(id, "built", title, "Aperçu", title, "Aperçu")


# --- Fiches ------------------------------------------------------------------------------------

func _act(action: String) -> void:
	var value := action.get_slice(":", 1)
	match action.get_slice(":", 0):
		"manage":
			open_activity()
			_from_building_card = true
		"building_upgrade", "stats": set_section(action)
		"building_go": upgrade_pressed.emit()
		"building_boost": boost_requested.emit({"kind": "building", "id": _info.building.building_id, "level": _info.building.upgrade_to})
		"parcel_go": parcel_upgrade_pressed.emit()
		"parcel_boost": boost_requested.emit({"kind": "parcel", "epoch": _info.plot_epoch, "id": _info.id, "level": _info.plot_work.target})
		"hq_go": hq_upgrade_pressed.emit(value)
		"hq_build": hq_build_pressed.emit(hq_slot, value)
		"hq_boost": boost_requested.emit({"kind": "hq", "epoch": _info.plot_epoch, "id": _info.id, "hq_kind": value, "level": _hq_entry(value).upgrade_to})
		"build": build_pressed.emit(value)
		"look":
			_preview = "" if _preview == value else value
			set_section("")
		"others":
			_show_other_activities = not _show_other_activities
			_render()
		"service":
			_show_service = not _show_service
			_render()
		"stock": inventory_requested.emit(value)
		"acquire": purchase_requested.emit(int(_info.id), int(_info.price), int(_info.rank))
		_: action_pressed.emit(action)


## Bâtiment d'activité : la fiche de la maquette. Les travaux en cours remplacent l'amélioration.
func _page_building_card() -> Array:
	var b: Dictionary = _info.building
	var shop := _info.has("sales_lines")
	var rows := []
	if not shop:
		var names := PackedStringArray()
		var cycles := PackedStringArray()
		for recipe: Dictionary in b.recipes:
			var cycle := GameTime.duration(ProductionRules.cycle_ms(recipe.raw))
			if not cycle in cycles:
				cycles.append(cycle)
			for output: Dictionary in recipe.outputs:
				if not output.name in names:
					names.append(output.name)
		rows = [["Recettes", ", ".join(names)], ["Cycle", " · ".join(cycles)]]
	rows.append_array([["Employés", str(b.team_text)], ["Rayons" if shop else "Lignes de production", str(b.lines.size())]])
	var blocks := [["rows", rows], ["button", "Gérer les ventes" if shop else "Gérer la production", "manage", "gold"]]
	if b.upgrading:
		blocks.append_array(_works("Travaux vers le niveau %d · %s. La production est à l’arrêt." % [b.upgrade_to, b.upgrade_left_text], float(b.up_ratio), "building_boost"))
	elif not b.upgrade.is_empty():
		var next: Dictionary = b.upgrade
		blocks.append(["rows", [["Niveau %d" % next.to_level, next.price_text], ["Durée", next.hours_text], ["Niveau de joueur", str(next.min_level)]]])
		blocks.append(["button", "Améliorer le bâtiment", "building_upgrade", "dark", "upgrade_site"])
	return ["%s · Niveau %d/%d" % [b.name, b.level, b.max_level], blocks]


func _works(note: String, ratio: float, action: String) -> Array:
	return [["text", note], ["bar", ratio], ["button", "Accélérer", action, "dark"]]


## Ce que l'amélioration apporte, puis les dix niveaux, avant le devis du jeu.
func _page_building_upgrade() -> Array:
	var b: Dictionary = _info.building
	var blocks := []
	if b.upgrading:
		blocks = _works("Travaux vers le niveau %d · %s. La production est à l’arrêt." % [b.upgrade_to, b.upgrade_left_text], float(b.up_ratio), "building_boost")
	elif not b.upgrade.is_empty():
		var next: Dictionary = b.upgrade
		var now: Dictionary = b.levels[int(b.level) - 1]
		var then: Dictionary = b.levels[int(b.level)]
		blocks = [["rows", [["Niveau", "%d → %d" % [b.level, next.to_level]], ["Production", "×%s → ×%s" % [now.mult_text, then.mult_text]],
			["Postes", "%d → %d" % [now.slots, then.slots]], ["Rayons" if _info.has("sales_lines") else "Lignes", "%d → %d" % [now.lines, then.lines]],
			["Coût", next.price_text], ["Durée", next.hours_text]]]]
		if not next.ok:
			blocks.append(["text", next.blocked])
		blocks.append(["button", "Améliorer · " + str(next.price_text), "building_go" if next.ok else "", "gold", "upgrade"])
	else:
		blocks = [["text", "Niveau maximum"]]
	blocks.append_array([["button", "Devis de travaux", "quote", "dark"], ["heading", "Niveaux"]])
	var levels := []
	var needs := PackedStringArray()
	for step: Dictionary in b.levels:
		var state := "Actuel" if step.current else ("Atteint" if step.reached else ("En travaux" if step.building else "%s · %s" % [step.cost_text, step.hours_text]))
		if int(step.level) > int(b.level):
			needs.append("%d (niv. %d)" % [step.min_level, step.level])
		levels.append(["Niveau %d · ×%s · %d postes" % [step.level, step.mult_text, step.slots], state])
	blocks.append(["rows", levels])
	if not needs.is_empty():
		blocks.append(["text", "Niveau de joueur requis : %s." % ", ".join(needs)])
	return ["Améliorer · " + str(b.name), blocks]


## Emplacement libre : les bâtiments adaptés et accessibles, puis tout ce que la parcelle autorise.
func _page_build() -> Array:
	var blocks := _constructions(true)
	blocks.append(["text", "Tu as %s ducats." % _info.cash_text])
	return ["Construire · Activité %d" % (int(_info.activity_slot) + 1), blocks]


func _constructions(build: bool) -> Array:
	var near := []
	var others := []
	for item: Dictionary in _info.adapted:
		(near if item.level_ok else others).append(item)
	others.append_array(_info.others)
	var blocks := []
	if near.is_empty() and _info.recommendation != "":
		blocks.append(["text", "Bâtiment conseillé : %s." % _info.recommendation])
	for item: Dictionary in near:
		blocks.append(["build", _construction(item, build)])
	if not others.is_empty():
		if _show_other_activities:
			blocks.append(["heading", "Autres activités autorisées"])
			for item: Dictionary in others:
				blocks.append(["build", _construction(item, build)])
		blocks.append(["button", "Masquer les autres activités" if _show_other_activities else "Autres activités autorisées", "others", "dark"])
	return blocks


func _construction(item: Dictionary, build: bool) -> Dictionary:
	var can: bool = build and item.level_ok and item.affordable
	return {"image": Visuals.texture(Visuals.picture_path(item.id, 1).trim_prefix(Visuals.ROOT)), "name": item.name, "note": item.products, "detail": item.detail,
		"price": item.price_text if item.level_ok else "Niveau %d" % item.level, "action": "build:" + str(item.id) if can else "", "preview": "look:" + str(item.id)}


func _hq_entry(kind: String) -> Dictionary:
	for entry: Dictionary in _info.get("hq_list", []):
		if str(entry.kind) == kind:
			return entry
	return {}


func _page_hqbuild() -> Array:
	var entry := _hq_entry(Visuals.service_keys(_info.hq_pads)[hq_slot])
	var row := {"image": Visuals.texture(Visuals.picture_path(entry.kind, 1).trim_prefix(Visuals.ROOT)), "name": entry.name, "note": entry.bonus_next, "detail": "Travaux · " + str(entry.hours_text),
		"price": entry.short_price, "action": "hq_build:" + str(entry.kind) if entry.can else ""}
	var blocks := [["build", row]]
	if entry.short_of != "":
		blocks.append(["text", str(entry.short_of) + "."])
	blocks.append(["text", "Tu as %s ducats." % _info.cash_text])
	return ["Construire · " + str(entry.name), blocks]


## Service de la parcelle : la fiche de la maquette ; stock, production, énergie et niveaux se déplient dessous.
func _page_hq() -> Array:
	var d := _hq_entry(str(_info.hq_pads[hq_slot].kind))
	var effects := PackedStringArray()
	if int(d.level) > 0:
		effects.append(d.bonus_now)
	if d.bonus_next != "":
		effects.append("%s au niveau %d" % [d.bonus_next, int(d.level) + 1])
	var blocks := [["text", " → ".join(effects)]]
	if d.building:
		blocks.append_array(_works(str(d.note) + ".", float(d.ratio), "hq_boost:" + str(d.kind)))
	elif d.price_text != "":
		blocks.append(["rows", [["Niveau %d" % (int(d.level) + 1), d.price_text], ["Durée", d.hours_text]]])
		blocks.append(["button", "Améliorer le bâtiment", "hq_go:" + str(d.kind) if d.can else "", "dark"])
		if d.note != "":
			blocks.append(["text", str(d.note) + "."])
	blocks.append(["button", "Masquer le détail" if _show_service else str({"warehouse": "Stock et niveaux", "management": "Production et niveaux", "logistics": "Énergie et niveaux"}[d.kind]), "service", "dark"])
	if _show_service:
		blocks.append_array(_service_blocks(d))
	return ["%s · Niveau %d/%d" % [d.name, d.level, d.max], blocks]


func _service_blocks(d: Dictionary) -> Array:
	var blocks := []
	if d.kind == "warehouse":
		var stock: Dictionary = _info.warehouse
		blocks = [["heading", "Stock commun"], ["rows", [["Places occupées", "%s / %s" % [Money.grouped(int(stock.used)), Money.grouped(int(stock.capacity))]]]],
			["bar", clampf(float(stock.used) / maxi(1, int(stock.capacity)), 0.0, 1.0)]]
		var products := []
		for row: Dictionary in stock.stock:
			products.append([row.name, Money.grouped(int(row.qty))])
		blocks.append_array([["rows", products], ["button", "Ouvrir mon inventaire", "stock:", "dark"]])
	elif d.kind == "management":
		blocks = [["heading", "Production sur cette parcelle"]]
		for rate: String in d.rates:
			blocks.append(["text", rate])
	else:
		blocks = [["heading", "Énergie"], ["rows", [["Recharge des bâtiments", "%s / h" % d.regen]]],
			["text", "Estimer une vente depuis cette parcelle (unités) :"], ["number", _estimate_units, _estimate_text]]
	var levels := []
	for step: Dictionary in d.levels:
		levels.append(["Niveau %d%s" % [step.lv, " · atteint" if step.reached else ""], step.text])
	blocks.append_array([["heading", "Niveaux"], ["rows", levels]])
	return blocks


func _estimate_text(units: int) -> String:
	_estimate_units = units
	return "%s d’énergie pour %s unités." % [_hq_entry("logistics").estimate.call(units), Money.grouped(units)]


## Niveau de parcelle demandé par l'emplacement verrouillé qui a été touché.
func _locked_need() -> int:
	var index := int(_locked_spot.get_slice(":", 1))
	if _locked_spot.begins_with("hq:"):
		return int(_hq_entry(Visuals.service_keys(_info.hq_pads)[index]).required)
	return int(GameState.Land.rules.activity_levels[index])


func _page_locked() -> Array:
	var index := int(_locked_spot.get_slice(":", 1))
	var title := "Activité %d" % (index + 1)
	if _locked_spot.begins_with("hq:"):
		title = str(_hq_entry(Visuals.service_keys(_info.hq_pads)[index]).name)
	var blocks := [["text", "Cet emplacement s’ouvre quand la parcelle atteint le niveau %d. Elle est au niveau %d." % [_locked_need(), _info.plot_level]]]
	blocks.append_array(_plot_step())
	return [title, blocks]


## Prochain niveau du terrain : son prix, sa durée et l'action, ou le chantier en cours.
func _plot_step() -> Array:
	var p: Dictionary = _info.plot_work
	if p.busy:
		return _works(str(p.note) + ".", float(p.ratio), "parcel_boost")
	if int(_info.plot_level) >= int(p.max):
		return [["text", "Niveau maximum."]]
	var blocks := [["rows", [["Niveau %d" % p.target, p.price_text], ["Durée du niveau %d" % p.target, p.hours_text]]],
		["button", "Améliorer la parcelle", "parcel_go" if p.can else "", "gold"]]
	if not p.can:
		blocks.append(["text", "Tu as %s ducats." % _info.cash_text])
	return blocks


func _page_upgrade() -> Array:
	var p: Dictionary = _info.plot_work
	var bonus := str(_info.plot_bonus)
	if str(p.next_bonus) != "":
		bonus += " → " + str(p.next_bonus)
	var blocks := [["rows", [["Niveau", "%d / %d" % [_info.plot_level, p.max]], ["Productivité globale", bonus]]]]
	blocks.append_array(_plot_step())
	if not p.unlocks.is_empty():
		blocks.append(["heading", "Accès aux emplacements"])
		var rows := []
		for unlock: String in p.unlocks:
			rows.append([unlock.get_slice(" · ", 0), unlock.get_slice(" · ", 1)])
		blocks.append(["rows", rows])
	return ["Améliorer la parcelle", blocks]


## Titre de la parcelle : son terrain et ce qu'on peut en faire.
func _page_details() -> Array:
	var blocks := _land_blocks()
	blocks.append(["button", "Statistiques de la parcelle", "stats", "gold"])
	blocks.append(["button", "Devis de travaux", "quote", "dark"])
	if _info.get("sale_id", "") != "":
		blocks.append(["button", "Aux enchères", "auction", "dark"])
	elif _info.get("can_auction", false):
		blocks.append(["button", "Vendre aux enchères", "auction", "dark"])
	if not _info.get("has_activity", false):
		blocks.append(["button", "Céder le terrain nu", "cede", "dark"])
	return [str(_info.place_name), blocks]


func _land_blocks() -> Array:
	var rows := []
	for row: Array in _info.rows:
		rows.append([str(row[1]), str(row[2])])
	rows.append(["Biome", str(_info.biome)])
	var kinds := str(_info.family)
	if _info.family2 != "":
		kinds += " · " + str(_info.family2)
	rows.append(["Activités favorisées", kinds])
	var blocks := [["rows", rows]]
	for bonus: String in _info.bonuses:
		blocks.append(["text", bonus])
	return blocks


## Terrain libre ou occupé : la fiche de la carte, puis son détail et ce qu'on pourrait y construire.
func _page_zone() -> Array:
	var blocks: Array = _info.offer.duplicate()
	blocks.append_array([["button", "Devis de travaux", "quote", "dark"], ["heading", "Terrain"]])
	blocks.append_array(_land_blocks())
	blocks.append(["heading", "Possibilités après acquisition"])
	blocks.append_array(_constructions(false))
	return [str(_info.place_name), blocks]


func _page_stats() -> Array:
	var blocks := [["text", "%s · n° %d · %s" % [_info.owner_text, _info.id, _info.family]]]
	for group: Dictionary in _info.stats:
		var rows := []
		for row: Array in group.rows:
			rows.append([str(row[0]), str(row[1])])
		blocks.append_array([["heading", str(group.title)], ["rows", rows]])
	blocks.append(["button", "Devis de travaux", "quote", "dark"])
	return ["Entreprise", blocks]


# --- Production · Stock et ventes · Vue des flux ---------------------------------------------------
# Trois vues reliées d'une même exploitation. Le contexte (ligne, produit, rayon) se garde d'une vue à l'autre ;
# « Retour » (ou Échap / retour Android) retrouve la vue précédente.

## Taille de la maquette PC ; sur téléphone, jamais sous 11 px réels.
func _readable(font_px: int) -> int:
	return UiTheme.fs(font_px, maxi(11, roundi(font_px * 0.6)))


func _btn(text: String, color: Color, w: float, h: float, cb: Callable, fs: int = 20) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, h)
	UiTheme.style_button(b, color, 16)
	b.text = text
	b.add_theme_font_size_override("font_size", _readable(fs))
	b.pressed.connect(cb)
	return b


func _card(color: Color = UiTheme.NAVY_DARK) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.a_box(Color("#263446") if color == UiTheme.NAVY_DARK else color, UiTheme.A_BORDER, 0, UiTheme.sp(8), UiTheme.sp(8) if _compact else 14))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


func _line(parent: Control, text: String, size: int = 20, color: Color = UiTheme.TEXT_SOFT) -> void:
	var l: Label = UiTheme.label(text, _readable(size), color, 3)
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


func _lbl(text: String, d: int, c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l: Label = UiTheme.a_label(text, UiTheme.fs(d, c), color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _abtn(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	var canvas_per_px := size.x / maxf(UiTheme.window_size().x, 1)
	b.custom_minimum_size = Vector2(0, maxf(UiTheme.tap(), 42 * canvas_per_px))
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
	_scroll_top = true


func restore(c: Dictionary) -> void:
	_from_building_card = false
	_apply_ctx(c)
	_hist.clear()
	_render()
	section_changed.emit()


func _push() -> void:
	_hist.append(context())


## Retour d'un cran : vue précédente de l'exploitation, puis fiche, puis bourg. Faux depuis le bourg,
## ou quand un rayon ouvert depuis une autre parcelle doit y ramener.
func go_back() -> bool:
	if section == "production" and _view == "sale" and _prod != "" and _hist.is_empty():
		_back_to_products()
	elif not _hist.is_empty():
		_back_context()
	elif _use_screen():
		if _can_return:
			return false
		_close_screen()
	elif section != "":
		set_section({"building_upgrade": "building_card", "stats": "details"}.get(section, ""))
	elif _preview != "":
		_preview = ""
		_render()
	else:
		return false
	return true


func _back_context() -> void:
	_return_line = -1
	_apply_ctx(_hist.pop_back())
	_render()
	section_changed.emit()


func set_can_return(v: bool) -> void:
	_can_return = v
	_render()


## Ouvre la production sur une ligne précise (recherche « Voir la ligne »).
func focus_line(line: int) -> void:
	set_section("production")
	_view = "prod"
	_sel_line = line
	_render()


func selected_line() -> int:
	return _sel_line


## Arrivée depuis « Voir le rayon » : ouvre la vue des emplacements en mettant l'emplacement en évidence.
func focus_rack(line: int) -> void:
	_from_building_card = false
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
		_right.add_child(_abtn("← Retour", "secondary", _back_context))
	elif _can_return and section == "production":
		_right.add_child(_abtn("← Retour à la vue précédente", "secondary", func() -> void: return_pressed.emit()))


func _sale_title() -> String:
	return "Stock et vente" if mobile_landscape() else "Stock et ventes"


## Onglet « Production / Stock et vente / Vue des flux » (volet ou fenêtre).
func _pick_view(id: String) -> void:
	_view = id
	_hist.clear()
	_lock = {}
	_return_line = -1
	if id == "flow" and _prod != "":
		_flow_sel["prod"] = _prod
	_scroll_top = true
	_render()


# --- Fenêtre de production : cartes des lignes, pied avec statut et action ------------------------------------------

## Contexte d'en-tête commun aux deux écrans de production (lignes, configuration) : même titre, mêmes onglets, mêmes monnaies.
func _screen_head(b: Dictionary) -> Dictionary:
	var place := str(_info.get("place_name", _info.title)).split(" · ", true, 1)[0]
	var site: Dictionary = _info.sites[_info.activity_slot]
	var icon: int = UiIcon.family_kind(_info.family_id)
	if not UiIcon.ATLAS_ICONS.has(icon):
		icon = UiIcon.Kind.FACTORY
	var bonus := str(site.get("bonus_text", ""))
	return {"title": str(b.name), "level": "niv. %d/%d" % [int(b.level), int(b.max_level)], "subtitle": place if bonus == "" else "%s · %s" % [place, bonus],
		"icon": UiIcon.atlas_texture(icon), "cash": str(_info.get("cash_text", "")), "tokens": str(_info.get("tokens_text", "0")),
		"tabs": [["prod", "Rayons" if _info.has("sales_lines") else "Production"], ["sale", _sale_title()], ["flow", "Vue des flux"]],
		"bonus": bonus, "favored": bool(site.get("favored", false)), "biome": str(_info.get("biome", "")), "family": str(_info.get("family", ""))}


## Partie de « Rang F · Agriculture · Cadence +10 % » qui concerne la cadence (« +10 % »), sinon vide.
static func cadence_bonus(bonus_text: String) -> String:
	for part in bonus_text.split(" · "):
		if part.begins_with("Cadence "):
			return part.substr(8)
	return ""


func _sec_production(b: Dictionary) -> void:
	_ensure_screen()
	_attach_scroll(_holder)   # avant clear_body : la zone défilante ne doit pas être détruite avec le corps
	var head := _screen_head(b)
	_screen.setup(str(head.title), str(head.level), str(head.subtitle), head.icon)
	_screen.set_wallet(str(head.cash), str(head.tokens))
	_screen.set_tabs(head.tabs, _view)
	_screen.clear_body()
	_screen.clear_footer()
	if _view == "prod" and not _info.has("sales_lines"):
		_screen.set_footer_visible(true)
		_screen_lines(b)
		return
	_screen.set_footer_visible(false)
	_attach_scroll(_screen.body)
	_back_bar()
	match _view:
		"sale":
			_view_sale()
		"flow":
			_view_flow()
		_:
			_view_racks(b)


## Règles du jeu, par le chemin de l'autoload (les tests lancés en --script compilent ce fichier avant les autoloads).
func _ruleset() -> Ruleset:
	return get_node("/root/DataRegistry").ruleset


## Niveau du bâtiment qui débloque la ligne n° `index` (0 = première), 0 si aucun.
func _line_unlock_level(index: int) -> int:
	var rs: Ruleset = _ruleset()
	for lv in range(1, rs.building_max_level() + 1):
		if rs.building_lines(lv) > index:
			return lv
	return 0


func _screen_lines(b: Dictionary) -> void:
	var lines: Array = b["lines"]
	if lines.is_empty():
		return
	_sel_line = clampi(_sel_line, 0, lines.size() - 1)
	var rs: Ruleset = _ruleset()
	var total := maxi(rs.building_lines(rs.building_max_level()), lines.size())
	var holder := ScrollContainer.new()   # une fenêtre très basse fait défiler les cartes au lieu de déborder du cadre
	UiTheme.touch_scroll(holder)
	holder.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_screen.body.add_child(holder)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", ScreenModal.r(19))
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.add_child(layout)
	layout.add_child(row)
	for k in lines.size():
		row.add_child(_line_tile(b, lines[k], k))
	if total > lines.size():
		var future := HFlowContainer.new()
		layout.add_child(future)
		for k in range(lines.size(), total):
			future.add_child(_locked_tile(k))
	var d: Dictionary = lines[_sel_line]
	var li: int = int(d["index"])
	var queue: Array = d["queue"]
	var idle := queue.is_empty()
	var state := str(d["state"])
	_screen.set_status("%s · Ligne %d · %s" % ["À l'arrêt" if idle else _state_text(d), li + 1, b.team_text],
		ScreenModal.GOLD if idle else (UiTheme.GREEN if state == "running" else UiTheme.A_WARN))
	if not _hist.is_empty():
		_screen.add_footer_button("← Retour", "secondary", _back_context)
	elif _can_return:
		_screen.add_footer_button("← Retour à la vue précédente", "secondary", func() -> void: return_pressed.emit())
	if idle:
		if (d["staff"] as Array).is_empty():
			var manage := _screen.add_footer_button("Affecter un employé", "secondary", func() -> void:
				_push()
				_return_line = li
				_goto_section("team"))
			manage.set_meta("tut", "goto_team")
		var start := _screen.add_footer_button("Lancer la production", "primary", func() -> void: _open_production_dialog(b, d))
		start.set_meta("tut", "add_order")
	else:
		var cur: Dictionary = queue[0]
		_screen.add_footer_button("Arrêter", "secondary", func() -> void: remove_order_pressed.emit(li, 0))
		_screen.add_footer_button("Accélérer", "primary", func() -> void: boost_requested.emit({"kind": "production", "id": b.building_id, "line": li, "task_id": cur.task_id}))


## Carte de ligne de la maquette : fond relevé et bord doré si sélectionnée, fond creusé et bord discret sinon.
func _tile_box(selected: bool, locked: bool) -> StyleBoxFlat:
	var fill: Color = ScreenModal.RAISED if selected else ScreenModal.CARD
	var box := ScreenModal.box(fill, ScreenModal.GOLD_EDGE if selected else ScreenModal.LINE, 10.0, 18.0, 20.0)
	box.content_margin_bottom = ScreenModal.r(18)
	return box


## Pastille d'état (« Libre ») : contour fin, texte de la même couleur.
func _chip(text: String, color: Color) -> PanelContainer:
	var c := PanelContainer.new()
	var edge := ScreenModal.GOLD_EDGE if color == ScreenModal.GOLD else color
	c.add_theme_stylebox_override("panel", ScreenModal.box(ScreenModal.BAR, edge, 8.0, 12.0, 6.0))
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	c.add_child(ScreenModal.text(text, 14, color))
	return c


func _tile_rule() -> ColorRect:
	return ScreenModal.rule()


## Carte d'une ligne débloquée : numéro et état en haut, produit au centre, bonus de parcelle en bas. Un toucher la sélectionne.
func _line_tile(b: Dictionary, d: Dictionary, k: int) -> Control:
	var li: int = int(d["index"])
	var selected := li == _sel_line
	var queue: Array = d["queue"]
	var state := str(d["state"])
	var tile := PanelContainer.new()
	tile.name = "Line%d" % li
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile.custom_minimum_size = Vector2(UiTheme.sp(60), ScreenModal.r(150))
	tile.add_theme_stylebox_override("panel", _tile_box(selected, false))
	tile.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed and li != _sel_line:
			_sel_line = li
			_render())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", ScreenModal.r(4))
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var name_l := ScreenModal.text("Ligne %d" % (li + 1), 19, ScreenModal.TEXT, "semi")
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	var idle := queue.is_empty()
	top.add_child(_chip("Libre" if idle else ("En production" if state == "running" else "En pause"),
		ScreenModal.GOLD if idle else (UiTheme.GREEN if state == "running" else UiTheme.A_WARN)))
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(gap)
	if idle:
		var recipes: Array = b["recipes"]
		var heading: String = str((recipes[0] as Dictionary)["short"]) if recipes.size() == 1 else str(b.name)
		var products: Array = []
		for recipe: Dictionary in recipes:
			for output: Dictionary in recipe.get("outputs", []):
				if products.size() < 4 and not products.has(str(output.id)):
					products.append(str(output.id))
		_tile_pictures(v, products, 110)
		v.add_child(_tile_text(heading, 19, ScreenModal.TEXT))
		var ready := (d["staff"] as Array).is_empty()
		v.add_child(_tile_text("Aucun employé affecté" if ready else "Prête à être lancée", 13, UiTheme.A_WARN if ready else ScreenModal.SOFT, "medium"))
	else:
		var cur: Dictionary = queue[0]
		_tile_pictures(v, [str(cur.get("product_id", ""))], 150)
		v.add_child(_tile_text(str(cur["product"]), 19, ScreenModal.TEXT))
		v.add_child(_tile_text("%d / %d" % [int(cur["made"]), int(cur["total"])] if int(cur["total"]) > 0 else str(cur["count_text"]), 13, ScreenModal.SOFT, "medium"))
		var bar := _bar(clampf(float(d["order_ratio"]), 0.0, 1.0), ScreenModal.GOLD if state == "running" else UiTheme.A_LOCKED, float(ScreenModal.r(6)))
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(bar)
		if float(d["unit_secs"]) > 0.0 and int(cur["left"]) > 0:
			var rest_u: float = float(int(cur["left"])) - float(int(d["unit_pct"])) / 100.0
			v.add_child(_tile_text("Reste : %s" % ProductionRules.real_text(rest_u * float(d["unit_secs"])).replace(".", ","), 13, ScreenModal.SOFT, "medium"))
		if state != "running":
			_pause_banner(v, d, li)
	var crew := HFlowContainer.new()
	v.add_child(crew)
	for person: Dictionary in b.get("roster", []):
		if int(person.person.assigned) == int(b.building_id) and int(person.person.get("line", 0)) == li:
			crew.add_child(EmployeePortrait.make(person, UiTheme.fs(44, 38)))
	v.add_child(_tile_text("%d employé%s" % [d.staff.size(), "s" if d.staff.size() > 1 else ""], 13, ScreenModal.SOFT))
	var gap2 := Control.new()
	gap2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(gap2)
	var bonus := cadence_bonus(str(_info.sites[_info.activity_slot].get("bonus_text", "")))
	if bonus != "":
		v.add_child(_tile_rule())
		var foot := HBoxContainer.new()
		foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(foot)
		var key := ScreenModal.text("Bonus parcelle", 14, ScreenModal.SOFT, "medium")
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(key)
		foot.add_child(ScreenModal.text(bonus, 14, ScreenModal.GOLD, "semi"))
	return tile


## Portraits des produits au-dessus du nom ; absents sur téléphone, où la carte est basse.
func _tile_pictures(parent: Control, products: Array, side: float) -> void:
	if UiTheme.narrow_layout():
		return
	var row := HBoxContainer.new()
	row.name = "ProductPictures"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", ScreenModal.r(10))
	parent.add_child(row)
	for product: String in products:
		var art := ParcelArtCatalog.texture(product)
		if art == null:
			continue
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", ScreenModal.box(Color("#e1e1dc"), ScreenModal.LINE, 10.0, 10.0, 10.0))
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var picture := TextureRect.new()
		picture.texture = art
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size = Vector2.ONE * ScreenModal.r(side)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(picture)
		row.add_child(frame)


## Carte d'une ligne pas encore débloquée : fond creusé, cadenas, niveau de déblocage.
func _locked_tile(k: int) -> Control:
	var tile := _chip("Ligne %d · niveau %d requis" % [k + 1, _line_unlock_level(k)], ScreenModal.SOFT)
	tile.name = "LineLocked%d" % k
	return tile


func _tile_text(text: String, size_px: float, color: Color, weight: String = "regular") -> Label:
	var l := ScreenModal.text(text, size_px, color, weight)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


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
	return "Libre"


func _pause_banner(parent: Control, d: Dictionary, li: int) -> void:
	var state: String = str(d["state"])
	if state == "running":
		return
	var cause: String = ""
	var act: String = ""
	var cb: Callable
	match state:
		"no_staff":
			cause = "Aucun employé"
			act = "Affecter un employé"
			cb = func() -> void:
				_push()
				_return_line = li
				_goto_section("team")
		"missing_input":
			cause = "%s manquant : %d" % [str(d["missing_name"]), int(d["missing_qty"])]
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
			cause = "Entrepôt plein"
			act = "Voir le stock"
			cb = func() -> void:
				_push()
				_view = "sale"
				_prod = ""
				_lock = {}
				_scroll_top = true
				_render()
		"energy":
			cause = "Énergie insuffisante"
	if cause == "":
		return
	parent.add_child(_lbl(cause, 21, 12, UiTheme.A_WARN, true))
	if act != "":
		var act_btn: Button = _abtn(act, "primary", cb)
		if state == "no_staff":
			act_btn.set_meta("tut", "goto_team")
		parent.add_child(act_btn)


func _goto_section(id: String) -> void:
	section = id
	_scroll_top = true
	_render()
	section_changed.emit()


# --- Modales de démarrage ---------------------------------------------------------------------------------------

## Ouvre la modale sur la racine de l'arbre : elle reste affichée pendant que la vue parcelle se reconstruit à chaque tick.
func _show_dialog(dlg: OrderDialog) -> void:
	_order_dialog = dlg
	var layer := CanvasLayer.new()   # fenêtre plein écran : au-dessus de la fiche de production (couche 38)
	layer.name = "OrderLayer"
	dlg.name = "OrderDialog"
	layer.layer = 39
	layer.add_child(dlg)
	get_tree().root.add_child(layer)
	if _screen_layer != null:
		_screen_layer.visible = false
	dlg.tree_exited.connect(func() -> void:
		_order_dialog = null
		layer.queue_free()
		if is_inside_tree():
			_sync_screen())


## Production : un produit par recette du bâtiment ; la durée d'une unité tient compte de l'équipe de la ligne.
func _open_production_dialog(b: Dictionary, d: Dictionary) -> void:
	var li: int = int(d["index"])
	var mult := maxi(int(d["mult"]), 1)
	var items: Array = []
	var select: int = 0
	for r in b["recipes"]:
		var rec: Dictionary = r
		var names: Dictionary = {}
		var have: Dictionary = {}
		for i in rec["inputs"]:
			names[str((i as Dictionary)["id"])] = str((i as Dictionary)["name"])
			have[str((i as Dictionary)["id"])] = int((i as Dictionary)["have"])
		for o in rec["outputs"]:
			names[str((o as Dictionary)["id"])] = str((o as Dictionary)["name"])
		var outs: Array = rec["outputs"]
		if int(rec["idx"]) == _add_recipe:
			select = items.size()
		var out_sheet: Dictionary = ((_info.get("sale", {}) as Dictionary).get("sheets", {}) as Dictionary).get(str((outs[0] as Dictionary)["id"]) if not outs.is_empty() else "", {})
		items.append({"id": int(rec["idx"]), "name": str((outs[0] as Dictionary)["name"]) if not outs.is_empty() else str(rec["short"]),
			"stock": int(out_sheet.get("stock", -1)), "ref_cents": int(out_sheet.get("ref_cents", -1)),
			"mult": mult, "unit_mh": ProductionRules.unit_milli_hours(rec["raw"], mult), "raw": rec["raw"], "have": have, "names": names,
			"e_cycle_milli": int(rec["energy_cycle"]) * 1000, "batch": int(rec["batch"])})
	var dlg := OrderDialog.new()
	_show_dialog(dlg)
	dlg.confirmed.connect(func(id: Variant, qty: int, _unit: int) -> void:
		_add_recipe = int(id)
		queue_pressed.emit(li, int(id), qty))
	var ctx := {"kind": "production", "title": "Lancer la production", "go_text": "Lancer la production", "tick_s": float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR)),
		"max_hours": int(_info.get("max_hours", 24)), "items": items, "select": select, "energy_milli": int(_info.get("energy_now_milli", 0))}
	if b.has("roster"):
		ctx["roster"] = b.roster
		ctx["line"] = li
		ctx["bid"] = int(b.building_id)
		ctx["slots"] = int(b.slots)
		ctx["refresh_roster"] = b.refresh_roster
		ctx["project_team"] = b.project_team
		ctx["launch_team"] = b.launch_team
		ctx.recipe_revision = b.get("recipe_revision",0)
	var head := _screen_head(b)
	head["cadence"] = cadence_bonus(str(head["bonus"]))
	head["line_text"] = "Ligne %d · %s" % [li + 1, _state_text(d)]
	ctx["screen"] = head
	ctx["on_tab"] = _pick_view
	ctx["energy_cap_milli"] = int(_info.get("energy_cap_milli", 0))
	dlg.open(ctx)


## Vente : les produits en stock que ce commerce accepte, avec le prix et la vitesse propres à l'emplacement.
func _open_sale_dialog(li: int) -> void:
	var sheets: Dictionary = (_info["sale"] as Dictionary)["sheets"]
	var items: Array = []
	var steps: Array = []
	for sv in _info.get("sellable", []):
		var sh: Dictionary = sheets.get(str((sv as Dictionary)["id"]), {})
		if sh.is_empty():
			continue
		steps = sh.get("speed_steps", steps)
		for ch in sh["channels"]:
			if str((ch as Dictionary)["id"]) != "shelf":
				continue
			for t in (ch as Dictionary).get("targets", []):
				var td: Dictionary = t
				if int(td.building_id) == int(_info.building.building_id) and int(td["line"]) == li and bool(td["free"]):
					var mq: int = mini(int(sh["stock"]), int(td["capacity_free"]))
					if mq > 0:
						items.append({"id": str(sh["id"]), "name": str(sh["name"]), "stock": int(sh["stock"]), "max_qty": mq, "ref_cents": int(sh["ref_cents"]), "max_unit": int(sh["max_unit"]),
							"base_rate_milli": int(td["base_rate_milli"]), "tol_ref_cents": int(td["tol_ref_cents"]), "revenue_permille": int(td["revenue_permille"])})
	var dlg := OrderDialog.new()
	_show_dialog(dlg)
	var pid: int = int(_info["id"])
	dlg.confirmed.connect(func(id: Variant, qty: int, unit: int) -> void: shelve_pressed.emit(str(id), pid, int(_info.building.building_id), li, qty, unit))
	dlg.open({"kind": "sale", "title": "Démarrer une vente", "go_text": "Lancer la vente", "tick_s": float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR)), "max_hours": int(_info.get("max_hours", 24)),
		"speed_steps": steps, "items": items, "empty_text": "Aucun produit en stock pour cet emplacement."})


# --- Rayons (bâtiment de vente) ---------------------------------------------------------------------

func _view_racks(b: Dictionary) -> void:
	var sellable: Array = _info.get("sellable", [])
	var tick_s: float = float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR))
	for e in _info["sales_lines"]:
		var ed: Dictionary = e
		var li: int = int(ed["index"])
		var card: PanelContainer = _acard(UiTheme.A_FOCUS if li == _focus_rack else UiTheme.A_BORDER)
		_right.add_child(card)
		var v: VBoxContainer = _vbox(card)
		if bool(ed["busy"]):
			v.add_child(ProductPortrait.caption(str(ed["product_id"]), _lbl("Emplacement %d · %s" % [li + 1, str(ed["product"])], 24, 13, UiTheme.A_TEXT, true), UiTheme.fs(38, 22)))
			v.add_child(_bar(float(ed["ratio"]), UiTheme.A_ACTION, float(UiTheme.sp(6) if _compact else 12)))
			_kv2(v, "Vendu", "%d / %d" % [int(ed["sold"]), int(ed["qty"])])
			_kv2(v, "Prix", str(ed["price_text"]))
			_kv2(v, "Encaissé", str(ed["earned_text"]), UiTheme.A_ACTION)
			var rate: int = int(ed.get("rate_milli", 0))
			if rate > 0:
				v.add_child(_lbl("Reste : %s" % OrderDialog.real_text((int(ed["left"]) * 1000000 + rate - 1) / rate, tick_s), 22, 12, UiTheme.A_SOFT))
			else:
				v.add_child(_lbl("Plus personne n'achète à ce prix", 21, 12, UiTheme.A_WARN, true))
			v.add_child(_abtn("Arrêter", "secondary", func() -> void: cancel_sale_pressed.emit(int(_info["id"]), int(_info.building.building_id), li)))
		else:
			v.add_child(_lbl("Emplacement %d · libre" % (li + 1), 24, 13, UiTheme.A_TEXT, true))
			if sellable.is_empty():
				v.add_child(_lbl("Aucun produit en stock", 20, 11, UiTheme.A_WARN))
			else:
				var go: Button = _abtn("Démarrer une vente", "primary", func() -> void: _open_sale_dialog(li))
				go.set_meta("tut", "add_order")
				v.add_child(go)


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
				_product_list_scroll = _scroll.scroll_vertical
				_prod = pid
				_scroll_top = true
				_render())
			rb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			rb.custom_minimum_size.y = UiTheme.tap() * 1.4
			_right.add_child(ProductPortrait.on_button(rb, pid, UiTheme.fs(36, 22)))
		if shown == 0:
			_right.add_child(_lbl("Aucun produit en stock%s." % (" compatible avec cet emplacement" if not _lock.is_empty() else ""), 20, 11, UiTheme.A_WARN))
		var tr: ProductSheet = ProductSheet.new()
		_right.add_child(tr)
		tr.setup_tracking((sale["tracking"] as Dictionary)["listings"], (sale["tracking"] as Dictionary)["sales"])
		_wire_sheet(tr)
		return
	var sh := ProductSheet.new()
	sh.return_to_products = _back_to_products
	sh.shell = _screen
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


func _back_to_products() -> void:
	_prod = ""
	_scroll_top = true
	_render()
	_scroll.set_deferred("scroll_vertical", _product_list_scroll)


func _wire_sheet(sh: ProductSheet) -> void:
	sh.publish_pressed.connect(func(p: String, q: int, u: int) -> void: publish_pressed.emit(p, q, u))
	sh.shelve_pressed.connect(func(p: String, pa: int, bid: int, l: int, q: int, u: int) -> void: shelve_pressed.emit(p, pa, bid, l, q, u))
	sh.cancel_listing_pressed.connect(func(i: int) -> void: cancel_listing_pressed.emit(i))
	sh.relist_pressed.connect(func(i: int) -> void: relist_pressed.emit(i))
	sh.cancel_sale_pressed.connect(func(pa: int, bid: int, l: int) -> void: cancel_sale_pressed.emit(pa, bid, l))
	sh.open_shelf_pressed.connect(func(pa: int, bid: int, l: int) -> void: open_shelf_pressed.emit(pa, bid, l))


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


# --- Employés ----------------------------------------------------------------------------------

func _team_screen() -> void:
	_ensure_screen()
	_attach_scroll(_holder)
	_screen.setup("Affectation", "", str(_info.building.name), UiIcon.atlas_texture(UiIcon.Kind.PERSON))
	_screen.set_tabs([], "")
	_screen.set_wallet(_info.cash_text, _info.tokens_text)
	_screen.clear_body()
	_screen.clear_footer()
	_screen.set_footer_visible(false)
	_attach_scroll(_screen.body)
	_back_bar()
	_sec_team(_info.building)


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
		var narrow := mobile_landscape()
		var h := BoxContainer.new()
		h.vertical = narrow
		h.add_theme_constant_override("separation", UiTheme.sp(2) if narrow else 12)
		card.add_child(h)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not narrow:
			h.add_child(EmployeePortrait.make(p, 72))
		h.add_child(v)
		var eid: int = int(p.id)
		var release := _btn("Libérer", UiTheme.NAVY_LIGHT, 140, 48, func() -> void: unassign_pressed.emit(eid), 19)
		var inline_action := narrow and n_lines == 1
		var line: Container
		if narrow:
			line = EmployeePortrait.heading(v, p, "", release if inline_action else null)
		else:
			line = HBoxContainer.new()
			line.add_theme_constant_override("separation", 10)
			v.add_child(line)
			line.add_child(EmployeePortrait.link(UiTheme.label(str(p.name), 26, UiTheme.TEXT, 5), p))
			line.add_child(UiTheme.chip(str(p.spec_name), p.spec_color, 16))
		line.add_child(UiTheme.chip("Ligne %d" % (int(p.line) + 1), UiTheme.GOLD, UiTheme.sp(11) if narrow else 16))
		_line(v, "%s · salaire %s" % [p.yield_text, p.wage_text], 18, UiTheme.RED if bool(p.suspended) else UiTheme.GREEN)
		_line(v, "Compétences : %s" % str(p.get("skills_text", "")), 16)
		if not inline_action:
			var col: Container = HFlowContainer.new() if narrow else VBoxContainer.new()
			h.add_child(col)
			if n_lines > 1:
				var mv: Container = HFlowContainer.new() if narrow else HBoxContainer.new()
				mv.add_theme_constant_override("separation", 6)
				col.add_child(mv)
				for li in n_lines:
					if li == int(p["line"]):
						continue
					var l2: int = li
					mv.add_child(_btn("→ L%d" % (l2 + 1), UiTheme.BLUE, 76, 44, func() -> void: assign_pressed.emit(eid, l2), 17))
			col.add_child(release)
		_right.add_child(card)
	if free_posts > 0:
		var empty: PanelContainer = _card(Color("#2c3b52"))
		_line(empty, "%d poste%s libre%s : choisis un employé ci-dessous (et sa ligne)." % [free_posts, "s" if free_posts > 1 else "", "s" if free_posts > 1 else ""], 20)
		_right.add_child(empty)
	_line(_right, "Tous les employés sur une même ligne la rendent plus rapide (rendements dégressifs) ; un par ligne permet de lancer plusieurs productions. Plus de niveaux = plus de postes et de lignes.", 16)
	_line(_right, "Employés disponibles · classés par rendement ici (★ = spécialiste)", 22, UiTheme.GOLD)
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
		var h2 := BoxContainer.new()
		h2.add_theme_constant_override("separation", 12)
		row.add_child(h2)
		var narrow := mobile_landscape()
		h2.vertical = narrow
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not narrow:
			h2.add_child(EmployeePortrait.make(d, 64))
		h2.add_child(info)
		var prefix := "★ " if bool(d.star) else ""
		if narrow:
			EmployeePortrait.heading(info, d, prefix)
		else:
			var line2 := HBoxContainer.new()
			line2.add_theme_constant_override("separation", 10)
			info.add_child(line2)
			line2.add_child(UiTheme.label(prefix + str(d.name), 24, UiTheme.TEXT, 5))
			line2.add_child(UiTheme.chip(str(d.spec_name), d.spec_color, 15))
		_line(info, "%s · %s" % [d.where, d.wage_text], 17)
		h2.add_child(UiTheme.label("%d %%" % int(d.yield_pct), 30, UiTheme.GOLD, 6))
		var eid2: int = int(d["id"])
		var full: bool = int(b["free_slots"]) <= 0
		if n_lines == 1:
			var assign: Button = _btn("Affecter", UiTheme.GREEN, 150, 52, func() -> void: assign_pressed.emit(eid2, 0), 19)
			assign.disabled = full
			if not full:
				assign.set_meta("tut", "assign")
			h2.add_child(assign)
		else:
			var lb: Container = HFlowContainer.new() if narrow else HBoxContainer.new()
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
		_line(_right, "Aucun employé disponible dans cette catégorie.", 20)
		_right.add_child(_btn("Aller au marché pour recruter", UiTheme.TEAL, 0, 56, func() -> void: market_pressed.emit(), 20))
