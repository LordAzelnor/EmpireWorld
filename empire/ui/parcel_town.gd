extends Control
## Habillage du bourg (maquette EW-068) : étiquettes au-dessus des emplacements, titre de la parcelle,
## flèches entre mes parcelles et retour au continent. Affichage pur : ParcelView donne les textes.

signal picked(spot: String)
signal title_pressed()
signal stepped(direction: int)
signal left()

const PLAIN := Color("#dcc18c")
const EDGES := {"built": PLAIN, "work": PLAIN, "free": Color("#8edb4b"), "lock": Color("#56657a")}
const CHIP_TOP := 94.0          # unités de la maquette
const GOLD_LIP := Color("#a8905f")

var _labels := Control.new()     # les étiquettes passent sous le bandeau du haut
var _banners := {}              # emplacement -> Banner
var _back := Button.new()
var _previous := Button.new()
var _next := Button.new()
var _title := Button.new()
var _name := Label.new()
var _place := Label.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_labels.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_labels)
	for chip: Button in [_back, _previous, _next, _title]:
		add_child(chip)
	_back.name = "BackToContinent"
	_previous.name = "PreviousParcel"
	_next.name = "NextParcel"
	_title.name = "ParcelTitle"
	_previous.text = "‹"
	_next.text = "›"
	_previous.accessibility_name = "Parcelle précédente"
	_next.accessibility_name = "Parcelle suivante"
	_title.tooltip_text = "Détails du terrain"
	_back.pressed.connect(left.emit)
	_previous.pressed.connect(stepped.emit.bind(-1))
	_next.pressed.connect(stepped.emit.bind(1))
	_title.pressed.connect(title_pressed.emit)
	for label: Label in [_name, _place]:
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_font_override("font", ScreenModal.POPPINS_MEDIUM)
		_title.add_child(label)
	_name.add_theme_color_override("font_color", PlotSheet.TEXT)
	_place.add_theme_color_override("font_color", PlotSheet.NOTE)


## `spots` : [{id, title, sub, state: built, free, lock ou work, ratio, idle, target}], de l'arrière vers l'avant.
func show_spots(spots: Array) -> void:
	var kept := {}
	for spot: Dictionary in spots:
		var banner: Banner = _banners.get(spot.id)
		if banner == null:
			banner = Banner.new()
			banner.name = "Spot_" + str(spot.id).replace(":", "_")
			banner.pressed.connect(picked.emit.bind(spot.id))
			_labels.add_child(banner)
			_banners[spot.id] = banner
		banner.fill(spot)
		kept[spot.id] = true
	for id: String in _banners.keys():
		if not kept.has(id):
			_banners[id].queue_free()
			_banners.erase(id)


func show_title(title: String, place: String, continent: String, neighbours: bool) -> void:
	_name.text = title
	_place.text = place
	_title.accessibility_name = "%s · %s · Détails du terrain" % [title, place]
	_back.text = "‹ " + continent
	_back.accessibility_name = "Retour au continent · " + continent
	_previous.visible = neighbours
	_next.visible = neighbours


func banner(id: String) -> Button:
	return _banners.get(id)


