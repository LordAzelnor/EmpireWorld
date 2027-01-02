class_name ParcelScene
extends Control
## Terrain isométrique et ses bâtiments, en lecture seule. La simulation et l'horloge de production restent dans l'autorité.
## Dans la vue parcelle (maquette EW-068) : terrain détouré, emplacements dessinés, taille donnée par `place`.
## En visite (`visit_only`) : même terrain, centré sur le papier ivoire, sans interaction.
signal spot_pressed(id: String)

const ROOT := "res://empire/atlas/"
const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const BOARD := Visuals.BOARD
const LEGACY_BOARD := Rect2(0, 0, 800, 440)
const LEGACY_PADS := [Vector2(243, 156), Vector2(193, 184), Vector2(143, 212)]
const LEGACY_SITES := [Vector2(386, 180), Vector2(525, 240), Vector2(348, 286)]
const BUILDING := Rect2(169, 12, 462, 346.5)
const FRAME := Vector2(384, 288)
const WALK := preload("res://empire/atlas/marche.svg")
const LOCK := preload("res://empire/atlas/parcel/cadenas.svg")
const MODEL_ANCHOR := Vector2(400, 227)
const PAD_DROP := Vector2(0, 14)          # centre d'un emplacement vide sous le repère du kit
const PAD_FREE := [Color(0.557, 0.859, 0.294, 0.35), Color.WHITE]
const PAD_LOCKED := [Color(0.118, 0.161, 0.216, 0.3), Color(0.118, 0.161, 0.216, 0.55)]
var _board := Node2D.new()
var _soil := Sprite2D.new()
var _art := Node2D.new()
var _paper := ColorRect.new()
var _sky := TextureRect.new()              # ciel d’un skin, à la place du papier ou de la région floutée
var _fade := ShaderMaterial.new()
var _cutout := ShaderMaterial.new()
var _frame_at := Rect2()                   # place du plateau à l'écran, donnée par la vue parcelle
var _roads: Texture2D
var _park: Texture2D
var _plot_level := 0
var _skin := {}
var _worn := ""                           # skin demandé, même si ce climat garde le décor d’origine
var _biome := ""
var _legacy := false
var _by_key := {}
var _sites: Array = []
var _press_origin := Vector2.INF
var _moving := false
static var _textures: Dictionary = {}
static var _chimneys: Dictionary = {}
var _ground: Texture2D
var _foreground: Texture2D
var _model: Texture2D
var _frame := Rect2()
var _pads: Array = []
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

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)
	_paper.mouse_filter = MOUSE_FILTER_IGNORE
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://empire/ui/parcel_paper.gdshader")
	_paper.material = ink
	_paper.hide()
	add_child(_paper)
	_paper.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_sky.mouse_filter = MOUSE_FILTER_IGNORE
	_sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sky.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sky.hide()
	add_child(_sky)
	_board.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_board)
	_fade.shader = preload("res://empire/ui/parcel_ground.gdshader")
	_cutout.shader = preload("res://empire/ui/parcel_cutout.gdshader")
	_soil.centered = false
	_board.add_child(_soil)
	_board.add_child(_art)
	_art.draw.connect(_paint)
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

func _set_terrain(biome: String, skin: String, level: int, force: bool) -> void:
	if not force and _biome == biome and _worn == skin and _plot_level == level and _ground != null:
		return
	_biome = biome
	_worn = skin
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
	_soil.material = null
	if not _legacy:
		_soil.material = _fade if visit_only else _cutout
		_cutout.set_shader_parameter("silhouette", terrain.silhouette)
	_skin = {} if _legacy else Visuals.skin(skin, biome)
	if not _skin.is_empty():
		_soil.texture = _skin.sol
		_soil.material = null
		_ground = _skin.sol
		_roads = null
	_plot_level = level
	_park = null if _legacy else Visuals.decor(biome, "" if _skin.is_empty() else skin, level)
	_sky.texture = _skin.get("ciel")
	_sky.visible = not _skin.is_empty()
	if _ground:
		_soil.scale = _bounds().size / _ground.get_size()


## Place du plateau dans la scène, en unités de conception.
func place(board: Rect2) -> void:
	_frame_at = board
	_view_changed()


