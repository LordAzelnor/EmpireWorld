class_name WorldMapView
extends Control
## Carte à plat d'un continent (maquette EW-068) : échelle fixe, déplaçable, sans zoom ni vue de région.
## La vue dessine les états fournis par main.gd et ne connaît aucune règle du jeu.
## Mesures de la maquette, dans son cadre de 1920×1080 ; `_unit` les agrandit sur téléphone.
## Coordonnées : x = longitude, y = −latitude, en degrés.

signal continent_changed(title: String)
signal parcel_selected(parcel: Dictionary)
signal empty_tapped()

const FAMILY_COLORS: Dictionary = {
	"agriculture": Color("#6fae4f"),
	"extraction": Color("#8c6f4e"),
	"transformation": Color("#e08a2e"),
	"manufacturing": Color("#4f86d6"),
	"commerce": Color("#d9506a"),
	"services_tech": Color("#9a6fe0"),
}
## Une teinte franche par rareté (S la plus rare → H) : le badge se lit à la couleur ET à la lettre, sans avoir à comparer des gris.
const RARITY_COLORS: Dictionary = {
	"S": Color("#ffc93c"), "A": Color("#b45cff"), "B": Color("#3fa0ff"),
	"C": Color("#2fd1b0"), "D": Color("#8edb4b"), "E": Color("#f29a3c"),
	"F": Color("#e2553f"), "G": Color("#a9876a"), "H": Color("#8d98a5"),
}
static var _badge_boxes: Dictionary = {}