## Bandeau du haut et étiquettes, d'après la place du terrain (`scene`). `safe` : zone hors encoches et barres.
func arrange(scene: ParcelScene, safe: Rect2) -> void:
	var compact := UiTheme.compact_mode()
	var unit: float = UiTheme.sp(1) if compact else 1.0
	var middle: float = safe.get_center().x if compact else size.x * 0.5
	var tall: float = 44.0 * unit if compact else 60.0
	var top: float = safe.position.y + 4.0 * unit if compact else CHIP_TOP
	var font_px: int = UiTheme.sp(12) if compact else 20
	for chip: Button in [_back, _previous, _next]:
		PlotSheet.dress(chip, PLAIN, GOLD_LIP, PlotSheet.INK, font_px, Color.TRANSPARENT, roundi((5 if compact else 6) * unit), roundi((3 if compact else 4) * unit), 0)
	var back_width: float = UiTheme.bold_font().get_string_size(_back.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x + (16.0 * unit if compact else 32.0)
	_lay(_back, Rect2(safe.position.x + 6.0 * unit, top, maxf(back_width, 44.0 * unit), tall) if compact else Rect2(18, 100, maxf(190.0, back_width), 56))
	var arrow: float = 44.0 * unit if compact else 62.0
	var gap: float = 4.0 * unit if compact else 10.0
	var wide := 656.0
	if compact:
		var room := 2.0 * minf(middle - _back.get_rect().end.x, safe.end.x - middle) - 2.0 * (arrow + 2.0 * gap)
		wide = clampf(room, 120.0 * unit, 300.0 * unit)
	_lay(_title, Rect2(middle - wide * 0.5, top, wide, tall))
	_lay(_previous, Rect2(middle - wide * 0.5 - gap - arrow, top, arrow, tall))
	_lay(_next, Rect2(middle + wide * 0.5 + gap, top, arrow, tall))
	var face := UiTheme.map_panel(unit)
	var lit := UiTheme.map_panel(unit)
	lit.bg_color = Color("#2f4058")
	for state: String in ["normal", "pressed", "hover", "focus"]:
		_title.add_theme_stylebox_override(state, lit if state == "hover" else face)
	_name.add_theme_font_size_override("font_size", UiTheme.sp(13) if compact else 20)
	_place.add_theme_font_size_override("font_size", UiTheme.sp(10) if compact else 14)
	var inner := Vector2(wide - 16.0 * unit, 0)
	_lay(_name, Rect2(8.0 * unit, tall * 0.13, inner.x, tall * 0.4))
	_lay(_place, Rect2(8.0 * unit, tall * 0.53, inner.x, tall * 0.29))
	for id: String in _banners:
		var data := scene.spot_data(id)
		var banner_node: Banner = _banners[id]
		banner_node.visible = not data.is_empty()
		if data.is_empty():
			continue
		# Bas de l'étiquette : sur le toit du bâtiment, sinon sur le bord de l'emplacement vide.
		var foot: Vector2 = data.center - Vector2(0, scene.pad_radius(data).y - 22.0)
		if data.tex != null:
			foot = Vector2(data.center.x, maxf(60.0, data.rect.position.y + 14.0))
		banner_node.fit(scene.on_screen(foot), scene._scale_factor())
		if compact:
			banner_node.position.y = maxf(banner_node.position.y, top + tall + 3.0 * unit)
	if compact and safe.size.x > safe.size.y and _banners.has("activity:0"):
		_separate_banners(safe, unit)


## Sur un terrain très court, les six cibles de 44 points dépassent parfois
## l’espacement des toits. Garder les deux repères centraux d’activité,
## puis écarter seulement les étiquettes qui se touchent, vers leur bord.
func _separate_banners(safe: Rect2, unit: float) -> void:
	var placed: Array[Rect2] = []
	var left := safe.position.x + UiTheme.sp(76)
	for id: String in ["activity:0","activity:2","hq:0","hq:2","activity:1","hq:1"]:
		var tag := banner(id)
		if tag == null or not tag.visible:
			continue
		var bounds := tag.get_rect()
		var outward := bounds.get_center().x >= safe.get_center().x
		for other: Rect2 in placed:
			if not other.intersects(bounds):
				continue
			var x := other.end.x + unit*2 if outward else other.position.x - bounds.size.x - unit*2
			bounds.position.x = clampf(x, left, safe.end.x - bounds.size.x)
		tag.position = bounds.position.round()
		placed.append(tag.get_rect())


func _lay(control: Control, rect: Rect2) -> void:
	control.position = rect.position.round()
	control.size = rect.size.round()


## Étiquette d'un emplacement : nom, précision et, pendant des travaux, leur avancement.
class Banner extends Button:
	var _spot := {}
	var _box := Rect2()              # partie dessinée ; sur téléphone la cible descend sur le bâtiment
	var _k := 1.0
	var _bar := UiTheme.work_bar()

	func _init() -> void:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		add_child(_bar)

	func fill(spot: Dictionary) -> void:
		if spot == _spot:
			return
		_spot = spot
		accessibility_name = "%s · %s" % [spot.title, spot.sub]
		tooltip_text = ""
		_bar.visible = float(spot.ratio) >= 0.0
		_bar.value = float(spot.ratio)
		_bar.accessibility_name = "Travaux · %s · %d %%" % [spot.title, roundi(100 * float(spot.ratio))]
		disabled = not bool(spot.get("active", true))
		mouse_filter = Control.MOUSE_FILTER_IGNORE if disabled else Control.MOUSE_FILTER_STOP
		if str(spot.get("target", "")) != "":
			set_meta("tut", spot.target)
		elif has_meta("tut"):
			remove_meta("tut")
		UiTheme.idle_dot(self, str(spot.get("idle", "")))
		queue_redraw()

	func _texts() -> Array:
		var compact := UiTheme.compact_mode()
		var small := str(_spot.state) == "lock"
		var title_px: int = UiTheme.sp(10 if small else 11) if compact else roundi((15 if small else 18) * _k)
		var sub_px: int = UiTheme.sp(9) if compact else roundi(13 * _k)
		return [[str(_spot.short if compact else _spot.title), UiTheme.bold_font(), title_px],
			[str(_spot.short_sub if compact else _spot.sub), ScreenModal.POPPINS_MEDIUM, sub_px]]

	## `foot` : milieu du bas de l'étiquette. `board` : échelle du terrain.
	func fit(foot: Vector2, board: float) -> void:
		var compact := UiTheme.compact_mode()
		_k = UiTheme.sp(1) if compact else board
		var wide := 0.0
		var tall: float = (8.0 if compact else 15.0) * _k
		for part: Array in _texts():
			wide = maxf(wide, part[1].get_string_size(part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, part[2]).x)
			tall += part[2] * 1.5 if not compact else part[2] * 1.3
		wide += (14.0 if compact else 32.0) * _k
		if compact and str(_spot.get("idle", "")) != "":
			wide += 14.0 * _k   # la pastille ne recouvre pas le nom
		if _bar.visible:
			tall += (8.0 if compact else 11.0) * _k
		_box = Rect2(Vector2.ZERO, Vector2(wide, tall).round())
		position = (foot - Vector2(wide * 0.5, tall)).round()
		size = Vector2(_box.size.x, maxf(_box.size.y, UiTheme.tap() if compact else 0.0))
		var bar_tall: float = (5.0 if compact else 7.0) * _k
		_bar.position = Vector2(8.0 * _k, _box.size.y - bar_tall - 5.0 * _k)
		_bar.size = Vector2(_box.size.x - 16.0 * _k, bar_tall)
		queue_redraw()

	func _draw() -> void:
		if _spot.is_empty() or not _box.has_area():
			return
		var compact := UiTheme.compact_mode()
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#2f4058") if is_hovered() else Color(0.118, 0.161, 0.216, 0.94)
		face.border_color = EDGES[_spot.state]
		face.set_border_width_all(maxi(1, roundi((1.5 if compact else 2.0) * _k)))
		face.set_corner_radius_all(roundi((6.0 if compact else 8.0) * _k))
		face.shadow_color = Color(0, 0, 0, 0.16)
		face.shadow_size = roundi(9.0 * _k)
		face.shadow_offset = Vector2(0, 4.0 * _k)
		draw_style_box(face, _box)
		if has_focus():
			var ring := StyleBoxFlat.new()
			ring.draw_center = false
			ring.border_color = Color("#ffd687")
			ring.set_border_width_all(roundi(3.0 * _k))
			ring.set_corner_radius_all(roundi(10.0 * _k))
			ring.set_expand_margin_all(4.0 * _k)
			draw_style_box(ring, _box)
		var y: float = (4.0 if compact else 7.0) * _k
		var colors := [Color("#aab6c8") if _spot.state == "lock" else PlotSheet.TEXT, PlotSheet.NOTE]
		var texts := _texts()
		for i in texts.size():
			var font: Font = texts[i][1]
			var px: int = texts[i][2]
			var line: float = px * (1.5 if not compact else 1.3)
			var wide := font.get_string_size(texts[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			var base := y + (line - (font.get_ascent(px) + font.get_descent(px))) * 0.5 + font.get_ascent(px)
			draw_string(font, Vector2((_box.size.x - wide) * 0.5, base), texts[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, colors[i])
			y += line
