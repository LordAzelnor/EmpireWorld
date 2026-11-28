class_name InfoPanel
extends Control
## Fenêtre générique : titre, fiches de lignes « libellé / valeur » et réglages (bascules / choix).
## Sert au profil joueur et à l'écran Paramètres. Aucun état de jeu ici : main.gd fournit les données.

signal closed()
signal setting_changed(key: String, value: Variant)
signal action_pressed(id: String)

var _box: VBoxContainer
var _title: Label


func _init(title: String = "") -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.06, 0.12, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 30))
	center.add_child(card)
	var outer := VBoxContainer.new()
	outer.custom_minimum_size = Vector2(900, 0)
	outer.add_theme_constant_override("separation", 14)
	card.add_child(outer)
	var top := HBoxContainer.new()
	outer.add_child(top)
	_title = UiTheme.label(title, 38, UiTheme.GOLD, 8)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_title)
	var close := Button.new()
	close.custom_minimum_size = Vector2(64, 64)
	UiTheme.style_button(close, UiTheme.RED, 20)
	var x: UiIcon = UiIcon.make(UiIcon.Kind.CLOSE, 36)
	x.position = Vector2(14, 12)
	close.add_child(x)
	close.pressed.connect(func() -> void: closed.emit())
	top.add_child(close)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.custom_minimum_size = Vector2(0, 520)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 12)
	scroll.add_child(_box)


func title_text() -> String:
	return _title.text


func _clear() -> void:
	for c in _box.get_children():
		c.queue_free()


func _card(title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY_DARK, 22, 5, UiTheme.OUTLINE, false))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	if title != "":
		v.add_child(UiTheme.label(title, 26, UiTheme.GOLD, 5))
	return v


## sections = [{title, rows: [[libellé, valeur], …], bar (0..1, optionnel)}]
func show_sections(sections: Array) -> void:
	_clear()
	for s in sections:
		var sd: Dictionary = s
		var v: VBoxContainer = _card(str(sd.get("title", "")))
		if sd.has("bar"):
			var bar := ProgressBar.new()
			bar.custom_minimum_size = Vector2(0, 20)
			bar.show_percentage = false
			bar.max_value = 1.0
			bar.value = float(sd["bar"])
			var bg := StyleBoxFlat.new()
			bg.bg_color = UiTheme.NAVY
			bg.set_corner_radius_all(10)
			var fg := StyleBoxFlat.new()
			fg.bg_color = UiTheme.GREEN
			fg.set_corner_radius_all(10)
			bar.add_theme_stylebox_override("background", bg)
			bar.add_theme_stylebox_override("fill", fg)
			v.add_child(bar)
		for r in sd.get("rows", []):
			var row := HBoxContainer.new()
			v.add_child(row)
			var l: Label = UiTheme.label(str(r[0]), 22, UiTheme.TEXT_SOFT, 3)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			row.add_child(UiTheme.label(str(r[1]), 22, UiTheme.TEXT, 4))
		for bt in sd.get("buttons", []):
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(0, 60)
			UiTheme.style_button(btn, bt[2] if bt.size() > 2 else UiTheme.GREEN, 16)
			btn.text = str(bt[1])
			btn.disabled = bt.size() > 3 and bool(bt[3])
			var bid: String = str(bt[0])
			btn.pressed.connect(func() -> void: action_pressed.emit(bid))
			v.add_child(btn)


