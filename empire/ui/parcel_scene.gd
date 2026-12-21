class_name ParcelScene
extends Control
## Vue isométrique en lecture seule. La simulation et l'horloge de production restent dans l'autorité.
signal spot_pressed(id: String)
signal site_selected(slot: int)

const ROOT := "res://empire/atlas/"
const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const BOARD := Visuals.BOARD
const LEGACY_BOARD := Rect2(0, 0, 800, 440)
const LEGACY_PADS := [Vector2(243, 156), Vector2(193, 184), Vector2(143, 212)]
const LEGACY_SITES := [Vector2(386, 180), Vector2(525, 240), Vector2(348, 286)]
const BUILDING := Rect2(169, 12, 462, 346.5)
const FRAME := Vector2(384, 288)
const WALK := preload("res://empire/atlas/marche.svg")
const MODEL_ANCHOR := Vector2(400, 227)
var _board := Node2D.new()
var _soil := Sprite2D.new()
var _art := Node2D.new()
var _ground_mask := ShaderMaterial.new()
var _roads: Texture2D
var _biome := ""
var _legacy := false
var _outline := Polygon2D.new()
var _inspected_pad := -1
var _by_key := {}
var _sites: Array = []
var _inspected_slot := -1
var _pin := StyleBoxFlat.new()
var _zoom := 1.0
var _pan := Vector2.ZERO
var _contacts := {}
var _press_origin := Vector2.ZERO
var _dragging := false
var _moving := false
static var _textures: Dictionary = {}
static var _chimneys: Dictionary = {}
var _ground: Texture2D
var _foreground: Texture2D
var _model: Texture2D
var _frame := Rect2()
var _pads: Array = []
var _service_labels: Array[Button] = []
var _work_bars: Dictionary = {}
var _layers: Array = []
var _smoke := Vector2.INF
var _workers := 0
var _active := false
var _reduced := false
var _elapsed := 0.0
var _pid := -1
var _built := false
var _hover := ""
var visit_only := false
var blueprint_background := false
var mobile_landscape := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)
	var paper := ColorRect.new()
	paper.mouse_filter = MOUSE_FILTER_IGNORE
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://empire/ui/parcel_paper.gdshader")
	paper.material = ink
	add_child(paper)
	paper.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_board.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_board)
	_ground_mask.shader = preload("res://empire/ui/parcel_ground.gdshader")
	_soil.centered = false
	_board.add_child(_soil)
	_board.add_child(_art)
	_art.draw.connect(_paint)
	_outline.color = Color("#ffc659")
	_outline.polygon = PackedVector2Array([Vector2(-8,-11),Vector2(8,-11),Vector2.ZERO])
	_outline.hide()
	add_child(_outline)
	_pin.bg_color = Color("#405242df")
	_pin.border_color = Color("#d5d6b7")
	_pin.set_border_width_all(1)
	_pin.set_corner_radius_all(5)
	resized.connect(_view_changed)

func _ready() -> void:
	visibility_changed.connect(_refresh_motion)
	mouse_exited.connect(func() -> void: _highlight(""))
	var settings := get_node_or_null("/root/GameSettings")
	if settings:
		settings.changed.connect(func(key: String) -> void:
			if key == "reduced_motion":
				_set_motion(bool(settings.get_value(key))))
		_set_motion(bool(settings.get_value("reduced_motion")))

func _set_motion(reduced: bool) -> void:
	_reduced = reduced
	if OS.has_feature("web"):
		_reduced = _reduced or bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))
	_refresh_motion()

func _refresh_motion() -> void:
	set_process(is_visible_in_tree() and _moving and not _reduced)
	_art.queue_redraw()

func _process(delta: float) -> void:
	_elapsed = fmod(_elapsed + delta, 3600.0)
	_art.queue_redraw()

