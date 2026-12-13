class_name ParcelView
extends Control
## Vue de la parcelle (remplace la carte du monde) : le terrain autour de l'entreprise avec le bâtiment au
## centre (ParcelScene), et à droite le panneau du menu choisi en bas :
## Production · Employés · Améliorations · Entreprise (stats) · Parcelles · (Construire / Terrain).
## Affichage pur : main.gd fournit les données (refresh, voir `_parcel_view_info`) et traite les signaux.

signal activity_picked(slot: int)
signal activity_selected(slot: int)
signal build_pressed(building_id: String)
signal upgrade_pressed()
signal parcel_upgrade_pressed()
signal assign_pressed(employee_id: int, line: int)
signal unassign_pressed(employee_id: int)
signal boost_requested(target: Dictionary)
signal queue_pressed(line: int, recipe: int, count: int)
signal remove_order_pressed(line: int, index: int)
signal parcel_picked(parcel_id: int)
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

var section: String = "production"
var _service_filter := ""
var hq_slot: int = -1               # emplacement d'entreprise sélectionné (sections hq / hqbuild)
var _info: Dictionary = {}
var _filter: String = ""
var _left: VBoxContainer
var _right: VBoxContainer
var _section_title: Label
var _preview := ""
var _columns: BoxContainer
var _margin: MarginContainer
var _actions: PanelContainer
var _scene: ParcelScene
var _head: HBoxContainer
var _tags: HBoxContainer
var _status_margin: MarginContainer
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
var _add_recipe: int = 0              # recette proposée en premier dans la modale de démarrage
var _focus_rack: int = -1
var _product_list_scroll := 0
var _scroll_top: bool = false
var _sel_head: Control = null       # en-tête de la ligne dépliée (pour l'amener à l'écran)
var _sale_drafts: Dictionary = {}   # produit → saisie (quantité, prix, canal) conservée entre deux ticks
var _sheet: ProductSheet = null
var _scroll: ScrollContainer
var _help_slot: VBoxContainer
const MobileOverview := preload("res://empire/ui/parcel_mobile_overview.gd")
var _mobile: MobileOverview
var _last_narrow := false
var _shade := ColorRect.new()
var _close_sheet: Button
var _footer := VBoxContainer.new()
var _estimate_units := 100
var _from_building_card := false
var _sheet_open := false
var _show_other_activities := false
var _expanded_stats := {"Ce bâtiment": true}
var _shade_press := Vector2.INF
var _screen: ScreenModal = null         # fiche de production en fenêtre quasi plein écran (téléphone en paysage)
var _order_dialog: OrderDialog
var _screen_layer: CanvasLayer = null
var _scroll_home: VBoxContainer         # emplacement d'origine de la zone défilante (volet latéral)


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
	bg.color = Color("#152e3f") if mobile_landscape() else UiTheme.NAVY_DARK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_shade.color = Color("#07101b80")
	_shade.gui_input.connect(_on_shade_input)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	_shade.hide()
	var margin := MarginContainer.new()
	_margin = margin
	_margin.mouse_filter = MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_top", 120)
	margin.add_theme_constant_override("margin_bottom", 178)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	add_child(margin)
	var cols := BoxContainer.new()
	_columns = cols
	_columns.mouse_filter = MOUSE_FILTER_IGNORE
	cols.add_theme_constant_override("separation", 20)
	margin.add_child(cols)
	_left = VBoxContainer.new()
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left.add_theme_constant_override("separation", 8)
	cols.add_child(_left)
	_head = HBoxContainer.new()
	_head.add_theme_constant_override("separation", 12)
	_left.add_child(_head)
	_tags = HBoxContainer.new()
	_tags.add_theme_constant_override("separation", 6)
	_left.add_child(_tags)
	_scene = ParcelScene.new()
	_scene.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene.custom_minimum_size = Vector2(560, 300)
	_scene.spot_pressed.connect(_on_spot)
	_scene.site_selected.connect(func(slot: int) -> void:
		if slot != int(_info.get("activity_slot", -1)):
			_sel_line = 0
			_view = "prod"
			_prod = ""
		activity_selected.emit(slot)
		set_section("building_card"))
	_left.add_child(_scene)
	_status_box = VBoxContainer.new()
	_status_box.add_theme_constant_override("separation", 4)
	_status_margin = MarginContainer.new()
	if _compact and win.aspect() > 1:
		var details := ScrollContainer.new()
		UiTheme.touch_scroll(details)
		details.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		details.size_flags_vertical = Control.SIZE_EXPAND_FILL
		details.size_flags_stretch_ratio = 0.6
		_left.add_child(details)
		_status_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		details.add_child(_status_margin)
	else:
		_left.add_child(_status_margin)
	_status_margin.add_child(_status_box)
	var rpanel := PanelContainer.new()
	_actions = rpanel
	rpanel.custom_minimum_size = Vector2(360.0 * _k if _compact else 660.0, 0)
	rpanel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, _s(16)))
	cols.add_child(rpanel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rpanel.add_child(rv)
	_section_title = UiTheme.a_label("", _s(11 if _compact else 20), UiTheme.A_ACTION, true)
	_section_title.clip_text = true
	_section_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var heading := HBoxContainer.new()
	_section_title.add_theme_font_override("font", ScreenModal.PLAYFAIR)
	rv.add_child(heading)
	_section_title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(_section_title)
	_close_sheet = Button.new()
	_close_sheet.flat = true
	_close_sheet.icon = UiIcon.atlas_texture(UiIcon.Kind.CLOSE)
	_close_sheet.custom_minimum_size = Vector2.ONE * UiTheme.tap()
	_close_sheet.add_theme_constant_override("icon_max_width", UiTheme.sp(17))
	_close_sheet.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_sheet.accessibility_name = "Fermer le volet"
	_close_sheet.pressed.connect(_close_mobile_sheet)
	heading.add_child(_close_sheet)
	var scroll := ScrollContainer.new()
	_scroll = scroll
	UiTheme.touch_scroll(scroll)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(scroll)
	_scroll_home = rv
	var rpad := MarginContainer.new()
	rpad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rpad.add_theme_constant_override("margin_right", _s(12 if _compact else 20))
	scroll.add_child(rpad)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 10)
	rpad.add_child(_right)
	_help_slot = VBoxContainer.new()
	rv.add_child(_footer)
	rv.add_child(_help_slot)
	UiTheme.mobile_fit(rv, 1.0)   # téléphone : plancher de lisibilité et cibles tactiles pour les sections encore en tailles de bureau
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var was_mobile := _last_narrow
	var mobile := mobile_landscape()
	_last_narrow = mobile
	var landscape := UiTheme.window_size().aspect() > 1
	_scene.mobile_landscape = mobile
	_scene.blueprint_background = landscape
	if landscape and _mobile == null:
		_mobile = MobileOverview.new()
		add_child(_mobile)
		_mobile.action_requested.connect(_mobile_action)
		_mobile.site_requested.connect(_pick_site)
		_mobile.service_requested.connect(_service_shortcut)
	if _mobile != null:
		_mobile.visible = landscape
		if landscape:
			var host: Control = self if mobile else _left
			if _mobile.get_parent() != host:
				_mobile.reparent(host, false)
			if mobile and _mobile.get_index() > _shade.get_index():
				move_child(_mobile, _shade.get_index())
			_mobile.size_flags_vertical = SIZE_EXPAND_FILL
			if _scene.get_parent() != _mobile.terrain:
				_scene.reparent(_mobile.terrain, false)
			_mobile.configure_layout(mobile)
		elif _scene.get_parent() != _left:
			_scene.reparent(_left, false)
			_left.move_child(_scene, _tags.get_index() + 1)
	_left.visible = not mobile
	_compact = UiTheme.compact_mode()
	_k = UiTheme.design_k()
	_head.visible = not landscape
	_tags.visible = not landscape and _compact
	var status_parent := _status_margin.get_parent()
	if status_parent is ScrollContainer:
		status_parent.visible = not landscape
	else:
		_status_margin.visible = not landscape
	_close_sheet.visible = mobile
	_actions.size_flags_horizontal = SIZE_EXPAND_FILL if mobile else SIZE_FILL
	if mobile:
		var safe := UiTheme.available_rect(size)
		var top := safe.position.y + UiTheme.sp(50)
		var bottom := size.y - safe.end.y + UiTheme.sp(54)
		_mobile.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_mobile.offset_top = top
		_mobile.offset_bottom = -bottom
		_mobile.offset_left = safe.position.x
		_mobile.offset_right = safe.end.x - size.x
		var width := minf(safe.size.x, clampf(safe.size.x * 0.43, UiTheme.sp(300), UiTheme.sp(510)))
		_margin.add_theme_constant_override("margin_top", roundi(top))
		_margin.add_theme_constant_override("margin_bottom", roundi(bottom))
		_margin.add_theme_constant_override("margin_left", roundi(safe.end.x - width))
		_margin.add_theme_constant_override("margin_right", roundi(size.x - safe.end.x))
		_columns.vertical = false
		_actions.custom_minimum_size = Vector2.ZERO
		_scene.custom_minimum_size = Vector2.ZERO
		var paper := UiTheme.a_box(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 0, 0, UiTheme.sp(12))
		paper.set_border_width_all(0)
		paper.border_width_left = UiTheme.sp(1)
		_actions.add_theme_stylebox_override("panel", paper)
		_section_title.add_theme_font_override("font", MobileOverview.SERIF)
		_section_title.add_theme_font_size_override("font_size", UiTheme.sp(21))
	else:
		if was_mobile:
			_sheet_open = false
		_margin.add_theme_constant_override("margin_left", 30)
		_margin.add_theme_constant_override("margin_right", 30)
		_layout_regular()
		if was_mobile:
			_actions.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, _s(16)))
			_section_title.add_theme_font_override("font", ScreenModal.PLAYFAIR)
			_section_title.add_theme_font_size_override("font_size", _s(11 if _compact else 20))
	_sync_sheet()
	if mobile != was_mobile and not _info.is_empty():
		_render()