## Badge de rareté : carré arrondi (rayon 4, comme les boutons Atlas) plein de la teinte de la rareté, liseré sombre ;
## les raretés S, A et B ont en plus un halo de leur couleur.
static func rarity_box(rarity: String, dim: float) -> StyleBoxFlat:
	var key: String = "%s%d" % [rarity, int(dim * 100.0)]
	if _badge_boxes.has(key):
		return _badge_boxes[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(RARITY_COLORS.get(rarity, Color.GRAY), dim)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(2)
	sb.border_color = Color("#0a1226", dim)
	if rarity in ["S", "A", "B"]:
		sb.shadow_color = Color(RARITY_COLORS[rarity], 0.55 * dim)
		sb.shadow_size = 5
	_badge_boxes[key] = sb
	return sb


## Planche de tools/bake_map_markers.js : quatre cases par ligne, puis les neuf rangs, en double définition.
const MARKERS := preload("res://empire/features/world_map/continent/reperes.webp")
const DENSITY := 2.0
const CELL := Rect2(-66, -60, 132, 112)   # autour de la parcelle
const RANK_CELL := 28.0
const RANK_AT := Vector2(3, 5)
const RANKS := "SABCDEFGH"
enum Mark {FREE, AUCTION, LOCKED, MINE, LAND, MINE_FLAG, SHADOW, CLOTH, POLE, HOT}

const PLAN := preload("res://empire/features/world_map/continent/plan.jpg")
const CONTOURS := preload("res://empire/features/world_map/continent/contours.gdshader")
const LEGEND := [["#4fbf3f", "Libre"], ["#b45cff", "Enchère"], ["#ffc93c", "À toi"], ["#8d98a5", "Niveau requis"]]
const GOLD := Color("#ffc93c")
const HOT := Color("#ffd687")
const DARK := Color("#2b2118")
const ENTRY_SECONDS := 0.65
const ENTRY_SCALE := 0.62
const DRAG_THRESHOLD := 8.0
const TOUCH_REACH := 60.0
const KEY_STEP := 120.0
const MARGIN := 240.0          # débord dessiné autour de l'écran : la carte glisse sans être redessinée
const NAME_OUTLINE := 12.0     # Godot compte quatre fois l'épaisseur visible : 3 unités autour des lettres
const OVERHANG := 90.0         # un repère peut dépasser de l'écran
const ART_LIMIT := 96          # images de bâtiments gardées d'un continent à l'autre
const ART_BUDGET_USEC := 4000

class Layer extends Node2D:
	var painter: Callable

	func _draw() -> void:
		painter.call(self)

## Limites des parcelles d'une région, en un seul maillage.
class Border:
	var item := MeshInstance2D.new()
	var anchor := Vector2.ZERO
	var bounds := Rect2()      # relatif à `anchor`
	var arrays := []
	var slices := {}           # rang de la parcelle -> triangles
	var complete := false

var continent := ""
var continents: MapContinents
var describe: Callable = Callable()        # parcelle -> texte de l'infobulle
var keys_allowed: Callable = Callable()    # vrai quand aucune fenêtre n'a la main
var _index := WorldIndex.new()
var _ink: AtlasInk
var _points := PackedVector2Array()
var _ranks := {}                           # identifiant -> rang dans _index.parcels
var _north_to_south := PackedInt32Array()
var _borders: Array[Border] = []
var _states := {}                          # identifiant -> owned, taken, buyable, auction, player_auction, locked
var _lands := {}                           # identifiant -> {"art": image du bâtiment, "flag": couleur}
var _filters := {}
var _masked := PackedByteArray()           # rang -> 1 si le filtre cache la parcelle
var _frame: MapContinents.Frame
var _limits := Rect2()                     # centres de vue permis à cette taille d'écran
var _near := PackedInt32Array()            # parcelles qui peuvent paraître sur ce continent, du nord au sud
var _view := Vector2.ZERO                  # centre de l'écran
var _anchor := Vector2.ZERO                # centre lors du dernier dessin des repères
var _laid_scale := Vector2.ZERO
var _stale := true
var _shown: Array = []                     # [rang, position par rapport à _anchor]
var _entry := 1.0
var _velocity := Vector2.ZERO              # unités par image à 60 images/s
var _pressed := false
var _dragging := false
var _press := Vector2.ZERO
var _touches := {}
var _hovered := -1
var _selected := -1
var _art := {}
var _wanted := {}
var _unit := 1.0
var _name_top := 230.0
var _name_bottom := 960.0
var _surface := WorldSurface.new()
var _board := Node2D.new()
var _fills := Layer.new()
var _lines := Node2D.new()
var _hot := Layer.new()
var _plots := Layer.new()
var _names := Layer.new()
var _mini := Panel.new()
var _mini_view := Control.new()
var _legend := PanelContainer.new()
var _tip := PanelContainer.new()
var _tip_name: Label
var _tip_text: Label


func _init() -> void:
	name = "Continent"
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_DRAG
	clip_contents = true
	add_child(_surface)
	add_child(_board)
	for pair: Array in [[_fills, _paint_fills], [_lines, null], [_hot, _paint_hot], [_plots, _paint_plots]]:
		if pair[1] != null:
			pair[0].painter = pair[1]
		_board.add_child(pair[0])
	_plots.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_names.painter = _paint_names
	add_child(_names)
	_build_mini()
	_legend.name = "MapLegend"
	_legend.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_legend)
	_build_tip()


func _build_mini() -> void:
	_mini.name = "MiniMap"
	_mini.mouse_filter = MOUSE_FILTER_STOP
	_mini.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_mini.gui_input.connect(_mini_input)
	add_child(_mini)
	_mini_view.mouse_filter = MOUSE_FILTER_IGNORE
	_mini_view.clip_contents = true
	_mini_view.texture_repeat = TEXTURE_REPEAT_ENABLED
	_mini_view.draw.connect(_paint_mini)
	_mini.add_child(_mini_view)
	_mini_view.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 1)


func _build_tip() -> void:
	_tip.name = "PlotTip"
	_tip.mouse_filter = MOUSE_FILTER_IGNORE
	_tip.hide()
	add_child(_tip)
	var lines := VBoxContainer.new()
	lines.mouse_filter = MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", -1)
	_tip.add_child(lines)
	_tip_name = UiTheme.label("", 18, Color("#e9f1ff"), 0)
	_tip_name.add_theme_font_override("font", UiTheme.bold_font())
	_tip_text = UiTheme.label("", 18, Color("#e9f1ff"), 0)
	_tip_text.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
	lines.add_child(_tip_name)
	lines.add_child(_tip_text)
	var face := UiTheme.map_panel()
	face.content_margin_left = 15
	face.content_margin_right = 15
	face.content_margin_top = 8
	face.content_margin_bottom = 8
	_tip.add_theme_stylebox_override("panel", face)


