class_name NightKit
extends RefCounted
## Pièces des grandes et petites fenêtres « nuit et or » (maquette EW-069) : lignes de liste, faits, choix, quantité, portraits.
## Les tailles sont celles de la maquette, `k` les convertit en unités du canevas ; `px` choisit entre PC et téléphone.

const DUCAT := preload("res://empire/atlas/monnaies/ducat.png")
const TOKEN := preload("res://empire/atlas/monnaies/jeton_empire.png")

static var _blank := {}
static var _glow: GradientTexture2D


static func px(desktop: float, small: float) -> float:
	return small if UiNight.phone() else desktop


# --- Textes ----------------------------------------------------------------------------------------------

## Texte sur plusieurs lignes.
static func paragraph(text: String, size_px: float, color: Color = UiNight.SOFT, face: Font = UiNight.POPPINS) -> Label:
	var made := UiNight.label(text, size_px, color, face)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made


## Texte sur une ligne, coupé par « … » s'il manque de place.
static func line(text: String, size_px: float, color: Color = UiNight.TEXT, face: Font = UiNight.POPPINS) -> Label:
	var made := UiNight.label(text, size_px, color, face)
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made


static func picture(image: Texture2D, side: float) -> TextureRect:
	var made := TextureRect.new()
	made.texture = image
	made.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	made.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	made.custom_minimum_size = Vector2.ONE * side
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return made


## Montant avec sa pièce ; le texte est l'enfant « Text ».
static func coin_label(text: String, size_px: float, color: Color, k: float, coin: Texture2D = DUCAT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", roundi(6.0 * k))
	row.add_child(picture(coin, size_px * 1.12))
	var words := UiNight.label(text, size_px, color, UiNight.SEMI)
	words.name = "Text"
	row.add_child(words)
	return row


## Titre d'une partie, avec un repère à droite.
static func heading(k: float, text: String, right: String = "", below := true) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = px(42.0, 40.0) * k if below else 0.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_constant_override("separation", roundi(px(14.0, 8.0) * k))
	var title := UiNight.label(text, px(16.0, 15.0) * k, UiNight.TEXT, UiNight.SEMI)
	title.name = "Title"
	bar.add_child(title)
	var note := line(right, px(15.0, 13.0) * k, UiNight.SOFT)
	note.name = "Note"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(note)
	return bar


static func gap(height: float) -> Control:
	var made := Control.new()
	made.custom_minimum_size.y = height
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


static func column(separation: float = 0.0) -> VBoxContainer:
	var made := VBoxContainer.new()
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.add_theme_constant_override("separation", roundi(separation))
	return made


## Rien à montrer : dire quoi faire, avec le bouton qui y mène.
static func empty(k: float, icon: String, title: String, text: String, action: Button = null) -> VBoxContainer:
	var box := column(px(10.0, 5.0) * k)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var side := px(84.0, 54.0) * k
	var badge := disc(k, icon, side)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(badge)
	for words: Label in [paragraph(title, px(24.0, 19.0) * k, UiNight.TEXT, UiNight.PLAYFAIR), paragraph(text, px(15.0, 13.0) * k)]:
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(words)
		box.resized.connect(func() -> void: words.custom_minimum_size.x = minf(box.size.x, px(420.0, 370.0) * k))   # lignes courtes
	if action != null:
		action.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(action)
	return box


# --- Listes ----------------------------------------------------------------------------------------------

## Jauge arrondie.
class Meter extends Control:
	var ratio := 0.0
	var tint := UiNight.MAKE

	func _init(height: float, color: Color = UiNight.MAKE) -> void:
		custom_minimum_size.y = height
		tint = color
		mouse_filter = MOUSE_FILTER_IGNORE

	func show_part(part: float, color: Color = tint) -> void:
		part = clampf(part, 0.0, 1.0)
		if is_equal_approx(part, ratio) and color == tint:
			return
		ratio = part
		tint = color
		queue_redraw()

	func _draw() -> void:
		draw_style_box(UiNight.box(Color(1, 1, 1, 0.12), size.y * 0.5), Rect2(Vector2.ZERO, size))
		if ratio > 0.0:
			draw_style_box(UiNight.box(tint, size.y * 0.5), Rect2(0, 0, maxf(size.x * ratio, size.y), size.y))


## Fond de la ligne choisie : or très léger, plus marqué à gauche, et filet doré.
class Picked extends StyleBox:
	var k := 1.0
	var radius := 12.0

	func _draw(item: RID, rect: Rect2) -> void:
		var outline := UiNight.rounded(rect.grow(-0.5), radius * k)
		var colors := PackedColorArray()
		for point in outline:
			colors.append(Color(UiNight.GOLD, lerpf(0.17, 0.07, (point.x - rect.position.x) / maxf(rect.size.x, 1.0))))
		RenderingServer.canvas_item_add_polygon(item, outline, colors)
		var edge := UiNight.box(Color.TRANSPARENT, radius * k)
		edge.draw_center = false
		edge.border_color = Color(UiNight.GOLD, 0.4)
		edge.set_border_width_all(maxi(1, roundi(k)))
		edge.draw(item, rect)


## Suite de lignes séparées par un filet, sauf autour de la ligne choisie.
class Rows extends VBoxContainer:
	var _k := 1.0

	func _init(k: float) -> void:
		_k = k
		size_flags_horizontal = SIZE_EXPAND_FILL
		mouse_filter = MOUSE_FILTER_IGNORE
		add_theme_constant_override("separation", roundi(4.0 * k))
		sort_children.connect(queue_redraw)

	func _draw() -> void:
		var before: Control = null
		for child: Control in get_children():
			if not child.visible:
				continue
			if before != null and not (before is Row and before.picked) and not (child is Row and child.picked):
				var y := (before.position.y + before.size.y + child.position.y) * 0.5
				draw_line(Vector2(16 * _k, y), Vector2(size.x - 16 * _k, y), Color(1, 1, 1, 0.055), maxf(1.0, _k))
			before = child


## Ligne de liste : médaillon ou portrait, titre, détail, jauge, valeur à droite. Toute la ligne est un bouton.
class Row extends PanelContainer:
	signal pressed()

	var k := 1.0
	var picked := false
	var button := Button.new()
	var line_box := HBoxContainer.new()
	var words := VBoxContainer.new()
	var title: Label
	var sub: Label
	var meter: Meter
	var value: Label
	var note: Label
	var _right := VBoxContainer.new()
	var _coin: TextureRect
	var _spoken := ""

	func _init(unit: float, medal: Control, text: String, detail: String, closed := false) -> void:
		k = unit
		var small := UiNight.phone()
		custom_minimum_size.y = ((46.0 if small else 60.0) if closed else (54.0 if small else 72.0)) * k
		size_flags_horizontal = SIZE_EXPAND_FILL
		mouse_filter = MOUSE_FILTER_IGNORE
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		button.name = "Button"
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.disabled = closed
		button.pressed.connect(pressed.emit)
		add_child(button)
		var pad := MarginContainer.new()
		pad.mouse_filter = MOUSE_FILTER_IGNORE
		var sides := [8.0, 5.0, 10.0, 5.0] if small else [12.0, 9.0, 16.0, 9.0]
		if closed:
			sides[0] += 4.0 if small else 5.0
		for i in 4:
			pad.add_theme_constant_override(["margin_left", "margin_top", "margin_right", "margin_bottom"][i], roundi(sides[i] * k))
		add_child(pad)
		line_box.mouse_filter = MOUSE_FILTER_IGNORE
		line_box.add_theme_constant_override("separation", roundi((11.0 if small else 16.0) * k))
		pad.add_child(line_box)
		if medal != null:
			medal.size_flags_vertical = SIZE_SHRINK_CENTER
			line_box.add_child(medal)
			if closed:
				line_box.add_theme_constant_override("separation", roundi((15.0 if small else 21.0) * k))
		words.mouse_filter = MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.size_flags_horizontal = SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", 0)
		line_box.add_child(words)
		title = NightKit.line(text, (15.0 if small else 17.0) * k, UiNight.TEXT, UiNight.MEDIUM if closed else UiNight.SEMI)
		sub = NightKit.line(detail, (12.0 if small else 14.0) * k, UiNight.SOFT)
		words.add_child(title)
		words.add_child(sub)
		sub.visible = not detail.is_empty()
		_right.mouse_filter = MOUSE_FILTER_IGNORE
		_right.alignment = BoxContainer.ALIGNMENT_CENTER
		_right.add_theme_constant_override("separation", 0)
		_right.hide()
		line_box.add_child(_right)
		var top := HBoxContainer.new()
		top.mouse_filter = MOUSE_FILTER_IGNORE
		top.alignment = BoxContainer.ALIGNMENT_END
		top.add_theme_constant_override("separation", roundi((5.0 if small else 7.0) * k))
		_right.add_child(top)
		_coin = NightKit.picture(NightKit.DUCAT, (16.0 if small else 18.0) * k)
		_coin.hide()
		top.add_child(_coin)
		value = UiNight.label("", (15.0 if small else 17.0) * k, UiNight.TEXT, UiNight.SEMI)
		top.add_child(value)
		note = UiNight.label("", (12.0 if small else 14.0) * k, UiNight.SOFT)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_right.add_child(note)
		if closed:
			modulate.a = 0.72
		pick(false)

	## Ce qui se lit à droite ; `coin` montre la pièce devant un montant.
	func show_value(text: String, detail := "", color := UiNight.TEXT, coin := false) -> void:
		value.text = text
		value.add_theme_color_override("font_color", color)
		note.text = detail
		note.visible = not detail.is_empty()
		_coin.visible = coin
		(value.get_parent() as Control).visible = not text.is_empty()
		_right.visible = not (text + detail).is_empty()
		speak()

	func show_detail(text: String, color := UiNight.SOFT) -> void:
		sub.text = text
		sub.visible = not text.is_empty()
		sub.add_theme_color_override("font_color", color)
		speak()

	func show_progress(part: float, color: Color) -> void:
		if meter == null:
			var small := UiNight.phone()
			var room := MarginContainer.new()
			room.mouse_filter = MOUSE_FILTER_IGNORE
			room.add_theme_constant_override("margin_top", roundi((5.0 if small else 8.0) * k))
			words.add_child(room)
			meter = Meter.new((5.0 if small else 6.0) * k, color)
			room.add_child(meter)
			words.resized.connect(func() -> void: room.add_theme_constant_override("margin_right", roundi(maxf(0.0, words.size.x - 340.0 * k))))
		meter.show_part(part, color)

	func pick(on: bool) -> void:
		picked = on
		var chosen := Picked.new()
		chosen.k = k
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			button.add_theme_stylebox_override(state, chosen if on else UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 12.0 * k))
		button.add_theme_stylebox_override("focus", UiNight.focus(k, 10.0 * k))
		speak()
		if get_parent() is Rows:
			(get_parent() as Rows).queue_redraw()

	## Ce que lit le lecteur d'écran : la même chose que l'œil.
	func speak() -> void:
		var said := ", ".join([title.text, sub.text, value.text, note.text].filter(func(part: String) -> bool: return not part.is_empty())) + (", choisi" if picked else "")
		if said != _spoken:
			_spoken = said
			button.accessibility_name = said


