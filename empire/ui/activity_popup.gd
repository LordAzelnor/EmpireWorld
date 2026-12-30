class_name ActivityPopup
extends NightPopup
## « Productions » et « Ventes » : ce qui tourne, puis les lignes libres. Toucher une ligne ouvre son bâtiment.

signal chosen(row: Dictionary)
signal parcels_requested()

var sales := false
var _rows: Array = []
var _shown := ""                  # lignes affichées : les mêmes sont mises à jour sur place
var _parts: Array = []            # par ligne : {medal, time}
var _places: Dictionary


func _init(for_sales: bool, rows: Array, places: Dictionary, anchor: Control, hud: Hud) -> void:
	super("Ventes" if for_sales else "Productions", 420.0, anchor, hud)
	sales = for_sales
	_rows = rows
	_places = places


func refresh(rows: Array) -> void:
	_rows = rows
	if _signature() != _shown:
		var at := _scroll.scroll_vertical
		_fill(_k)
		_scroll.set_deferred("scroll_vertical", at)
		return
	_update()


func _signature() -> String:
	return "|".join(_rows.map(func(row: Dictionary) -> String: return ActivityFeed.key(row) + ":%d" % row.get("total", 0)))


func _fill(k: float) -> void:
	_shown = _signature()
	_parts.clear()
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	if _rows.is_empty():
		_fill_empty(k)
		return
	var small := UiNight.phone()
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		if i > 0:
			var rule := ColorRect.new()
			rule.color = Color(1, 1, 1, 0.055)
			rule.custom_minimum_size.y = maxf(1.0, k)
			rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
			body.add_child(rule)
		var free: bool = row.kind == "free"
		var number := "%s %d libre" % ["Rayon" if sales else "Ligne", int(row.line) + 1]
		var title: String = number if free else ActivityFeed.amount(maxi(int(row.total), 1), row.name) if int(row.total) > 0 else str(row.name)
		var place := "%s, %s" % [row.building, _places.get(int(row.parcel), "")]
		var button := Button.new()
		button.name = "Line_%d_%d" % [row.building_id, row.line]
		button.custom_minimum_size.y = (52.0 if small else 65.0) * k
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			button.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 12.0 * k))
		button.add_theme_stylebox_override("focus", UiNight.focus(k, 10.0 * k))
		button.pressed.connect(func() -> void: chosen.emit(row))
		body.add_child(button)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", roundi((10.0 if small else 13.0) * k))
		button.add_child(line)
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_right = -2.0 * k
		var medal := NightMedallion.make((38.0 if small else 46.0) * k, (2.5 if small else 3.0) * k, k)
		line.add_child(medal)
		var words := VBoxContainer.new()
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_theme_constant_override("separation", roundi(-2.0 * k))
		line.add_child(words)
		for text: Label in [UiNight.label(title, (14.0 if small else 16.0) * k, UiNight.TEXT, UiNight.SEMI), UiNight.label(place, (12.0 if small else 14.0) * k, UiNight.SOFT)]:
			text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			words.add_child(text)
		var time := UiNight.label("Vendre" if sales else "Produire", (14.0 if small else 16.0) * k, UiNight.GOLD if free else UiNight.TEXT, UiNight.MEDIUM if free else UiNight.SEMI)
		line.add_child(time)
		button.accessibility_name = "%s, %s, %s" % [title, place, time.text]
		_parts.append({"medal": medal, "time": time})
	_update()


func _update() -> void:
	var coming := 0
	var running := 0
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var medal: NightMedallion = _parts[i].medal
		if row.kind == "free":
			medal.show_free()
			continue
		running += 1
		coming += int(row.get("cents", 0))
		medal.show_lot(ParcelArtCatalog.texture(row.product), row.ratio, UiNight.SELL if sales else UiNight.MAKE)
		(_parts[i].time as Label).text = ActivityFeed.time(row)
	if _rows.is_empty():
		return
	if sales:
		set_subtitle("%s ducats à venir" % Money.amount(coming) if running > 0 else "Aucune vente en cours")
	else:
		set_subtitle(ActivityFeed.unit(running, "ligne", "lignes") + " en marche" if running > 0 else "Aucune ligne en marche")


## Aucun bâtiment de ce type : dire quoi faire.
func _fill_empty(k: float) -> void:
	body.add_theme_constant_override("separation", roundi(12.0 * k))
	var text := UiNight.label("Construis un commerce sur une de tes parcelles pour vendre en rayon." if sales else "Construis un bâtiment sur une de tes parcelles pour lancer une production.", (13.0 if UiNight.phone() else 15.0) * k, UiNight.SOFT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(text)
	body.add_child(UiNight.button("Voir mes parcelles", "gold", k, func() -> void: parcels_requested.emit()))