# --- Données -----------------------------------------------------------------------------------

func set_world(world: Dictionary, ink: AtlasInk) -> void:
	_ink = ink
	_index = WorldIndex.from_world(world)
	continents = MapContinents.new(_index)
	_points.clear()
	_ranks.clear()
	var order := PackedInt64Array()
	for i in _index.parcels.size():
		var plot: Dictionary = _index.parcels[i]
		_points.append(Vector2(plot.x, plot.y))
		_ranks[int(plot.id)] = i
		order.append((roundi((plot.y + 90.0) * 1e6) << 16) | i)
	order.sort()
	_north_to_south.clear()
	for key in order:
		_north_to_south.append(key & 0xffff)
	for border in _borders:
		border.item.queue_free()
	_borders.clear()
	for region: Dictionary in _index.regions:
		_borders.append(_border(region))


func _border(region: Dictionary) -> Border:
	var border := Border.new()
	border.anchor = Vector2(region.cx, region.cy)
	_ink.trace(region, _index.parcels, _index.by_region.get(int(region.index), PackedInt32Array()))
	var outline := _ink.outline(int(region.index))
	border.arrays = outline.arrays
	border.slices = outline.slices
	border.bounds = outline.bounds
	border.item.mesh = ArrayMesh.new()
	border.item.material = ShaderMaterial.new()
	border.item.material.shader = CONTOURS
	_lines.add_child(border.item)
	return border


## `states` : état de chaque parcelle. `lands` : bâtiment et drapeau des parcelles possédées.
func set_plots(states: Dictionary, lands: Dictionary) -> void:
	if states == _states and lands == _lands:
		return
	_states = states
	_lands = lands
	_apply_filter()


func set_filter(filters: Dictionary) -> void:
	_filters = filters
	_apply_filter()


func _apply_filter() -> void:
	var masked := PackedByteArray()
	masked.resize(_points.size())
	if _filters.values().any(func(group: Dictionary) -> bool: return not group.is_empty()):
		for i in masked.size():
			masked[i] = int(_is_hidden(i))
	if masked != _masked:
		_masked = masked
		for border in _borders:
			border.complete = false
	if _hovered >= 0 and _masked[_hovered] == 1:
		_hover(-1)
	_stale = true


func _state(i: int) -> String:
	return _states.get(int(_index.parcels[i].id), "locked")


## Pour le filtre, une parcelle occupée est « Verrouillé » et une vente entre joueurs est une enchère.
## La parcelle dont la fiche est ouverte reste visible, même trouvée par la recherche.
func _is_hidden(i: int) -> bool:
	if i == _selected:
		return false
	var plot: Dictionary = _index.parcels[i]
	var state := _state(i)
	state = {"taken": "locked", "player_auction": "auction"}.get(state, state)
	return ParcelFilter.hides(_filters, state, str(plot.rarity), str(plot.family), str(plot.family2))


# --- Navigation --------------------------------------------------------------------------------

func neighbour(direction: int) -> String:
	var names := continents.names
	return names[posmod(names.find(continent) + direction, names.size())]


## Ouvre un continent sur `focus` (rang d'une parcelle), sinon sur une parcelle du joueur ou la plus centrale accessible.
func show_continent(title: String, focus: int = -1) -> void:
	continent = title
	_frame = continents.frames[title]
	_view = _points[focus if focus >= 0 else _arrival()]
	_entry = 1.0 if _surface.reduced_motion() else 0.0
	_velocity = Vector2.ZERO
	_pressed = false
	_dragging = false
	_selected = -1
	_hover(-1)
	_set_limits()
	_stale = true
	continent_changed.emit(title)


func go_home() -> void:
	continent = ""
	_frame = null
	_selected = -1
	_hover(-1)
	continent_changed.emit("")


func focus_parcel_by_id(id: int) -> void:
	var i: int = _ranks.get(id, -1)
	if i >= 0:
		show_continent(str(_index.parcels[i].continent), i)
		_select(i)