## Pastille d'une rangée : médaillon, titre court, détail. Un bouton à elle seule.
class Chip extends PanelContainer:
	signal pressed()

	var button := Button.new()
	var title: Label
	var sub: Label
	var _spoken := ""

	func _init(k: float, medal: Control, text: String, detail: String, color := UiNight.TEXT) -> void:
		var small := UiNight.phone()
		mouse_filter = MOUSE_FILTER_IGNORE
		custom_minimum_size.y = (44.0 if small else 52.0) * k
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		button.name = "Button"
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.pressed.connect(pressed.emit)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			button.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE_UP, 26.0 * k))
		button.add_theme_stylebox_override("focus", UiNight.focus(k, 24.0 * k))
		add_child(button)
		var pad := MarginContainer.new()
		pad.mouse_filter = MOUSE_FILTER_IGNORE
		pad.add_theme_constant_override("margin_left", roundi(3.0 * k))
		pad.add_theme_constant_override("margin_right", roundi((6.0 if small else 10.0) * k))
		add_child(pad)
		var row := HBoxContainer.new()
		row.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", roundi((7.0 if small else 11.0) * k))
		pad.add_child(row)
		medal.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(medal)
		var words := VBoxContainer.new()
		words.mouse_filter = MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_theme_constant_override("separation", roundi(-2.0 * k))
		row.add_child(words)
		title = UiNight.label(text, (13.0 if small else 15.0) * k, color, UiNight.SEMI)
		words.add_child(title)
		sub = UiNight.label(detail, (12.0 if small else 14.0) * k, UiNight.SOFT)
		words.add_child(sub)
		speak()

	func show_title(text: String, color := UiNight.TEXT) -> void:
		title.text = text
		title.add_theme_color_override("font_color", color)
		speak()

	func speak() -> void:
		var said := "%s, %s" % [title.text, sub.text]
		if said != _spoken:
			_spoken = said
			button.accessibility_name = said


## Petite image d'un bâtiment sur fond de prairie ; sans bâtiment, un pictogramme.
class Vignette extends Control:
	static var _meadow: GradientTexture2D
	var landscape: Texture2D
	var _k := 1.0

	func _init(k: float, room: Vector2, image: Texture2D, icon: String) -> void:
		_k = k
		custom_minimum_size = room * k
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE
		var shown := NightKit.picture(image, 0.0) if image != null else UiNight.icon(icon, room.y * 0.3 * k, Color(1, 1, 1, 0.75))
		add_child(shown)
		shown.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		if image != null:
			shown.offset_left = room.x * 0.06 * k
			shown.offset_right = -shown.offset_left
			shown.offset_top = 2.0 * k
			shown.offset_bottom = -2.0 * k
		else:
			var half := room.y * 0.21 * k
			shown.set_anchors_preset(PRESET_CENTER)
			shown.offset_left = -half
			shown.offset_top = -half
			shown.offset_right = half
			shown.offset_bottom = half

	func _draw() -> void:
		if _meadow == null:
			var shades := Gradient.new()
			shades.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
			shades.colors = PackedColorArray([Color("#5b8a46"), Color("#2c5142"), Color("#1c3548")])
			_meadow = GradientTexture2D.new()
			_meadow.gradient = shades
			_meadow.width = 128
			_meadow.height = 128
			_meadow.fill = GradientTexture2D.FILL_RADIAL
			_meadow.fill_from = Vector2(0.5, 1.0)
			_meadow.fill_to = Vector2(1.45, 1.0)
		var outline := UiNight.rounded(Rect2(Vector2.ZERO, size), 12.0 * _k)
		var spots := PackedVector2Array()
		for point in outline:
			spots.append(point / size)
		draw_polygon(outline, PackedColorArray([Color.WHITE]), spots, landscape if landscape != null else _meadow)