func _texture(relative: String) -> Texture2D:
	var path := ROOT + relative + ".webp"
	if not _textures.has(path):
		if _textures.size() >= 12:
			_textures.erase(_textures.keys()[0])
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]

static func level_frame(level: int) -> Rect2:
	var n := clampi(level, 1, 10) - 1
	return Rect2(Vector2(n % 5, floori(n / 5.0)) * FRAME, FRAME)

func _set_terrain(biome: String) -> void:
	if _biome == biome and _ground != null:
		return
	_biome = biome
	var terrain := Visuals.terrain(biome)
	_legacy = terrain.is_empty()
	_ground = terrain.get("soil")
	_roads = terrain.get("roads")
	_foreground = null
	if _legacy:
		var id := biome if ResourceLoader.exists(ROOT + "terrain/" + biome + "-sol.webp") else "temperate"
		_ground = _texture("terrain/" + id + "-sol")
		_foreground = _texture("terrain/" + id + "-premier_plan")
	_soil.texture = _ground
	_soil.material = null if _legacy else _ground_mask
	if _ground:
		_soil.scale = _bounds().size / _ground.get_size()


func configure(info: Dictionary, selected: int, preview: String = "") -> void:
	if _pid != int(info.id):
		_elapsed = float(int(info.id) % 17)
		_inspected_slot = -1
		_inspected_pad = -1
		_zoom = 1.0
		_pan = Vector2.ZERO
		_contacts.clear()
		_highlight("")
	_pid = int(info.id)
	_set_terrain(str(info.get("biome_key", "")))
	_built = bool(info.built)
	var building: Dictionary = info.get("building", {})
	var kind := str(building.get("type", preview))
	var level := int(building.get("level", 1 if preview != "" else -1))
	var lines: Array = building.get("lines", [])
	var line: Dictionary = lines[selected] if selected >= 0 and selected < lines.size() else {}
	_workers = 0
	for person: Dictionary in line.get("staff", []):
		if not bool(person.suspended):
			_workers += 1
	_active = bool(line.get("running", false)) and _workers > 0
	var shelves: Array = info.get("sales_lines", [])
	if selected >= 0 and selected < shelves.size():
		var shelf: Dictionary = shelves[selected]
		_active = bool(shelf.get("busy", false)) and bool(shelf.get("speed_ok", false))
	_active = _built and _active and not bool(building.get("upgrading", false))
	var orders: Array = line.get("queue", [])
	var crop := str(orders[0].product_id) if _built and not orders.is_empty() else ""
	var ratio := float(line.get("order_ratio", -1.0))
	if ratio < 0:
		ratio = float(line.get("ratio", 0.0))
	var displayed_slot := int(info.get("activity_slot", 0))
	_sites.clear()
	_pads.clear()
	_by_key.clear()
	_moving = false
	_model = null
	_smoke = Vector2.INF
	var sites: Array = info.get("sites", [])
	if visit_only or info.get("owned", false):
		for i in mini(sites.size(), Visuals.ACTIVITIES.size()):
			var site: Dictionary = sites[i]
			var current := i == displayed_slot and not visit_only
			var key: String = Visuals.ACTIVITIES[i]
			var name := kind if current and kind != "" else str(site.get("type", ""))
			var lvl := level if current and level >= 0 else int(site.get("level", -1))
			if site.has("id") and name.is_empty():
				Visuals.missing("type/" + key)
			var data := _sprite(key, name, lvl, site_center(i), false)
			data.merge({"open":site.open, "occupied":site.has("id"), "name":site.get("name", ""),
				"work_ratio":float(site.get("work_ratio", -1.0)), "spot":"activity:%d" % i})
			data.active = _active if current else bool(site.get("active", false))
			data.workers = _workers if current else int(site.get("workers", 0))
			data.smoke = _chimney(name, lvl, data.rect) if data.tex != null else Vector2.INF
			var product := crop if current else str(site.get("crop", ""))
			if product != "":
				# Les stades de culture restent visibles sur le bouton d’activité.
				var field := _texture("crops/" + name + "-" + product)
				if field:
					var progress := ratio if current else float(site.get("ratio", 0.0))
					data.crop = field
					data.frame = Rect2(Vector2(clampi(floori(4 * progress), 0, 3), maxi(0, lvl - 1)) * FRAME, FRAME)
					if data.legacy:
						data.tex = field
			if current:
				_model = data.tex
				_frame = data.frame
				_smoke = data.smoke
			_moving = _moving or (data.active and (data.workers > 0 or data.smoke.is_finite()))
			_sites.append(data)
			_by_key[key] = data
	elif preview != "":
		var sample := _sprite("activity_1", preview, 1, site_center(0), false)
		sample.spot = "zone"
		_model = sample.tex
		_by_key[sample.key] = sample
	var pads: Array = info.get("hq_pads", [])
	var keys := Visuals.service_keys(pads)
	var permissions := {}
	for service: Dictionary in info.get("hq_list", []):
		permissions[service.kind] = service.can
	for i in pads.size():
		var pad: Dictionary = pads[i]
		var position_on_ground: Vector2 = LEGACY_PADS[i] if _legacy else Visuals.center(keys[i])
		var id := str(pad.get("kind", ""))
		var data := _sprite(keys[i], id, int(pad.get("level", -1)), position_on_ground, true)
		data.merge({"name":pad.get("name", id), "occupied":pad.has("kind"), "open":permissions.get(keys[i], true), "spot":"hq:%d" % i})
		if pad.get("building", false):
			data.work_ratio = float(pad.get("ratio", 0.0))
		_pads.append(data)
		_by_key[keys[i]] = data
	if _inspected_slot >= _sites.size() or (_inspected_slot >= 0 and not _sites[_inspected_slot].occupied):
		_inspected_slot = -1
	if _inspected_pad >= _pads.size():
		_inspected_pad = -1
	_layers.clear()
	if _legacy:
		_layers = ParcelDecor.pieces(info, _biome)
		_layers.append_array(_by_key.values())
		_layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.y < b.y)
	else:
		for key: String in Visuals.order:
			if _by_key.has(key):
				_layers.append(_by_key[key])
	_view_changed()
	_refresh_motion()


