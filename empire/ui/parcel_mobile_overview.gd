extends Control
## Surface paysage. Les contrôles sont indépendants du terrain et restent stables pendant les ticks.
signal action_requested(action: String)

signal site_requested(slot: int)
signal service_requested(kind: String)

const SERIF := ScreenModal.PLAYFAIR
const SERVICE_ICON := {"management": UiIcon.Kind.FACTORY, "warehouse": UiIcon.Kind.SHOP, "logistics": UiIcon.Kind.BOLT}
const CREAM := Color("#fff2d6")
const GOLD := Color("#efd098")
var terrain := VBoxContainer.new()
var _content := Control.new()
var product_id := ""
var _region := Label.new()
var _place := Label.new()
var _locality := Label.new()
var _biome := Label.new()
var _land_level := Button.new()
var _head := VBoxContainer.new()
var _land_work := UiTheme.work_bar()
var _bonus := Label.new()
var _number := Label.new()
var _primary := Button.new()
var _title := Label.new()
var _status := Label.new()
var _thumb := TextureRect.new()
var _compass := TextureRect.new()
var _hammer := UiIcon.make(UiIcon.Kind.HAMMER, 0)
var _progress := ProgressBar.new()
var _action := ""
var _services := VBoxContainer.new()
var _details := Button.new()
var _narrow := true
var _activities := HBoxContainer.new()
var _service_buttons := {}
var _site_buttons: Array[Button] = []


func _px(value: float) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	return roundi(value * tree.root.get_visible_rect().size.x / maxf(UiTheme.window_size().x, 1))


func _label(parent: Control, label: Label, px: int, color: Color, bold := false) -> void:
	label.add_theme_font_size_override("font_size", _px(px))
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", UiTheme.bold_font())
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)