## Rouvre la fiche d'une parcelle sans déplacer la carte.
func reselect(id: int) -> void:
	_select(_ranks[id])


## Comparer à l’espace laissé par les commandes, en coordonnées du viewport.
func is_left(id: int, divider: float) -> bool:
	return _frame == null or global_position.x + _world_to_screen(_points[_ranks[id]]).x < divider


func deselect() -> void:
	if _selected >= 0:
		_selected = -1
		_apply_filter()
		_refresh_hot()


func _select(i: int) -> void:
	_selected = i
	_apply_filter()
	_refresh_hot()
	parcel_selected.emit(_index.parcels[i])


func _arrival() -> int:
	var best := _frame.members[0]
	var open := false
	var shortest := INF
	for i in _frame.members:
		var state := _state(i)
		if state == "owned":
			return i
		var free := state == "buyable" or state == "auction"
		if open and not free:
			continue
		var gap := _points[i] - _frame.middle
		var distance := Vector2(wrapf(gap.x, -180.0, 180.0) * _frame.scale.x * MapContinents.FLATTEN / _frame.scale.y, gap.y).length()
		if free and not open or distance < shortest:
			open = free
			shortest = distance
			best = i
	return best


func _set_limits() -> void:
	var edge := Vector2(size.x * 0.5 - 60.0 * _unit, 0)
	var room := Rect2(-edge.x, _name_top + 30.0 * _unit - size.y * 0.5, edge.x * 2.0, _name_bottom - _name_top - 60.0 * _unit)
	_limits = _frame.reachable(Rect2(room.position / (_frame.scale * _unit), room.size / (_frame.scale * _unit)))
	_view = _frame.clamp_view(_view, _limits)
	_find_near()


func _find_near() -> void:
	var middle := Vector2(_frame.center.x, 0) + _limits.get_center()
	var reach := _limits.size * 0.5 + (size * 0.5 / ENTRY_SCALE + Vector2.ONE * (MARGIN + OVERHANG) * _unit) / (_frame.scale * _unit)
	_near.clear()
	for i in _north_to_south:
		var gap := _points[i] - middle
		if absf(gap.y) < reach.y and absf(wrapf(gap.x, -180.0, 180.0)) < reach.x:
			_near.append(i)


## Unités de l'écran par degré.
func _scale() -> Vector2:
	return _frame.scale * _unit * lerpf(ENTRY_SCALE, 1.0, 1.0 - pow(1.0 - _entry, 3.0))


func _between(from: Vector2, to: Vector2) -> Vector2:
	return Vector2(wrapf(to.x - from.x, -180.0, 180.0), to.y - from.y)


func _pan(units: Vector2) -> void:
	_view = _frame.clamp_view(_view - units / _scale(), _limits)


func _world_to_screen(point: Vector2) -> Vector2:
	return size * 0.5 + _between(_view, point) * _scale()


## Rang de la parcelle touchée, ou -1.
func _parcel_at_screen(at: Vector2) -> int:
	var best := -1
	var shortest := TOUCH_REACH * _unit
	for entry: Array in _shown:
		var gap := _world_to_screen(_points[entry[0]]) - at
		var distance := Vector2(gap.x, gap.y * 1.25).length()
		if distance < shortest:
			shortest = distance
			best = entry[0]
	return best


# --- Dessin ------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _frame == null or not is_visible_in_tree():
		return
	if _entry < 1.0:
		_entry = minf(_entry + delta / ENTRY_SECONDS, 1.0)
	elif _velocity != Vector2.ZERO and not _pressed:
		# Somme des pas de la maquette (×0,9 par image à 60 images/s), quelle que soit la cadence.
		var kept := pow(0.9, delta * 60.0)
		_pan(_velocity * (1.0 - kept) / (1.0 - 0.9))
		_velocity *= kept
		if absf(_velocity.x) + absf(_velocity.y) < 0.3 * _unit:
			_velocity = Vector2.ZERO
	_load_art()
	_place()
	var units := _scale() * 180.0 / PI
	_surface.render({"flat_map": true, "map_center": Vector2(deg_to_rad(_view.x), deg_to_rad(-_view.y)), "map_scale": units}, delta, true)