func _layout_regular() -> void:
	var portrait := size.y > size.x
	_margin.add_theme_constant_override("margin_top", UiTheme.fs(120, 97 if portrait else 64))
	_margin.add_theme_constant_override("margin_bottom", UiTheme.fs(178, 59))
	_columns.vertical = portrait
	_status_margin.add_theme_constant_override("margin_left", UiTheme.sp(59) if portrait else 0)
	_scene.custom_minimum_size = Vector2(0, 260 if portrait else 170)
	_actions.custom_minimum_size.x = 0 if portrait else (UiTheme.sp(minf(360.0, UiTheme.window_size().x * 0.46)) if _compact else 660.0)
	_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_actions.size_flags_stretch_ratio = 0.83 if portrait else 1.0
	if not portrait:
		var unit := size.x / maxf(UiTheme.window_size().x, 1)
		_margin.add_theme_constant_override("margin_top", roundi(77 * unit))
		_margin.add_theme_constant_override("margin_bottom", roundi(77 * unit))
		_margin.add_theme_constant_override("margin_left", roundi(13 * unit))
		_margin.add_theme_constant_override("margin_right", roundi(13 * unit))
		_actions.custom_minimum_size.x = size.x * 0.312
		_section_title.add_theme_font_size_override("font_size", roundi(21 * unit))
		_scene.custom_minimum_size = Vector2.ZERO


func mobile_landscape() -> bool:
	return UiTheme.narrow_layout() and UiTheme.window_size().aspect() > 1


func _sync_sheet() -> void:
	var screen := _use_screen()
	_shade.visible = mobile_landscape() and _sheet_open and not screen
	_margin.visible = not mobile_landscape() or (_sheet_open and not screen)
	if _screen_layer != null:
		_screen_layer.visible = screen and not is_instance_valid(_order_dialog)
	if not screen:
		_attach_scroll(_scroll_home)


## Téléphone en paysage : la fiche de production s'ouvre en fenêtre quasi plein écran (ScreenModal) au lieu du volet latéral.
func _use_screen() -> bool:
	if not _info.get("built", false) or not _info.get("owned", false):
		return false
	if section == "team":
		return _sheet_open
	return section == "production" and (_sheet_open or (not mobile_landscape() and _view == "sale" and _prod != ""))


## Vrai quand la fenêtre plein écran de la fiche de production est affichée (couche 38).
func screen_visible() -> bool:
	return _screen_layer != null and is_instance_valid(_screen_layer) and _screen_layer.visible


func _ensure_screen() -> void:
	if _screen == null:
		_screen_layer = CanvasLayer.new()
		_screen_layer.layer = 38   # comme la boutique : recouvre la barre du haut, le tchat et la recherche
		add_child(_screen_layer)
		_screen = ScreenModal.new()
		_screen.closed.connect(_close_mobile_sheet)
		_screen.tab_picked.connect(_pick_view)
		_screen_layer.add_child(_screen)
	_screen_layer.visible = not is_instance_valid(_order_dialog)