func _sprite(key: String, kind: String, level: int, center: Vector2, hq: bool) -> Dictionary:
	var radius := (34.0 if hq else 72.0) if _legacy else float(Visuals.slots[key].ring_rx)
	var data := {"key":key, "center":center, "y":center.y, "radius":radius, "level":level, "kind":kind,
		"frame":level_frame(level), "tex":null, "rect":Rect2(), "hq":hq, "legacy":false}
	if kind.is_empty() or level == 0:
		return data
	var sprite := {} if _legacy else Visuals.sprite(kind, level, key)
	if not sprite.is_empty():
		data.merge(sprite, true)
	else:
		data.legacy = true
		data.tex = _texture("buildings/" + kind)
		var factor := (0.26 if hq else 0.53) if _legacy else radius / 144.0
		data.rect = Rect2(center + (BUILDING.position - MODEL_ANCHOR) * factor, BUILDING.size * factor)
	return data


func _chimney(kind: String, level: int, rect: Rect2) -> Vector2:
	if _chimneys.is_empty():
		_chimneys = DataLoader.load_json(ROOT + "ancrages.json").cheminees
	var point: Array = _chimneys.get(kind, {}).get(str(level), [])
	if point.size() != 2:
		return Vector2.INF
	return rect.position + Vector2(point[0],point[1]) * rect.size / Vector2(240,180)


func _bounds() -> Rect2:
	return LEGACY_BOARD if _legacy else BOARD


func _scale_factor() -> float:
	var room := size * Vector2(0.978, 0.967)
	if mobile_landscape:
		# Laisser accessibles les raccourcis des deux côtés du terrain.
		room.x = minf(room.x, size.x * 0.68)
	var fit := room / _bounds().size
	return maxf(0.001, minf(fit.x, fit.y)) * _zoom