func _place() -> void:
	var offset := _between(_view, _anchor) * _scale()
	if _stale or _laid_scale != _scale() or maxf(absf(offset.x), absf(offset.y)) > MARGIN * _unit:
		_lay_out()
		offset = Vector2.ZERO
	var at := _whole(size * 0.5 + offset)
	if _board.position != at:
		_board.position = at
		_names.queue_redraw()
		_mini_view.queue_redraw()


func _whole(at: Vector2) -> Vector2:
	var pixels := get_window().get_final_transform().get_scale().x
	return (at * pixels).round() / pixels


func _lay_out() -> void:
	_stale = false
	_anchor = _view
	_laid_scale = _scale()
	var area := Rect2(size * -0.5, size).grow((MARGIN + OVERHANG) * _unit)
	var mine := []
	_shown.clear()
	for i in _near:
		if _masked[i] == 1:
			continue
		var at := _between(_anchor, _points[i]) * _laid_scale
		if area.has_point(at):
			(mine if _state(i) == "owned" else _shown).append([i, _whole(at)])
	_shown.append_array(mine)   # les parcelles du joueur passent devant
	_place_borders(area)
	_forget_art()
	for layer: Layer in [_fills, _plots, _hot, _names]:
		layer.queue_redraw()
	_mini_view.queue_redraw()


func _place_borders(area: Rect2) -> void:
	for border in _borders:
		var at := _between(_anchor, border.anchor) * _laid_scale
		var box := Rect2(at + border.bounds.position * _laid_scale, border.bounds.size * _laid_scale).grow(4.0 * _unit)
		border.item.visible = area.intersects(box)
		if not border.item.visible:
			continue
		if not border.complete:
			_trace(border)
		border.item.position = at
		border.item.material.set_shader_parameter("scale", _laid_scale)
		border.item.material.set_shader_parameter("unit", _unit)
		# Le maillage est en degrés : Godot ne peut pas en déduire la place à l'écran.
		RenderingServer.canvas_item_set_custom_rect(border.item.get_canvas_item(), true, Rect2(box.position - at, box.size))


func _trace(border: Border) -> void:
	border.complete = true
	var triangles := PackedInt32Array()
	for i: int in border.slices:
		if _masked[i] == 0:
			triangles.append_array(border.slices[i])
	border.item.mesh.clear_surfaces()
	if not triangles.is_empty():
		border.arrays[Mesh.ARRAY_INDEX] = triangles
		border.item.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, border.arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)


func _refresh_hot() -> void:
	_hot.queue_redraw()
	_plots.queue_redraw()


func _paint_fills(layer: Layer) -> void:
	for k in range(_shown.size() - 1, -1, -1):
		if _state(_shown[k][0]) != "owned":
			return
		_fill(layer, _shown[k][0], Color(1.0, 201 / 255.0, 60 / 255.0, 0.2))


func _paint_hot(layer: Layer) -> void:
	var i := _hovered if _hovered >= 0 else _selected
	if i < 0:
		return
	_fill(layer, i, Color(1, 1, 1, 0.2))
	for ring in _outline(i):
		layer.draw_polyline(ring, HOT, 3.0 * _unit, true)


func _outline(i: int) -> Array[PackedVector2Array]:
	var place := Transform2D(Vector2(_laid_scale.x, 0), Vector2(0, _laid_scale.y),
		(_between(_anchor, _points[i]) - _points[i]) * _laid_scale)
	var rings: Array[PackedVector2Array] = []
	for ring: PackedVector2Array in _ink.rings(int(_index.parcels[i].id)):
		rings.append(place * ring)
	return rings


func _fill(layer: Layer, i: int, color: Color) -> void:
	for ring in _outline(i):
		ring.remove_at(ring.size() - 1)
		# Quelques limites se touchent elles-mêmes : un léger décalage les sépare.
		var parts := [ring] if not Geometry2D.triangulate_polygon(ring).is_empty() else Geometry2D.offset_polygon(ring, -0.2)
		for part: PackedVector2Array in parts:
			if not Geometry2D.triangulate_polygon(part).is_empty():
				layer.draw_colored_polygon(part, color)


