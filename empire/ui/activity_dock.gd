class_name ActivityDock
extends Button
## Extrémité de la barre du bas : productions à gauche, ventes à droite. Sur PC, les trois lignes qui finissent en premier ;
## sur téléphone, la première. Mise à jour sur place, sans reconstruire la barre.

const MOST := 3

var sales := false

var _row := HBoxContainer.new()
var _words := VBoxContainer.new()
var _strip := HBoxContainer.new()  # médaillons
var _title: Label
var _note: Label
var _medals: Array = []           # [{box, medal, time}]
var _small := false
var _room := MOST                 # médaillons qui tiennent dans la largeur
var _words_room := 0.0            # place du texte à côté d'un médaillon
var _lots: Array = []
var _free := 0


func _init(for_sales: bool) -> void:
	sales = for_sales
	name = "SalesDock" if sales else "ProductionDock"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.alignment = BoxContainer.ALIGNMENT_END if sales else BoxContainer.ALIGNMENT_BEGIN
	add_child(_row)
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.alignment = BoxContainer.ALIGNMENT_CENTER
	_title = UiNight.label("Ventes" if sales else "Productions", 15.0)
	_note = UiNight.label("", 13.0)
	for text: Label in [_title, _note]:
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if sales else HORIZONTAL_ALIGNMENT_LEFT
		_words.add_child(text)
	for i in MOST:
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", 0)
		var medal := NightMedallion.make(39.0, 3.0, 1.0)
		var time := UiNight.label("", 12.0, UiNight.TEXT, UiNight.MEDIUM)
		time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(medal)
		box.add_child(time)
		_strip.add_child(box)
		_medals.append({"box": box, "medal": medal, "time": time})
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(_strip)
	_row.add_child(_words)
	focus_mode = Control.FOCUS_ALL


## `u` : unité de la barre ; `margin` : marge extérieure ; `width` : place entre le bord et les onglets.
func fit(u: float, small: bool, margin: float, width: float) -> void:
	_small = small
	# Sur PC le texte est contre le bord ; sur téléphone, c'est le médaillon.
	_row.move_child(_words, 0 if small == sales else -1)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else Color(1, 1, 1, 0.035), 0.0))
	var ring := UiNight.focus(u, 8.0 * u)
	ring.set_expand_margin_all(-3.0 * u)
	add_theme_stylebox_override("focus", ring)
	_row.add_theme_constant_override("separation", roundi((8.0 if small else 16.0) * u))
	_strip.add_theme_constant_override("separation", roundi(10.0 * u))
	_row.offset_left = 4.0 * u if sales else margin
	_row.offset_right = -margin if sales else -4.0 * u
	_words.add_theme_constant_override("separation", 0 if small else roundi(-1.0 * u))
	UiNight.dress_label(_title, (14.0 if small else 15.0) * u, UiNight.TEXT, UiNight.SEMI)
	UiNight.dress_label(_note, (12.0 if small else 13.0) * u, UiNight.SOFT, UiNight.POPPINS)
	for part: Dictionary in _medals:
		(part.medal as NightMedallion).resize((38.0 if small else 39.0) * u, (2.5 if small else 3.0) * u, u)
		UiNight.dress_label(part.time, 12.0 * u, UiNight.TEXT, UiNight.MEDIUM)
		part.time.add_theme_constant_override("line_spacing", 0)
		part.time.custom_minimum_size.y = 15.0 * u
		part.time.clip_text = false
		(part.box as Control).custom_minimum_size.x = (38.0 if small else 50.0) * u
	var medal := (38.0 if small else 50.0) * u
	_words_room = width - margin - medal - (12.0 if small else 20.0) * u
	var words := maxf(_text_width(_title, "Productions"), _text_width(_note, "99 lignes libres"))
	_room = 1 if small else clampi(floori((_words_room - words) / (60.0 * u)) + 1, 1, MOST)
	_show()


func _text_width(target: Label, text: String) -> float:
	return target.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, target.get_theme_font_size("font_size")).x


## Lignes de la société : `rows` vient d'ActivityFeed.all, la fin la plus proche d'abord.
func set_rows(rows: Array) -> void:
	_lots = rows.filter(func(row: Dictionary) -> bool: return row.kind != "free")
	_free = rows.size() - _lots.size()
	_show()


func _show() -> void:
	var lots := mini(_lots.size(), _room)
	for i in MOST:
		var part: Dictionary = _medals[i]
		# Rien ne tourne : une ligne libre invite à produire ou à vendre.
		part.box.visible = i < maxi(lots, 1)
		part.time.visible = i < lots and not _small
		if i < lots:
			var lot: Dictionary = _lots[i]
			part.medal.show_lot(ParcelArtCatalog.texture(lot.product), lot.ratio, UiNight.SELL if sales else UiNight.MAKE)
			_put(part.time, ActivityFeed.time(lot).trim_prefix("En "))
		elif i == 0:
			part.medal.show_free()
	var caption := "Ventes" if sales else "Productions"
	var note := ""
	if _small:
		_put(_title, ActivityFeed.time(_lots[0]) if lots > 0 else caption)
		note = ActivityFeed.unit(_free, "libre", "libres") if _free > 0 else ("Ventes" if sales else "En cours") if lots > 0 else "Construire"
	else:
		_put(_title, caption)
		note = ActivityFeed.unit(_free, "rayon libre" if sales else "ligne libre", "rayons libres" if sales else "lignes libres") if _free > 0 else "Tout tourne" if lots > 0 else ("Construis un commerce" if sales else "Construis un bâtiment")
	_put(_note, note)
	_words.visible = maxf(_text_width(_title, _title.text), _text_width(_note, note)) <= _words_room
	_note.add_theme_color_override("font_color", UiNight.SOFT if _free == 0 and lots > 0 else UiNight.GOLD)
	var spoken := "%s, %s" % [caption, ("%d en cours, " % _lots.size() if lots > 0 else "") + note]
	if accessibility_name != spoken:
		accessibility_name = spoken
		tooltip_text = "Voir les ventes en cours" if sales else "Voir les productions en cours"


func _put(target: Label, text: String) -> void:
	if target.text != text:
		target.text = text
