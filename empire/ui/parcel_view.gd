class_name ParcelView
extends Control
## Vue de la parcelle en bourg (maquette EW-068) : le terrain et ses bâtiments devant la région floutée, une étiquette
## par emplacement et une fiche au clic. Production et employés s'ouvrent dans une grande fenêtre (NightWindow).
## Affichage pur : main.gd fournit les données (refresh, voir `_parcel_view_info`) et traite les signaux.

signal activity_selected(slot: int)
signal solar_market(mode: String)
signal build_pressed(building_id: String)
signal upgrade_pressed()
signal demolish_pressed(slot: int, service: bool)
signal parcel_upgrade_pressed()
signal assign_pressed(employee_id: int, line: int)
signal unassign_pressed(employee_id: int)
signal boost_requested(target: Dictionary)
signal remove_order_pressed(line: int, index: int)
signal inventory_requested(product: String)
signal market_pressed(tab: String)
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
var _staff_before := []
var _return_line: int = -1          # ligne à retrouver après l'affectation d'un employé
var _shown_line := -1               # ligne ou rayon ouvert dans la fenêtre ; -1 : le premier libre
var _add_recipe: int = 0              # recette proposée en premier au lancement
var _focus_rack: int = -1
var _sale_drafts: Dictionary = {}   # produit → saisie (quantité, prix, canal) conservée entre deux ticks
var _sheet: ProductSheet:           # fiche de vente affichée, s'il y en a une
	get:
		return _desk.sheet if _desk is SaleDesk else null
var _estimate_units := 100
var _from_building_card := false
var _show_other_activities := false
var _show_service := false              # détail déplié sous la fiche d'un service
var _vacancy := {}                      # reçu confirmé, uniquement tant que cet emplacement est libre
var _screen: NightWindow = null         # production et employés, en grande fenêtre
var _screen_layer: CanvasLayer = null
var _desk: Node = null                  # onglet affiché dans cette fenêtre : LinesView, SaleDesk, FlowView ou TeamView
var _desk_key := []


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
		_screen_layer.visible = screen
	if not screen:
		_drop_desk()


func _ensure_screen() -> void:
	if _screen == null:
		_screen_layer = CanvasLayer.new()
		_screen_layer.layer = 38   # comme la boutique, sous le tchat et les confirmations
		add_child(_screen_layer)
		_screen = NightWindow.new()
		_screen.closed.connect(_close_screen)
		_screen.tab_picked.connect(_pick_view)
		_screen.refit.connect(func() -> void:
			if _use_screen():
				_drop_desk()
				_render())
		_screen_layer.add_child(_screen)
	_screen_layer.show()


func _drop_desk() -> void:
	if is_instance_valid(_desk):
		_desk.queue_free()
		_screen.clear()
	_desk = null
	_desk_key = []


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
	_shown_line = -1
	_focus_rack = -1
	_show_service = false
	section = id
	_render()
	section_changed.emit()


func refresh(info: Dictionary) -> void:
	var before := _info
	if before.get("built", false) and before.id == info.id and before.activity_slot == info.activity_slot and (
			not info.built or info.building.building_id != before.building.building_id):
		# Une synchronisation peut arriver avant le reçu. Aucun contexte ne suit le nouveau bâtiment.
		_hist.clear()
		_from_building_card = false
		_return_line = -1
		_preview = ""
		_apply_ctx({"section": "" if section in ["production", "team", "building_card", "building_upgrade"] else section,
			"view": "prod", "prod": "", "line": 0, "flow": {"prod": "", "line": -1, "target": ""}, "lock": {}})
		_add_recipe = 0
	if info.id != before.get("id", -1) or info.activity_slot != before.get("activity_slot", -1):
		_show_other_activities = false
	if info.id != before.get("id", -1) or info.built:
		_preview = ""
	if info.id != before.get("id", -1):
		section = "" if not before.is_empty() else section
		_decor.look_at_point(info.get("longitude", 0.0), info.get("latitude", 0.0))
	_info = info
	if not _vacancy.is_empty() and not _vacant():
		_vacancy = {}
	# Après « Affecter un employé » : retour automatique à la ligne concernée dès que l'affectation a eu lieu.
	if _return_line >= 0 and section == "team" and info.has("building"):
		var lines: Array = (info["building"] as Dictionary).get("lines", [])
		if _return_line < lines.size() and not _hist.is_empty() and (lines[_return_line].staff as Array).any(func(person: Dictionary) -> bool:
			return not _staff_before.has(int(person.id))):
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
		"vacancy":
			return id if _vacant() else ""
		"production", "team", "building_card", "building_upgrade":
			if _info.built:
				return "building_card" if _info.building.get("type") == EnergyRules.PLANT else id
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