## Image qui remplit un rectangle aux coins arrondis.
class Shot extends Control:
	var image: Texture2D:
		set(value):
			image = value
			queue_redraw()
	var _radius := 12.0

	func _init(texture: Texture2D, room: Vector2, radius: float) -> void:
		image = texture
		_radius = radius
		custom_minimum_size = room
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if image == null or size.x < 1.0 or size.y < 1.0:
			return
		var wide := size.x / size.y / (float(image.get_width()) / image.get_height())
		var part := Vector2(minf(wide, 1.0), minf(1.0 / wide, 1.0))   # part de l'image visible, centrée
		var outline := UiNight.rounded(Rect2(Vector2.ZERO, size), _radius)
		var spots := PackedVector2Array()
		for point in outline:
			spots.append((point / size - Vector2(0.5, 0.5)) * part + Vector2(0.5, 0.5))
		draw_polygon(outline, PackedColorArray([Color.WHITE]), spots, image)


## Disque d'un joueur : son avatar ou son initiale, cerclé d'or ; ou son rang, or, argent et bronze pour les trois premiers.
class Seal extends Control:
	const METALS := [["#f8e4bb", "#cda766"], ["#e6ebf0", "#a7b2bd"], ["#ebbb94", "#b9794c"]]
	var edge := -1.0               # largeur du filet doré ; négatif : selon la taille
	var _image: Texture2D
	var _text := ""
	var _rank := 0
	var _lit := false
	var _part := -1.0             # part de l'anneau d'expérience ; négatif : simple filet

	func _init(side: float) -> void:
		custom_minimum_size = Vector2.ONE * side
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	## `lit` : disque doré même au-delà du troisième rang.
	static func place(side: float, rank: int, lit := false) -> Seal:
		var made := Seal.new(side)
		made._rank = rank
		made._lit = lit
		made._text = str(rank)
		return made

	static func person(side: float, avatar: Texture2D, title: String) -> Seal:
		var made := Seal.new(side)
		made._image = avatar
		made._text = title.left(1).to_upper()
		return made

	func show_ring(part: float) -> void:
		_part = clampf(part, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var side := minf(size.x, size.y)
		if side < 2.0:
			return
		if _part >= 0.0:
			var thick := side * 0.034
			draw_arc(size * 0.5, (side - thick) * 0.5, 0.0, TAU, 96, Color("#2c3e50"), thick, true)
			if _part > 0.0:
				draw_arc(size * 0.5, (side - thick) * 0.5, -PI * 0.5, -PI * 0.5 + TAU * _part, 96, UiNight.GOLD, thick, true)
			side -= thick * 2.0
		var rect := Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side)
		var outline := UiNight.rounded(rect, side * 0.5)
		var ink := UiNight.SOFT
		if _rank in [1, 2, 3] and not _lit or _rank > 0 and _lit:
			var metal: Array = METALS[0 if _lit else _rank - 1]
			UiNight.gradient(get_canvas_item(), outline, rect.position.y, side, [[0.0, Color(metal[0])], [1.0, Color(metal[1])]])
			ink = UiNight.INK
		elif _rank > 0:
			draw_colored_polygon(outline, UiNight.TONE)
		elif _image != null:
			var spots := PackedVector2Array()
			for point in outline:
				spots.append((point - rect.position) / side)
			draw_polygon(outline, PackedColorArray([Color.WHITE]), spots, _image)
		else:
			draw_colored_polygon(outline, Color("#22364a"))
			ink = UiNight.TEXT
		if _rank == 0:
			var wide := edge if edge >= 0.0 else maxf(1.0, side * 0.035)
			if _part < 0.0 and wide > 0.0:
				draw_arc(size * 0.5, side * 0.5 - wide * 0.5, 0.0, TAU, 64, UiNight.GOLD, wide, true)
			if _image != null:
				return
		var face := UiNight.font(UiNight.SEMI)
		var height := roundi(side * (0.42 if _text.length() < 3 else 0.32))
		draw_string(face, Vector2(rect.position.x, size.y * 0.5 + (face.get_ascent(height) - face.get_descent(height)) * 0.5), _text, HORIZONTAL_ALIGNMENT_CENTER, side, height, ink)


## Pictogramme dans un disque discret.
static func disc(k: float, icon: String, side: float, tint := UiNight.SOFT) -> PanelContainer:
	var made := PanelContainer.new()
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.custom_minimum_size = Vector2.ONE * side
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE, side * 0.5))
	var sign := UiNight.icon(icon, side * 0.46, tint)
	sign.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	made.add_child(sign)
	return made


## Couples « libellé, valeur » séparés d'un filet.
class Facts extends VBoxContainer:
	var _k := 1.0

	func _init(k: float) -> void:
		_k = k
		size_flags_horizontal = SIZE_EXPAND_FILL
		mouse_filter = MOUSE_FILTER_IGNORE
		add_theme_constant_override("separation", 0)
		sort_children.connect(queue_redraw)

	## `coin` : pièce devant la valeur ; `suffix` : complément discret après elle. Rend le texte de la valeur, à mettre à jour sur place.
	func add(key: String, text: String, color := UiNight.TEXT, coin: Texture2D = null, suffix := "") -> Label:
		var small := UiNight.phone()
		var row := HBoxContainer.new()
		row.name = "Fact"
		row.mouse_filter = MOUSE_FILTER_IGNORE
		row.custom_minimum_size.y = (32.0 if small else 42.0) * _k
		row.add_theme_constant_override("separation", roundi(7.0 * _k))
		var caption := NightKit.line(key, (13.0 if small else 15.0) * _k, UiNight.SOFT)
		caption.name = "Key"
		row.add_child(caption)
		if coin != null:
			row.add_child(NightKit.picture(coin, (15.0 if small else 18.0) * _k))
		var value := UiNight.label(text, (14.0 if small else 16.0) * _k, color, UiNight.SEMI)
		value.name = "Value"
		row.add_child(value)
		if not suffix.is_empty():
			row.add_child(UiNight.label(suffix, (12.0 if small else 14.0) * _k, UiNight.SOFT))
		add_child(row)
		return value

	## Une marchandise : son image devant son nom.
	func add_product(id: String, key: String, text: String, color := UiNight.TEXT, suffix := "") -> Label:
		var value := add(key, text, color, null, suffix)
		var medal := NightMedallion.make((26.0 if UiNight.phone() else 30.0) * _k, 0.0, _k)
		medal.show_product(ParcelArtCatalog.texture(id))
		medal.set_meta("product", id)
		value.get_parent().add_child(medal)
		value.get_parent().move_child(medal, 0)
		return value

	## Un contrôle à la place du texte : portraits, bouton…
	func add_control(key: String, control: Control) -> void:
		var value := add(key, "")
		var row := value.get_parent()
		row.remove_child(value)
		value.queue_free()
		row.add_child(control)

	func _draw() -> void:
		var first := true
		for child: Control in get_children():
			if child.visible:
				if not first:
					draw_line(Vector2(0, child.position.y), Vector2(size.x, child.position.y), Color(1, 1, 1, 0.06), maxf(1.0, _k))
				first = false


