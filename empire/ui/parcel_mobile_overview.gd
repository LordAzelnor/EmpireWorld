extends Control
## Surface paysage. Les contrôles sont indépendants du terrain et restent stables pendant les ticks.
signal action_requested(action: String)

const SERIF := preload("res://empire/fonts/tchat_serif.ttf")
const CREAM := Color("#fff2d6")
const GOLD := Color("#efd098")
var terrain := VBoxContainer.new()
var product_id := ""
var _region := Label.new()
var _place := Label.new()
var _locality := Label.new()
var _biome := Label.new()
var _land_level := Button.new()
var _bonus := Label.new()
var _number := Label.new()
var _primary := Button.new()
var _title := Label.new()
var _status := Label.new()
var _thumb := TextureRect.new()
var _progress := ProgressBar.new()
var _action := ""


func _label(parent: Control, label: Label, px: int, color: Color, bold := false) -> void:
	label.add_theme_font_size_override("font_size", UiTheme.sp(px))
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
	resized.connect(func() -> void:
		ink.set_shader_parameter("logical_size", size / UiTheme.design_k())
		queue_redraw())
	var curves := TextureRect.new()
	curves.texture = preload("res://empire/atlas/blueprint/courbes_parcelle.svg")
	curves.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	curves.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	curves.modulate.a = 0.15
	curves.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(curves)
	curves.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(terrain)
	terrain.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var frame := Panel.new()
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UiTheme.a_box(Color.TRANSPARENT, Color("#abccd31c"), 0, 0, 0))
	add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, UiTheme.sp(8))

	var head := VBoxContainer.new()
	head.mouse_filter = MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 0)
	add_child(head)
	head.anchor_right = 0.30
	head.offset_left = UiTheme.sp(16)
	head.offset_top = UiTheme.sp(10)
	_label(head, _region, 11, GOLD, true)
	_region.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(head, _place, 27, CREAM)
	_place.add_theme_font_override("font", SERIF)
	_place.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place.max_lines_visible = 2
	_place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(head, _locality, 14, Color("#d2e0e1"))
	_locality.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var bio := HBoxContainer.new()
	bio.mouse_filter = MOUSE_FILTER_IGNORE
	head.add_child(bio)
	bio.add_child(UiIcon.make(UiIcon.Kind.LEAF, UiTheme.sp(12)))
	_label(bio, _biome, 12, Color("#c1d9d3"))
	head.add_child(_land_level)
	UiTheme.atlas_button(_land_level, "secondary", UiTheme.tap(), UiTheme.sp(12))
	_land_level.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_land_level.pressed.connect(func() -> void: action_requested.emit("upgrade"))
	_label(head, _bonus, 12, GOLD)
	_bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var details := Button.new()
	details.text = "Détails"
	details.flat = true
	details.icon = UiIcon.atlas_texture(UiIcon.Kind.MAP)
	details.add_theme_constant_override("icon_max_width", UiTheme.sp(15))
	details.add_theme_font_size_override("font_size", UiTheme.sp(13))
	details.custom_minimum_size = Vector2(UiTheme.sp(76), UiTheme.tap())
	add_child(details)
	details.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	details.offset_left = -UiTheme.sp(90)
	details.offset_right = -UiTheme.sp(12)
	details.offset_top = UiTheme.sp(6)
	details.offset_bottom = UiTheme.sp(6) + UiTheme.tap()
	details.pressed.connect(func() -> void: action_requested.emit("details"))
	var compass := TextureRect.new()
	compass.texture = preload("res://empire/atlas/blueprint/boussole.svg")
	compass.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	compass.modulate.a = 0.48
	compass.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(compass)
	compass.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	compass.offset_left = -UiTheme.sp(66)
	compass.offset_right = -UiTheme.sp(28)
	compass.offset_top = -UiTheme.sp(30)
	compass.offset_bottom = UiTheme.sp(8)
	_label(self, _number, 11, Color("#c7d4d3"))
	_number.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	_number.grow_horizontal = GROW_DIRECTION_BEGIN
	_number.grow_vertical = GROW_DIRECTION_BEGIN
	_number.offset_bottom = -UiTheme.sp(15)
	_number.offset_right = -UiTheme.sp(16)
	var shape := UiTheme.a_box(Color("#142f3bf4"), Color("#547177"), 0, 4, UiTheme.sp(9))
	shape.border_width_left = UiTheme.sp(3)
	for state in ["normal", "pressed", "hover"]:
		_primary.add_theme_stylebox_override(state, shape)
	add_child(_primary)
	_primary.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	_primary.grow_vertical = GROW_DIRECTION_BEGIN
	_primary.offset_left = UiTheme.sp(16)
	_primary.offset_bottom = -UiTheme.sp(12)
	_primary.pressed.connect(func() -> void: action_requested.emit(_action))
	var strip := ColorRect.new()
	strip.color = Color("#c0a376")
	strip.mouse_filter = MOUSE_FILTER_IGNORE
	_primary.add_child(strip)
	strip.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	strip.offset_right = UiTheme.sp(3)
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", UiTheme.sp(7))
	_primary.add_child(row)
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, UiTheme.sp(7))
	_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_thumb.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(_thumb)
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
	_progress.custom_minimum_size.y = UiTheme.sp(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#a2d496")
	_progress.add_theme_stylebox_override("fill", fill)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#3c5960")
	_progress.add_theme_stylebox_override("background", track)
	labels.add_child(_progress)


func refresh(info: Dictionary, line: Dictionary, state_text: String) -> void:
	var place := str(info.get("place_name", info.title)).split(" · ", true, 1)
	_region.text = "—  " + str(info.region).to_upper()
	_place.text = place[0]
	_locality.text = place[1] if place.size() > 1 else ""
	_locality.visible = _locality.text != ""
	_biome.text = info.biome
	_land_level.visible = info.owned
	_land_level.text = "Niv. %d  ·  %s" % [int(info.get("plot_level", 1)), info.get("plot_bonus", "")]
	_bonus.text = str(info.sites[info.activity_slot].get("bonus_text", "")) if info.built else "\n".join(info.bonuses)
	_bonus.visible = not _bonus.text.is_empty()
	_number.text = "N° %d" % info.id
	_progress.hide()
	product_id = ""
	var icon := UiIcon.Kind.COINS
	if not info.owned:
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
	_thumb.texture = ParcelArtCatalog.texture(product_id) if product_id != "" else UiIcon.atlas_texture(icon)
	_thumb.custom_minimum_size.x = UiTheme.sp(34 if info.built else 21)
	_thumb.modulate = Color.WHITE if product_id != "" else GOLD
	_primary.accessibility_name = _title.text + " · " + _status.text
	var width := UiTheme.sp(218 if info.owned else 158)
	_primary.offset_right = _primary.offset_left + width
	_primary.offset_top = _primary.offset_bottom - UiTheme.sp(62 if info.owned else 49)