## La zone défilante du volet sert aussi de corps à la fenêtre (stock, flux, rayons) : on la déplace sans la reconstruire.
func _attach_scroll(parent: Control) -> void:
	if _scroll == null or _scroll.get_parent() == parent:
		return
	_scroll.reparent(parent, false)
	if parent == _scroll_home:
		_scroll_home.move_child(_scroll, 1)


func _close_mobile_sheet() -> void:
	if section == "team" and _sheet_open and bool(_info.get("built", false)):
		set_section("building_card")
		return
	if _from_building_card and section == "production":
		set_section("building_card")
		return
	if not mobile_landscape() and not _sheet_open:
		_back_to_products()
		return
	_hist.clear()
	_sheet_open = false
	_sync_sheet()
	_render()
	section_changed.emit()


func _on_shade_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_shade_press = event.position
		elif not event.canceled and event.position.distance_to(_shade_press) <= UiTheme.sp(6):
			_close_mobile_sheet()
	elif event is InputEventMouseMotion and event.position.distance_to(_shade_press) > UiTheme.sp(6):
		_shade_press = Vector2.INF


func nav_section() -> String:
	if mobile_landscape() and not _sheet_open:
		return "production" if _info.get("owned", false) else "zone"
	return section


func open_service_pad(slot: int) -> void:
	_on_spot("hq:%d" % slot)


func _service_shortcut(kind: String) -> void:
	var service := _hq_entry(kind)
	if service.is_empty():
		return
	if service.placed:
		open_service_pad(int(service.slot))
		return
	var pads: Array = _info.get("hq_pads", [])
	for slot in pads.size():
		if pads[slot].is_empty():
			hq_slot = slot
			set_section("hqbuild")
			_service_filter = kind
			_render()
			return


func _mobile_action(id: String) -> void:
	match id:
		"acquire": purchase_requested.emit(int(_info.id), int(_info.price), int(_info.rank))
		"quote", "bid": action_pressed.emit(id)
		"stock":
			_view = "sale"
			_prod = _mobile.product_id
			set_section("production")
		"production":
			_view = "prod"
			set_section("production")
		_: set_section(id)


func open_activity() -> void:
	_view = "prod"
	set_section("production" if _info.built else "build")


## Sections : production, team, upgrade, stats, parcels (bâtiment construit) ; build, stats, parcels (terrain nu
## possédé) ; zone, parcels (parcelle libre).
func set_section(id: String) -> void:
	_service_filter = ""
	_from_building_card = false
	_sheet_open = mobile_landscape() or id in ["production", "team"]
	_hist.clear()
	_return_line = -1
	_lock = {}
	_scroll_top = true
	section = id
	_render()
	section_changed.emit()


func refresh(info: Dictionary) -> void:
	if info.owned and not _info.is_empty() and not _info.owned:
		_sheet_open = false
	if info.id != _info.get("id", -1) or info.activity_slot != _info.get("activity_slot", -1):
		_show_other_activities = false
	if info.id != _info.get("id", -1) or info.built:
		_preview = ""
	# Un rafraîchissement identique garde le champ et le clavier natif en place.
	if is_instance_valid(_sheet) and info == _info and _sheet._draft.has("qty"):
		return
	_info = info
	# Après « Affecter un employé » : retour automatique à la ligne concernée dès que l'affectation a eu lieu.
	if _return_line >= 0 and section == "team" and info.has("building"):
		var lines: Array = (info["building"] as Dictionary).get("lines", [])
		if _return_line < lines.size() and not ((lines[_return_line] as Dictionary)["staff"] as Array).is_empty() and not _hist.is_empty():
			_back_context()
			return
	_render()


func _pick_site(slot: int) -> void:
	var site: Dictionary = _info.sites[slot]
	if site.has("id"):
		_scene.select_site(slot)
	else:
		activity_picked.emit(slot)


func _on_spot(id: String) -> void:
	if id.begins_with("activity:"):
		activity_picked.emit(int(id.get_slice(":", 1)))
		return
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
		box.remove_child(c)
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
	_clear(_head)
	_clear(_tags)
	_clear(_status_box)
	_clear(_right)
	_clear(_footer)
	_footer.visible = section in ["building_card", "upgrade", "building_upgrade", "hq"]
	var i: Dictionary = _info
	var built: bool = bool(i["built"])
	var owned: bool = bool(i.get("owned", true))
	var allowed: Array
	if not owned:
		allowed = ["zone", "parcels"]
	elif not built:
		allowed = ["build", "stats", "parcels", "upgrade"]
		if i.has("hq_pads"):
			allowed.append_array(["hq", "hqbuild"])
	else:
		allowed = ["production", "building_card", "building_upgrade", "team", "upgrade", "stats", "parcels", "hq", "hqbuild"]
	if _mobile != null and _mobile.visible:
		allowed.append("details")
	if owned and section == "production" and not built:
		section = "build"
	if not allowed.has(section):
		section = allowed[0]
	_push_scene()
	_sync_sheet()
	if _mobile != null and _mobile.visible:
		var lines: Array = i.get("building", {}).get("lines", [])
		var line: Dictionary = lines[clampi(_sel_line, 0, lines.size() - 1)] if not lines.is_empty() else {}
		for candidate: Dictionary in lines:
			if line.get("queue", []).is_empty() and not candidate.queue.is_empty():
				line = candidate
		_mobile.refresh(i, line, _state_text(line) if not line.is_empty() else "")
		if mobile_landscape() and not _sheet_open:
			return
	else:
		_render_terrain(i, owned, built)
	_render_section(i, keep_scroll)