func _origin() -> Vector2:
	return (size - _bounds().size * _scale_factor()) * 0.5 + _pan


func site_center(slot: int) -> Vector2:
	return LEGACY_SITES[slot] if _legacy else Visuals.center(Visuals.ACTIVITIES[slot])


func pad_center(slot: int) -> Vector2:
	return _pads[slot].center


func _opaque(data: Dictionary, p: Vector2) -> bool:
	var rect: Rect2 = data.rect
	var tex: Texture2D = data.tex
	if tex == null or not rect.has_point(p):
		return false
	var uv := (p - rect.position) / rect.size
	var pixel: Vector2 = data.frame.position + uv * FRAME if data.legacy else uv * tex.get_size()
	# Le masque est dérivé à la première interaction, puis libéré avec
	# la texture. Aucune lecture des 690 images au chargement du monde.
	if not tex.has_meta(&"_parcel_alpha"):
		var image := tex.get_image()
		if image == null or image.is_empty():
			return false
		var alpha := BitMap.new()
		alpha.create_from_image_alpha(image, 0.15)
		tex.set_meta(&"_parcel_alpha", alpha)
	var mask: BitMap = tex.get_meta(&"_parcel_alpha")
	return mask.get_bitv(Vector2i(pixel))


func _spot(pos: Vector2) -> String:
	if visit_only:
		return ""
	var p := (pos - _origin()) / _scale_factor()
	# Ordre inverse de peinture. Un coin transparent laisse passer vers le voisin.
	for i in range(_layers.size()-1, -1, -1):
		var data: Dictionary = _layers[i]
		if data.has("spot") and _opaque(data, p):
			return data.spot
	var nearest := ""
	var distance := INF
	var minimum := UiTheme.tap() / (2 * _scale_factor()) if mobile_landscape else 0.0
	for data: Dictionary in _by_key.values():
		var delta: Vector2 = (p - data.center).abs()
		var base := float(data.radius) * (0.72 if data.tex != null else 0.63)
		if delta.x + delta.y / 0.49 <= base or delta.length() <= minimum:
			if delta.length_squared() < distance:
				distance = delta.length_squared()
				nearest = data.spot
	if nearest == "" and _sites.is_empty():
		var delta := (p / _bounds().size - Vector2(0.5, 0.48)).abs()
		if delta.x / 0.49 + delta.y / 0.46 <= 1.0:
			return "building" if _built else "zone"
	return nearest


func _highlight(spot: String) -> void:
	if spot != _hover:
		_hover = spot
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if spot != "" else CURSOR_ARROW
		_art.queue_redraw()

func select_site(slot: int) -> void:
	_inspected_pad = -1
	_inspected_slot = slot
	_view_changed()
	if slot >= 0:
		site_selected.emit(slot)


func site_image(slot: int) -> Texture2D:
	if slot < 0 or slot >= _sites.size() or _sites[slot].tex == null:
		return null
	var site: Dictionary = _sites[slot]
	if not site.legacy and not site.has("crop"):
		return site.tex
	var image := AtlasTexture.new()
	image.atlas = site.get("crop", site.tex)
	image.region = site.frame
	return image


func _selected() -> Dictionary:
	if _inspected_pad >= 0 and _inspected_pad < _pads.size():
		return _pads[_inspected_pad]
	if _inspected_slot >= 0 and _inspected_slot < _sites.size():
		return _sites[_inspected_slot]
	return {}


