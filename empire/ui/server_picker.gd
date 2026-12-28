class_name ServerPicker
extends Control
## « Choisis ton serveur » (maquette EW-068) : une carte par monde, devant le globe.
## Chaque monde : {id, name, url, here, speed, opened: "AAAA-MM-JJ", players, plots, free, me: {level, parcels, cash_cents} ou null}.
## Une valeur que le serveur ne donne pas (`players` négatif, `opened` vide) n'est pas affichée.

signal chosen(world: Dictionary)

const TEXT := Color("#e9f1ff")
const SOFT := Color("#93a4bd")
const NOTE := Color("#b9c6da")
const GOLD := Color("#dcc18c")
const COLUMNS := 3
const MONTHS := ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

var worlds: Array = []
var _compact := false
var _shape := Vector2.ZERO
var _notice := ""
var _waiting := false


func _init() -> void:
	name = "ServerPicker"
	mouse_filter = MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	resized.connect(_rebuild, CONNECT_DEFERRED)


## Adresse où envoyer la session d'un joueur : chiffrée, ou sur cette machine pour les essais.
static func trusted(url: String) -> bool:
	if url.begins_with("https://"):
		return url.length() > 8
	var host := url.trim_prefix("http://").get_slice("/", 0).get_slice(":", 0)
	return url.begins_with("http://") and host in ["127.0.0.1", "localhost"]


func show_worlds(list: Array) -> void:
	worlds = list
	_waiting = false
	_rebuild(true)


## Demande en cours : les boutons attendent la réponse. Un refus se lit sous l'introduction.
func wait(on: bool, notice: String = "") -> void:
	_waiting = on
	_notice = notice
	_rebuild(true)


static func speed_text(speed: float) -> String:
	var whole := roundf(speed)
	return "Vitesse ×%d" % int(whole) if is_equal_approx(whole, speed) else "Vitesse ×" + ("%.1f" % speed).replace(".", ",")


static func opening_text(day: String) -> String:
	var parts := day.split("-")
	return "" if parts.size() < 3 or not int(parts[1]) in range(1, 13) else "Ouvert en %s %s" % [MONTHS[int(parts[1]) - 1], parts[0]]


static func progress_text(me: Variant) -> String:
	if typeof(me) != TYPE_DICTIONARY:
		return "Nouveau départ : niveau 1, aucune parcelle, 10 000 ducats. Tu choisis ta première parcelle sur la carte."
	var parcels := int(me.parcels)
	var owned := "aucune parcelle" if parcels == 0 else "%d parcelle%s" % [parcels, "s" if parcels > 1 else ""]
	return "Tu joues ici : niveau %d, %s, %s ducats." % [int(me.level), owned, Money.amount(int(me.cash_cents))]


func _px(desktop: float, compact: float) -> int:
	return UiTheme.sp(compact) if _compact else roundi(desktop)


func _rebuild(force := false) -> void:
	if size.x < 1 or not force and _shape == size:
		return
	_shape = size
	_compact = UiTheme.compact_mode()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var safe := UiTheme.safe_rect(size)
	var narrow := _compact and UiTheme.window_size().x < 640
	var short := _compact and not narrow and UiTheme.window_size().y < 420
	var area := safe.size.x - 2 * _px(220, 12)
	var gap := _px(32, 10)
	var columns := 1 if narrow else clampi(worlds.size(), 1, COLUMNS)
	var wide := minf((area - gap * (COLUMNS - 1)) / COLUMNS if not narrow else area, _px(472, 420))
	if _compact and not narrow and worlds.size() < COLUMNS:
		wide = minf((area - gap) / 2, _px(472, 320))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UiTheme.touch_scroll(scroll)
	add_child(scroll)
	var page := VBoxContainer.new()
	page.custom_minimum_size.y = safe.size.y - 1
	page.size_flags_horizontal = SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 0)
	scroll.add_child(page)
	scroll.position = safe.position
	scroll.size = safe.size
	if _compact:
		page.alignment = BoxContainer.ALIGNMENT_CENTER
	else:   # titre à 150, introduction à 226, cartes à 310, comme dans la maquette ; un écran plus haut reste centré
		var top := Control.new()
		top.custom_minimum_size.y = maxf(0, 150 + (safe.size.y - 1080) * 0.5)
		page.add_child(top)
	var title := _text("Choisis ton serveur", _px(52, 21 if short else 24), TEXT, UiTheme.bold_font())
	title.name = "Title"
	title.custom_minimum_size.y = _px(76, 28 if short else 34)
	page.add_child(title)
	var intro := _text(_notice if _notice != "" else "Chaque serveur a ses propres parcelles, ses joueurs et ta propre progression.", _px(21, 12), GOLD if _notice != "" else NOTE, ScreenModal.POPPINS_MEDIUM)
	intro.name = "Intro"
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	intro.custom_minimum_size.y = _px(84, 26 if short else 34)
	page.add_child(intro)
	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.columns = columns
	grid.size_flags_horizontal = SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", gap)
	grid.add_theme_constant_override("v_separation", gap)
	page.add_child(grid)
	for i in worlds.size():
		grid.add_child(_card(worlds[i], i, wide, short))


func _text(text: String, px: int, color: Color, font: Font) -> Label:
	var label := UiTheme.label(text, px, color, 0)
	label.add_theme_font_override("font", font)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_PASS
	return label