func _render_terrain(i: Dictionary, owned: bool, built: bool) -> void:
	_head.add_child(UiIcon.badge(str(i["rarity"]), i["rarity_color"], 50))
	var t: Label = UiTheme.label(str(i["title"]), UiTheme.fs(34,15), UiTheme.GOLD, 8)
	t.custom_minimum_size.x = 0
	t.tooltip_text = t.text
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_head.add_child(t)
	_tags.visible = _compact
	var tags := _tags if _compact else _head
	tags.add_child(UiTheme.chip(str(i["family"]), i["family_color"], UiTheme.fs(18,9)))
	if str(i["family2"]) != "":
		tags.add_child(UiTheme.chip(str(i["family2"]), i["family2_color"], UiTheme.fs(18,9)))
	tags.add_child(UiTheme.chip(str(i["biome"]), i["biome_color"], UiTheme.fs(18,9)))
	tags.add_child(UiTheme.chip(str(i["region"]), UiTheme.NAVY_LIGHT, UiTheme.fs(18,9)))
	if owned and i.has("sites"):
		tags.add_child(_abtn("Parcelle · niv. %d" % i.plot_level, "secondary", set_section.bind("upgrade")))
		var sites := HBoxContainer.new()
		_status_box.add_child(sites)
		for index in GameState.ACTIVITY_SLOTS:
			var site: Dictionary = i.sites[index]
			var btn := _abtn("Activité %d" % (index + 1), "primary" if index == i.activity_slot else "secondary", func() -> void: _pick_site(index))
			btn.tooltip_text = str(site.get("name", "Construire")) if site.open else str(site.requirement)
			if not site.open:
				btn.text = "Act. %d · niv. %d" % [index + 1, GameState.Land.rules.activity_levels[index]]
			if site.has("id"):
				btn.icon = _scene.site_image(index)
				btn.expand_icon = true
				btn.text = "%s\nActivité %d · niv. %d" % [site.name, index + 1, site.level]
			elif site.open:
				btn.text = "Construire\nActivité %d" % (index + 1)
			btn.custom_minimum_size.y = maxi(UiTheme.sp(58), UiTheme.tap())
			btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			btn.size_flags_horizontal = SIZE_EXPAND_FILL
			sites.add_child(btn)
		if i.sites[i.activity_slot].get("favored", false):
			_status_box.add_child(_lbl(str(i.sites[i.activity_slot].bonus_text), 20, 12, UiTheme.GREEN))
	# La fiche présente déjà le statut, le niveau et la cadence du site.
	if built and not _compact:
		return
	if built:
		var b: Dictionary = i["building"]
		_status_box.add_child(UiTheme.label("%s · niveau %d/%d" % [str(b["name"]), int(b["level"]), int(b["max_level"])], UiTheme.fs(26,13), UiTheme.TEXT, 5))
		var upg: bool = bool(b["upgrading"])
		_status_box.add_child(UiTheme.label(str(b["status"]), UiTheme.fs(20,11), UiTheme.GOLD if upg else (UiTheme.GREEN if bool(b["running"]) else UiTheme.ORANGE), 4))
		_status_box.add_child(_bar(float(b["up_ratio"]) if upg else float(b["ratio"]), UiTheme.GOLD if upg else UiTheme.GREEN, 14.0))
		_status_box.add_child(UiTheme.label("⚡ %s" % str(i.get("energy_text", "")), UiTheme.fs(18,10), UiTheme.TEXT_SOFT, 3))
		_status_box.add_child(_bar(float(i.get("energy_ratio", 0.0)), UiTheme.TEAL, 10.0))
	elif owned:
		_status_box.add_child(UiTheme.label("Emplacement %d libre · %s" % [int(i.get("activity_slot", 0)) + 1, str(i["owner_text"])], 22, UiTheme.TEXT_SOFT, 3))
	else:
		_status_box.add_child(UiTheme.label("Terrain libre · aucune entreprise", 22, UiTheme.TEXT_SOFT, 3))


func _render_section(i: Dictionary, keep_scroll: int) -> void:
	if section == "production" or section == "team" and not _use_screen():
		_back_bar()
	match section:
		"zone":
			if mobile_landscape():
				_terrain_details()
			else:
				_section_title.text = "Terrain"
				_sec_zone()
		"details":
			_terrain_details()
		"build":
			_section_title.text = "Construction"
			_sec_build()
		"team":
			_section_title.text = "Employés · %s" % str(i["building"]["team_text"])
			if _use_screen():
				_ensure_screen()
				_attach_scroll(_scroll_home)
				_screen.setup("Affectation", "", str(i.building.name), UiIcon.atlas_texture(UiIcon.Kind.PERSON))
				_screen.set_tabs([], "")
				_screen.set_wallet(i.cash_text, i.tokens_text)
				_screen.clear_body()
				_screen.clear_footer()
				_screen.set_footer_visible(false)
				_attach_scroll(_screen.body)
			_sec_team(i["building"])
		"building_card":
			_sec_building_card()
		"upgrade":
			_section_title.text = "Améliorer la parcelle"
			_sec_plot_upgrade()
		"building_upgrade":
			_section_title.text = "Améliorer le bâtiment"
			_sec_upgrade(i.building)
		"hqbuild":
			_section_title.text = "Emplacement %d" % (hq_slot + 1)
			_sec_hqbuild()
		"hq":
			_section_title.text = "Bâtiment d'entreprise"
			_sec_hq()
		"stats":
			_section_title.text = "Entreprise" if mobile_landscape() else "L'entreprise"
			_sec_stats()
		"parcels":
			_section_title.text = "Mes parcelles"
			_sec_parcels()
		_:
			_section_title.text = {"sale": _sale_title(), "flow": "Vue des flux"}.get(_view, "Rayons" if i.has("sales_lines") else "Production")
			_sec_production(i["building"])
	if not mobile_landscape() and section not in ["building_card","upgrade","building_upgrade"] and str(_section_title.text) != "":
		_section_title.text = "%s  /  %s" % [str(_section_title.text).to_upper(), str(i["title"]).to_upper()]
	if keep_scroll > 0 and _scroll != null:
		_scroll.set_deferred("scroll_vertical", keep_scroll)
	else:
		_scroll.scroll_vertical = 0