func _view_changed() -> void:
	var extent := _bounds().size * _scale_factor()
	var limit := (extent - size).max(Vector2.ZERO) * 0.5 + size * 0.22
	_pan = _pan.clamp(-limit, limit)
	_board.position = _origin()
	_board.scale = Vector2.ONE * _scale_factor()
	var selected := _selected()
	_outline.visible = not visit_only and selected.get("tex") != null
	if _outline.visible:
		var rect: Rect2 = selected.rect
		_outline.scale = Vector2.ONE * UiTheme.view_size().x / maxf(UiTheme.window_size().x, 1)
		_outline.position = _origin() + Vector2(rect.get_center().x, rect.position.y) * _scale_factor() - Vector2(0,UiTheme.sp(4))
	_position_work_bars()
	_position_services()
	_art.queue_redraw()


## Même transformation que les modèles, avec une épaisseur lisible à tout zoom.
func _position_work_bars() -> void:
	for bar: ProgressBar in _work_bars.values():
		bar.hide()
	var k := _scale_factor()
	var unit := UiTheme.view_size().x / maxf(1.0, UiTheme.window_size().x)
	var placed: Array[Rect2] = []
	for hq in [false, true]:
		var group := _pads if hq else _sites
		for i in group.size():
			var data: Dictionary = group[i]
			var fraction := float(data.get("work_ratio", -1.0))
			if fraction < 0.0:
				continue
			var center: Vector2 = data.center
			var pos := _origin() + center * k
			if not Rect2(Vector2.ZERO, size).has_point(pos):
				continue
			var key := ("hq:" if hq else "site:") + str(i)
			if not _work_bars.has(key):
				var created := UiTheme.work_bar()
				add_child(created)
				_work_bars[key] = created
			var bar: ProgressBar = _work_bars[key]
			var width := minf(size.x, clampf(k * data.radius * 0.9, 30 * unit, 88 * unit))
			var height := maxf(5.0 * unit, minf(8.0 * unit, k * 8))
			var rise := (center.y - float(data.rect.position.y) if data.tex != null else float(data.radius) * 0.32) * k + unit * 3
			var location := Vector2(clampf(pos.x - width * 0.5, 0, size.x - width), maxf(0, pos.y - rise - height))
			var rect := Rect2(location, Vector2(width, height))
			for attempt in placed.size():
				var previous := rect.position.y
				for other in placed:
					if rect.intersects(other.grow(1.5 * unit)):
						rect.position.y = other.position.y - height - 2 * unit
				if previous == rect.position.y:
					break
			if rect.position.y < 0:
				rect.position.y = 0
				for attempt in placed.size():
					for other in placed:
						if rect.intersects(other.grow(1.5 * unit)):
							rect.position.y = other.end.y + 2 * unit
			placed.append(rect)
			bar.position = rect.position
			bar.size = rect.size
			bar.value = fraction
			bar.accessibility_name = "Amélioration · %s · %d %%" % [data.get("name", ""), roundi(100 * fraction)]
			bar.show()


func _position_services() -> void:
	var k := _scale_factor()
	var origin := _origin()
	var unit := UiTheme.view_size().x / maxf(UiTheme.window_size().x, 1)
	for slot in _pads.size():
		if slot >= _service_labels.size():
			var button := Button.new()
			button.pressed.connect(_press_pad.bind(slot))
			button.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
			var face := UiTheme.a_box(ScreenModal.CARD, ScreenModal.GOLD_EDGE, 0, 5, 6)
			face.content_margin_top = 2
			face.content_margin_bottom = 2
			button.add_theme_stylebox_override("normal", face)
			add_child(button)
			_service_labels.append(button)
		var label := _service_labels[slot]
		var pad: Dictionary = _pads[slot]
		label.visible = not visit_only and blueprint_background and not mobile_landscape and pad.occupied
		if label.visible:
			label.text = str(pad.name)
			label.tooltip_text = "%s · niveau %d" % [pad.name, pad.level]
			# Même repère que le toit dessiné, indépendamment de l’ordre des services.
			var model: Rect2 = pad.rect
			var anchor: Vector2 = pad.center - Vector2(0, float(pad.radius) * 0.32)
			if pad.tex != null and model.has_area():
				anchor = Vector2(model.get_center().x, model.position.y)
			var roof := origin + anchor * k
			var above := roof.y
			var bar := _work_bars.get("hq:%d" % slot) as ProgressBar
			if is_instance_valid(bar) and bar.visible:
				above = minf(above, bar.position.y)
			if _inspected_pad == slot and _outline.visible:
				above = minf(above, _outline.position.y - 11.0 * _outline.scale.y)
			var font_px := roundi(clampf(13.0 * unit, 13.0, 18.0))
			if label.get_theme_font_size("font_size") != font_px:
				label.add_theme_font_size_override("font_size", font_px)
			label.reset_size()
			var pos := Vector2(roof.x - label.size.x * 0.5, above - 5.0 * unit - label.size.y)
			# Ne pas coller un libellé au bord quand son bâtiment sort du champ.
			label.visible = Rect2(Vector2.ZERO, size).encloses(Rect2(pos, label.size))
			label.position = pos
	for slot in range(_pads.size(), _service_labels.size()):
		_service_labels[slot].hide()