# --- Choix -----------------------------------------------------------------------------------------------

static func _faces(button: Button, k: float, radius: float, on: bool, inset := 0.0) -> void:
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := UiNight.box(Color(UiNight.GOLD, 0.13) if on else (UiNight.TONE if state in ["normal", "disabled"] else UiNight.TONE_UP), radius * k)
		if on:
			face.border_color = UiNight.GOLD
			face.set_border_width_all(maxi(1, roundi(1.5 * k)))
		face.set_expand_margin_all(-inset)
		button.add_theme_stylebox_override(state, face)
	button.add_theme_stylebox_override("focus", UiNight.focus(k, radius * k))


## Carte à choisir : image dans un disque ivoire, nom, détail.
static func choice(k: float, image: Texture2D, title: String, detail: String, on: bool, action: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size.y = px(60.0, 50.0) * k
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.accessibility_name = "%s, %s%s" % [title, detail, ", choisi" if on else ""]
	button.set_meta("choice", title)
	_faces(button, k, 12.0, on)
	button.pressed.connect(action)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", roundi(px(12.0, 8.0) * k))
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = px(10.0, 8.0) * k
	row.offset_right = -px(8.0, 6.0) * k
	if image != null:
		var medal := NightMedallion.make(px(50.0, 38.0) * k, 0.0, k)
		medal.show_product(image)
		row.add_child(medal)
	var words := column()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(words)
	words.add_child(line(title, px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
	if not detail.is_empty():
		words.add_child(line(detail, px(13.0, 12.0) * k, UiNight.SOFT))
	return button


## Rangée qui défile de gauche à droite : le dernier élément visible, coupé, montre qu'il y en a d'autres.
static func strip(k: float) -> ScrollContainer:
	var made := ScrollContainer.new()
	made.name = "Strip"
	made.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	made.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.follow_focus = true
	made.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	UiTheme.touch_scroll(made)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(px(10.0, 8.0) * k))
	made.add_child(row)
	return made


## Une rangée d'outils ajoutée à une colonne : sur un petit téléphone elle défile au lieu d'élargir la fenêtre.
static func tools(into: Container, bar: HBoxContainer, k: float) -> void:
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not UiNight.phone():
		into.add_child(bar)
		return
	var lane := strip(k)
	lane.get_child(0).free()
	lane.add_child(bar)
	into.add_child(lane)


static func grid(k: float, columns: int) -> GridContainer:
	var made := GridContainer.new()
	made.columns = columns
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.add_theme_constant_override("h_separation", roundi(px(10.0, 8.0) * k))
	made.add_theme_constant_override("v_separation", roundi(px(10.0, 8.0) * k))
	return made


## Filtres et choix courts. `entries` : [[id, texte, nombre facultatif], …].
static func pills(k: float, entries: Array, current: String, action: Callable) -> HFlowContainer:
	var made := HFlowContainer.new()
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.add_theme_constant_override("h_separation", roundi(6.0 * k))
	made.add_theme_constant_override("v_separation", roundi(px(6.0, 0.0) * k))
	for entry: Array in entries:
		made.add_child(pill(k, str(entry[1]) + ("  %s" % str(entry[2]) if entry.size() > 2 else ""), str(entry[0]) == current, action.bind(entry[0])))
	return made


## Les mêmes sur une seule ligne, jamais coupée en deux.
static func pill_row(k: float, entries: Array, current: String, action: Callable) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.add_theme_constant_override("separation", roundi(6.0 * k))
	for entry: Array in entries:
		made.add_child(pill(k, str(entry[1]), str(entry[0]) == current, action.bind(entry[0])))
	return made


static func pill(k: float, text: String, on: bool, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.accessibility_name = text + (", choisi" if on else "")
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2.ONE * px(40.0, 44.0) * k
	button.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
	button.add_theme_font_size_override("font_size", roundi(px(15.0, 13.0) * k))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := UiNight.box(UiNight.PICKED if on else (UiNight.TONE if state in ["normal", "disabled"] else UiNight.TONE_UP), 20.0 * k, px(17.0, 13.0) * k)
		if UiNight.phone():   # 38 de haut à l'œil, 44 sous le doigt
			face.expand_margin_top = -3.0 * k
			face.expand_margin_bottom = -3.0 * k
		button.add_theme_stylebox_override(state, face)
	button.add_theme_stylebox_override("focus", UiNight.focus(k, 20.0 * k))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, UiNight.GOLD_LIGHT if on else UiNight.SOFT)
	button.add_theme_color_override("font_disabled_color", UiNight.PALE)
	button.pressed.connect(action)
	return button


## Quelques valeurs dans un même cadre, une seule choisie. `entries` : [[valeur, texte], …].
class Segments extends PanelContainer:
	var _k := 1.0
	var _box := HBoxContainer.new()

	func _init(k: float, entries: Array, action: Callable) -> void:
		_k = k
		size_flags_vertical = SIZE_SHRINK_CENTER
		add_theme_stylebox_override("panel", UiNight.box(Color(0.024, 0.051, 0.078, 0.45), 12.0 * k, NightKit.px(4.0, 3.0) * k, NightKit.px(4.0, 0.0) * k))
		_box.add_theme_constant_override("separation", 0)
		add_child(_box)
		for entry: Array in entries:
			var button := Button.new()
			button.text = str(entry[1])
			button.set_meta("value", entry[0])
			button.custom_minimum_size = Vector2(NightKit.px(0.0, 44.0), NightKit.px(40.0, 44.0)) * k
			button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
			button.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * k))
			button.pressed.connect(func() -> void:
				if not button.get_meta("on", false):
					action.call(entry[0]))
			_box.add_child(button)

	func button_at(i: int) -> Button:
		return _box.get_child(i)

	func show_value(value: Variant) -> void:
		for button: Button in _box.get_children():
			var on := str(button.get_meta("value")) == str(value)
			button.set_meta("on", on)
			button.accessibility_name = button.text + (", choisi" if on else "")
			button.add_theme_font_override("font", UiNight.font(UiNight.SEMI if on else UiNight.MEDIUM))
			for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
				var face := UiNight.box(UiNight.GOLD if on else (UiNight.TONE if state != "normal" else Color.TRANSPARENT), 9.0 * _k, NightKit.px(17.0, 11.0) * _k)
				if UiNight.phone():   # 38 de haut à l'œil, 44 sous le doigt
					face.expand_margin_top = -3.0 * _k
					face.expand_margin_bottom = -3.0 * _k
				button.add_theme_stylebox_override(state, face)
			button.add_theme_stylebox_override("focus", UiNight.focus(_k, 9.0 * _k))
			for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				button.add_theme_color_override(state, UiNight.INK if on else UiNight.SOFT)