func _paint_plots(layer: Layer) -> void:
	for entry: Array in _shown:
		var i: int = entry[0]
		var at: Vector2 = entry[1]
		var state := _state(i)
		match state:
			"owned":
				_mark(layer, Mark.MINE, at)
				_building(layer, i, at, 106.0)
			"taken":
				_mark(layer, Mark.SHADOW, at)
				_building(layer, i, at, 88.0)
				_mark(layer, Mark.CLOTH, at, _lands.get(int(_index.parcels[i].id), {}).get("flag", Color.WHITE))
				_mark(layer, Mark.POLE, at)
			"locked":
				_mark(layer, Mark.LOCKED, at)
			_:
				_mark(layer, Mark.FREE if state == "buyable" else Mark.AUCTION, at)
				var rank := RANKS.find(str(_index.parcels[i].rarity))
				var source := Rect2(rank * RANK_CELL, CELL.size.y * 3.0, RANK_CELL, RANK_CELL)
				layer.draw_texture_rect_region(MARKERS, Rect2(at + RANK_AT * _unit, source.size * _unit), Rect2(source.position * DENSITY, source.size * DENSITY))
		if i == _hovered or i == _selected:
			_mark(layer, Mark.HOT, at)
		if state == "owned":
			# Le liseré de survol ou de sélection traversait « À toi ».
			_mark(layer, Mark.MINE_FLAG, at)


func _mark(layer: Layer, mark: Mark, at: Vector2, tint: Color = Color.WHITE) -> void:
	var column := mark % 4
	var line := (mark - column) >> 2
	layer.draw_texture_rect_region(MARKERS, Rect2(at + CELL.position * _unit, CELL.size * _unit),
		Rect2(Vector2(column, line) * CELL.size * DENSITY, CELL.size * DENSITY), tint)


## Le premier bâtiment de la parcelle, ou la terre nue. L'image paraît dès qu'elle est chargée.
func _building(layer: Layer, i: int, at: Vector2, width: float) -> void:
	var path := str(_lands.get(int(_index.parcels[i].id), {}).get("art", ""))
	if path.is_empty():
		_mark(layer, Mark.LAND, at)
		return
	var picture: Texture2D = _art.get(path)
	if picture == null:
		_wanted[path] = true
		return
	var box := Vector2(width, width * picture.get_height() / picture.get_width()) * _unit
	layer.draw_texture_rect(picture, Rect2(at + Vector2(-box.x * 0.5, 26.0 * _unit - box.y), box), false)


func _load_art() -> void:
	if _wanted.is_empty():
		return
	var deadline := Time.get_ticks_usec() + ART_BUDGET_USEC
	for path: String in _wanted.keys():
		_wanted.erase(path)
		var picture: Texture2D = load(path) if ResourceLoader.exists(path) else null
		if picture != null:
			_art[path] = picture
		if Time.get_ticks_usec() >= deadline:
			break
	_plots.queue_redraw()


func _forget_art() -> void:
	_wanted.clear()
	if _art.size() <= ART_LIMIT:
		return
	var used := {}
	for entry: Array in _shown:
		var path := str(_lands.get(int(_index.parcels[entry[0]].id), {}).get("art", ""))
		if _art.has(path):
			used[path] = _art[path]
	_art = used


func _paint_names(layer: Layer) -> void:
	if _frame == null:
		return
	var font := UiTheme.bold_font()
	var px := roundi(27 * _unit)
	for region: Dictionary in _index.regions:
		var at := _world_to_screen(Vector2(region.cx, region.cy)) - Vector2(0, 48) * _unit
		if at.x < -200 * _unit or at.x > size.x + 200 * _unit or at.y < _name_top or at.y > _name_bottom:
			continue
		var title := str(region.name).to_upper()
		var wide := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var start := _whole(at + Vector2(-wide * 0.5, 0.25 * px))
		layer.draw_string_outline(font, start, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, roundi(NAME_OUTLINE * _unit), Color(10 / 255.0, 18 / 255.0, 38 / 255.0, 0.75))
		layer.draw_string(font, start, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(1.0, 244 / 255.0, 214 / 255.0, 0.92))