func _card(world: Dictionary, index: int, wide: float, short: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "World%d" % index
	card.custom_minimum_size.x = wide
	card.mouse_filter = MOUSE_FILTER_PASS
	var face := UiTheme.map_panel(1.0 if not _compact else UiTheme.sp(1) * 0.7)
	face.bg_color = Color(30 / 255.0, 41 / 255.0, 55 / 255.0, 0.96)
	face.content_margin_left = _px(30, 13)
	face.content_margin_right = _px(30, 13)
	face.content_margin_top = _px(28, 9 if short else 13)
	face.content_margin_bottom = _px(30, 11 if short else 14)
	card.add_theme_stylebox_override("panel", face)
	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_PASS
	column.add_theme_constant_override("separation", 0)
	card.add_child(column)
	var head := HBoxContainer.new()
	head.mouse_filter = MOUSE_FILTER_PASS
	column.add_child(head)
	var title := _text(str(world.name), _px(34, 17), TEXT, UiTheme.bold_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size.y = _px(51, 26)
	head.add_child(title)
	head.add_child(_pill(speed_text(float(world.speed))))
	var opened := _line(opening_text(str(world.get("opened", ""))), SOFT, short)
	opened.visible = opened.text != ""
	column.add_child(_space(_px(6, 0)))
	column.add_child(opened)
	column.add_child(_space(_px(20, 4 if short else 8)))
	if int(world.get("players", -1)) >= 0:
		column.add_child(_row("Joueurs", Money.grouped(int(world.players)), short))
		column.add_child(_space(_px(10, 2)))
	column.add_child(_row("Parcelles libres", "%s / %s" % [Money.grouped(int(world.free)), Money.grouped(int(world.plots))], short))
	column.add_child(_space(_px(14, 5)))
	column.add_child(_gauge(1.0 - float(world.free) / maxf(float(world.plots), 1.0)))
	column.add_child(_space(_px(18, 6 if short else 10)))
	var me: Variant = world.get("me")
	var progress := _line(progress_text(me), NOTE, short)
	progress.name = "Progress"
	progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	progress.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	progress.custom_minimum_size.y = _px(58, 34)
	column.add_child(progress)
	var rest := _space(_px(18, 6 if short else 10))
	rest.size_flags_vertical = SIZE_EXPAND_FILL if _compact else SIZE_FILL
	column.add_child(rest)
	var button := Button.new()
	button.name = "Enter"
	button.text = "Continuer" if typeof(me) == TYPE_DICTIONARY or world.get("here", false) else "Rejoindre"
	button.accessibility_name = "%s · %s" % [button.text, world.name]
	button.custom_minimum_size.y = _px(66, 44)
	button.disabled = _waiting
	PlotSheet.dress(button, GOLD, Color("#a8905f"), Color("#1e2937"), _px(23, 14), Color.TRANSPARENT, _px(6, 5), _px(4, 3), _px(12, 6))
	button.pressed.connect(func() -> void: chosen.emit(world))
	column.add_child(button)
	return card


func _line(text: String, color: Color, short: bool) -> Label:
	var label := _text(text, _px(19, 11.5 if short else 12.5), color, ScreenModal.POPPINS_MEDIUM)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.y = _px(29, 16)
	label.add_theme_constant_override("line_spacing", 0)
	return label


func _row(caption: String, value: String, short: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_PASS
	var key := _line(caption, SOFT, short)
	key.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(key)
	var amount := _line(value, TEXT, short)
	amount.add_theme_font_override("font", UiTheme.bold_font())
	row.add_child(amount)
	return row


func _pill(text: String) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.mouse_filter = MOUSE_FILTER_PASS
	pill.size_flags_vertical = SIZE_SHRINK_CENTER
	var face := StyleBoxFlat.new()
	face.draw_center = false
	face.border_color = GOLD
	face.set_border_width_all(_px(2, 1))
	face.set_corner_radius_all(_px(20, 12))
	face.content_margin_left = _px(16, 8)
	face.content_margin_right = _px(16, 8)
	face.content_margin_top = _px(4, 2)
	face.content_margin_bottom = _px(4, 2)
	pill.add_theme_stylebox_override("panel", face)
	pill.add_child(_text(text, _px(18, 11.5), GOLD, UiTheme.bold_font()))
	return pill


## Part des parcelles déjà prises, visible dès la première.
func _gauge(taken: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.value = clampf(taken, 0.01, 1.0)
	bar.mouse_filter = MOUSE_FILTER_PASS
	bar.custom_minimum_size.y = _px(12, 6)
	for part: String in ["background", "fill"]:
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#111a27") if part == "background" else GOLD
		face.set_corner_radius_all(_px(6, 3))
		bar.add_theme_stylebox_override(part, face)
	return bar


func _space(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	return gap


## Voile de la maquette : sombre au centre (35 %), presque noir vers les bords (85 %).
func _draw() -> void:
	draw_texture_rect(_shade(), Rect2(Vector2.ZERO, size), false)


static var _shade_texture: GradientTexture2D


static func _shade() -> Texture2D:
	if _shade_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(5 / 255.0, 10 / 255.0, 18 / 255.0, 0.35))
		gradient.set_color(1, Color(5 / 255.0, 10 / 255.0, 18 / 255.0, 0.85))
		_shade_texture = GradientTexture2D.new()
		_shade_texture.gradient = gradient
		_shade_texture.fill = GradientTexture2D.FILL_RADIAL
		_shade_texture.fill_from = Vector2(0.5, 0.5)
		_shade_texture.fill_to = Vector2(0.5 + 0.5 * sqrt(2.0), 0.5)   # jusqu'aux coins, comme « ellipse at center »
		_shade_texture.width = 256
		_shade_texture.height = 256
	return _shade_texture