func _sec_building_card() -> void:
	var b: Dictionary = _info.building
	_section_title.text = "Ventes" if _info.has("sales_lines") else "Production"
	var identity := HBoxContainer.new()
	_right.add_child(identity)
	var image := TextureRect.new()
	image.texture = _scene.site_image(int(_info.activity_slot))
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = Vector2(UiTheme.sp(79), UiTheme.sp(53))
	identity.add_child(image)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	identity.add_child(titles)
	titles.add_child(_lbl(str(b.name), 29, 17, UiTheme.A_TEXT, true))
	_line(titles, "Activité %d · Niveau %d/%d" % [int(_info.activity_slot) + 1, b.level, b.max_level], UiTheme.fs(18, 12))
	for status: Dictionary in _info.card_lines:
		var row := _vbox(_card_for_status())
		var head := HBoxContainer.new()
		row.add_child(head)
		if not str(status.get("product_id", "")).is_empty():
			head.add_child(ProductPortrait.make(status.product_id, UiTheme.sp(24)))
		head.add_child(_lbl(status.title, 22, 14, UiTheme.A_TEXT, true))
		_line(row, status.detail, UiTheme.fs(18, 12))
		if float(status.ratio) >= 0:
			row.add_child(_bar(status.ratio, UiTheme.GOLD))
	_kv2(_right, "Rayons" if _info.has("sales_lines") else "Lignes de production", str(b.lines.size()))
	_right.add_child(_abtn("Employés · %s  ›" % b.team_text, "secondary", set_section.bind("team")))
	_section_head(_right, "Sur cette parcelle")
	_right.add_child(_abtn("Parcelle · niveau %d    %s" % [_info.plot_level, _info.plot_bonus], "secondary", set_section.bind("upgrade")))
	for d: Dictionary in _info.hq_list:
		if not d.placed:
			continue
		var button := _abtn("%s · %s" % [d.name, d.bonus_now], "secondary", func() -> void:
			hq_slot = int(d.slot)
			set_section("hq"))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_right.add_child(button)
	_footer.add_child(_abtn("Gérer les ventes" if _info.has("sales_lines") else "Gérer la production", "primary", func() -> void:
		open_activity()
		_from_building_card = true))
	var maxed := int(b.level) >= int(b.max_level)
	var upgrade := _abtn("Niveau maximum" if maxed else "Améliorer le bâtiment", "secondary", set_section.bind("building_upgrade"))
	var hammer := UiIcon.make(UiIcon.Kind.HAMMER, UiTheme.sp(19))
	upgrade.add_child(hammer)
	hammer.mouse_filter = MOUSE_FILTER_IGNORE
	hammer.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT)
	hammer.position.x = UiTheme.sp(9)
	upgrade.add_theme_color_override("font_color", UiTheme.GOLD)
	upgrade.disabled = maxed
	_footer.add_child(upgrade)


func _card_for_status() -> PanelContainer:
	var card := _acard()
	_right.add_child(card)
	return card


func _sec_plot_upgrade() -> void:
	var p: Dictionary = _info.plot_work
	_right.add_child(_lbl("Niveau de la parcelle", 26, 16, UiTheme.A_TEXT, true))
	_line(_right, "%s · n° %d" % [_info.place_name, _info.id], UiTheme.fs(19, 12))
	_right.add_child(_bar(float(_info.plot_level) / maxi(1, int(p.max)), UiTheme.GOLD))
	_kv2(_right, "Niveau", "%d / %d" % [_info.plot_level, p.max])
	var bonus := str(_info.plot_bonus)
	if not str(p.next_bonus).is_empty():
		bonus += " → " + str(p.next_bonus)
	_kv2(_right, "Productivité globale", bonus, UiTheme.A_ACTION)
	if not p.unlocks.is_empty():
		_section_head(_right, "Accès aux bâtiments")
		for unlock: String in p.unlocks:
			_line(_right, unlock, UiTheme.fs(18, 12))
	_line(_right, str(p.note), UiTheme.fs(19, 12))
	if p.busy:
		_footer.add_child(_abtn("Accélérer", "primary", func() -> void: boost_requested.emit({"kind": "parcel", "epoch": _info.plot_epoch, "id": _info.id, "level": p.target})))
	elif int(_info.plot_level) < int(p.max):
		var btn := _abtn("Améliorer · " + str(p.cost_text), "primary", func() -> void: parcel_upgrade_pressed.emit())
		btn.disabled = not p.can
		_footer.add_child(btn)


func _terrain_details() -> void:
	_section_title.text = "Détails du terrain"
	_right.add_child(_lbl(str(_info.title), 30, 18, UiTheme.A_TEXT, true))
	for row: Array in _info.rows:
		_kv2(_right, str(row[1]), str(row[2]))
	_kv2(_right, "Biome", str(_info.biome))
	var families := str(_info.family)
	if _info.family2 != "":
		families += " · " + str(_info.family2)
	_kv2(_right, "Activités favorisées", families)
	for bonus: String in _info.bonuses:
		_right.add_child(_lbl(bonus, 20, 13, UiTheme.A_ACTION, true))
	if _info.owned:
		_right.add_child(_abtn("Statistiques de la parcelle", "secondary", set_section.bind("stats")))
	else:
		if _info.action in ["acquire", "bid"]:
			var text := "Acheter" if _info.action == "acquire" else "Enchérir"
			_right.add_child(_abtn("%s · %s" % [text, _info.price_text], "primary", func() -> void: _mobile_action(str(_info.action))))
		_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
		_zone_possibilities()


func _push_scene() -> void:
	_scene.configure(_info, _sel_line, _preview)


func _preview_button(id: String, label: String) -> Button:
	var button := _btn(label, UiTheme.NAVY_LIGHT, 0, 52, func() -> void:
		_preview = "" if _preview == id else id
		if mobile_landscape():
			_close_mobile_sheet()
		else:
			_push_scene())
	button.tooltip_text = "Aperçu sur le terrain"
	return button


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
	_sheet_open = mobile_landscape()
	_apply_ctx(c)
	_hist.clear()
	_render()
	section_changed.emit()


func _push() -> void:
	_hist.append(context())


## Retour à la vue précédente (ligne, produit, flux) ; faux s'il n'y en a pas.
func go_back() -> bool:
	if _from_building_card and section == "production" and _hist.is_empty() and _view == "prod":
		_close_mobile_sheet()
		return true
	if section == "production" and _view == "sale" and _prod != "" and _hist.is_empty():
		_back_to_products()
		return true
	if mobile_landscape() and _sheet_open:
		_close_mobile_sheet()
		return true
	if _hist.is_empty():
		return false
	_back_context()
	return true


func _back_context() -> void:
	_return_line = -1
	_apply_ctx(_hist.pop_back())
	_render()
	section_changed.emit()


func set_can_return(v: bool) -> void:
	_can_return = v
	_render()


## Arrivée depuis « Voir le rayon » : ouvre la vue des emplacements en mettant l'emplacement en évidence.
## Ouvre la production sur une ligne précise et l'amène à l'écran (recherche « Voir la ligne »).
func focus_line(line: int) -> void:
	_sheet_open = true
	section = "production"
	_view = "prod"
	_hist.clear()
	_lock = {}
	_sel_line = line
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
	_sheet_open = mobile_landscape()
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


