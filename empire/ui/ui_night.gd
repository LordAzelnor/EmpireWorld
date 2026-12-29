class_name UiNight
extends RefCounted
## Style « nuit et or » (maquette EW-069) : les deux barres et les fenêtres. Le style du monde et du bourg reste dans UiTheme.
## Les tailles données ici sont celles de la maquette ; `unit` ou l'unité d'une barre les convertit en unités du canevas.

const POPPINS := preload("res://empire/fonts/Poppins-Regular.ttf")
const MEDIUM := preload("res://empire/fonts/Poppins-Medium.ttf")
const SEMI := preload("res://empire/fonts/Poppins-SemiBold.ttf")
const PLAYFAIR := preload("res://empire/fonts/PlayfairDisplay.ttf")

const GOLD := Color("#e2c48d")
const GOLD_LIGHT := Color("#f6e0b4")
const FRAME := Color("#d3b277")
const INK := Color("#1b1c1e")
const TEXT := Color("#f4f6f8")
const SOFT := Color("#aebccb")
const PALE := Color("#8495a8")
const MAKE := Color("#74d6b0")      # production
const SELL := Color("#f4ac6a")      # vente
const ALERT := Color("#ff8a7f")
const DANGER := Color("#c9463d")
const BADGE := Color("#e5534b")
const RULE := Color(0.886, 0.769, 0.553, 0.24)   # filet or des barres et des en-têtes
const TONE := Color(1, 1, 1, 0.065)
const TONE_UP := Color(1, 1, 1, 0.115)
const FIELD := Color(0.024, 0.051, 0.078, 0.42)
const ASIDE := Color(0.027, 0.055, 0.086, 0.36)   # fiche de droite des grandes fenêtres
const PICKED := Color(0.886, 0.769, 0.553, 0.17)

const BAR_TOP := [Color("#1b2c3f"), Color("#15222f")]
const BAR_BOTTOM := [Color("#1b2c3f"), Color("#111d29")]
const WINDOW := [[0.0, Color("#1d2f42")], [0.45, Color("#142231")], [1.0, Color("#111d2a")]]
const POPUP := [[0.0, Color("#203448")], [0.6, Color("#152433")], [1.0, Color("#122030")]]
const GOLD_FILL := [[0.0, Color("#f8e4bb")], [0.55, Color("#dfbd80")], [1.0, Color("#cda766")]]

static var _fonts: Dictionary = {}


## Mise en page du téléphone : la même limite que les deux barres.
static func phone() -> bool:
	return UiTheme.narrow_layout()


## Unités du canevas par pixel logique de l'écran.
static func pixel() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_visible_rect().size.x / maxf(UiTheme.window_size().x, 1.0)


## Unités du canevas par pixel de la maquette, pour les fenêtres : elle est dessinée pour 800 de haut sur PC,
## en pixels logiques sur téléphone.
static func unit() -> float:
	if phone():
		return pixel()
	var window := UiTheme.window_size()
	var fit := clampf(minf(window.y / 800.0, window.x / 1280.0), 0.92, 2.7)
	return pixel() * fit * (UiTheme.desktop_preference if UiTheme.desktop_preference > 0.0 else 1.0)


## Vrai quand « Réduire les animations » est choisi dans le jeu ou dans le navigateur.
static func still() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if bool(tree.root.get_node("GameSettings").get_value("reduced_motion")):
		return true
	return OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))


## Police avec les signes de secours du jeu (flèches, ✓, …).
static func font(base: Font = MEDIUM) -> Font:
	if not _fonts.has(base):
		UiTheme.install_symbol_font()
		var chained := FontVariation.new()
		chained.base_font = base
		chained.fallbacks = [ThemeDB.fallback_font]
		if base == PLAYFAIR:
			chained.variation_opentype = {"wght": 500}
		_fonts[base] = chained
	return _fonts[base]


static func label(text: String, px: float, color: Color = TEXT, face: Font = POPPINS) -> Label:
	var made := Label.new()
	made.text = text
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dress_label(made, px, color, face)
	return made


static func dress_label(target: Label, px: float, color: Color, face: Font) -> void:
	target.add_theme_font_override("font", font(face))
	target.add_theme_font_size_override("font_size", roundi(px))
	target.add_theme_color_override("font_color", color)


static func icon(id: String, side: float, tint: Color) -> TextureRect:
	var made := TextureRect.new()
	made.texture = load("res://empire/atlas/pictogrammes/%s.svg" % id)
	made.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	made.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	made.custom_minimum_size = Vector2.ONE * side
	made.modulate = tint
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return made