func configure(info: Dictionary, selected: int, preview: String = "") -> void:
	if _pid != int(info.id):
		_elapsed = float(int(info.id) % 17)
		_highlight("")
	var changed := _pid != int(info.id) or (_soil.material == _fade) != (visit_only and _skin.is_empty())
	_pid = int(info.id)
	_set_terrain(str(info.get("biome_key", "")), str(info.get("skin", "")), maxi(1, int(info.get("plot_level", 1))), changed)
	_paper.visible = visit_only and _skin.is_empty()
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
	var mine := bool(info.get("owned", false))
	if visit_only or mine or info.get("foreign_owner", false):
		for i in mini(sites.size(), Visuals.ACTIVITIES.size()):
			var site: Dictionary = sites[i]
			var current := i == displayed_slot and not visit_only
			var key: String = Visuals.ACTIVITIES[i]
			var name := kind if current and kind != "" else str(site.get("type", ""))
			var lvl := level if current and level >= 0 else int(site.get("level", -1))
			if site.has("id") and name.is_empty():
				Visuals.missing("type/" + key)
			var data := _sprite(key, name, lvl, site_center(i), false)
			data.merge({"open":site.open, "occupied":site.has("id"), "name":site.get("name", ""), "spot":"activity:%d" % i, "pad":mine})
			data.active = _active if current else bool(site.get("active", false))
			data.workers = _workers if current else int(site.get("workers", 0))
			data.smoke = _chimney(name, lvl, data.rect) if data.tex != null else Vector2.INF
			var product := crop if current else str(site.get("crop", ""))
			if product != "" and data.legacy:
				var field := _texture("crops/" + name + "-" + product)
				if field:
					var progress := ratio if current else float(site.get("ratio", 0.0))
					data.tex = field
					data.frame = Rect2(Vector2(clampi(floori(4 * progress), 0, 3), maxi(0, lvl - 1)) * FRAME, FRAME)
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
		permissions[service.kind] = service.open
	for i in pads.size():
		var pad: Dictionary = pads[i]
		var position_on_ground: Vector2 = LEGACY_PADS[i] if _legacy else Visuals.center(keys[i])
		var id := str(pad.get("kind", ""))
		var data := _sprite(keys[i], id, int(pad.get("level", -1)), position_on_ground, true)
		data.merge({"name":pad.get("name", id), "occupied":pad.has("kind"), "open":permissions.get(keys[i], true), "spot":"hq:%d" % i, "pad":mine})
		_pads.append(data)
		_by_key[keys[i]] = data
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
	if _frame_at.has_area():
		return _frame_at.size.x / _bounds().size.x
	var fit := size * Vector2(0.978, 0.967) / _bounds().size
	return maxf(0.001, minf(fit.x, fit.y))


func _origin() -> Vector2:
	return _frame_at.position if _frame_at.has_area() else (size - _bounds().size * _scale_factor()) * 0.5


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
	var minimum := UiTheme.tap() / (2 * _scale_factor()) if UiTheme.compact_mode() else 0.0
	for data: Dictionary in _by_key.values():
		var delta: Vector2 = (p - data.center - PAD_DROP).abs()
		var reach := pad_radius(data)
		if (delta / reach).length() <= 1.0 or delta.length() <= minimum:
			if delta.length_squared() < distance:
				distance = delta.length_squared()
				nearest = data.spot
	return nearest


func _highlight(spot: String) -> void:
	if spot != _hover:
		_hover = spot
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if spot != "" else CURSOR_ARROW
		_art.queue_redraw()

func _view_changed() -> void:
	_board.position = _origin()
	_board.scale = Vector2.ONE * _scale_factor()
	# Le ciel garde le repère du plateau, agrandi autour de lui jusqu'à couvrir la vue.
	var board := Rect2(_origin(), _bounds().size * _scale_factor())
	var middle := board.get_center()
	var reach := middle.max(size - middle) / (board.size * 0.5)
	board.size *= maxf(1.0, maxf(reach.x, reach.y))
	_sky.position = middle - board.size * 0.5
	_sky.size = board.size
	_art.queue_redraw()


## Emplacement « activity:N » ou « hq:N », avec son repère et son image. {} si la parcelle ne le montre pas.
func spot_data(id: String) -> Dictionary:
	for data: Dictionary in _by_key.values():
		if data.get("spot", "") == id:
			return data
	return {}