func _render() -> void:
	if _info.is_empty():
		return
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
			rows.append(_built_spot(spot, str(site.name), int(site.level), 1 if site.get("type") == EnergyRules.PLANT else best, float(site.get("work_ratio", -1.0)), str(site.get("idle", "")), built_target))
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
		"demolish":
			if _can_demolish() and section in ["building_card", "hq"]:
				demolish_pressed.emit(hq_slot if section == "hq" else int(_info.activity_slot), section == "hq")
		"replace":
			if section == "vacancy" and _vacant():
				set_section("hqbuild" if _vacancy.service else "build")
		"later": set_section("")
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
		"solar_market": solar_market.emit("sell")
		"solar_find": _pick("activity:" + value)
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
	if b.get("type") == EnergyRules.PLANT:
		var e: Dictionary = b.energy
		var facts := [["Production solaire", "+%s/h" % EnergyRules.exact_amount(b.rate)],
			["Recharge naturelle", "+%s/h" % EnergyRules.exact_amount(b.natural)],
			["Capacité ajoutée", "+%d" % b.capacity],
			["Réserve commune", "%s / %s" % [EnergyRules.exact_amount(e.now), EnergyRules.exact_amount(e.cap)]],
			["Solaire revendable", Money.grouped(int(e.green)/1000)]]
		var solar := [["text", "En construction" if b.upgrading else "Production automatique, sans employé."], ["rows",facts]]
		if _can_demolish():
			solar.append(["button","Vendre de l’énergie","solar_market","gold"])
		_demolition_footer(solar)
		return [b.name,solar]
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
	_demolition_footer(blocks)
	return ["%s · Niveau %d/%d" % [b.name, b.level, b.max_level], blocks]


func _can_demolish() -> bool:
	return _info.owned and not _info.foreign_owner and not _scene.visit_only and not _info.get("read_only", false)


func _demolition_footer(blocks: Array) -> void:
	if _can_demolish():
		blocks.append(["button", "Démolir", "demolish", "danger"])
	elif _info.owned and _info.get("read_only", false):
		blocks.append(["text", "Démolition indisponible pendant la vente. Retire l’annonce ou attends la fin de l’enchère."])


func _vacant() -> bool:
	if _vacancy.is_empty() or _vacancy.parcel_id != _info.id or not _can_demolish():
		return false
	if _vacancy.service:
		return hq_slot == int(_vacancy.slot) and _info.hq_pads[hq_slot].is_empty()
	return _info.activity_slot == int(_vacancy.slot) and not _info.built


func show_vacancy(receipt: Dictionary) -> void:
	_vacancy = receipt
	if not _vacant():
		return
	_preview = ""
	_show_other_activities = false
	set_section("vacancy")


func _page_vacancy() -> Array:
	var place := "Service" if _vacancy.service else "Activité"
	var rows := [["%s %d" % [place, int(_vacancy.slot) + 1], "Parcelle n° %d" % _info.id],
		["Crédit reçu", Money.format_short(_vacancy.refund)]]
	if int(_vacancy.get("energy_lost_milli", 0)) > 0:
		rows.append(["Énergie perdue", EnergyRules.exact_amount(int(_vacancy.energy_lost_milli))])
	if int(_vacancy.estimated) > 0:
		rows.append(["Part estimée", Money.format(_vacancy.estimated)])
	if int(_vacancy.unknown) > 0:
		rows.append(["Niveaux non chiffrables", str(int(_vacancy.unknown))])
	return ["Emplacement libre", [["rows", rows], ["button", "Construire ici", "replace", "gold"],
		["button", "Plus tard", "later", "dark"]]]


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
	var blocks := []
	for item: Dictionary in _info.others:
		if item.id != EnergyRules.PLANT:
			others.append(item)
			continue
		var existing := -1
		for i in _info.sites.size():
			if _info.sites[i].get("type") == EnergyRules.PLANT:
				existing = i
		if existing >= 0 and build:
			blocks.append(["button","Voir la centrale · Activité %d" % (existing + 1),"solar_find:%d" % existing,"dark"])
		else:
			near.append(item)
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
	# Le pad logique est conservé. Un service déjà installé n'est jamais proposé une deuxième fois.
	var preferred := str(_vacancy.kind) if _vacant() and _vacancy.service else str(Visuals.service_keys(_info.hq_pads)[hq_slot])
	var choices := [_hq_entry(preferred)]
	for entry: Dictionary in _info.hq_list:
		if entry.kind != preferred and entry.open and not entry.placed:
			choices.append(entry)
	var blocks := []
	for entry: Dictionary in choices:
		if entry.is_empty() or entry.placed:
			continue
		var row := {"image": Visuals.texture(Visuals.picture_path(entry.kind, 1).trim_prefix(Visuals.ROOT)), "name": entry.name, "note": entry.bonus_next, "detail": "Travaux · " + str(entry.hours_text),
			"price": entry.short_price, "action": "hq_build:" + str(entry.kind) if entry.can else ""}
		blocks.append(["build", row])
		if entry.short_of != "":
			blocks.append(["text", str(entry.short_of) + "."])
	blocks.append(["text", "Tu as %s ducats." % _info.cash_text])
	return ["Construire · Service %d" % (hq_slot + 1), blocks]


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
	_demolition_footer(blocks)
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
	if int(_info.plot_level) < int(p.max):
		var preview := {"id": _info.id, "skin": _info.get("skin",""), "biome_key": _info.biome_key, "plot_level": int(p.target),
			"sites": _info.sites, "hq_pads": _info.hq_pads, "built": false}
		blocks.append(["heading", "Niveau %d · %s" % [p.target, Visuals.DECOR_NAMES[int(p.target)-1]]])
		blocks.append(["land_preview", preview])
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
	if _info.owned:
		blocks.append(["button", "Apparence", "appearance", "dark"])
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

