class_name InfoPanel
extends Control
## Fenêtre générique : titre, fiches de lignes « libellé / valeur » et réglages (bascules / choix).
## Sert au profil joueur et à l'écran Paramètres. Aucun état de jeu ici : main.gd fournit les données.

signal closed()
signal setting_changed(key: String, value: Variant)
signal action_pressed(id: String)

const RankingView := preload("res://empire/ui/ranking_view.gd")

var ranking: RankingView

## Pictogramme de l'en-tête selon le titre ; un bâtiment par défaut.
const TITLE_ICONS := {"Mes parcelles": "pin", "Énergie": "bolt", "Accélérer": "clock", "Devis de travaux": "pick", "Confirmer les travaux": "pick",
	"Enchère foncière": "coin", "Céder ce terrain nu": "coin", "Profil": "people"}

var body_width := 620.0   # largeur du contenu, en pixels d'écran
var min_body := 0.0       # hauteur minimale du contenu, en pixels d'écran

var _box: VBoxContainer
var _title: Label
var _scroll: ScrollContainer
var _outer: VBoxContainer
var _head: HBoxContainer
var _card_frame: PanelContainer


func _init(title: String = "", standard_layout: bool = true) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not standard_layout:
		return
	if title == "Classement":
		ranking = RankingView.new()
		add_child(ranking)
		ranking.action_pressed.connect(action_pressed.emit)
		ranking.closed.connect(closed.emit)
		return
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(closed.emit)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var unit := UiTheme.panel_unit(UiTheme.view_size())
	var phone := UiTheme.phone_layout() or UiTheme.compact_mode()
	_card_frame = PanelContainer.new()
	dim.panel = _card_frame
	var frame := UiTheme.window_frame(unit)
	frame.set_content_margin_all(maxi(1, roundi(unit)))
	_card_frame.add_theme_stylebox_override("panel", frame)
	center.add_child(_card_frame)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 0)
	_card_frame.add_child(stack)
	var bar := UiTheme.window_header(title, TITLE_ICONS.get(title, "building"), unit, phone, closed.emit)
	stack.add_child(bar)
	_head = bar.get_child(0)
	_title = _head.get_node("Title")
	var inset := MarginContainer.new()
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, roundi((10 if phone else UiTheme.PC.padding) * unit))
	stack.add_child(inset)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", roundi(8 * unit))
	inset.add_child(outer)
	_outer = outer
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_scroll = scroll
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", roundi(8 * unit))
	scroll.add_child(_box)
	UiTheme.mobile_fit(inset)   # téléphone en paysage : texte lisible, boutons au format du doigt (sans effet sur grand écran)
	_box.minimum_size_changed.connect(fit, CONNECT_DEFERRED)
	outer.minimum_size_changed.connect(fit, CONNECT_DEFERRED)
	resized.connect(fit)
	fit.call_deferred()


## La fenêtre suit son contenu, entre `min_body` et la place disponible ; au-delà, le contenu défile.
func fit() -> void:
	if not is_instance_valid(_card_frame) or size.x < 1:
		return
	var room := UiTheme.modal_rect(size)
	var unit := UiTheme.panel_unit(size)
	var others := _card_frame.get_combined_minimum_size().y - _scroll.custom_minimum_size.y
	var tallest := maxf(room.size.y - others, 60 * unit)
	_scroll.custom_minimum_size.y = clampf(_box.get_combined_minimum_size().y, minf(min_body * unit, tallest), tallest)
	_outer.custom_minimum_size.x = minf(body_width * unit, room.size.x - 2 * (UiTheme.PC.padding + 1) * unit)


func _initials(company: String) -> String:
	var letters := ""
	for word in company.split(" ",false):
		letters += word.left(1).to_upper()
		if letters.length() >= 2:
			break
	return letters


func form_card(title: String) -> VBoxContainer:
	_clear()
	return _card(title)


func title_text() -> String:
	return "Classement" if ranking != null else _title.text


func _clear() -> void:
	for c in _box.get_children():
		c.queue_free()


func _card(title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.a_box(Color("#263446"), UiTheme.A_BORDER, 0, UiTheme.sp(8), UiTheme.sp(12) if UiTheme.compact_mode() else 18))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	if title != "":
		var heading := UiTheme.label(title, UiTheme.fs(21, 13), UiTheme.GOLD, 0)
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(heading)
	return v