func _tabs(_b: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.sp(4) if _compact else 8)
	_right.add_child(row)
	for e in [["prod", "Rayons" if _info.has("sales_lines") else "Production"], ["sale", _sale_title()], ["flow", "Vue des flux"]]:
		var id: String = str((e as Array)[0])
		var btn := Button.new()
		btn.text = str((e as Array)[1])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, UiTheme.tap())
		UiTheme.atlas_button(btn, "primary" if _view == id else "secondary", UiTheme.tap(), UiTheme.fs(20, 11))
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.clip_text = true
		btn.pressed.connect(func() -> void: _pick_view(id))
		row.add_child(btn)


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


func _sec_production(b: Dictionary) -> void:
	if _use_screen():
		_screen_production(b)
		return
	var site: Dictionary = _info.sites[_info.activity_slot]
	if site.get("favored", false):
		_right.add_child(_lbl(str(site.bonus_text), 20, 13, UiTheme.A_ACTION, true))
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


# --- Fenêtre de production (téléphone en paysage) : cartes des lignes, pied avec statut et action -------------------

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


func _screen_production(b: Dictionary) -> void:
	_ensure_screen()
	_attach_scroll(_scroll_home)   # avant clear_body : la zone défilante ne doit pas être détruite avec le corps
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
		v.add_child(_tile_text(heading, 19, ScreenModal.TEXT))
		var ready := (d["staff"] as Array).is_empty()
		v.add_child(_tile_text("Aucun employé affecté" if ready else "Prête à être lancée", 13, UiTheme.A_WARN if ready else ScreenModal.SOFT, "medium"))
	else:
		var cur: Dictionary = queue[0]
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


## Carte d'une ligne pas encore débloquée : fond creusé, cadenas, niveau de déblocage.
func _locked_tile(k: int) -> Control:
	var tile := _chip("Ligne %d · niveau %d requis" % [k + 1, _line_unlock_level(k)], ScreenModal.SOFT)
	tile.name = "LineLocked%d" % k
	return tile


func _tile_text(text: String, size_px: float, color: Color, weight: String = "regular") -> Label:
	var l := ScreenModal.text(text, size_px, color, weight)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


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
	return "Libre"


func _view_prod(b: Dictionary) -> void:
	var lines: Array = b["lines"]
	if lines.is_empty():
		return
	_sel_line = clampi(_sel_line, 0, lines.size() - 1)
	for ln in lines:
		_line_card(b, ln)


## Une ligne : libre (bouton « Lancer la production »), ou en cours (produit, avancement, reste, « Arrêter »).
## Rien ne démarre tout seul : ni la construction, ni l'affectation d'un employé.
func _line_card(b: Dictionary, d: Dictionary) -> void:
	var li: int = int(d["index"])
	var sel: bool = li == _sel_line
	var head: Button = _abtn("Ligne %d · %s" % [li + 1, _state_text(d)], "primary" if sel else "secondary", func() -> void:
		_sel_line = li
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
	if queue.is_empty():
		if (d["staff"] as Array).is_empty():
			var go_team: Button = _abtn("Affecter un employé", "primary", func() -> void:
				_push()
				_return_line = li
				_goto_section("team"))
			go_team.set_meta("tut", "goto_team")
			v.add_child(go_team)
		var start_btn: Button = _abtn("Lancer la production", "primary", func() -> void: _open_production_dialog(b, d))
		start_btn.set_meta("tut", "add_order")
		v.add_child(start_btn)
		return
	var cur: Dictionary = queue[0]
	var total: int = int(cur["total"])
	v.add_child(ProductPortrait.caption(str(cur.get("product_id", "")), _lbl("%s · %d / %d" % [str(cur["product"]), int(cur["made"]), total], 26, 14, UiTheme.A_TEXT, true), UiTheme.fs(38, 22)))
	var bar_col: Color = UiTheme.A_ACTION if str(d["state"]) == "running" else UiTheme.A_LOCKED
	v.add_child(_bar(clampf(float(d["order_ratio"]), 0.0, 1.0), bar_col, float(UiTheme.sp(6) if _compact else 12)))
	if float(d["unit_secs"]) > 0.0 and int(cur["left"]) > 0:
		var rest_u: float = float(int(cur["left"])) - float(int(d["unit_pct"])) / 100.0
		v.add_child(_lbl("Reste : %s" % ProductionRules.real_text(rest_u * float(d["unit_secs"])).replace(".", ","), 22, 12, UiTheme.A_SOFT))
	_pause_banner(v, d, li)
	v.add_child(_abtn("Accélérer", "primary", func() -> void: boost_requested.emit({"kind": "production", "id": b.building_id, "line": li, "task_id": cur.task_id})))
	v.add_child(_abtn("Arrêter", "secondary", func() -> void: remove_order_pressed.emit(li, 0)))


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
			_sync_sheet())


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
			"unit_mh": ProductionRules.unit_milli_hours(rec["raw"], mult), "raw": rec["raw"], "have": have, "names": names,
			"e_cycle_milli": int(rec["energy_cycle"]) * 1000, "batch": int(rec["batch"])})
	var dlg := OrderDialog.new()
	_show_dialog(dlg)
	dlg.confirmed.connect(func(id: Variant, qty: int, _unit: int) -> void:
		_add_recipe = int(id)
		queue_pressed.emit(li, int(id), qty))
	var ctx := {"kind": "production", "title": "Lancer la production", "go_text": "Lancer la production", "tick_s": float(_info.get("tick_s", 150.0)),
		"max_hours": int(_info.get("max_hours", 24)), "items": items, "select": select, "energy_milli": int(_info.get("energy_now_milli", 0))}
	if b.has("roster"):
		ctx["roster"] = b.roster
		ctx["line"] = li
		ctx["bid"] = int(b.building_id)
		ctx["slots"] = int(b.slots)
		ctx["refresh_roster"] = b.refresh_roster
		ctx["project_team"] = b.project_team
		ctx["launch_team"] = b.launch_team
	if _use_screen() or b.has("roster"):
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
	dlg.open({"kind": "sale", "title": "Démarrer une vente", "go_text": "Lancer la vente", "tick_s": float(_info.get("tick_s", 150.0)), "max_hours": int(_info.get("max_hours", 24)),
		"speed_steps": steps, "items": items, "empty_text": "Aucun produit en stock pour cet emplacement."})


# --- Rayons (bâtiment de vente) ---------------------------------------------------------------------

func _view_racks(b: Dictionary) -> void:
	var sellable: Array = _info.get("sellable", [])
	var tick_s: float = float(_info.get("tick_s", 150.0))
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
	if _use_screen():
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


# --- Améliorations -----------------------------------------------------------------------------