## Grand nombre abrégé : « 1,23 Md », « 45,6 M » ; exact sous le million.
static func short_number(value: int) -> String:
	for unit: Array in [[1000000000, "Md"], [1000000, "M"]]:
		if absi(value) >= unit[0]:
			var part := float(value) / float(unit[0])
			var digits := 2 if absf(part) < 10.0 else 1 if absf(part) < 100.0 else 0
			var scale := pow(10.0, digits)
			return (("%." + str(digits) + "f") % (floorf(part * scale) / scale)).replace(".", ",") + Money.NBSP + str(unit[1])
	return Money.grouped(value)


# --- Fonds ------------------------------------------------------------------------------------------

static func box(fill: Color, radius: float, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = fill
	face.set_corner_radius_all(roundi(radius))
	face.content_margin_left = pad_x
	face.content_margin_right = pad_x
	face.content_margin_top = pad_y
	face.content_margin_bottom = pad_y
	return face


## Contour de la sélection au clavier.
static func focus(k: float, radius: float) -> StyleBoxFlat:
	var face := box(Color.TRANSPARENT, radius + 2.0 * k)
	face.draw_center = false
	face.border_color = GOLD_LIGHT
	face.set_border_width_all(maxi(1, roundi(2.0 * k)))
	face.set_expand_margin_all(2.0 * k)
	return face


## Dégradé vertical dans un contour, une bande par arrêt : dans chaque bande la couleur ne dépend que de la hauteur.
static func gradient(item: RID, outline: PackedVector2Array, top: float, height: float, stops: Array) -> void:
	for i in stops.size() - 1:
		var y0 := top + height * float(stops[i][0])
		var y1 := top + height * float(stops[i + 1][0])
		var band := PackedVector2Array([Vector2(-1e5, y0), Vector2(1e5, y0), Vector2(1e5, y1), Vector2(-1e5, y1)])
		for part: PackedVector2Array in Geometry2D.intersect_polygons(outline, band):
			var colors := PackedColorArray()
			for point in part:
				colors.append((stops[i][1] as Color).lerp(stops[i + 1][1], clampf((point.y - y0) / maxf(y1 - y0, 0.01), 0.0, 1.0)))
			RenderingServer.canvas_item_add_polygon(item, part, colors)


## Contour à coins creusés d'un quart de cercle, à `inset` du bord ; `start` : départ du creux depuis le coin.
static func notched(rect: Rect2, inset: float, start: float, radius: float) -> PackedVector2Array:
	var r := rect.grow(-inset)
	var gap := start - inset
	var points := PackedVector2Array()
	# Un creux par coin, dans le sens des aiguilles d'une montre ; son centre est au-dehors du cadre.
	for corner: Array in [[Vector2(r.end.x, r.position.y), Vector2(-1, 0), Vector2(0, 1)], [r.end, Vector2(0, -1), Vector2(-1, 0)],
			[Vector2(r.position.x, r.end.y), Vector2(1, 0), Vector2(0, -1)], [r.position, Vector2(0, 1), Vector2(1, 0)]]:
		var from: Vector2 = corner[0] + corner[1] * gap
		var to: Vector2 = corner[0] + corner[2] * gap
		var middle := (from + to) * 0.5
		var out: Vector2 = -(corner[1] + corner[2]).normalized()
		var centre := middle + out * sqrt(maxf(radius * radius - from.distance_squared_to(to) * 0.25, 0.0))
		var a0 := (from - centre).angle()
		var turn := wrapf((to - centre).angle() - a0, -PI, PI)
		for step in 9:
			points.append(centre + Vector2.from_angle(a0 + turn * step / 8.0) * radius)
	return points


## Fenêtre de la maquette : dégradé, coins creusés, deux filets dorés. `corner` : 16 sur PC, 12 sur téléphone et petites fenêtres.
class Frame extends StyleBox:
	var k := 1.0
	var corner := 16.0
	var stops: Array = WINDOW
	var shade := 0.5
	var aside := 0.0     # largeur de la fiche de droite, plus sombre ; 0 : aucune
	var head := 0.0      # hauteur de l'en-tête, au-dessus de cette fiche

	func _draw(item: RID, rect: Rect2) -> void:
		var s := k * corner / 16.0
		var shadow := StyleBoxFlat.new()
		shadow.bg_color = Color(0, 0, 0, 0)
		shadow.draw_center = false
		shadow.set_corner_radius_all(roundi(corner * k))
		shadow.shadow_color = Color(0, 0, 0, shade * 0.5)
		shadow.shadow_size = roundi(22.0 * k)
		shadow.shadow_offset = Vector2(0, 10.0 * k)
		shadow.draw(item, rect.grow(-corner * k * 0.5))
		var line := 1.5 * s
		var outer := UiNight.notched(rect, line * 0.5, 17.0 * s, 16.25 * s)
		UiNight.gradient(item, outer, rect.position.y, rect.size.y, stops)
		if aside > 0.0:
			var from := Vector2(rect.end.x - aside, rect.position.y + head)
			for part: PackedVector2Array in Geometry2D.intersect_polygons(outer, PackedVector2Array([from, Vector2(rect.end.x, from.y), rect.end, Vector2(from.x, rect.end.y)])):
				RenderingServer.canvas_item_add_polygon(item, part, PackedColorArray([ASIDE]))
			RenderingServer.canvas_item_add_line(item, from, Vector2(from.x, rect.end.y - line), Color(1, 1, 1, 0.055), k)
		var inner := UiNight.notched(rect, 5.5 * s, 22.0 * s, 17.0 * s)
		for path: Array in [[outer, FRAME, line], [inner, Color(FRAME, 0.32), maxf(1.0, s)]]:
			var closed: PackedVector2Array = path[0].duplicate()
			closed.append(closed[0])
			RenderingServer.canvas_item_add_polyline(item, closed, PackedColorArray([path[1]]), path[2], true)


static func frame(k: float, small: bool, pad_x: float = 0.0, pad_top: float = 0.0, pad_bottom: float = -1.0) -> Frame:
	var face := Frame.new()
	face.k = k
	face.corner = 12.0 if small or phone() else 16.0
	face.stops = POPUP if small else WINDOW
	face.content_margin_left = pad_x
	face.content_margin_right = pad_x
	face.content_margin_top = pad_top
	face.content_margin_bottom = pad_top if pad_bottom < 0.0 else pad_bottom
	return face


## Bouton doré : dégradé, reflet en haut, ombre en bas.
class GoldFace extends StyleBox:
	@export_storage var k := 1.0      # enregistrés : une copie du fond garde son arrondi et son survol
	@export_storage var lift := 0.0

	func _draw(item: RID, rect: Rect2) -> void:
		var under := UiNight.box(GOLD_FILL[1][1].lightened(lift), 10.0 * k)
		under.shadow_color = Color(0, 0, 0, 0.16)
		under.shadow_size = roundi(9.0 * k)
		under.shadow_offset = Vector2(0, 4.0 * k)
		under.draw(item, rect)
		var stops := GOLD_FILL.map(func(stop: Array) -> Array: return [stop[0], (stop[1] as Color).lightened(lift)])
		UiNight.gradient(item, UiNight.rounded(rect.grow(-0.5), 10.0 * k), rect.position.y, rect.size.y, stops)
		var edge := 10.0 * k
		RenderingServer.canvas_item_add_line(item, rect.position + Vector2(edge, k), Vector2(rect.end.x - edge, rect.position.y + k), Color(1, 1, 1, 0.65), k)
		RenderingServer.canvas_item_add_line(item, Vector2(rect.position.x + edge, rect.end.y - k), rect.end - Vector2(edge, k), Color(0.43, 0.29, 0.08, 0.35), k)


static func rounded(rect: Rect2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var centres := [rect.position + Vector2(radius, radius), Vector2(rect.end.x - radius, rect.position.y + radius), rect.end - Vector2(radius, radius), Vector2(rect.position.x + radius, rect.end.y - radius)]
	for i in 4:
		for step in 7:
			var point: Vector2 = centres[i] + Vector2.from_angle(PI + (i + step / 6.0) * PI * 0.5) * radius
			if points.is_empty() or point.distance_squared_to(points[-1]) > 0.0025 and point.distance_squared_to(points[0]) > 0.0025:
				points.append(point)   # deux coins qui se touchent partagent leur point : en double, la forme ne se dessine pas
	return points


# --- Boutons ----------------------------------------------------------------------------------------

## `role` : "gold" (l'action de l'écran, une seule), "neutral", "danger", "sure" (danger à confirmer), "bare" (sans fond).
static func dress(button: Button, role: String, k: float, px: float = 0.0) -> Button:
	var small := phone()
	var pad := (16.0 if small else 22.0) * k
	button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, (44.0 if small else 48.0) * k)
	button.set_meta("night_role", role)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", font(SEMI))
	button.add_theme_font_size_override("font_size", roundi((px if px > 0.0 else (15.0 if small else 16.0)) * k))
	button.add_theme_constant_override("outline_size", 0)
	var tone: Color = {"danger": Color(ALERT, 0.1), "sure": DANGER, "bare": Color.TRANSPARENT}.get(role, TONE_UP)
	var over: Color = {"danger": Color(ALERT, 0.18), "sure": DANGER.lightened(0.08), "bare": TONE}.get(role, Color(1, 1, 1, 0.17))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face: StyleBox
		if state == "disabled":
			face = box(Color(1, 1, 1, 0.055), 10.0 * k)
		elif role == "gold":
			face = GoldFace.new()
			face.k = k
			face.lift = 0.12 if state == "hover" else 0.0
		else:
			face = box(tone if state == "normal" else over, 10.0 * k)
		face.content_margin_left = pad
		face.content_margin_right = pad
		face.content_margin_top = 0.0
		face.content_margin_bottom = 0.0
		button.add_theme_stylebox_override(state, face)
	button.add_theme_stylebox_override("focus", focus(k, 10.0 * k))
	var ink: Color = {"gold": INK, "danger": ALERT, "sure": Color.WHITE, "bare": GOLD}.get(role, TEXT)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", PALE)
	return button


static func button(text: String, role: String, k: float, action: Callable) -> Button:
	var made := Button.new()
	made.text = text
	dress(made, role, k)
	made.pressed.connect(action)
	return made


## Bouton rond : cloche, réglages, croix. L'icône est son seul enfant.
static func round_button(id: String, caption: String, side: float, icon_side: float, filled: bool = false) -> Button:
	var made := Button.new()
	made.accessibility_name = caption
	made.tooltip_text = caption
	made.custom_minimum_size = Vector2.ONE * side
	made.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var picture := icon(id, icon_side, TEXT if filled else SOFT)
	picture.name = "Icon"
	made.add_child(picture)
	round_face(made, side, icon_side, filled)
	return made


static func round_face(target: Button, side: float, icon_side: float, filled: bool = false) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		target.add_theme_stylebox_override(state, box((TONE if filled else Color.TRANSPARENT) if state in ["normal", "disabled"] else TONE_UP, side * 0.5))
	target.add_theme_stylebox_override("focus", focus(side / 44.0, side * 0.5))
	var picture := target.get_node("Icon") as TextureRect
	picture.custom_minimum_size = Vector2.ONE * icon_side
	picture.set_anchors_preset(Control.PRESET_CENTER)
	picture.offset_left = -icon_side * 0.5
	picture.offset_top = -icon_side * 0.5
	picture.offset_right = icon_side * 0.5
	picture.offset_bottom = icon_side * 0.5


static func close_button(k: float, small: bool, action: Callable) -> Button:
	var side := (40.0 if small else 44.0) * k
	if phone():
		side = 44.0 * k
	var made := round_button("x", "Fermer", side, 22.0 * k, not small and not phone())
	made.name = "Close"
	made.pressed.connect(action)
	return made


# --- En-tête des grandes fenêtres ----------------------------------------------------------------------

## Titre en Playfair, onglets soulignés au centre, croix neutre à droite. `tabs` : [[id, texte], …].
## Le nœud rendu porte les enfants « Title », « Tabs », « Tools » (commandes avant la croix) et « Close ».
static func header(title: String, subtitle: String, tabs: Array, active: String, on_tab: Callable, on_close: Callable) -> Control:
	var k := unit()
	var small := phone()
	var bar := HeaderBar.new()
	bar.name = "Header"
	bar.custom_minimum_size.y = (52.0 if small else 76.0) * k
	bar.k = k
	var words := VBoxContainer.new()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := label(title, (21.0 if small else 30.0) * k, TEXT, PLAYFAIR)
	name_label.name = "Title"
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(name_label)
	if not small and not subtitle.is_empty():
		words.add_child(label(subtitle, 14.0 * k, SOFT))
	bar.add_child(words)
	var strip := HBoxContainer.new()
	strip.name = "Tabs"
	strip.add_theme_constant_override("separation", roundi(4.0 * k))
	bar.add_child(strip)
	for entry: Array in tabs:
		strip.add_child(_tab(str(entry[1]), str(entry[0]) == active, k, small, on_tab.bind(str(entry[0]))))
	var tools := HBoxContainer.new()
	tools.name = "Tools"
	tools.alignment = BoxContainer.ALIGNMENT_END
	tools.add_theme_constant_override("separation", roundi(10.0 * k))
	bar.add_child(tools)
	var close := close_button(k, false, on_close)
	close.set_meta("tut", "panel_close")
	tools.add_child(close)
	return bar


static func _tab(text: String, active: bool, k: float, small: bool, action: Callable) -> Button:
	var made := Button.new()
	made.text = text
	made.accessibility_name = text + (", onglet affiché" if active else "")
	made.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	made.custom_minimum_size.x = 44.0 * k
	made.size_flags_vertical = Control.SIZE_FILL
	made.add_theme_font_override("font", font(MEDIUM))
	made.add_theme_font_size_override("font_size", roundi((14.0 if small else 16.0) * k))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := Underline.new()
		face.k = k
		face.shown = active
		face.side = (10.0 if small else 16.0) * k
		face.content_margin_left = (12.0 if small else 20.0) * k
		face.content_margin_right = face.content_margin_left
		made.add_theme_stylebox_override(state, face)
	made.add_theme_stylebox_override("focus", focus(k, 8.0 * k))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		made.add_theme_color_override(state, GOLD_LIGHT if active else (TEXT if state == "font_hover_color" else SOFT))
	made.pressed.connect(action)
	return made


class Underline extends StyleBox:
	var k := 1.0
	var side := 16.0
	var shown := false

	func _draw(item: RID, rect: Rect2) -> void:
		if shown:
			UiNight.box(GOLD, 2.0 * k).draw(item, Rect2(rect.position.x + side, rect.end.y - 3.0 * k, rect.size.x - side * 2.0, 3.0 * k))


## Onglet de la barre du bas : lueur dorée en haut et trait sur le bord quand il est actif.
class TabFace extends StyleBox:
	var k := 1.0
	var active := false

	func _draw(item: RID, rect: Rect2) -> void:
		if not active:
			return
		var top := Vector2(rect.get_center().x, rect.position.y)
		var reach := Vector2(minf(rect.size.x * 0.54, rect.size.x * 0.5), rect.size.y * 0.72)
		var points := PackedVector2Array([top])
		var colors := PackedColorArray([Color(GOLD, 0.2)])
		for step in 25:
			points.append(top + Vector2.from_angle(PI * step / 24.0) * reach)
			colors.append(Color(GOLD, 0.0))
		var fan := PackedInt32Array()
		for step in 24:
			fan.append_array([0, step + 1, step + 2])
		RenderingServer.canvas_item_add_triangle_array(item, fan, points, colors)
		var x := [0.2, 0.332, 0.668, 0.8].map(func(part: float) -> float: return rect.position.x + rect.size.x * part)
		for i in 3:
			var from := Color(GOLD, 0.0 if i == 0 else 1.0)
			var to := Color(GOLD, 0.0 if i == 2 else 1.0)
			RenderingServer.canvas_item_add_polygon(item, PackedVector2Array([Vector2(x[i], top.y), Vector2(x[i + 1], top.y), Vector2(x[i + 1], top.y + 3.0 * k), Vector2(x[i], top.y + 3.0 * k)]), PackedColorArray([from, to, to, from]))


## Trois zones : titre à gauche, onglets au centre s'ils y tiennent (sinon juste après le titre), commandes à droite.
class HeaderBar extends Container:
	var k := 1.0

	func _notification(what: int) -> void:
		if what != NOTIFICATION_SORT_CHILDREN:
			return
		var small := UiNight.phone()
		var left := (20.0 if small else 34.0) * k
		var right := size.x - (10.0 if small else 24.0) * k
		var gap := (10.0 if small else 20.0) * k
		var words := get_child(0) as Control
		var tabs := get_child(1) as Control
		var tools := get_child(2) as Control
		var tools_w := tools.get_combined_minimum_size().x
		fit_child_in_rect(tools, Rect2(right - tools_w, 0, tools_w, size.y))
		var tabs_w := tabs.get_combined_minimum_size().x
		var title := words.find_child("Title", true, false) as Label
		var words_w := words.get_combined_minimum_size().x
		words_w = maxf(words_w, title.get_theme_font("font").get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x + 2.0)
		var x := (size.x - tabs_w) * 0.5
		x = clampf(x, left + words_w + gap, maxf(left + words_w + gap, right - tools_w - gap - tabs_w))
		if tabs_w > 0.0:
			x = minf(x, right - tools_w - gap - tabs_w)
			fit_child_in_rect(tabs, Rect2(x, 0, tabs_w, size.y))
		fit_child_in_rect(words, Rect2(left, 0, maxf(0.0, (x - gap if tabs_w > 0.0 else right - tools_w - gap) - left), size.y))
		queue_redraw()

	func _draw() -> void:
		var y := size.y - k * 0.5
		var clear := Color(RULE, 0.0)
		draw_polyline_colors(PackedVector2Array([Vector2(6 * k, y), Vector2(size.x * 0.12, y), Vector2(size.x * 0.88, y), Vector2(size.x - 6 * k, y)]), PackedColorArray([clear, RULE, RULE, clear]), k)