## Interrupteur : oui ou non.
class Toggle extends Button:
	var on := false
	var _k := 1.0
	var _part := -1.0             # place du bouton rond, de 0 à 1 ; négatif : pas encore montré

	func _init(k: float, caption: String, action: Callable) -> void:
		_k = k
		tooltip_text = caption
		custom_minimum_size = Vector2(NightKit.px(58.0, 52.0), NightKit.px(40.0, 44.0)) * k
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		add_theme_stylebox_override("focus", UiNight.focus(k, 20.0 * k))
		pressed.connect(func() -> void: action.call(not on))

	func show_state(value: bool) -> void:
		var target := 1.0 if value else 0.0
		var moving := _part >= 0.0 and value != on and is_inside_tree() and not UiNight.still()
		on = value
		accessibility_name = tooltip_text + (", activé" if on else ", désactivé")
		if moving:
			create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_method(_slide_to, _part, target, 0.18)
		else:
			_slide_to(target)

	func _slide_to(part: float) -> void:
		_part = part
		queue_redraw()

	func _draw() -> void:
		var room := Vector2(NightKit.px(58.0, 52.0), NightKit.px(34.0, 31.0)) * _k
		var track := Rect2((size - room) * 0.5, room)
		var fill := Color(1, 1, 1, 0.14).lerp(UiNight.GOLD, maxf(_part, 0.0))
		draw_style_box(UiNight.box(fill, room.y * 0.5), track)
		var radius := room.y * 0.5 - 4.0 * _k
		var x := lerpf(track.position.x + room.y * 0.5, track.end.x - room.y * 0.5, maxf(_part, 0.0))
		draw_circle(Vector2(x, track.get_center().y + 1.5 * _k), radius, Color(0, 0, 0, 0.22), true, -1.0, true)
		draw_circle(Vector2(x, track.get_center().y), radius, Color.WHITE, true, -1.0, true)


## Liste déroulante. `entries` : [[id, texte, fermé facultatif], …].
static func options(k: float, entries: Array, current: String, action: Callable) -> OptionButton:
	var made := OptionButton.new()
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.clip_text = true
	made.fit_to_longest_item = false
	for i in entries.size():
		made.add_item(str(entries[i][1]))
		made.set_item_disabled(i, entries[i].size() > 2 and bool(entries[i][2]))
		if str(entries[i][0]) == current:
			made.select(i)
	made.item_selected.connect(func(i: int) -> void: action.call(str(entries[i][0])))
	made.custom_minimum_size.y = px(40.0, 44.0) * k
	made.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	made.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		made.add_theme_color_override(state, UiNight.TEXT)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := UiNight.box(UiNight.TONE if state in ["normal", "disabled"] else UiNight.TONE_UP, 10.0 * k, px(14.0, 10.0) * k)
		if UiNight.phone():
			face.expand_margin_top = -3.0 * k
			face.expand_margin_bottom = -3.0 * k
		made.add_theme_stylebox_override(state, face)
	made.add_theme_stylebox_override("focus", UiNight.focus(k, 10.0 * k))
	UiTheme.dress_options(made, roundi(px(15.0, 13.0) * k))
	var menu := made.get_popup()
	menu.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
	var paper := UiNight.box(Color("#16273a"), 10.0 * k, 8.0 * k, 8.0 * k)
	paper.border_color = Color(UiNight.GOLD, 0.4)
	paper.set_border_width_all(maxi(1, roundi(k)))
	menu.add_theme_stylebox_override("panel", paper)
	menu.add_theme_stylebox_override("hover", UiNight.box(UiNight.PICKED, 6.0 * k))
	menu.add_theme_color_override("font_color", UiNight.TEXT)
	menu.add_theme_color_override("font_hover_color", UiNight.GOLD_LIGHT)
	return made


## Quand le tchat réduit la colonne d'un rayon, « Au cours » peut passer
## à la ligne au lieu de réduire les quatre autres cibles tactiles.
static func shortcuts(k: float, entries: Array) -> Container:
	var wrap := UiNight.phone() and entries.size() > 4
	var row: Container = HFlowContainer.new() if wrap else HBoxContainer.new()
	row.name = "Shortcuts"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if wrap:
		row.add_theme_constant_override("h_separation", roundi(6.0 * k))
		row.add_theme_constant_override("v_separation", 0)
	else:
		row.add_theme_constant_override("separation", roundi(px(8.0, 6.0) * k))
	for entry: Array in entries:
		var button := Button.new()
		button.text = str(entry[0])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if wrap:
			button.custom_minimum_size.x = 44.0 * k
		button.size_flags_stretch_ratio = maxf(1.0, str(entry[0]).length() / 4.0)
		button.custom_minimum_size.y = px(34.0, 44.0) * k
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
		button.add_theme_font_size_override("font_size", roundi(px(14.0, 13.0) * k))
		button.add_theme_color_override("font_disabled_color", UiNight.PALE)
		_faces(button, k, 9.0, false, 3.0 * k if UiNight.phone() else 0.0)
		button.pressed.connect(entry[1])
		row.add_child(button)
	return row


## Lien doré discret : « Toute l'équipe ».
static func link(k: float, text: String, action: Callable) -> Button:
	var button := UiNight.button(text, "bare", k, action)
	button.custom_minimum_size.y = px(32.0, 44.0) * k
	button.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
	button.add_theme_font_size_override("font_size", roundi(px(14.0, 13.0) * k))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face := UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 8.0 * k, 8.0 * k)
		button.add_theme_stylebox_override(state, face)
	return button


## Petit bouton neutre avec un pictogramme : « Améliorer ».
static func small_button(k: float, text: String, icon: String, action: Callable) -> Button:
	var button := UiNight.button(text, "neutral", k, action)
	button.custom_minimum_size.y = px(40.0, 44.0) * k
	button.add_theme_font_size_override("font_size", roundi(px(15.0, 14.0) * k))
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return button if icon.is_empty() else with_picture(button, load("res://empire/atlas/pictogrammes/%s.svg" % icon), 18.0 * k, k)


## Image collée devant le texte d'un bouton, l'ensemble centré (jeton de « Accélérer ») : l'icône native reste contre le bord.
static func with_picture(button: Button, image: Texture2D, side: float, k: float) -> Button:
	var room := side + 8.0 * k
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var face: StyleBox = button.get_theme_stylebox(state).duplicate()
		face.content_margin_left = face.get_margin(SIDE_LEFT) + room
		button.add_theme_stylebox_override(state, face)
	var shown := picture(image, side)
	shown.name = "Picture"
	button.add_child(shown)
	button.draw.connect(func() -> void:   # après chaque changement de texte ou de taille
		var face := button.get_theme_stylebox("normal")
		var wide := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		var left := face.get_margin(SIDE_LEFT)
		var free := button.size.x - left - face.get_margin(SIDE_RIGHT)
		shown.position = Vector2(left - room + maxf(free - wide, 0.0) * 0.5, (button.size.y - side) * 0.5)
		shown.size = Vector2(side, side)
		shown.modulate.a = 0.45 if button.disabled else 1.0)
	return button


# --- Saisie ----------------------------------------------------------------------------------------------

static func field(k: float, text: String, hint: String, keyboard := LineEdit.KEYBOARD_TYPE_DEFAULT) -> LineEdit:
	var made := LineEdit.new()
	made.text = text
	made.placeholder_text = hint
	made.virtual_keyboard_type = keyboard
	made.custom_minimum_size.y = 44.0 * k
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dress_field(made, k, px(15.0, 14.0), 12.0)
	return made