# --- Mini-carte et légende -----------------------------------------------------------------------

func _paint_mini() -> void:
	if _frame == null:
		return
	var box := _mini_view.size
	var ratio := box / MapContinents.MINI_SIZE
	var corners := Rect2(Vector2.ZERO, box)
	# Le plan couvre 360° sur 180° : la zone vue se déduit du centre et de l'échelle.
	var seen := MapContinents.MINI_SIZE / _frame.mini
	var from := Vector2((_frame.middle.x - seen.x * 0.5 + 180.0) / 360.0, (_frame.middle.y - seen.y * 0.5 + 90.0) / 180.0)
	var span := Vector2(seen.x / 360.0, seen.y / 180.0)
	var shape := _rounded(corners, 9.0 * _unit)
	var uvs := PackedVector2Array()
	for point in shape:
		uvs.append(from + point / box * span)
	_mini_view.draw_polygon(shape, PackedColorArray([Color.WHITE]), uvs, PLAN)
	for i in _frame.members:
		if _state(i) == "owned":
			var at := (MapContinents.MINI_SIZE * 0.5 + _between(_frame.middle, _points[i]) * _frame.mini) * ratio
			_mini_view.draw_circle(at, 6.0 * ratio.x, DARK, true, -1.0, true)
			_mini_view.draw_circle(at, 4.0 * ratio.x, GOLD, true, -1.0, true)
	var window := Vector2(size.x, _name_bottom + 30.0 * _unit - 82.0 * size.y / 1080.0) / _scale() * _frame.mini
	var middle := MapContinents.MINI_SIZE * 0.5 + _between(_frame.middle, _view) * _frame.mini
	_mini_view.draw_rect(Rect2((middle - window * 0.5) * ratio, window * ratio), Color.WHITE, false, 2.0 * ratio.x)


func _rounded(box: Rect2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var inner := box.grow(-radius)
	var corners := [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)]
	for k in 4:
		for step in 7:
			points.append(corners[k] + Vector2.from_angle(PI + (k + step / 6.0) * PI / 2.0) * radius)
	return points


func _mini_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _frame != null:
		var at: Vector2 = event.position / _mini.size * MapContinents.MINI_SIZE - MapContinents.MINI_SIZE * 0.5
		_view = _frame.clamp_view(_frame.middle + at / _frame.mini, _limits)
		_velocity = Vector2.ZERO
		_mini.accept_event()


static func mini_rect(view: Vector2, bottom: float) -> Rect2:
	var extent := MapContinents.MINI_SIZE
	if UiTheme.compact_mode():
		extent *= UiTheme.sp(124) / extent.x
		var room := bottom - UiTheme.safe_rect(view).get_center().y - UiTheme.sp(ChatDock.TARGET.y * 0.5 + 4)
		extent *= clampf(room / extent.y, UiTheme.tap() / extent.y, 1.0)
	var band := UiTheme.row_area(view, UiTheme.safe_rect(view), bottom - extent.y, bottom)
	return Rect2(Vector2(band.position.x, bottom - extent.y), extent)


## La légende évite les commandes de droite. La mini-carte suit sa propre bande sûre.
func fit_between(top: float, bottom: float, right: float) -> void:
	var unit := UiTheme.fs(15, 9) / 15.0
	if unit != _unit or _legend.get_child_count() == 0:
		_unit = unit
		_stale = true
		_dress()
		_name_top = INF
	if _name_top != top + 8.0 * _unit or _name_bottom != bottom - 30.0 * _unit:
		_name_top = top + 8.0 * _unit
		_name_bottom = bottom - 30.0 * _unit
		if _frame != null:
			_set_limits()
	var mini := mini_rect(size, bottom)
	_mini.position = mini.position
	_mini.size = mini.size
	_legend.position = Vector2(right - 22.0 - _legend.size.x, bottom - 14.0 - _legend.size.y).round()
	if _mini.get_rect().intersects(_legend.get_rect()):
		_legend.position.y = floorf(_mini.position.y - _legend.size.y - 6.0 * _unit)