func _press_pad(slot: int) -> void:
	_inspected_pad = slot
	_view_changed()
	spot_pressed.emit("hq:%d" % slot)


func _tap_at(point: Vector2) -> void:
	if visit_only:
		return
	var spot := _spot(point)
	if spot.begins_with("hq:"):
		_press_pad(int(spot.get_slice(":",1)))
		return
	if spot.begins_with("activity:"):
		var slot := int(spot.get_slice(":", 1))
		if _sites[slot].occupied:
			select_site(slot)
			return
	if spot == "":
		select_site(-1)
	if not spot.is_empty():
		spot_pressed.emit(spot)


func _zoom_at(from: Vector2, to: Vector2, ratio: float) -> void:
	var world := (from - _origin()) / _scale_factor()
	_zoom = clampf(_zoom * ratio, 1.0, 4.0)
	_pan += to - (_origin() + world * _scale_factor())
	_view_changed()


func _contact(id: int, point: Vector2, down: bool, cancelled: bool) -> void:
	if down:
		if _contacts.is_empty():
			_press_origin = point
			_dragging = false
		else:
			_dragging = true
		_contacts[id] = point
	elif _contacts.has(id):
		_contacts.erase(id)
		if _contacts.is_empty() and not _dragging and not cancelled and point.distance_to(_press_origin) <= UiTheme.sp(6):
			_tap_at(point)


func _move_contact(id: int, point: Vector2) -> void:
	if not _contacts.has(id):
		return
	var previous: Vector2 = _contacts[id]
	_contacts[id] = point
	if _contacts.size() == 2:
		var ids := _contacts.keys()
		var other: Vector2 = _contacts[ids[1] if ids[0] == id else ids[0]]
		_zoom_at((previous + other) / 2, (point + other) / 2, point.distance_to(other) / maxf(1, previous.distance_to(other)))
	elif _contacts.size() == 1:
		_dragging = _dragging or point.distance_to(_press_origin) > UiTheme.sp(6)
		if _dragging:
			_pan += point - previous
			_view_changed()


