class_name EmployeesPanel
extends Control
## Écran « Employés » : ta collection de cartes employés : affectation aux bâtiments et mise en vente (le recrutement se fait au Marché).
## Affichage pur : main.gd fournit les données (refresh) et réagit aux signaux.

signal closed()
signal market_pressed()
signal sell_pressed(employee_id: int)
signal assign_pressed(employee_id: int)
signal unassign_pressed(employee_id: int)
signal picker_chosen(choice_id: String)

var _info: Dictionary = {}
var _box: VBoxContainer
var _market_btn: Button
var _filter: String = ""
var _bar_holder: VBoxContainer
var _count_label: Label
var _picker: Control = null


func _init() -> void:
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
	outer.custom_minimum_size = Vector2(1150, 0)
	outer.add_theme_constant_override("separation", 14)
	card.add_child(outer)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	outer.add_child(top)
	top.add_child(UiIcon.make(UiIcon.Kind.PERSON, 52))
	var title: Label = UiTheme.label("EMPLOYÉS", 38, UiTheme.GOLD, 8)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	_count_label = UiTheme.label("", 28, UiTheme.TEXT_SOFT, 5)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_count_label)
	_market_btn = Button.new()
	_market_btn.custom_minimum_size = Vector2(300, 60)
	UiTheme.style_button(_market_btn, UiTheme.TEAL, 18)
	_market_btn.text = "RECRUTER AU MARCHÉ"
	_market_btn.add_theme_font_size_override("font_size", 22)
	_market_btn.pressed.connect(func() -> void: market_pressed.emit())
	top.add_child(_market_btn)
	var close := Button.new()
	close.custom_minimum_size = Vector2(64, 64)
	UiTheme.style_button(close, UiTheme.RED, 20)
	var x: UiIcon = UiIcon.make(UiIcon.Kind.CLOSE, 36)
	x.position = Vector2(14, 12)
	close.add_child(x)
	close.pressed.connect(func() -> void: closed.emit())
	top.add_child(close)

	_bar_holder = VBoxContainer.new()
	outer.add_child(_bar_holder)

	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.custom_minimum_size = Vector2(0, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_box)


## info = { count_text, can_hire, team: [employee card dicts], pool: [candidate card dicts] } ; un dict
## « carte » : {id, name, rarity, rarity_color, age, spec_name, spec_color, skills_text, wage_text, assignment,
## assigned (bool), price_text, affordable, value_text}.
func refresh(info: Dictionary) -> void:
	_info = info
	_render()


func _render() -> void:
	_count_label.text = str(_info.get("count_text", ""))
	for c in _box.get_children():
		c.queue_free()
	for c in _bar_holder.get_children():
		c.queue_free()
	var bar_filters: Array = (_info.get("filters", []) as Array).duplicate()
	bar_filters.append({"id": "manager", "name": "Managers", "color": UiTheme.GOLD})
	_bar_holder.add_child(FilterBar.build(bar_filters, _filter, func(id: String) -> void:
		_filter = id
		_render()))
	var list: Array = []
	for e in _info.get("team", []):
		if _filter == "" or (_filter == "manager" and int((e as Dictionary).get("manager_level", 0)) > 0) or str((e as Dictionary)["family"]) == _filter:
			list.append(e)
	if list.is_empty():
		_box.add_child(UiTheme.label("Aucun employé dans cette catégorie : recrute des cartes au Marché." if _filter != "" else "Aucun employé : recrute des cartes au Marché.", 22, UiTheme.TEXT_SOFT, 3))
	for e in list:
		_box.add_child(_row(e, true))


func _row(e: Dictionary, team: bool) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY_DARK, 22, 5, UiTheme.OUTLINE, false))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	card.add_child(h)
	h.add_child(UiIcon.badge(str(e["rarity"]), e["rarity_color"], 56))

	var info := VBoxContainer.new()
	info.custom_minimum_size = Vector2(430, 0)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	info.add_child(line)
	line.add_child(UiTheme.label(str(e["name"]), 26, UiTheme.TEXT, 5))
	line.add_child(UiTheme.chip(str(e["spec_name"]), e["spec_color"], 16))
	if int(e.get("manager_level", 0)) > 0:
		line.add_child(UiTheme.chip("MANAGER niv. %d" % int(e["manager_level"]), UiTheme.GOLD, 16))
	info.add_child(UiTheme.label("%d ans · %s" % [int(e["age"]), str(e["skills_text"])], 18, UiTheme.TEXT_SOFT, 3))
	if int(e.get("manager_level", 0)) > 0:
		info.add_child(UiTheme.label(str(e["bonus_text"]), 18, UiTheme.GOLD, 3))
	if team:
		info.add_child(UiTheme.label(str(e["assignment"]), 20, UiTheme.GREEN if bool(e["assigned"]) else UiTheme.ORANGE, 4))

	var id: int = int(e["id"])
	if team:
		var wage: Label = UiTheme.label(str(e["wage_text"]), 20, UiTheme.GOLD, 4)
		wage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(wage)
		h.add_child(_btn("AFFECTER", UiTheme.BLUE, 150, func() -> void: assign_pressed.emit(id)))
		if bool(e["assigned"]):
			h.add_child(_btn("LIBÉRER", UiTheme.ORANGE, 130, func() -> void: unassign_pressed.emit(id)))
		h.add_child(_btn("VENDRE", UiTheme.ORANGE, 130, func() -> void: sell_pressed.emit(id)))
	return card


func _btn(text: String, color: Color, w: float, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(w, 54)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_button(b, color, 16)
	b.text = text
	b.add_theme_font_size_override("font_size", 19)
	b.pressed.connect(cb)
	return b


## Petit menu de choix au-dessus de l'écran : choices = [[id, texte]].
func show_picker(title: String, choices: Array) -> void:
	hide_picker()
	_picker = Control.new()
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 26))
	center.add_child(card)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(620, 0)
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var t: Label = UiTheme.label(title, 30, UiTheme.GOLD, 6)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	for c in choices:
		var cid: String = str((c as Array)[0])
		v.add_child(_btn(str((c as Array)[1]), UiTheme.BLUE, 0, func() -> void:
			hide_picker()
			picker_chosen.emit(cid)))
	v.add_child(_btn("ANNULER", UiTheme.GREY, 0, hide_picker))
	add_child(_picker)


func hide_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	_picker = null