## Point du terrain, dans le repère de la scène.
func on_screen(point: Vector2) -> Vector2:
	return _origin() + point * _scale_factor()


func pad_radius(data: Dictionary) -> Vector2:
	return Vector2(1.0, 0.56) * float(data.radius) * 0.72


func _gui_input(event: InputEvent) -> void:
	if visit_only or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		_highlight(_spot(event.position))
		return
	var touch := event as InputEventScreenTouch
	var click := event as InputEventMouseButton
	if touch == null and (click == null or click.button_index != MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		_press_origin = event.position
	else:
		if not event.canceled and _press_origin.distance_to(event.position) <= UiTheme.sp(6):
			spot_pressed.emit(_spot(event.position))
		_press_origin = Vector2.INF
	accept_event()


func _paint() -> void:
	if _foreground:
		_art.draw_texture_rect(_foreground, LEGACY_BOARD, false)
	if _roads:
		_art.draw_texture_rect(_roads, BOARD, false)
	if _park:
		_art.draw_texture_rect(_park, BOARD, false)
	for data: Dictionary in _layers:
		if data.has("decor"):
			_art.draw_texture_rect(data.tex, data.rect, false)
		elif data.tex == null:
			if data.get("pad", false):
				_draw_pad(data)
		else:
			_draw_sprite(data)


## Emplacement sans bâtiment : ellipse à bord tireté, avec un plus, un cadenas ou une horloge de chantier.
func _draw_pad(data: Dictionary) -> void:
	var center: Vector2 = data.center + PAD_DROP
	var radius := pad_radius(data)
	var waiting := bool(data.occupied)
	var colors: Array = PAD_FREE if data.open and not waiting else PAD_LOCKED
	var disc := PackedVector2Array()
	for i in 72:
		disc.append(center + Vector2.from_angle(TAU * i / 72.0) * radius)
	_art.draw_colored_polygon(disc, colors[0])
	_art.draw_multiline(_dashes(center, radius - Vector2(2, 2)), colors[1], 4.0, true)
	if waiting:
		_art.draw_texture_rect(UiIcon.atlas_texture(UiIcon.Kind.CLOCK), Rect2(center - Vector2(21, 21), Vector2(42, 42)), false)
	elif data.open:
		var font := UiTheme.bold_font()
		var wide := font.get_string_size("+", HORIZONTAL_ALIGNMENT_LEFT, -1, 46).x
		_art.draw_string(font, center + Vector2(-wide * 0.5, 16), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 46, Color("#e9f1ff"))
	else:
		_art.draw_texture_rect(LOCK, Rect2(center - Vector2(23, 23), Vector2(46, 46)), false)


## Tirets de 8 séparés de 4, répartis également le long de l'ellipse.
static func _dashes(center: Vector2, radius: Vector2) -> PackedVector2Array:
	const STEPS := 360
	var lengths := PackedFloat32Array([0.0])
	for i in range(1, STEPS + 1):
		lengths.append(lengths[i - 1] + (Vector2.from_angle(TAU * i / STEPS) * radius).distance_to(Vector2.from_angle(TAU * (i - 1) / STEPS) * radius))
	var count := roundi(lengths[STEPS] / 12.0)
	var pitch := lengths[STEPS] / count
	var points := PackedVector2Array()
	var at := 0
	for i in count:
		for along: float in [i * pitch, i * pitch + 8.0]:
			while at < STEPS and lengths[at] < along:
				at += 1
			points.append(center + Vector2.from_angle(TAU * at / STEPS) * radius)
	return points


func _draw_sprite(data: Dictionary) -> void:
	var rect: Rect2 = data.rect
	var tex: Texture2D = data.tex
	var tint: Color = _skin.get("tint", Color.WHITE)
	if data.legacy:
		_art.draw_texture_rect_region(tex, rect, data.frame, tint)
	else:
		if visit_only:   # ombre de contact sur l’alpha réel, sans moduler le sprite
			for offset: Vector2 in [Vector2(1,4), Vector2(5,4), Vector2(3,2), Vector2(3,6)]:
				_art.draw_texture_rect(tex, Rect2(rect.position + offset, rect.size), false, Color("#3f311b12"))
		_art.draw_texture_rect(tex, rect, false, tint)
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