## Contexte courant (pour « Retour » et le retour depuis un rayon d'une autre parcelle).
func context() -> Dictionary:
	return {"section": section, "view": _view, "prod": _prod, "line": _sel_line, "shown": _shown_line, "flow": _flow_sel.duplicate(), "lock": _lock.duplicate(), "rack": _focus_rack}


func _apply_ctx(c: Dictionary) -> void:
	section = str(c["section"])
	_view = str(c["view"])
	_prod = str(c["prod"])
	_sel_line = int(c["line"])
	_shown_line = int(c.get("shown", -1))
	_flow_sel = (c["flow"] as Dictionary).duplicate()
	_lock = (c["lock"] as Dictionary).duplicate()
	_focus_rack = int(c.get("rack", -1))
	_drop_desk()


func restore(c: Dictionary) -> void:
	_from_building_card = false
	_apply_ctx(c)
	_hist.clear()
	_render()
	section_changed.emit()


func _push() -> void:
	_hist.append(context())


## Retour d'un cran : liste de l'équipe, vue précédente de l'exploitation, puis fiche, puis bourg. Faux depuis le bourg,
## ou quand un rayon ouvert depuis une autre parcelle doit y ramener.
func go_back() -> bool:
	if _desk is LinesView and _desk.back() or _desk is SaleDesk and _desk.close_price():
		pass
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
	_shown_line = line
	_drop_desk()
	_render()


func selected_line() -> int:
	return _sel_line


## Arrivée depuis « Voir le rayon » : ouvre la vue des emplacements en mettant l'emplacement en évidence.
func focus_rack(line: int) -> void:
	_from_building_card = false
	section = "production"
	_view = "prod"
	_focus_rack = line
	_shown_line = line
	_drop_desk()
	_render()
	section_changed.emit()


func reset_qty(pid: String) -> void:
	(_sale_drafts.get(pid, {}) as Dictionary).erase("qty")


## Onglet « Production », « Stock et ventes » ou « Vue des flux ».
func _pick_view(id: String) -> void:
	if id == _view:
		return
	_hist.clear()
	_lock = {}
	_return_line = -1
	_view = id
	if id == "flow" and _prod != "":
		_flow_sel["prod"] = _prod
	_render()


## Ouvre une autre vue de l'exploitation ; « Retour » ramène à celle-ci.
func _go(view: String, pid: String = _prod) -> void:
	_push()
	section = "production"
	_view = view
	_prod = pid
	_lock = {}
	_drop_desk()
	_render()


## Partie de « Rang F · Agriculture · Cadence +10 % » qui concerne la cadence (« +10 % »), sinon vide.
static func cadence_bonus(bonus_text: String) -> String:
	for part in bonus_text.split(" · "):
		if part.begins_with("Cadence "):
			return part.substr(8)
	return ""


func _sec_production(b: Dictionary) -> void:
	_ensure_screen()
	var place := str(_info.place_name).get_slice(" · ", 0)
	var bonus := cadence_bonus(str(_info.sites[_info.activity_slot].get("bonus_text", "")))
	_screen.setup(str(b.name), "%s, niveau %d%s" % [place, int(b.level), ", cadence " + bonus if bonus != "" else ""],
		[["prod", "Rayons" if _info.has("sales_lines") else "Production"], ["sale", "Stock et ventes"], ["flow", "Vue des flux"]], _view)
	var back := not _hist.is_empty() or _can_return
	var key := [_info.id, b.building_id, _view]
	var fresh := key != _desk_key
	if fresh:
		_drop_desk()
		_desk_key = key
		_screen.scroll_to_top()
	match _view:
		"sale":
			if fresh:
				_open_desk(SaleDesk.new(_screen, _sale_drafts), _on_sale)
				_desk.product = _prod
			_desk.lock = _lock
			var places := [int(_info.warehouse.used), int(_info.warehouse.capacity)]
			_desk.refresh((_info["sale"] as Dictionary).merged({"places": places}), back)
			_prod = _desk.product
		"flow":
			if fresh:
				_open_desk(FlowView.new(_screen), Callable())
				_desk.step_pressed.connect(_on_flow_step)
				_desk.back_pressed.connect(_step_back)
			_desk.refresh(_info, _flow_sel, back)
		_:
			if fresh:
				_open_desk(LinesView.new(_screen, _shown_line), _on_line)
			_desk.recipe = _add_recipe
			_desk.refresh(_info, back)
			_shown_line = _desk.line


