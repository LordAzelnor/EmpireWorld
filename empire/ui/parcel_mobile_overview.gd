extends HBoxContainer
## Les commandes et la sélection restent en place pendant les mises à jour de la simulation.

signal action_requested(action: String)
signal slot_picked(slot: int)

const Paper := preload("res://empire/ui/blueprint_paper.gd")
var terrain := VBoxContainer.new()
var _region: Label
var _place: Label
var _coords: Label
var _slots := HBoxContainer.new()
var _slots_buttons: Array[Button] = []
var _eyebrow: Label
var _title: Label
var _icon: UiIcon
var _status: Label
var _price: Label
var _product := HBoxContainer.new()
var _product_name: Label
var product_id := ""
var _primary: Button
var _secondary: Button
var _secondary_action := ""
var _action := ""


func _label(px: int, color: Color, bold := false) -> Label:
	var label := UiTheme.a_label("", UiTheme.sp(px), color, bold)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _button(caption: String, role: String, cb: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	UiTheme.atlas_button(button, role, UiTheme.tap(), UiTheme.sp(13))
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.pressed.connect(cb)
	return button


func _panel(ratio: float, pad: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(pad)))
	add_child(panel)
	Paper.frame(panel)
	return panel


func _init() -> void:
	add_theme_constant_override("separation", UiTheme.sp(7))
	var stage := _panel(1.55, 5)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", UiTheme.sp(2))
	stage.add_child(left)
	var plot := Control.new()
	plot.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(plot)
	plot.add_child(terrain)
	terrain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var head := HBoxContainer.new()
	plot.add_child(head)
	head.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	head.mouse_filter = MOUSE_FILTER_IGNORE
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.size_flags_vertical = SIZE_SHRINK_CENTER
	heading.mouse_filter = MOUSE_FILTER_IGNORE
	heading.add_theme_constant_override("separation", 0)
	head.add_child(heading)
	_region = _label(11, UiTheme.A_SOFT, true)
	heading.add_child(_region)
	_place = _label(18, UiTheme.A_TEXT, true)
	_place.max_lines_visible = 2
	_place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_child(_place)
	head.add_child(_button("Détails", "secondary", func() -> void: action_requested.emit("details")))
	# Le terrain passe sous l'en-tête, ses zones actives restent sous le titre.
	terrain.offset_top = UiTheme.sp(27)
	_coords = _label(11, UiTheme.A_SOFT, true)
	_coords.autowrap_mode = TextServer.AUTOWRAP_OFF
	plot.add_child(_coords)
	_coords.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	_coords.offset_left = UiTheme.sp(4)
	_coords.grow_vertical = GROW_DIRECTION_BEGIN
	_coords.mouse_filter = MOUSE_FILTER_IGNORE
	_slots.add_theme_constant_override("separation", UiTheme.sp(3))
	left.add_child(_slots)
	for slot in GameState.ACTIVITY_SLOTS:
		var b := _button("", "secondary", func() -> void: slot_picked.emit(slot))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.clip_text = true
		b.add_theme_font_size_override("font_size", UiTheme.sp(12))
		_slots.add_child(b)
		_slots_buttons.append(b)

	var summary := _panel(1, 10)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", UiTheme.sp(3))
	summary.add_child(body)
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", UiTheme.sp(7))
	body.add_child(identity)
	_icon = UiIcon.make(UiIcon.Kind.PIN, UiTheme.sp(32))
	_icon.size_flags_vertical = SIZE_SHRINK_CENTER
	identity.add_child(_icon)
	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = SIZE_EXPAND_FILL
	labels.add_theme_constant_override("separation", 0)
	identity.add_child(labels)
	_eyebrow = _label(11, UiTheme.A_SOFT, true)
	labels.add_child(_eyebrow)
	_title = _label(19, UiTheme.A_TEXT, true)
	labels.add_child(_title)
	body.add_child(HSeparator.new())
	_price = _label(17, UiTheme.A_ACTION, true)
	body.add_child(_price)
	_status = _label(15, UiTheme.A_ACTION, true)
	body.add_child(_status)
	_product.add_theme_constant_override("separation", UiTheme.sp(6))
	body.add_child(_product)
	_product_name = _label(13, UiTheme.A_TEXT)
	_product.add_child(_product_name)
	var space := Control.new()
	space.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(space)
	_primary = _button("", "primary", func() -> void: action_requested.emit(_action))
	body.add_child(_primary)
	_secondary = _button("", "secondary", func() -> void: action_requested.emit(_secondary_action))
	body.add_child(_secondary)