static func dress_field(target: LineEdit, k: float, size_px: float, pad: float, bare := false) -> void:
	target.add_theme_font_override("font", UiNight.font(UiNight.SEMI if bare else UiNight.POPPINS))
	target.add_theme_font_size_override("font_size", roundi(size_px * k))
	target.add_theme_color_override("font_color", UiNight.TEXT)
	target.add_theme_color_override("font_uneditable_color", UiNight.PALE)
	target.add_theme_color_override("font_placeholder_color", UiNight.PALE)
	target.add_theme_color_override("caret_color", UiNight.GOLD_LIGHT)
	target.add_theme_color_override("selection_color", Color(UiNight.GOLD, 0.32))
	target.add_theme_constant_override("caret_width", maxi(1, roundi(1.5 * k)))
	for state: String in ["normal", "read_only"]:
		target.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if bare else UiNight.FIELD, 10.0 * k, pad * k))
	var lit := UiNight.box(UiNight.FIELD, 10.0 * k, pad * k)
	lit.border_color = UiNight.GOLD
	lit.set_border_width_all(maxi(1, roundi(1.5 * k)))
	target.add_theme_stylebox_override("focus", lit)


## Curseur doré.
class Slide extends HSlider:
	var _k := 1.0

	func _init(k: float) -> void:
		_k = k
		custom_minimum_size.y = (34.0 if UiNight.phone() else 30.0) * k
		size_flags_horizontal = SIZE_EXPAND_FILL
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		scrollable = false
		var blank := NightKit.blank(roundi(26.0 * k))
		for id: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
			add_theme_icon_override(id, blank)
		var track := UiNight.box(Color(1, 1, 1, 0.13), 3.0 * k)
		track.content_margin_top = 3.0 * k
		track.content_margin_bottom = 3.0 * k
		add_theme_stylebox_override("slider", track)
		for id: String in ["grabber_area", "grabber_area_highlight"]:
			var part := UiNight.box(UiNight.GOLD, 3.0 * k)
			part.content_margin_top = 3.0 * k
			part.content_margin_bottom = 3.0 * k
			add_theme_stylebox_override(id, part)
		value_changed.connect(func(_value: float) -> void: queue_redraw())
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _draw() -> void:
		var side := 26.0 * _k
		var at := Vector2(side * 0.5 + (size.x - side) * (value - min_value) / maxf(max_value - min_value, 0.0001), size.y * 0.5)
		draw_circle(at + Vector2(0, 2) * _k, side * 0.5 + 1.5 * _k, Color(0, 0, 0, 0.28), true, -1.0, true)
		draw_circle(at, side * 0.5 + 4.0 * _k, Color(0.07, 0.12, 0.176, 0.9), true, -1.0, true)
		if has_focus(true):
			draw_circle(at, side * 0.5 + 4.5 * _k, UiNight.GOLD_LIGHT, false, 2.0 * _k, true)
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		for i in 40:
			var point := Vector2.from_angle(TAU * i / 40.0)
			points.append(at + point * side * 0.5)
			colors.append(Color("#fdf0d2").lerp(Color("#d7b275"), point.y * 0.5 + 0.5) if editable else UiNight.PALE)
		draw_polygon(points, colors)
		draw_arc(at, side * 0.5 - 0.5, 0.0, TAU, 40, Color("#e9d1a4") if editable else UiNight.PALE, 1.0, true)


static func blank(side: int) -> Texture2D:
	if not _blank.has(side):
		_blank[side] = ImageTexture.create_from_image(Image.create_empty(side, side, false, Image.FORMAT_RGBA8))
	return _blank[side]


## Nombre réglé par − et +, au clavier, et par un curseur s'il a un plafond. Le propriétaire garde la valeur : chaque geste émet
## `edited(texte)`, puis il rappelle `show_text`. Sur téléphone, le libellé est à gauche et les boutons à droite.
class Stepper extends VBoxContainer:
	signal edited(text: String)
	signal stepped(way: int)

	var field := LineEdit.new()
	var slide: Slide
	var less: Button
	var more: Button
	var tail: Label               # complément après le nombre : « au cours », « +5 % »
	var _note: Label
	var _quiet := false
	var _step := 1

	func _init(k: float, caption: String, digits_px: float, with_slide: bool, separate_caption := false) -> void:
		size_flags_horizontal = SIZE_EXPAND_FILL
		var small := UiNight.phone()
		add_theme_constant_override("separation", roundi((0.0 if small else 6.0) * k))
		var title := UiNight.label(caption, (14.0 if small else 16.0) * k, UiNight.TEXT, UiNight.SEMI)
		_note = UiNight.label("", (12.0 if small else 14.0) * k, UiNight.SOFT)
		_note.name = "Note"
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		var inline := small and not separate_caption
		var words: BoxContainer = VBoxContainer.new() if inline else HBoxContainer.new()
		words.mouse_filter = MOUSE_FILTER_IGNORE
		words.add_theme_constant_override("separation", 0)
		words.add_child(title)
		words.add_child(_note)
		if inline:
			words.alignment = BoxContainer.ALIGNMENT_CENTER
			words.size_flags_horizontal = SIZE_EXPAND_FILL
			title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(words)
		else:
			_note.size_flags_horizontal = SIZE_EXPAND_FILL
			_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			add_child(words)
		add_child(row)
		var side := (44.0 if small else 48.0) * k
		less = UiNight.round_button("minus", "Moins", side, 20.0 * k, true)
		less.name = "Less"
		less.pressed.connect(func() -> void: stepped.emit(-1))
		row.add_child(less)
		tail = UiNight.label("", (12.0 if small else 15.0) * k, UiNight.SOFT)
		tail.hide()
		var middle: BoxContainer = VBoxContainer.new() if small else HBoxContainer.new()
		middle.alignment = BoxContainer.ALIGNMENT_CENTER
		middle.add_theme_constant_override("separation", roundi((-8.0 if small else 2.0) * k))
		middle.custom_minimum_size.x = (88.0 if small else 0.0) * k
		if not inline:
			middle.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(middle)
		field.name = "Field"
		field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.accessibility_name = caption
		field.select_all_on_focus = false
		field.context_menu_enabled = false
		field.expand_to_text_length = true
		field.custom_minimum_size = Vector2((84.0 if small else 96.0) * k, side)
		field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		NightKit.dress_field(field, k, digits_px, 4.0, true)
		field.text_changed.connect(func(text: String) -> void:
			if not _quiet:
				edited.emit(text))
		middle.add_child(field)
		tail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		middle.add_child(tail)
		more = UiNight.round_button("plus", "Plus", side, 20.0 * k, true)
		more.name = "More"
		more.pressed.connect(func() -> void: stepped.emit(1))
		row.add_child(more)
		if with_slide:
			slide = Slide.new(k)
			slide.name = "Slide"
			slide.min_value = 1
			slide.accessibility_name = caption
			slide.value_changed.connect(func(value: float) -> void:
				if not _quiet:
					edited.emit(str(int(slide.max_value) if value >= slide.max_value else maxi(1, roundi(value / _step) * _step))))
			add_child(slide)

	func note(text: String, color := UiNight.SOFT) -> void:
		_note.text = text
		_note.add_theme_color_override("font_color", color)

	func show_tail(text: String, color := UiNight.SOFT) -> void:
		tail.text = text
		tail.visible = not text.is_empty()
		tail.add_theme_color_override("font_color", color)

	## `count` : la valeur lue dans le texte, ou -1 ; `cap` : le plus grand nombre permis.
	func show_text(text: String, count := -1, cap := -1) -> void:
		_quiet = true
		if field.text != text:
			field.text = text
		if slide != null:
			slide.editable = cap > 1
			slide.max_value = maxi(cap, 2)
			_step = 1 if cap <= 500 else (5 if cap <= 2000 else (10 if cap <= 10000 else 100))
			slide.value = clampi(count, 1, maxi(cap, 1))
			slide.queue_redraw()
			for pair: Array in [[less, count <= 1], [more, cap >= 0 and count >= cap]]:
				pair[0].disabled = pair[1]
				pair[0].modulate.a = 0.4 if pair[1] else 1.0
		_quiet = false