func _open_desk(desk: Node, listener: Callable) -> void:
	_desk = desk
	if listener.is_valid():
		desk.connect("asked", listener)
	add_child(desk)


## « Retour » dans la fenêtre : la vue précédente, sinon la parcelle d'où l'on vient.
func _step_back() -> void:
	if not _hist.is_empty():
		_back_context()
	else:
		return_pressed.emit()


func _on_line(kind: String, args: Array) -> void:
	var b: Dictionary = _info.building
	match kind:
		"back": _step_back()
		"pick":
			_shown_line = args[0]
			if _info.has("sales_lines"):
				_focus_rack = args[0]
			else:
				_sel_line = args[0]
			_desk.line = args[0]
			_render()
		"upgrade": upgrade_pressed.emit()
		"works": boost_requested.emit({"kind": "building", "id": b.building_id, "level": b.upgrade_to})
		"team":
			_push()
			_return_line = args[0]
			_staff_before = (b.lines[_return_line].staff as Array).map(func(person: Dictionary) -> int: return int(person.id))
			section = "team"
			_render()
			section_changed.emit()
		"stock": _go("sale", args[0])
		"stop": remove_order_pressed.emit(args[0], 0)
		"boost": boost_requested.emit({"kind": "production", "id": b.building_id, "line": args[0], "task_id": args[1]})
		"stop_sale": cancel_sale_pressed.emit(int(_info.id), int(b.building_id), args[0])
		"sell": shelve_pressed.emit(args[0], int(_info.id), int(b.building_id), args[1], args[2], args[3])
		"market": market_pressed.emit("products")


func _on_sale(kind: String, args: Array) -> void:
	match kind:
		"back": _step_back()
		"product": _prod = args[0]
		"unlock":
			_lock = {}
			_render()
		"flow":
			_flow_sel["prod"] = args[0]
			_go("flow")
		"market": market_pressed.emit("products")
		_:
			callv("emit_signal", [kind] + args)


## Nouveau prix d'une annonce, dans la fiche de droite de « Stock et ventes ».
func show_price(cfg: Dictionary) -> PriceForm:
	return _desk.show_price(cfg) if _desk is SaleDesk else null


func _on_flow_step(kind: String, data: Dictionary) -> void:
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
			_sel_line = maxi(int(data.get("line", 0)), 0)
			_shown_line = _sel_line
			_add_recipe = maxi(int(_info.sale.flow.views.get(str(data["id"]), {}).get("recipe", -1)), 0)
			_view = "prod"
			_render()
		"stock": _go("sale", str(data["id"]))
		"market", "shelf":
			var pid := str(data["id"])
			if not _sale_drafts.has(pid):
				_sale_drafts[pid] = {"pid": pid}
			_sale_drafts[pid]["chan"] = kind
			for entry: Dictionary in _info.sale.sheets.get(pid, {}).get("channels", [{}, {}])[1].get("targets", []):
				if kind == "shelf" and "%d:%d" % [int(entry.parcel_id), int(entry.line)] == str(data.get("target", "")):
					_sale_drafts[pid]["target"] = "%d:%d" % [int(entry.building_id), int(entry.line)]
			_go("sale", pid)


# --- Employés ----------------------------------------------------------------------------------

func _team_screen() -> void:
	_ensure_screen()
	_screen.setup("Équipe", "%s, %s" % [str(_info.building.name), str(_info.place_name).get_slice(" · ", 0)])
	var key := [_info.id, _info.building.building_id, "team"]
	if key != _desk_key:
		_drop_desk()
		_desk_key = key
		_screen.scroll_to_top()
		_open_desk(TeamView.new(_screen), _on_team)
	_desk.refresh(_info, not _hist.is_empty(), _return_line)


func _on_team(kind: String, args: Array) -> void:
	match kind:
		"back": _step_back()
		"assign": assign_pressed.emit(args[0], args[1])
		"release": unassign_pressed.emit(args[0])
		"market": market_pressed.emit("employees")


## Règles du jeu, par le chemin de l'autoload (les tests lancés en --script compilent ce fichier avant les autoloads).
func _ruleset() -> Ruleset:
	return get_node("/root/DataRegistry").ruleset