func _init() -> void:
	clip_contents = true
	var paper := ColorRect.new()
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://empire/ui/parcel_paper.gdshader")
	paper.material = ink
	paper.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(paper)
	paper.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_content.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_content)
	_content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_content.add_child(terrain)
	terrain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var frame := Panel.new()
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UiTheme.a_box(Color.TRANSPARENT, Color("#b28a512d"), 0, 0, 0))
	_content.add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, _px(8))

	var head := _head
	head.mouse_filter = MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 0)
	_content.add_child(head)
	head.anchor_right = 0.30
	head.offset_left = _px(16)
	head.offset_top = _px(10)
	_label(head, _region, 11, Color("#895722"), true)
	_region.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(head, _place, 27, Color("#302819"))
	_place.add_theme_font_override("font", SERIF)
	_place.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place.max_lines_visible = 2
	_place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(head, _locality, 14, Color("#50452e"))
	_locality.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var bio := HBoxContainer.new()
	bio.mouse_filter = MOUSE_FILTER_IGNORE
	head.add_child(bio)
	var leaf := UiIcon.make(UiIcon.Kind.LEAF, _px(12))
	leaf.modulate = Color("#455339")
	bio.add_child(leaf)
	_label(bio, _biome, 12, Color("#455339"))
	head.add_child(_land_level)
	_land_level.add_child(_land_work)
	_land_work.set_anchors_preset(PRESET_BOTTOM_WIDE)
	_land_work.offset_left = _px(6)
	_land_work.offset_right = -_px(6)
	_land_work.offset_top = -_px(8)
	_land_work.offset_bottom = -_px(3)
	UiTheme.atlas_button(_land_level, "secondary", UiTheme.tap(), _px(12))
	_land_level.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_land_level.pressed.connect(func() -> void: action_requested.emit("upgrade"))
	_label(head, _bonus, 12, Color("#754a16"))
	_bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var details := _details
	details.text = "Détails"
	details.flat = true
	details.add_theme_color_override("font_color", Color("#50412b"))
	details.add_theme_color_override("icon_normal_color", Color("#765221"))
	details.icon = UiIcon.atlas_texture(UiIcon.Kind.MAP)
	details.add_theme_constant_override("icon_max_width", _px(15))
	details.add_theme_font_size_override("font_size", _px(13))
	details.custom_minimum_size = Vector2(_px(76), UiTheme.tap())
	_content.add_child(details)
	details.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	details.offset_left = -_px(90)
	details.offset_right = -_px(12)
	details.offset_top = _px(6)
	details.offset_bottom = _px(6) + UiTheme.tap()
	details.pressed.connect(func() -> void: action_requested.emit("details"))
	var compass := _compass
	compass.texture = preload("res://empire/atlas/blueprint/boussole.svg")
	compass.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	compass.modulate = Color("#936b3e80")
	compass.mouse_filter = MOUSE_FILTER_IGNORE
	_content.add_child(compass)
	compass.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	compass.offset_left = -_px(66)
	compass.offset_right = -_px(28)
	compass.offset_top = -_px(30)
	compass.offset_bottom = _px(8)
	_label(_content, _number, 11, Color("#594932"))
	_number.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	_number.grow_horizontal = GROW_DIRECTION_BEGIN
	_number.grow_vertical = GROW_DIRECTION_BEGIN
	_number.offset_bottom = -_px(15)
	_number.offset_right = -_px(16)
	var shape := UiTheme.a_box(Color("#142f3bf4"), Color("#547177"), 0, 4, _px(9))
	shape.border_width_left = _px(3)
	for state in ["normal", "pressed", "hover"]:
		_primary.add_theme_stylebox_override(state, shape)
	_content.add_child(_primary)
	_primary.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	_primary.grow_vertical = GROW_DIRECTION_BEGIN
	_primary.offset_left = _px(16)
	_primary.offset_bottom = -_px(12)
	_primary.pressed.connect(func() -> void: action_requested.emit(_action))
	var strip := ColorRect.new()
	strip.color = Color("#c0a376")
	strip.mouse_filter = MOUSE_FILTER_IGNORE
	_primary.add_child(strip)
	strip.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	strip.offset_right = _px(3)
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", _px(7))
	_primary.add_child(row)
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, _px(7))
	_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_thumb.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(_thumb)
	_thumb.add_child(_hammer)
	_hammer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = SIZE_EXPAND_FILL
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.add_theme_constant_override("separation", 0)
	labels.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(labels)
	_label(labels, _title, 14, CREAM, true)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(labels, _status, 11, Color("#c6ddd4"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress.show_percentage = false
	_progress.mouse_filter = MOUSE_FILTER_IGNORE
	_progress.custom_minimum_size.y = _px(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#a2d496")
	_progress.add_theme_stylebox_override("fill", fill)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#3c5960")
	_progress.add_theme_stylebox_override("background", track)
	labels.add_child(_progress)

	_services.name = "Services"
	_content.add_child(_services)
	_services.anchor_left = 0.845
	_services.anchor_right = 1.0
	_services.offset_right = -_px(8)
	_services.offset_top = _px(41)
	_services.add_theme_constant_override("separation", _px(3))
	for kind: String in ["management", "warehouse", "logistics"]:
		var button := _shortcut()
		button.icon = UiIcon.atlas_texture(SERVICE_ICON[kind])
		button.add_theme_constant_override("icon_max_width", _px(16))
		_service_buttons[kind] = button
		button.pressed.connect(service_requested.emit.bind(kind))
		_services.add_child(button)
	_activities.name = "Activites"
	_content.add_child(_activities)
	_activities.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	_activities.offset_bottom = -_px(4)
	_activities.grow_vertical = GROW_DIRECTION_BEGIN
	_activities.offset_left = _px(12)
	_activities.offset_right = -_px(12)
	_activities.add_theme_constant_override("separation", _px(5))
	for slot in GameState.ACTIVITY_SLOTS:
		var button := _shortcut()
		button.pressed.connect(site_requested.emit.bind(slot))
		_activities.add_child(button)
		_site_buttons.append(button)


func fit_edges(view: Vector2, safe: Rect2) -> void:
	_content.offset_left = safe.position.x
	_content.offset_right = safe.end.x - view.x
	if _narrow:
		var row := UiTheme.row_area(view, safe, safe.end.y - _px(106), safe.end.y - _px(54))
		_activities.offset_left = _px(8) + row.position.x - safe.position.x
		_activities.offset_right = -_px(8) + row.end.x - safe.end.x
		var phone := UiTheme.phone_layout()
		var center := safe.end.y - _px(ChatDock.PHONE_TAB_CENTER)
		var radius := _px(ChatDock.PHONE_TAB_HEIGHT * 0.5 + 2)
		var tab := UiTheme.row_area(view, safe, center - radius, center + radius)
		_details.offset_left = _px(ChatDock.PHONE_TAB_WIDTH + 6 if phone else 61) + tab.position.x - safe.position.x
		_details.offset_right = _details.offset_left + _px(82)
	# Réserver la hauteur de la ligne du tchat, y compris avec la barre de gestes.
	# Garder le numéro de parcelle lisible sous Logistique, ou à sa gauche
	# quand les trois cibles de 44 unités occupent toute la hauteur du terrain.
	var short := _narrow and safe.size.y < _px(358)
	var tight := _narrow and safe.size.y < _px(324)
	_services.offset_top = clampf(safe.size.y - _px(319), _px(4), _px(41)) if _narrow else _px(41)
	_number.offset_right = -_px(16) - (safe.size.x * 0.155 if tight else 0.0)
	_place.max_lines_visible = 1 if _narrow and safe.size.y < _px(394) else 2
	if short:
		if _land_level.get_parent() != _content:
			_land_level.reparent(_content, false)
		_land_level.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
		_land_level.offset_left = _details.offset_right + _px(5)
		_land_level.offset_right = _land_level.offset_left + _px(110)
		_land_level.offset_top = _details.offset_top
		_land_level.offset_bottom = _details.offset_bottom
	elif _land_level.get_parent() != _head:
		_land_level.reparent(_head, false)
		if _bonus.get_parent() == _head:
			_head.move_child(_land_level, _bonus.get_index())


func _shortcut() -> Button:
	var button := Button.new()
	UiTheme.atlas_button(button, "secondary", _px(44), _px(12))
	button.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	return button


func configure_layout(narrow: bool) -> void:
	_narrow = narrow
	_place.add_theme_font_size_override("font_size", _px(25 if narrow else 34))
	_activities.offset_left = _px(8 if narrow else 0)
	_activities.offset_right = -_activities.offset_left
	if narrow:
		# Sur un terrain libre, le côté des services est disponible pour les
		# deux spécialités. Le nom, le prix et le tchat restent à gauche.
		if _bonus.get_parent() != _content:
			_bonus.reparent(_content, false)
		_bonus.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
		_bonus.anchor_left = 0.79
		_bonus.offset_left = 0
		_bonus.offset_right = -_px(12)
		_bonus.offset_top = _px(10)
		_bonus.offset_bottom = _bonus.offset_top
		_bonus.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_details.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
		_details.offset_left = _px(61)
		_details.offset_right = _px(143)
		_details.offset_top = -_px(102)
		_details.offset_bottom = -_px(56)
	else:
		if _bonus.get_parent() != _head:
			_bonus.reparent(_head, false)
			_bonus.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
		_bonus.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_details.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
		_details.offset_left = -_px(118)
		_details.offset_right = -_px(12)
		_details.offset_top = _px(10)
		_details.offset_bottom = _px(54)


func _refresh_shortcuts(info: Dictionary) -> void:
	_services.visible = info.owned and _narrow
	_activities.visible = info.owned
	_primary.visible = not info.owned
	terrain.offset_bottom = -_px(51 if _narrow else 78) if info.owned else 0.0
	_number.visible = true
	_number.offset_bottom = -_px(57 if info.owned else 8)
	if not info.owned:
		return
	for service: Dictionary in info.hq_list:
		var button: Button = _service_buttons[service.kind]
		var status := "Travaux" if service.building else "Niv. %d" % int(service.level)
		if not service.placed:
			status = "Construire" if service.can else str(service.note)
		button.text = str(service.short)
		button.tooltip_text = "%s · %s" % [service.name, status]
		button.accessibility_name = button.tooltip_text
	for slot in info.sites.size():
		var site: Dictionary = info.sites[slot]
		var button := _site_buttons[slot]
		var selected: bool = site.has("id") and slot == int(info.activity_slot)
		UiTheme.atlas_button(button, "primary" if selected else "secondary", _px(44 if _narrow else 65), _px(12 if _narrow else 14))
		var status := str(site.requirement) if not site.open else "Libre"
		var heading := "Activité %d" % (slot + 1)
		if site.has("id"):
			heading = str(site.name)
			status = "Niv. %d · %s" % [site.level, site.get("status", "Disponible")]
			var scene := terrain.get_child(0) as ParcelScene
			button.icon = scene.site_image(slot)
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", _px(31))
		else:
			button.icon = null
		button.text = "%s\n%s" % [heading, status]
		button.tooltip_text = "Activité %d · %s · %s" % [slot + 1, heading, status]
		button.accessibility_name = button.tooltip_text
		UiTheme.idle_dot(button, str(site.get("idle", "")))
		for state in ["normal", "hover", "pressed"]:
			var face := button.get_theme_stylebox(state) as StyleBoxFlat
			face.bg_color = ScreenModal.RAISED if selected else ScreenModal.CARD
			face.border_color = ScreenModal.GOLD_EDGE if selected else ScreenModal.LINE
			face.border_width_bottom = _px(2 if selected else 1)
		button.add_theme_color_override("font_color", ScreenModal.GOLD if selected else ScreenModal.TEXT)



func refresh(info: Dictionary, line: Dictionary, state_text: String) -> void:
	_refresh_shortcuts(info)
	var place := str(info.get("place_name", info.title)).split(" · ", true, 1)
	_region.text = "—  " + str(info.region).to_upper()
	_place.text = place[0]
	_locality.text = place[1] if place.size() > 1 else ""
	_locality.visible = _locality.text != ""
	_biome.text = "%s · Rang %s" % [info.biome, info.rarity]
	_land_level.visible = info.owned
	_land_level.text = "Niv. %d  ·  %s" % [int(info.get("plot_level", 1)), info.get("plot_bonus", "")]
	_bonus.text = str(info.sites[info.activity_slot].get("bonus_text", "")) if info.built else "\n".join(info.bonuses)
	_bonus.visible = not info.owned and not _bonus.text.is_empty()
	# Les effets complémentaires de rareté peuvent occuper plusieurs lignes.
	_compass.anchor_top = 0.78 if _narrow and _bonus.visible else 0.5
	_compass.anchor_bottom = _compass.anchor_top
	var work: Dictionary = info.get("plot_work", {})
	_land_work.visible = info.owned and bool(work.get("busy", false))
	_land_work.value = float(work.get("ratio", 0.0))
	_land_level.tooltip_text = str(work.get("note", "")) if _land_work.visible else _bonus.text
	_land_level.accessibility_name = _land_level.text + (" · Amélioration %d %%" % roundi(_land_work.value * 100) if _land_work.visible else "")
	_number.text = "N° %d" % info.id
	_progress.hide()
	product_id = ""
	var icon := UiIcon.Kind.COINS
	if info.get("sale_id","") != "":
		_title.text = "Aux enchères"
		_action = "auction"
		_status.text = str(info.sale_price)
		icon = UiIcon.Kind.HAMMER
	elif not info.owned:
		_title.text = info.price_text
		_action = str(info.action)
		_status.text = {"acquire":"Acheter la parcelle", "bid":"Enchérir"}.get(_action, info.blocked_text)
		if _action == "blocked":
			_action = "details"
			icon = UiIcon.Kind.LOCK
	elif not info.built:
		icon = UiIcon.Kind.PLUS
		_title.text = "Emplacement libre"
		_status.text = "Construire un bâtiment"
		_action = "build"
	else:
		var b: Dictionary = info.building
		_title.text = b.name
		icon = UiIcon.family_kind(info.family_id)
		if not UiIcon.ATLAS_ICONS.has(icon):
			icon = UiIcon.Kind.FACTORY
		_action = "production"
		var status := state_text if not line.get("queue", []).is_empty() else "À l’arrêt"
		var ratio := -1.0
		if not line.get("queue", []).is_empty():
			product_id = line.queue[0].product_id
			if line.state == "storage_full":
				_action = "stock"
				status = "Entrepôt plein · Voir le stock"
			elif line.state == "running":
				status = "En production"
				ratio = line.order_ratio if line.order_ratio >= 0 else line.ratio
		if info.has("sales_lines"):
			status = "Rayons libres"
			for shelf: Dictionary in info.sales_lines:
				if shelf.busy:
					product_id = shelf.product_id
					status = "En vente" if shelf.speed_ok else "Vente en pause"
					ratio = shelf.ratio
					break
		if b.upgrading:
			status = str(b.status)
			ratio = b.up_ratio
		_status.text = "%s · niv. %d/%d" % [status, b.level, b.max_level]
		_progress.visible = ratio >= 0
		_progress.value = 100.0 * ratio
	_hammer.visible = icon == UiIcon.Kind.HAMMER
	if _hammer.visible:
		_thumb.texture = null
	else:
		_thumb.texture = ParcelArtCatalog.texture(product_id) if product_id != "" else UiIcon.atlas_texture(icon)
	_thumb.custom_minimum_size.x = _px(34 if info.built else 21)
	_thumb.modulate = Color.WHITE if product_id != "" else GOLD
	_primary.accessibility_name = _title.text + " · " + _status.text
	var width := _px(218 if info.owned else 158)
	_primary.offset_right = _primary.offset_left + width
	_primary.offset_top = _primary.offset_bottom - _px(62 if info.owned else 49)