## Portrait rond à toucher : anneau doré et coche quand la personne est choisie, prénom dessous.
class Face extends Button:
	var portrait := 0
	var side := 54.0
	var picked := false
	var caption := ""
	var _k := 1.0

	func _init(k: float, card: Dictionary, diameter: float, named: bool, on: bool) -> void:
		_k = k
		portrait = int(card.get("portrait", 0))
		side = diameter
		picked = on
		caption = str(card.get("name", "")).get_slice(" ", 0) if named else ""
		custom_minimum_size = Vector2(maxf(side, 84.0 * k) if named else maxf(side, 44.0 * k), side + (24.0 * k if named else 0.0))
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		accessibility_name = str(card.get("name", "")) + (", choisi" if on else "")
		tooltip_text = str(card.get("name", ""))
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		add_theme_stylebox_override("focus", UiNight.focus(k, 12.0 * k))
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var centre := Vector2(size.x * 0.5, side * 0.5 + (size.y - custom_minimum_size.y) * 0.5)
		NightKit.draw_portrait(self, portrait, centre, side * 0.5, 1.0 if picked or is_hovered() else 0.72)
		if picked:
			draw_arc(centre, side * 0.5 + 1.25 * _k, 0.0, TAU, 48, UiNight.GOLD, 2.5 * _k, true)
			var badge := centre + Vector2(side * 0.36, -side * 0.38)
			draw_circle(badge, 13.0 * _k, Color("#101c28"), true, -1.0, true)
			draw_circle(badge, 10.5 * _k, UiNight.GOLD, true, -1.0, true)
			draw_polyline(PackedVector2Array([badge + Vector2(-4.2, 0.2) * _k, badge + Vector2(-1.2, 3.4) * _k, badge + Vector2(4.4, -3.2) * _k]), UiNight.INK, 2.0 * _k, true)
		if not caption.is_empty():
			var face := UiNight.font(UiNight.MEDIUM if picked else UiNight.POPPINS)
			var height := roundi(14.0 * _k)
			draw_string(face, Vector2(0, centre.y + side * 0.5 + 6.0 * _k + face.get_ascent(height) * 0.86), caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, height, UiNight.TEXT if picked else UiNight.SOFT)


## Portrait rond simple, pour une ligne ou un fait. `rank` : lettre de rareté, dans sa couleur.
class Head extends Control:
	var portrait := 0
	var rank := ""
	var tint := Color.WHITE

	func _init(card: Dictionary, side: float, with_rank := false) -> void:
		portrait = int(card.get("portrait", 0))
		tint = card.get("rarity_color", UiNight.PALE)
		rank = str(card.get("rarity", "")) if with_rank else ""
		custom_minimum_size = Vector2.ONE * side
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	## Ouvre la fiche de la personne ; la cible garde 44 pixels même quand le portrait est plus petit.
	func touchable(card: Dictionary, k: float) -> Head:
		EmployeePortrait.link(self, card)
		var grow := maxf(((44.0 if UiNight.phone() else 36.0) * k - custom_minimum_size.x) * 0.5, 0.0)
		(get_child(0) as Control).set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, -ceili(grow))
		return self

	func _draw() -> void:
		var centre := size * 0.5
		var radius := minf(size.x, size.y) * 0.5
		NightKit.draw_portrait(self, portrait, centre, radius, 1.0)
		if rank.is_empty():
			return
		draw_arc(centre, radius - 1.0, 0.0, TAU, 48, tint, maxf(1.5, radius * 0.07), true)
		var dot := maxf(radius * 0.36, 8.0)
		var at := centre + Vector2(radius, radius) - Vector2.ONE * dot
		draw_circle(at, dot * 1.18, Color("#142231"), true, -1.0, true)
		draw_circle(at, dot, tint, true, -1.0, true)
		var face := UiNight.font(UiNight.SEMI)
		var height := roundi(dot * 1.25)
		draw_string(face, at + Vector2(-dot, (face.get_ascent(height) - face.get_descent(height)) * 0.5), rank, HORIZONTAL_ALIGNMENT_CENTER, dot * 2.0, height, UiNight.INK)


static func draw_portrait(on: CanvasItem, index: int, centre: Vector2, radius: float, strength: float) -> void:
	on.draw_circle(centre, radius, Color(Color("#35506a"), strength), true, -1.0, true)
	var atlas := EmployeePortrait.atlas_texture()
	if atlas == null:
		return
	var cell := EmployeePortrait.region(index)
	var points := PackedVector2Array()
	var spots := PackedVector2Array()
	for i in 48:
		var way := Vector2.from_angle(TAU * i / 48.0)
		points.append(centre + way * (radius - 0.5))
		spots.append((cell.get_center() + way * cell.size.x * 0.49) / atlas.get_size())
	on.draw_polygon(points, PackedColorArray([Color(1, 1, 1, strength)]), spots, atlas)


# --- Fiche -----------------------------------------------------------------------------------------------

## Haut d'une fiche : grand médaillon ou portrait, nom en Playfair, une ligne d'état.
## Un nom trop long rapetisse jusqu'aux deux tiers avant d'être abrégé.
static func snug(label: Label) -> void:
	var full := label.get_theme_font_size("font_size")
	var fit := func() -> void:
		if label.size.x < 1.0:
			return
		var wide := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, full).x
		var wanted := clampi(floori(full * (label.size.x - 1.0) / maxf(wide, 1.0)), ceili(full * 0.67), full)
		if wanted != label.get_theme_font_size("font_size"):
			label.add_theme_font_size_override("font_size", wanted)
	label.resized.connect(fit)
	label.draw.connect(func() -> void: fit.call_deferred())   # le texte peut changer sans que la place change