## sections = [{title, rows: [[libellé, valeur], …], bar (0..1, optionnel)}]
func show_sections(sections: Array) -> void:
	if ranking != null:
		ranking.show_profile(sections[0])
		return
	_clear()
	for s in sections:
		var sd: Dictionary = s
		var is_identity: bool = sd.has("company_name")
		var v: VBoxContainer = _card("" if is_identity else str(sd.get("title", "")))
		if is_identity:
			# Avatar rond à gauche, pseudo en grand à sa droite.
			var head := HBoxContainer.new()
			head.add_theme_constant_override("separation", 20)
			v.add_child(head)
			if sd.get("logo") is Texture2D:
				var picture := TextureRect.new()
				picture.texture = sd.logo
				picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				picture.custom_minimum_size = Vector2(96, 96)
				var round_mat := ShaderMaterial.new()
				round_mat.shader = preload("res://empire/ui/rank_banners/avatar_rond.gdshader")
				picture.material = round_mat
				head.add_child(picture)
			else:
				var ini: Label = UiTheme.label(_initials(str(sd.company_name)), 40, UiTheme.GOLD)
				ini.custom_minimum_size = Vector2(96, 96)
				ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				head.add_child(ini)
			var name_label: Label = UiTheme.label(str(sd.get("title", "")), 48, UiTheme.GOLD, 6)
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			head.add_child(name_label)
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
		if sd.has("timeline"):
			_add_timeline(v, sd["timeline"])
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
			if str(bt[0]).begins_with("message:"):
				btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, UiTheme.tap())
				btn.add_theme_font_size_override("font_size", UiTheme.fs(22, 15))
			btn.disabled = bt.size() > 3 and bool(bt[3])
			var bid: String = str(bt[0])
			btn.pressed.connect(func() -> void: action_pressed.emit(bid))
			v.add_child(btn)


## Frise chronologique à défilement horizontal. steps = [{label, items: [texte…], state: "done"|"current"|"todo"}]
func _add_timeline(v: VBoxContainer, steps: Array) -> void:
	var sc := ScrollContainer.new()
	UiTheme.touch_scroll(sc)
	sc.custom_minimum_size = Vector2(0, 360)
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	v.add_child(sc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	sc.add_child(row)
	var cur_x: float = 0.0
	var colw: float = 310.0
	for i in steps.size():
		var st: Dictionary = steps[i]
		var state: String = str(st.get("state", "todo"))
		if state == "current":
			cur_x = float(i) * colw
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(colw, 0)
		col.add_theme_constant_override("separation", 12)
		row.add_child(col)
		# rail + pastille du niveau
		var rail := Control.new()
		rail.custom_minimum_size = Vector2(colw, 76)
		col.add_child(rail)
		var done: bool = state != "todo"
		var line := ColorRect.new()
		line.color = UiTheme.GREEN if done and state != "current" else UiTheme.OUTLINE
		line.position = Vector2(0 if i > 0 else colw / 2.0, 34)
		line.size = Vector2(colw if i > 0 and i < steps.size() - 1 else colw / 2.0, 8)
		if i > 0 and i == steps.size() - 1:
			line.size.x = colw / 2.0
		rail.add_child(line)
		var dot := PanelContainer.new()
		var dc: Color = UiTheme.GOLD if state == "current" else (UiTheme.GREEN if done else UiTheme.NAVY)
		dot.add_theme_stylebox_override("panel", UiTheme.box(dc, 38, 5, UiTheme.OUTLINE, false))
		dot.custom_minimum_size = Vector2(76, 76)
		dot.position = Vector2(colw / 2.0 - 38.0, 0)
		rail.add_child(dot)
		var num: Label = UiTheme.label(str(st.get("label", "")), 28, Color.WHITE if state != "current" else UiTheme.NAVY_DARK, 4)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		num.size = Vector2(76, 76)
		dot.add_child(num)
		# déblocages
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY if done else UiTheme.NAVY_DARK, 18, 4, UiTheme.OUTLINE, false))
		card.custom_minimum_size = Vector2(colw - 28.0, 0)
		var wrap := MarginContainer.new()
		wrap.add_theme_constant_override("margin_left", 14)
		wrap.add_theme_constant_override("margin_right", 14)
		col.add_child(wrap)
		wrap.add_child(card)
		var iv := VBoxContainer.new()
		iv.add_theme_constant_override("separation", 8)
		card.add_child(iv)
		for it in st.get("items", []):
			var l: Label = UiTheme.label("• " + str(it), 19, UiTheme.TEXT if done else UiTheme.TEXT_SOFT, 3)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(colw - 70.0, 0)
			iv.add_child(l)
	var target: float = maxf(cur_x - colw, 0.0)
	sc.set_deferred("scroll_horizontal", int(target))
	get_tree().process_frame.connect(func() -> void: sc.scroll_horizontal = int(target), CONNECT_ONE_SHOT)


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


func show_ranking(metrics: Array, current: String, rows: Array) -> void:
	ranking.show_ranking(metrics, current, rows)