func _sec_upgrade(b: Dictionary) -> void:
	_right.add_child(_lbl("%s · Activité %d · Niveau %d" % [b.name, int(_info.activity_slot) + 1, b.level], 26, 16, UiTheme.GOLD, true))
	var level := int(b.level)
	if level >= 1 and level < b.levels.size():
		var current: Dictionary = b.levels[level - 1]
		var upcoming: Dictionary = b.levels[level]
		_kv2(_right, "Postes", "%d → %d" % [current.slots, upcoming.slots])
		_kv2(_right, "Rayons" if _info.has("sales_lines") else "Lignes", "%d → %d" % [current.lines, upcoming.lines])
		_kv2(_right, "Production", "×%s → ×%s" % [current.mult_text, upcoming.mult_text], UiTheme.A_ACTION)
	if not b.upgrade.is_empty():
		var proposal: Dictionary = b.upgrade
		_line(_right, str(proposal.note), UiTheme.fs(19, 12))
		var submit := _abtn("Améliorer · " + str(proposal.cost_text), "primary", func() -> void: upgrade_pressed.emit())
		submit.disabled = not proposal.ok
		submit.set_meta("tut", "upgrade")
		_footer.add_child(submit)
	_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
	if bool(b["upgrading"]):
		var wc: PanelContainer = _card(Color(0.3, 0.24, 0.08))
		var wv := VBoxContainer.new()
		wc.add_child(wv)
		wv.add_child(UiTheme.label("Travaux en cours · niveau %d" % int(b["upgrade_to"]), 26, UiTheme.GOLD, 5))
		_line(wv, "%s · la production est à l'arrêt pendant les travaux." % str(b["upgrade_left_text"]), 19, UiTheme.TEXT)
		wv.add_child(_bar(float(b["up_ratio"]), UiTheme.GOLD, 16.0))
		_footer.add_child(_abtn("Accélérer", "primary", func() -> void: boost_requested.emit({"kind": "building", "id": b.building_id, "level": b.upgrade_to})))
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
		elif not bool(d["current"]):
			h.add_child(UiTheme.chip(str(d["cost_text"]), UiTheme.GREY, 20))
		_right.add_child(card)


# --- Entreprise (stats) ------------------------------------------------------------------------

func _sec_stats() -> void:
	if mobile_landscape():
		var banner := _acard(MobileOverview.GOLD)
		var content := _vbox(banner)
		content.add_child(_lbl(str(_info.owner_text), 24, 13, UiTheme.A_TEXT, true))
		content.add_child(_lbl("%s · %s" % [str(_info.place_name).get_slice(" · ", 0), _info.get("enterprise_family", _info.family)], 20, 11))
		_right.add_child(banner)
		for group: Dictionary in _info.stats:
			var title := str(group.title)
			var expanded := bool(_expanded_stats.get(title, false))
			var toggle := _abtn(title, "secondary", func() -> void:
				_expanded_stats[title] = not expanded
				_render())
			toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
			toggle.icon = UiIcon.atlas_texture(UiIcon.Kind.MINUS if expanded else UiIcon.Kind.PLUS)
			toggle.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			toggle.add_theme_constant_override("icon_max_width", UiTheme.sp(12))
			_right.add_child(toggle)
			if expanded:
				for row: Array in group.rows:
					_kv2(_right, str(row[0]), str(row[1]))
		_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
		return
	_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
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
		var title := UiTheme.label(str(d["title"]), 24, UiTheme.TEXT, 5)
		if mobile_landscape():
			title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(title)
		_line(v, "%s · %s" % [str(d["region"]), str(d["summary"])], 17)
		var pid: int = int(d["id"])
		var ob := _btn("Ici" if d.current else "Ouvrir", UiTheme.BLUE, 150, 52, func() -> void: parcel_picked.emit(pid), 19)
		if mobile_landscape():
			ob.custom_minimum_size = Vector2(UiTheme.sp(64), UiTheme.tap())
		ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(ob)
		_right.add_child(card)
	if (_info.get("parcels", []) as Array).is_empty():
		_right.add_child(UiTheme.label("Tu ne possèdes aucune parcelle.", 20, UiTheme.TEXT_SOFT, 3))


# --- Terrain nu / libre ------------------------------------------------------------------------

func _sec_zone() -> void:
	_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
	var i: Dictionary = _info
	var c: PanelContainer = _card()
	var v := VBoxContainer.new()
	c.add_child(v)
	v.add_child(UiTheme.label("Terrain occupé" if i.get("foreign_owner",false) else "Terrain libre", 26, UiTheme.GOLD, 5))
	for r in i.get("rows", []):
		_line(v, "%s : %s" % [str((r as Array)[1]), str((r as Array)[2])], 20, UiTheme.TEXT)
	_right.add_child(c)
	var act: String = str(i.get("action", "blocked"))
	if act == "acquire":
		_right.add_child(_btn("Acheter · %s" % str(i["price_text"]), UiTheme.GREEN, 0, 64, func() -> void: purchase_requested.emit(int(i.id), int(i.price), int(i.rank)), 22))
	elif act == "bid":
		_right.add_child(_btn("Enchérir · %s" % str(i["price_text"]), UiTheme.ORANGE, 0, 64, func() -> void: action_pressed.emit("bid"), 22))
	else:
		_right.add_child(UiTheme.label(str(i.get("blocked_text", "")), 20, UiTheme.ORANGE, 3))
	_zone_possibilities()


func _zone_possibilities() -> void:
	_section_head(_right, "Possibilités après acquisition")
	_construction_list(false)


func _construction_list(build: bool) -> void:
	_section_head(_right, "Bâtiments adaptés")
	if _info.recommendation != "":
		_right.add_child(_lbl(str(_info.recommendation), 24, 15, UiTheme.A_ACTION, true))
	for item: Dictionary in _info.adapted:
		_construction_card(item, build)
	if not _info.others.is_empty():
		var toggle := _abtn("Autres activités autorisées", "secondary", func() -> void:
			_show_other_activities = not _show_other_activities
			_render())
		toggle.toggle_mode = true
		toggle.set_pressed_no_signal(_show_other_activities)
		_right.add_child(toggle)
		if _show_other_activities:
			for item: Dictionary in _info.others:
				_construction_card(item, build)


func _build_recipe(parent: Control, item: Dictionary) -> void:
	var raw: Variant = item.get("recipe")
	if raw is Dictionary and not raw.is_empty():
		parent.add_child(ProductPortrait.recipe(raw, "· %d h" % raw.cycle_hours, UiTheme.fs(18, 12)))
	else:
		_line(parent, "Vend tes produits finis aux clients PNJ", 18)