static func hero(k: float, medal: Control, title: String, detail: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", roundi(px(20.0, 12.0) * k))
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(medal)
	var words := column(px(4.0, 0.0) * k)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(words)
	var name_label := line(title, px(28.0, 20.0) * k, UiNight.TEXT, UiNight.PLAYFAIR)
	name_label.name = "Title"
	snug(name_label)
	words.add_child(name_label)
	var state := paragraph(detail, px(15.0, 13.0) * k)
	state.name = "Detail"
	words.add_child(state)
	return row


## Trois résultats côte à côte : « Prêt à », « Énergie », « Valeur ».
class Totals extends HBoxContainer:
	var _k := 1.0
	var _parts := []

	## `captions` : [[libellé, pièce ou null], …].
	func _init(k: float, captions: Array) -> void:
		_k = k
		mouse_filter = MOUSE_FILTER_IGNORE
		size_flags_horizontal = SIZE_EXPAND_FILL
		add_theme_constant_override("separation", 0)
		var small := UiNight.phone()
		for i in captions.size():
			var room := MarginContainer.new()
			room.mouse_filter = MOUSE_FILTER_IGNORE
			room.size_flags_horizontal = SIZE_EXPAND_FILL
			room.custom_minimum_size.x = 1.0
			room.add_theme_constant_override("margin_left", roundi((0.0 if i == 0 else (10.0 if small else 16.0)) * k))
			add_child(room)
			var words := VBoxContainer.new()
			words.mouse_filter = MOUSE_FILTER_IGNORE
			words.add_theme_constant_override("separation", 0)
			room.add_child(words)
			words.add_child(UiNight.label(str(captions[i][0]), (12.0 if small else 14.0) * k, UiNight.SOFT))
			var row := HBoxContainer.new()
			row.mouse_filter = MOUSE_FILTER_IGNORE
			row.add_theme_constant_override("separation", roundi((4.0 if small else 6.0) * k))
			words.add_child(row)
			if captions[i][1] != null:
				row.add_child(NightKit.picture(captions[i][1], (15.0 if small else 19.0) * k))
			var value := UiNight.label("–", (16.0 if small else 20.0) * k, UiNight.TEXT, UiNight.SEMI)
			row.add_child(value)
			var note := UiNight.label(" ", (12.0 if small else 14.0) * k, UiNight.SOFT)
			note.visible = not small
			words.add_child(note)
			_parts.append({"value": value, "note": note, "base": (16.0 if small else 20.0) * k})
		sort_children.connect(queue_redraw)

	func show_part(i: int, text: String, detail := "", color := UiNight.TEXT) -> void:
		var part: Dictionary = _parts[i]
		var value: Label = part.value
		value.text = text
		value.add_theme_color_override("font_color", color)
		# Un très grand montant garde sa colonne.
		var room := size.x / _parts.size() - (30.0 if UiNight.phone() else 46.0) * _k
		var wide := value.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(part.base)).x
		value.add_theme_font_size_override("font_size", roundi(part.base * clampf(room / maxf(wide, 1.0), 0.62, 1.0) if size.x > 1.0 else part.base))
		(part.note as Label).text = detail if not detail.is_empty() else " "

	func text(i: int) -> String:
		return (_parts[i].value as Label).text

	func _draw() -> void:
		for i in range(1, get_child_count()):
			var x := (get_child(i) as Control).position.x
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.07), maxf(1.0, _k))


## Le bâtiment en image, son niveau et le bouton de travaux.
class Banner extends Control:
	var _k := 1.0
	var level: Label
	var meter: Meter
	var side_note: Label
	var button: Button

	func _init(k: float, image: Texture2D, action: Callable) -> void:
		_k = k
		custom_minimum_size.y = 150.0 * k
		clip_contents = true
		mouse_filter = MOUSE_FILTER_IGNORE
		if image != null:
			var art := NightKit.picture(image, 0.0)
			art.set_anchors_preset(PRESET_BOTTOM_RIGHT)
			var tall := 166.0 * k
			var wide := tall * image.get_width() / maxf(image.get_height(), 1.0)
			if wide > 250.0 * k:
				tall *= 250.0 * k / wide
				wide = 250.0 * k
			art.offset_left = -26.0 * k - wide
			art.offset_right = -26.0 * k
			art.offset_bottom = 12.0 * k
			art.offset_top = art.offset_bottom - tall
			add_child(art)
		var words := VBoxContainer.new()
		words.mouse_filter = MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_theme_constant_override("separation", roundi(3.0 * k))
		add_child(words)
		words.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
		words.offset_left = 24.0 * k
		words.offset_right = 254.0 * k
		var top := HBoxContainer.new()
		top.mouse_filter = MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", roundi(6.0 * k))
		words.add_child(top)
		level = UiNight.label("", 19.0 * k, UiNight.TEXT, UiNight.SEMI)
		top.add_child(level)
		side_note = UiNight.label("", 15.0 * k, UiNight.SOFT)
		side_note.size_flags_vertical = SIZE_SHRINK_END
		top.add_child(side_note)
		var room := MarginContainer.new()
		room.mouse_filter = MOUSE_FILTER_IGNORE
		room.add_theme_constant_override("margin_top", roundi(8.0 * k))
		room.add_theme_constant_override("margin_bottom", roundi(12.0 * k))
		words.add_child(room)
		meter = Meter.new(6.0 * k, UiNight.GOLD)
		meter.custom_minimum_size.x = 200.0 * k
		meter.size_flags_horizontal = SIZE_SHRINK_BEGIN
		room.add_child(meter)
		button = NightKit.small_button(k, "Améliorer", "pick", action)
		words.add_child(button)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var outline := UiNight.rounded(rect, 14.0 * _k)
		var stops := [[0.0, Color("#16283a")], [0.6, Color("#1f4150")], [1.0, Color("#2f6460")]]
		for i in 2:
			var x0 := size.x * float(stops[i][0])
			var x1 := size.x * float(stops[i + 1][0])
			for part: PackedVector2Array in Geometry2D.intersect_polygons(outline, PackedVector2Array([Vector2(x0, -1), Vector2(x1, -1), Vector2(x1, size.y + 1), Vector2(x0, size.y + 1)])):
				var colors := PackedColorArray()
				for point in part:
					colors.append((stops[i][1] as Color).lerp(stops[i + 1][1], clampf((point.x - x0) / maxf(x1 - x0, 0.01), 0.0, 1.0)))
				draw_polygon(part, colors)
		var spots := PackedVector2Array()
		for point in outline:
			spots.append(Vector2(point.x / size.x, 1.0 + (point.y / size.y - 1.0) * 0.5))
		draw_polygon(outline, PackedColorArray([Color.WHITE]), spots, NightKit.glow())


## Lueur verte derrière le bâtiment.
static func glow() -> Texture2D:
	if _glow == null:
		var shades := Gradient.new()
		shades.offsets = PackedFloat32Array([0.0, 0.48, 0.78])
		shades.colors = PackedColorArray([Color("#78a552"), Color("#3f7152"), Color(Color("#3f7152"), 0.0)])
		_glow = GradientTexture2D.new()
		_glow.gradient = shades
		_glow.width = 256
		_glow.height = 256
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.78, 1.0)
		_glow.fill_to = Vector2(1.38, 1.0)
	return _glow


static func dress_scroll(scroll: ScrollContainer, k: float) -> void:
	scroll.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = px(6.0, 4.0) * k
	bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	bar.add_theme_stylebox_override("scroll_focus", StyleBoxEmpty.new())
	for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var face := UiNight.box(Color(1, 1, 1, 0.14 if state == "grabber" else 0.32), 2.0 * k)
		face.content_margin_left = px(3.0, 2.0) * k
		face.content_margin_right = face.content_margin_left
		bar.add_theme_stylebox_override(state, face)


## Bouton qui demande un second appui dans les quatre secondes : « Arrêter » puis « Confirmer ».
class Sure extends Button:
	signal confirmed()

	const WAIT := 4.0
	var armed := false
	var _k := 1.0
	var _said := ""
	var _left := 0.0

	func _init(k: float, words: String) -> void:
		_k = k
		_said = words
		text = words
		UiNight.dress(self, "danger", k)
		pressed.connect(_press)
		set_process(false)

	func _press() -> void:
		if armed:
			_rest()
			confirmed.emit()
			return
		armed = true
		_left = WAIT
		text = "Confirmer"
		UiNight.dress(self, "sure", _k)
		set_process(true)

	func _rest() -> void:
		armed = false
		text = _said
		UiNight.dress(self, "danger", _k)
		set_process(false)

	func _process(delta: float) -> void:
		_left -= delta
		if _left <= 0.0:
			_rest()