## schema : GameSettings.SCHEMA ; values : GameSettings.values. Les réglages pas encore actifs sont grisés.
func show_settings(schema: Array, values: Dictionary, extra_buttons: Array = []) -> void:
	_clear()
	var v: VBoxContainer = _card("Préférences")
	for entry in schema:
		var key: String = str(entry[0])
		var available: bool = bool(entry[4])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		v.add_child(row)
		var l: Label = UiTheme.label(str(entry[1]) + ("" if available else "  (bientôt)"), 24, UiTheme.TEXT if available else UiTheme.TEXT_SOFT, 4)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		if str(entry[2]) == "bool":
			var b := Button.new()
			b.custom_minimum_size = Vector2(150, 56)
			var on: bool = bool(values.get(key, false))
			UiTheme.style_button(b, UiTheme.GREEN if on else UiTheme.GREY, 16)
			b.text = "OUI" if on else "NON"
			b.disabled = not available
			b.pressed.connect(func() -> void:
				setting_changed.emit(key, not on))
			row.add_child(b)
		else:
			for opt in entry[3]:
				var ob := Button.new()
				ob.custom_minimum_size = Vector2(130, 56)
				var cur: bool = str(values.get(key)) == str(opt[0])
				UiTheme.style_button(ob, UiTheme.BLUE if cur else UiTheme.NAVY_LIGHT, 16)
				ob.text = str(opt[1])
				ob.disabled = not available
				var val: Variant = opt[0]
				ob.pressed.connect(func() -> void: setting_changed.emit(key, val))
				row.add_child(ob)
	if not extra_buttons.is_empty():
		var v2: VBoxContainer = _card("Partie")
		for eb in extra_buttons:
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(0, 60)
			UiTheme.style_button(btn, eb[2], 18)
			btn.text = str(eb[1])
			var id: String = str(eb[0])
			btn.pressed.connect(func() -> void: action_pressed.emit(id))
			v2.add_child(btn)


## Classement : metrics = [[id, libellé]], rows = [{rank, name, value_text, sub_text, is_player, id}].
## Émet action_pressed("metric:<id>") pour changer de critère et ("player:<id>") pour ouvrir une fiche.
func show_ranking(metrics: Array, current: String, rows: Array) -> void:
	_clear()
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	for m in metrics:
		var mid: String = str(m[0])
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		UiTheme.style_button(b, UiTheme.GOLD if mid == current else UiTheme.NAVY_LIGHT, 14)
		b.text = str(m[1])
		b.add_theme_font_size_override("font_size", 20)
		b.pressed.connect(func() -> void: action_pressed.emit("metric:" + mid))
		flow.add_child(b)
	var contracts_btn := Button.new()
	contracts_btn.custom_minimum_size = Vector2(0, 52)
	UiTheme.style_button(contracts_btn, UiTheme.GREEN, 14)
	contracts_btn.text = "MES CONTRATS"
	contracts_btn.add_theme_font_size_override("font_size", 20)
	contracts_btn.pressed.connect(func() -> void: action_pressed.emit("contracts"))
	flow.add_child(contracts_btn)
	_box.add_child(flow)
	for r in rows:
		var rd: Dictionary = r
		var card := PanelContainer.new()
		var col: Color = UiTheme.NAVY_LIGHT.darkened(0.2) if bool(rd["is_player"]) else UiTheme.NAVY_DARK
		card.add_theme_stylebox_override("panel", UiTheme.box(col, 20, 5, UiTheme.GOLD if bool(rd["is_player"]) else UiTheme.OUTLINE, false))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_box.add_child(card)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		card.add_child(h)
		var rank: Label = UiTheme.label("#%d" % int(rd["rank"]), 30, UiTheme.GOLD, 6)
		rank.custom_minimum_size = Vector2(80, 0)
		h.add_child(rank)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label(str(rd["name"]), 26, UiTheme.TEXT, 5))
		v.add_child(UiTheme.label(str(rd["sub_text"]), 18, UiTheme.TEXT_SOFT, 3))
		h.add_child(UiTheme.label(str(rd["value_text"]), 26, UiTheme.GOLD, 5))
		var see := Button.new()
		see.custom_minimum_size = Vector2(120, 54)
		UiTheme.style_button(see, UiTheme.BLUE, 16)
		see.text = "FICHE"
		see.add_theme_font_size_override("font_size", 19)
		var pid: int = int(rd["id"])
		see.pressed.connect(func() -> void: action_pressed.emit("player:%d" % pid))
		h.add_child(see)