func _sec_build() -> void:
	_right.add_child(_abtn("Devis de travaux", "secondary", func() -> void: action_pressed.emit("quote")))
	if not _info.get("has_activity",false):
		_right.add_child(_abtn("Céder le terrain nu", "secondary", func() -> void: action_pressed.emit("cede")))
	_construction_list(true)


func _construction_card(d: Dictionary, build: bool) -> void:
	var card := _card()
	var h := BoxContainer.new()
	h.vertical = mobile_landscape() or not build
	h.add_theme_constant_override("separation", 12)
	card.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	v.add_child(_preview_button(str(d.id), str(d.name)))
	_line(v, "%s · niv. %d · %s" % [d.family, d.level, d.cost_text], 18)
	_build_recipe(v, d)
	if not d.bonus_text.is_empty():
		_line(v, str(d.bonus_text), 18, UiTheme.GREEN)
	if build:
		var can: bool = d.level_ok and d.affordable
		var label := "Construire · %s" % d.cost_text if d.level_ok else "Niveau %d requis" % d.level
		var b := _btn(label, UiTheme.GREEN if can else UiTheme.GREY, 280, 60, func() -> void: build_pressed.emit(str(d.id)), 20)
		if mobile_landscape():
			b.custom_minimum_size = Vector2(0, UiTheme.tap())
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
	_line(_right, "Choisis un service pour cette parcelle.", 19)
	var any: bool = false
	for h in _info.get("hq_list", []):
		var d: Dictionary = h
		if bool(d["placed"]) or (_service_filter != "" and d.kind != _service_filter):
			continue
		any = true
		var card: PanelContainer = _card()
		var row := BoxContainer.new()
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
		row.vertical = mobile_landscape()
		b.custom_minimum_size = Vector2(0, UiTheme.tap())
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
	_section_title.text = str(d.short)
	var card: PanelContainer = _card()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var picture := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = _scene._texture("buildings/" + str(d.kind))
	atlas.region = ParcelScene.level_frame(maxi(1, int(d.level)))
	picture.texture = atlas
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size.y = UiTheme.sp(66)
	var head := HBoxContainer.new()
	v.add_child(head)
	picture.custom_minimum_size = Vector2(UiTheme.sp(58), UiTheme.sp(36))
	head.add_child(picture)
	head.add_child(_lbl("%s · niveau %d/%d" % [d.name, d.level, d.max], 27, 16, UiTheme.GOLD, true))
	_line(v, str(d["desc"]), 18)
	_kv2(v, "Effet actuel", str(d.bonus_now))
	if str(d.bonus_next) != "":
		_kv2(v, "Niveau suivant", str(d.bonus_next), UiTheme.A_ACTION)
	if bool(d["building"]):
		v.add_child(_bar(float(d["ratio"]), UiTheme.GOLD, 16.0))
	if str(d["note"]) != "":
		_line(v, str(d["note"]), 19, UiTheme.GOLD if bool(d["building"]) else UiTheme.ORANGE)
	_right.add_child(card)
	if bool(d["building"]):
		_footer.add_child(_abtn("Accélérer", "primary", func() -> void: boost_requested.emit({"kind": "hq", "epoch": _info.plot_epoch, "id": _info.id, "hq_kind": d.kind, "level": d.upgrade_to})))
	if str(d["cost_text"]) != "" and not bool(d["building"]):
		var kind: String = str(d["kind"])
		var up := _abtn("Améliorer · %s · %s" % [d.cost_text, d.hours_text], "primary", func() -> void: hq_upgrade_pressed.emit(kind))
		up.disabled = not bool(d["can"])
		_footer.add_child(up)
	if d.kind == "warehouse":
		_warehouse_stock_card()
	elif d.kind == "management":
		_section_head(_right, "Production sur cette parcelle")
		for rate: String in d.rates:
			_line(_right, rate, UiTheme.fs(19, 12))
	elif d.kind == "logistics":
		_line(_right, "Recharge des bâtiments · %s / h de jeu" % d.regen, UiTheme.fs(20, 13))
		_line(_right, "Estimer une vente depuis cette parcelle", UiTheme.fs(20, 13))
		var qty := SpinBox.new()
		qty.min_value = 1
		qty.max_value = 1000000
		qty.value = _estimate_units
		_right.add_child(qty)
		var estimate := _lbl("", 20, 13)
		_right.add_child(estimate)
		var update := func(value: float) -> void:
			_estimate_units = int(value)
			estimate.text = "%s d’énergie pour %d unités" % [d.estimate.call(_estimate_units), _estimate_units]
		qty.value_changed.connect(update)
		update.call(qty.value)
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


## Entrepôt : les produits en stock de l'entreprise (quantité sur la capacité par produit).
func _warehouse_stock_card() -> void:
	var w: Dictionary = _info.get("warehouse", {})
	var cap: int = maxi(int(w.get("capacity", 0)), 1)
	var card: PanelContainer = _card()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	v.add_child(UiTheme.label("Stock disponible sur la parcelle", 24, UiTheme.GOLD, 4))
	v.add_child(_abtn("Ouvrir mon inventaire", "secondary", func() -> void: inventory_requested.emit("")))
	var rows: Array = w.get("stock", [])
	if rows.is_empty():
		_line(v, "Vide", 19)
	for r in rows:
		var rd: Dictionary = r
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 12)
		v.add_child(head)
		var nm: Label = UiTheme.label(str(rd["name"]), 21, UiTheme.TEXT, 4)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(ProductPortrait.make(str(rd.id), UiTheme.fs(38, 22)))
		head.add_child(nm)
		head.add_child(_abtn("Voir le stock", "secondary", func() -> void: inventory_requested.emit(str(rd.id))))
		head.add_child(UiTheme.label("%d / %d" % [int(rd["qty"]), cap], 20, UiTheme.TEXT_SOFT, 3))
		v.add_child(_bar(clampf(float(int(rd["qty"])) / float(cap), 0.0, 1.0), UiTheme.GREEN, 8.0))
	_right.add_child(card)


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
		var release := _btn("Libérer", UiTheme.ORANGE, 140, 48, func() -> void: unassign_pressed.emit(eid), 19)
		var sheet_width := size.x - _margin.get_theme_constant("margin_left") - _margin.get_theme_constant("margin_right")
		var inline_action := narrow and n_lines == 1 and sheet_width >= UiTheme.sp(285)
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
		var empty: PanelContainer = _card(Color(0.1, 0.16, 0.3))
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