func _show_product(id: String, caption: String) -> void:
	if product_id != id:
		product_id = id
		if _product.get_child_count() > 1:
			var old := _product.get_child(0)
			_product.remove_child(old)
			old.queue_free()
		if id != "":
			var portrait := ProductPortrait.make(id, UiTheme.sp(30))
			_product.add_child(portrait)
			_product.move_child(portrait, 0)
	_product_name.text = caption
	_product.visible = not caption.is_empty()


func _cta(action: String, caption: String) -> void:
	_action = action
	_primary.text = caption


func refresh(info: Dictionary, line: Dictionary, state_text: String) -> void:
	_region.text = "%s  ·  N° %d  ·  %s" % [info.region.to_upper(), info.id, info.biome]
	_place.text = info.get("place_name", info.title)
	_slots.visible = info.owned
	_coords.visible = not info.owned
	_coords.text = info.get("coords", "")
	_price.visible = not info.owned
	_secondary.visible = false
	_icon.kind = UiIcon.family_kind(info.family_id) if info.owned else UiIcon.Kind.PIN
	_icon.queue_redraw()
	if not info.owned:
		_eyebrow.text = info.family if info.family2 == "" else "%s · %s" % [info.family, info.family2]
		_title.text = "Terrain occupé" if info.foreign_owner else "Terrain libre"
		_price.text = "Prix · %s" % info.price_text
		_status.text = {"acquire":"Disponible à l’achat", "bid":"Aux enchères"}.get(info.action, info.blocked_text)
		_show_product("", "")
		_secondary.visible = info.action != "blocked"
		_secondary_action = "quote"
		_secondary.text = "Devis de travaux"
		match str(info.action):
			"acquire": _cta("acquire", "Acheter · " + str(info.price_text))
			"bid": _cta("bid", "Enchérir · " + str(info.price_text))
			_: _cta("quote", "Devis de travaux")
		return
	for slot in _slots_buttons.size():
		var site: Dictionary = info.sites[slot]
		var b := _slots_buttons[slot]
		var role := "locked" if not site.open else ("primary" if slot == info.activity_slot else "secondary")
		if b.get_meta("role", "") != role:
			b.set_meta("role", role)
			UiTheme.atlas_button(b, role, UiTheme.tap(), UiTheme.sp(12))
			b.add_theme_color_override("icon_normal_color", UiTheme.A_BG if role == "primary" else Color.WHITE)
			b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		var caption := str(site.get("name", "Libre")) if site.open else "Verrouillé"
		b.icon = UiIcon.atlas_texture(UiIcon.Kind.LOCK if not site.open else (UiIcon.Kind.FACTORY if site.has("id") else UiIcon.Kind.PLUS))
		b.add_theme_constant_override("icon_max_width", UiTheme.sp(16))
		b.text = "Activité %d\n%s" % [slot + 1, caption]
		b.tooltip_text = caption if site.open else str(site.requirement)
		b.accessibility_name = "Activité %d · %s" % [slot + 1, b.tooltip_text]
	_eyebrow.text = "ACTIVITÉ %d  ·  PARCELLE ACHETÉE" % (int(info.activity_slot) + 1)
	if not info.built:
		_title.text = "Emplacement libre"
		_status.text = "Disponible pour construire"
		_show_product("", str(info.owner_text))
		_cta("build", "Construire")
		return
	var building: Dictionary = info.building
	_eyebrow.text = "ACTIVITÉ %d  ·  NIVEAU %d/%d" % [int(info.activity_slot) + 1, building.level, building.max_level]
	_title.text = building.name
	_status.text = str(building.status) if building.upgrading else state_text
	_cta("production", "Ouvrir la gestion")
	if info.has("sales_lines"):
		for shelf: Dictionary in info.sales_lines:
			if shelf.busy:
				if not building.upgrading:
					_status.text = "Vente en cours" if shelf.speed_ok else "Vente à l’arrêt"
				_show_product(str(shelf.product_id), "%s · %d / %d vendus" % [shelf.product, shelf.sold, shelf.qty])
				return
		_status.text = str(building.status) if building.upgrading else "Rayons libres"
		_show_product("", "")
	elif not line.get("queue", []).is_empty():
		var order: Dictionary = line.queue[0]
		var amount := "%d / %d" % [order.made, order.total] if order.total > 0 else "%d produits" % order.made
		_show_product(str(order.product_id), "%s · %s" % [order.product, amount])
		if line.state == "storage_full":
			_cta("stock", "Voir le stock")
		elif line.state == "no_staff":
			_cta("team", "Affecter un employé")
		if _action != "production":
			_secondary_action = "production"
			_secondary.text = "Gérer la production"
			_secondary.visible = true
	else:
		_status.text = str(building.status) if building.upgrading else "Aucune production en cours"
		_show_product("", "")