func _gui_input(event: InputEvent) -> void:
	if visit_only or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_contact(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_move_contact(event.index, event.position)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_move_contact(-1, event.position)
		elif _contacts.has(-1):
			_contact(-1, event.position, false, true)
		_highlight(_spot(event.position))
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_contact(-1, event.position, event.pressed, event.canceled)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_at(event.position, event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
		else:
			return
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.position, event.factor)
	else:
		return
	accept_event()

func _diamond(center: Vector2, radius: float) -> PackedVector2Array:
	var x := Vector2(radius, 0)
	var y := Vector2(0, radius * 0.49)
	return PackedVector2Array([center-y,center+x,center+y,center-x,center-y])


func _paint() -> void:
	if _foreground:
		_art.draw_texture_rect(_foreground, LEGACY_BOARD, false)
	if _roads:
		_art.draw_texture_rect(_roads, BOARD, false)
	var selected := _selected()
	if not selected.is_empty() and not visit_only:
		var ring := _diamond(selected.center, selected.radius)
		_art.draw_polyline(ring, Color("#8e580d70"), 10.0, true)
		_art.draw_colored_polygon(ring.slice(0,4), Color("#ffdd6840"))
		_art.draw_polyline(ring, Color("#fff4b1"), 5.0, true)
	for data: Dictionary in _layers:
		if data.has("decor"):
			_art.draw_texture_rect(data.tex, data.rect, false)
		elif data.tex == null:
			if not visit_only:
				_draw_empty(data)
		else:
			_draw_sprite(data)


func _draw_empty(data: Dictionary) -> void:
	var center: Vector2 = data.center
	var points := _diamond(center, data.radius * 0.58)
	var enabled := bool(data.get("open", true))
	_art.draw_colored_polygon(points.slice(0,4), Color("#f1e2bb88") if enabled else Color("#675e5077"))
	_art.draw_polyline(points, Color("#fff4b1") if data.spot == _hover else Color("#8c744e"), 2, true)
	var mark := UiIcon.Kind.PLUS if enabled else UiIcon.Kind.LOCK
	if data.get("occupied", false):
		mark = UiIcon.Kind.CLOCK
	var unit := UiTheme.view_size().x / maxf(UiTheme.window_size().x, 1.0)
	var extent := Vector2.ONE * minf(data.radius * 0.63, 23 * unit / _scale_factor())
	_art.draw_style_box(_pin, Rect2(center - extent * 0.5, extent))
	_art.draw_texture_rect(UiIcon.atlas_texture(mark), Rect2(center - extent * 0.3, extent * 0.6), false)


func _draw_sprite(data: Dictionary) -> void:
	var rect: Rect2 = data.rect
	var tex: Texture2D = data.tex
	if data.legacy:
		_art.draw_texture_rect_region(tex, rect, data.frame)
	else:
		# Ombre de contact sur l’alpha réel, sans moduler le sprite.
		for offset: Vector2 in [Vector2(1,4), Vector2(5,4), Vector2(3,2), Vector2(3,6)]:
			_art.draw_texture_rect(tex, Rect2(rect.position + offset, rect.size), false, Color("#3f311b12"))
		_art.draw_texture_rect(tex, rect, false)
	if data.get("active", false):
		_draw_activity(data.smoke, data.workers, data.center, data.radius)


func _draw_activity(smoke: Vector2, workers: int, center: Vector2, radius: float) -> void:
	var unit := radius / 100.0
	var t := 0.0 if _reduced else _elapsed
	if smoke.is_finite() and not _reduced:
		for i in 4:
			var phase := fmod(t * 0.58 + i / 4.0, 1.0)
			var pos := smoke + Vector2(phase * 11 + sin(phase * TAU) * 2, -phase * 27) * unit
			_art.draw_circle(pos, (1.8 + phase * 4.3) * unit, Color(0.92, 0.91, 0.84, 0.45 * (1.0 - phase)), true, -1, true)
	for i in range(mini(2, workers) - 1, -1, -1):
		var phase := fmod(t * 0.11 + 0.23 * i, 1.0)
		var walk := clampf((1.0 - absf(phase * 2.0 - 1.0) - 0.1) / 0.78, 0.0, 1.0)
		var pos := center + (Vector2(-94, 15).lerp(Vector2(-28, 48), walk) + Vector2(i * 5, -i * 4)) * unit
		var frame := int(t * 6) % 4 if walk > 0 and walk < 1 else 0
		_art.draw_texture_rect_region(WALK, Rect2(pos - Vector2(12,21) * unit, Vector2(24,24) * unit), Rect2(frame * 32, 0, 32, 32))