func _dress() -> void:
	var compact := UiTheme.compact_mode()
	_mini.add_theme_stylebox_override("panel", UiTheme.map_panel())
	for child in _legend.get_children():
		child.free()
	_legend.add_theme_stylebox_override("panel", UiTheme.map_panel(_unit))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", roundi(18 * _unit * (0.6 if compact else 1.0)))
	_legend.add_child(row)
	for item: Array in LEGEND:
		var pair := HBoxContainer.new()
		pair.mouse_filter = MOUSE_FILTER_IGNORE
		pair.add_theme_constant_override("separation", roundi(7 * _unit))
		var dot := Panel.new()
		dot.mouse_filter = MOUSE_FILTER_IGNORE
		dot.custom_minimum_size = Vector2.ONE * 14.0 * _unit
		dot.size_flags_vertical = SIZE_SHRINK_CENTER
		var disc := StyleBoxFlat.new()
		disc.bg_color = Color(item[0])
		disc.set_corner_radius_all(ceili(7 * _unit))
		dot.add_theme_stylebox_override("panel", disc)
		pair.add_child(dot)
		pair.add_child(UiTheme.label(item[1], roundi(16 * _unit), Color("#e9f1ff"), 0))
		row.add_child(pair)
	_legend.custom_minimum_size = Vector2(490, 58) if not compact else Vector2(0, 34) * _unit
	_legend.size = Vector2(row.get_combined_minimum_size().x + 24.0 * _unit, 0) if compact else Vector2.ZERO


# --- Gestes --------------------------------------------------------------------------------------

func _hover(i: int, at: Vector2 = Vector2.ZERO) -> void:
	if i != _hovered:
		_hovered = i
		_refresh_hot()
		mouse_default_cursor_shape = CURSOR_DRAG if i < 0 else CURSOR_POINTING_HAND
		if i >= 0:
			_tip_name.text = str(_index.parcels[i].name)
			_tip_text.text = describe.call(_index.parcels[i]) if describe.is_valid() else ""
			_tip.reset_size()
	_tip.visible = i >= 0
	if i >= 0:
		_tip.position = Vector2(minf(at.x + 20.0, size.x - _tip.size.x - 10.0), at.y + 22.0).round()


func _gui_input(event: InputEvent) -> void:
	if _frame == null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = true
		else:
			_touches.erase(event.index)
		if _touches.size() > 1:   # à deux doigts, rien : l'échelle est fixe
			_pressed = false
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed = true
			_dragging = false
			_press = event.position
			_velocity = Vector2.ZERO
		else:
			_release_at(event.position)
	elif event is InputEventMouseMotion:
		_move_to(event)


func _move_to(event: InputEventMouseMotion) -> void:
	if _pressed:
		if not _dragging and event.position.distance_to(_press) > maxf(DRAG_THRESHOLD, UiTheme.sp(6)):
			_dragging = true
			_tip.hide()
			mouse_default_cursor_shape = CURSOR_DRAG
		if _dragging:
			_entry = 1.0
			_velocity = event.relative
			_pan(_velocity)
	elif event.device != InputEvent.DEVICE_ID_EMULATION:
		_hover(_parcel_at_screen(event.position), event.position)


func _release_at(at: Vector2) -> void:
	var tapped := _pressed and not _dragging
	_pressed = false
	_dragging = false
	if not tapped:
		return
	var i := _parcel_at_screen(at)
	_tip.hide()
	if i >= 0:
		_select(i)
	else:
		empty_tapped.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or _frame == null or not is_visible_in_tree() or keys_allowed.is_valid() and not keys_allowed.call():
		return
	var step := Vector2.ZERO
	match (event as InputEventKey).keycode:
		KEY_LEFT: step.x = 1
		KEY_RIGHT: step.x = -1
		KEY_UP: step.y = 1
		KEY_DOWN: step.y = -1
	if step != Vector2.ZERO:
		_pan(step * KEY_STEP * _unit)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_stale = true
		if _frame != null:
			_set_limits()
	elif what == NOTIFICATION_MOUSE_EXIT_SELF and not _pressed:
		_hover(-1)
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_pressed = false
		_touches.clear()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touches.clear()
