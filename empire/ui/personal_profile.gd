extends InfoPanel
## Vue du profil personnel. Les montants, les paliers et les autorisations sont fournis par le jeu.
const Frame := preload("res://empire/ui/profile_frame.gd")
const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
const TABS := ["Empire", "Économie", "Déblocages"]

signal avatar_requested
var frame := Frame.new("Mon profil", true)
var layer := CanvasLayer.new()
var tab := 0
var filter := 0
var picker: AvatarPicker
var detail: Frame
var _model := {}
var _identity: VBoxContainer
var _side: PanelContainer
var _avatar_button: Button
var _tabs: HBoxContainer
var _content: VBoxContainer
var _positions := [0, 0, 0]
var _row_buttons := {}
var _active_step := -1


func _init() -> void:
	super("", false)
	layer.layer = 38
	add_child(layer)
	layer.add_child(frame)
	frame.dismissed.connect(closed.emit)
	var split := S.row(0)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.body.add_child(split)
	_side = S.panel(M.BAR, M.LINE, 0, 10, 8)
	split.add_child(_side)
	var left := S.col(6)
	_side.add_child(left)
	var identity_scroll := S.scroll()
	left.add_child(identity_scroll)
	_identity = S.col(4)
	S.expand(_identity)
	identity_scroll.add_child(_identity)
	_avatar_button = Frame.action("Changer d’avatar", avatar_requested.emit)
	left.add_child(_avatar_button)
	var right := S.col(0)
	S.expand(right)
	split.add_child(right)
	var nav := S.panel(M.BODY, M.LINE, 0, 8, 3)
	right.add_child(nav)
	_tabs = S.row(4)
	nav.add_child(_tabs)
	for i in TABS.size():
		var b := Frame.action(TABS[i], select_tab.bind(i), "tab")
		b.toggle_mode = true
		if UiTheme.phone_layout():
			S.expand(b)
		else:
			b.custom_minimum_size.x = 100 * D
		b.gui_input.connect(_tab_key.bind(i))
		_tabs.add_child(b)
	_scroll = S.scroll()
	right.add_child(_scroll)
	var pad := S.panel(M.INK, Color.TRANSPARENT, 0, 12, 9)
	S.expand(pad)
	_scroll.add_child(pad)
	_content = S.col(8)
	pad.add_child(_content)
	if not UiTheme.phone_layout():
		var footer := S.panel(M.BODY, M.LINE, 0, 15, 5)
		footer.add_child(S.label("Ton profil évolue avec ta compagnie.", 11, M.SOFT))
		right.add_child(footer)
	frame.resized.connect(_size_identity)
	_size_identity()


func title_text() -> String:
	return "Mon profil"


func _size_identity() -> void:
	var w := UiTheme.window_size().x
	if frame.size.x > 0:
		w *= UiTheme.modal_rect(frame.size).size.x / frame.size.x
	var target := (175 if w <= 760 else 195) if UiTheme.phone_layout() else 230
	_side.custom_minimum_size.x = minf(target, maxf(120, w * 0.33)) * D


func update_view(model: Dictionary) -> void:
	frame.set_wallet(model.cash_text, model.tokens_text)
	if _model == model:
		return
	var initial := _model.is_empty()
	var identity_changed: bool = initial or _model.identity != model.identity
	var section: String = ["empire", "economy", "steps"][tab]
	var page_changed: bool = initial or _model[section] != model[section]
	_model = model
	if identity_changed:
		_draw_identity()
	if page_changed:
		_draw_page()
	if initial:
		_tabs.get_child(0).grab_focus.call_deferred()


func _draw_identity() -> void:
	S.clear(_identity)
	var id: Dictionary = _model.identity
	var phone := UiTheme.phone_layout()
	var side := (56 if UiTheme.window_size().x <= 760 else 64) if phone else 84
	var center := CenterContainer.new()
	_identity.add_child(center)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2.ONE * side * D
	center.add_child(holder)
	var face := AvatarAtlas.badge(id.avatar, id.username, side * D)
	holder.add_child(face)
	var ring := face.get_child(0) as Panel
	ring.add_theme_stylebox_override("panel", S.box(M.CARD, M.GOLD_EDGE, side, 0))
	var name_label := S.label(id.username, 21 if phone else 27, M.GOLD, M.PLAYFAIR, true)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_identity.add_child(name_label)
	if not phone:
		var caption := S.label("COMPAGNIE", 10, M.SOFT)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_identity.add_child(caption)
	var company := S.label(id.company, 12, M.TEXT, M.POPPINS_MEDIUM, true)
	company.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_identity.add_child(company)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = (3 if phone else 12) * D
	_identity.add_child(spacer)
	_pair(_identity, "Niveau %d" % id.level, "sur %d" % id.max_level, M.GOLD)
	_identity.add_child(Frame.progress(id.xp, id.need))
	_pair(_identity, "Expérience", "%s / %s XP" % [Money.grouped(id.xp), Money.grouped(id.need)], M.SOFT, 11)
	var box := S.panel(M.RAISED, M.GOLD_EDGE, 5, 6, 4)
	_identity.add_child(box)
	_pair(box, "Bonus de vente", id.bonus, M.TEXT, 11, M.GOLD)


func _pair(parent: Control, left: String, value: String, color := M.TEXT, px := 14, value_color := M.TEXT) -> void:
	var row := S.row(4)
	parent.add_child(row)
	var title := S.label(left, px, color, M.POPPINS_MEDIUM)
	row.add_child(title)
	var number := S.label(value, px, value_color, M.POPPINS_MEDIUM, true)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(number)


func _tab_key(ev: InputEvent, from: int) -> void:
	if not ev is InputEventKey or not ev.pressed or ev.keycode not in [KEY_LEFT, KEY_RIGHT]:
		return
	var target := wrapi(from + (-1 if ev.keycode == KEY_LEFT else 1), 0, TABS.size())
	select_tab(target)
	_tabs.get_child(target).grab_focus()
	get_viewport().set_input_as_handled()


func select_tab(index: int) -> void:
	if tab != index:
		_positions[tab] = _scroll.scroll_vertical
		tab = index
		_draw_page()
		_scroll.set_deferred("scroll_vertical", _positions[index])
	else:
		_style_tabs()


func _style_tabs() -> void:
	for i in TABS.size():
		var b: Button = _tabs.get_child(i)
		Frame.segment(b, i == tab)
		if not UiTheme.phone_layout():
			b.custom_minimum_size.x = 104 * D


func _draw_page() -> void:
	var old_offset := _scroll.scroll_vertical
	S.clear(_content)
	_row_buttons.clear()
	_style_tabs()
	match tab:
		0: _empire()
		1: _economy()
		2: _unlocks()
	_scroll.set_deferred("scroll_vertical", old_offset)


func _heading(parent: Control, caption: String) -> void:
	parent.add_child(S.label(caption, 19 if UiTheme.phone_layout() else 22, M.TEXT, M.PLAYFAIR, true))


func _empire() -> void:
	_heading(_content, "Ton empire en chiffres")
	var e: Dictionary = _model.empire
	var entries := [
		["Entreprises", e.companies, UiIcon.Kind.FACTORY], ["Parcelles", e.parcels, UiIcon.Kind.MAP],
		["Bâtiments", e.buildings, UiIcon.Kind.HOME], ["Niveaux cumulés", e.levels, UiIcon.Kind.CHART],
		["Employés", e.employees, UiIcon.Kind.PERSON], ["Managers", e.managers, UiIcon.Kind.TROPHY]]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8 * D)
	grid.add_theme_constant_override("v_separation", 8 * D)
	_content.add_child(grid)
	for item: Array in entries:
		var staff: bool = item[0] == "Employés"
		var card := S.panel(Color("#253342"), M.GOLD_EDGE if staff else M.LINE, 7, 9, 6)
		S.expand(card)
		card.custom_minimum_size.y = (89 if UiTheme.phone_layout() else 109) * D
		grid.add_child(card)
		var v := S.col(2)
		card.add_child(v)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var top := S.row(2)
		v.add_child(top)
		var value := Money.grouped(item[1])
		if staff:
			value += " / %s" % Money.grouped(e.capacity)
		top.add_child(S.label(value, 24 if UiTheme.phone_layout() else 27, M.GOLD if staff else M.TEXT, M.POPPINS_SEMI, true))
		if not UiTheme.phone_layout() or UiTheme.window_size().x > 760:
			var icon := UiIcon.make(item[2], 16 * D)
			icon.modulate = M.SOFT
			icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			top.add_child(icon)
		v.add_child(S.label(item[0], 11, M.SOFT, M.POPPINS, true))
		if staff:
			v.add_child(Frame.progress(e.employees, e.capacity))
	_content.add_child(S.label("Les niveaux cumulés correspondent à la somme des niveaux de tes bâtiments.", 11, M.SOFT, M.POPPINS, true))


func _economy() -> void:
	_heading(_content, "Performance économique")
	var e: Dictionary = _model.economy
	var hero := S.panel(Color("#303c46"), M.GOLD_EDGE, 7, 12, 9)
	_content.add_child(hero)
	var row := S.row(12)
	hero.add_child(row)
	row.add_child(S.picture(M.DUCAT, 38))
	var v := S.col(1)
	S.expand(v)
	row.add_child(v)
	v.add_child(S.label("Fortune estimée", 12, M.SOFT))
	v.add_child(S.label(Money.format_short(e.fortune), 25, M.GOLD, M.POPPINS_SEMI, true))
	var cards := S.row(8)
	_content.add_child(cards)
	for item: Array in [["Trésorerie", e.cash], ["Valeur du stock", e.stock]]:
		var box := S.panel(M.BAR, M.LINE, 7, 10, 7)
		S.expand(box)
		cards.add_child(box)
		var c := S.col(3)
		box.add_child(c)
		c.add_child(S.label(item[0], 12, M.SOFT))
		c.add_child(S.label(Money.format_short(item[1]), 18, M.TEXT, M.POPPINS_SEMI, true))
	for item: Array in [["Salaires / jour", Money.format_short(e.wages)], ["Cycles de production", Money.grouped(e.cycles)]]:
		_content.add_child(M.rule())
		_pair(_content, item[0], item[1], M.TEXT, 12)
	_content.add_child(S.label("Fortune estimée = trésorerie + valeur du stock.", 11, M.SOFT, M.POPPINS, true))


func _unlocks() -> void:
	var row := S.row(8)
	_content.add_child(row)
	_heading(row, "Déblocages par niveau")
	var options := OptionButton.new()
	options.add_theme_font_override("font", M.POPPINS)
	options.add_theme_font_size_override("font_size", 12 * D)
	var menu := options.get_popup()
	menu.add_theme_font_override("font", M.POPPINS)
	menu.add_theme_font_size_override("font_size", 12 * D)
	menu.add_theme_stylebox_override("panel", S.box(M.BAR, M.LINE, 5, 6, 2))
	menu.add_theme_stylebox_override("hover", S.box(M.RAISED, M.GOLD_EDGE, 4))
	menu.add_theme_color_override("font_color", M.TEXT)
	menu.add_theme_color_override("font_hover_color", M.GOLD)
	options.custom_minimum_size = Vector2(130, 44) * D
	for style: String in ["normal", "pressed", "hover", "hover_pressed"]:
		options.add_theme_stylebox_override(style, S.box(M.BAR, M.LINE, 5, 8))
	for name_text: String in ["À venir", "Tous les paliers", "Atteints"]:
		options.add_item(name_text)
	UiTheme.dress_options(options, 12 * D)
	menu.add_theme_constant_override("v_separation", 32 * D)
	options.select(filter)
	options.accessibility_name = "Filtrer les déblocages"
	row.add_child(options)
	var rows := S.col(7)
	_content.add_child(rows)
	options.item_selected.connect(func(index: int) -> void:
		filter = index
		_scroll.scroll_vertical = 0
		_draw_steps(rows))
	_draw_steps(rows)


func _draw_steps(rows: VBoxContainer) -> void:
	S.clear(rows)
	_row_buttons.clear()
	for step: Dictionary in _model.steps:
		if (filter == 0 and step.state != "todo") or (filter == 2 and step.state == "todo"):
			continue
		var b := Frame.action("", show_step.bind(step))
		b.add_theme_stylebox_override("normal", S.box(M.BAR, M.GOLD_EDGE if step.state == "current" else M.LINE, 7, 0))
		rows.add_child(b)
		_row_buttons[step.level] = b
		var margin := MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for edge: String in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + edge, 8 * D)
		b.add_child(margin)
		var h := S.row(10)
		margin.add_child(h)
		var circle := S.panel(M.CARD, M.LINE, 22)
		circle.custom_minimum_size = Vector2.ONE * 40 * D
		circle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(circle)
		var num := S.label(str(step.level), 18, M.GOLD if step.state == "current" else M.TEXT, M.POPPINS_SEMI)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		circle.add_child(num)
		var v := S.col(2)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		S.expand(v)
		h.add_child(v)
		v.add_child(S.label(step.items[0], 13, M.TEXT, M.POPPINS_MEDIUM, true))
		v.add_child(S.label("+ %d autres déblocages" % (step.items.size() - 1) if step.items.size() > 1 else "Voir le détail du palier", 11, M.SOFT, M.POPPINS, true))
		var status: String = {"current":"Palier atteint", "done":"Débloqué", "todo":"À venir"}[step.state]
		h.add_child(S.label(status, 11, M.SOFT))
		h.add_child(S.picture(UiIcon.atlas_texture(UiIcon.Kind.NEXT), 12))
		b.accessibility_name = "Niveau %d · %s · %s" % [step.level, step.items[0], status]
		for child: Control in b.find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.custom_minimum_size.y = 64 * D
		margin.minimum_size_changed.connect(func() -> void:
			b.custom_minimum_size.y = maxf(64 * D, margin.get_combined_minimum_size().y))
	if _row_buttons.is_empty():
		rows.add_child(S.label("Tous les paliers sont atteints." if filter == 0 else "Aucun palier atteint.", 14, M.SOFT))


func show_step(step: Dictionary) -> void:
	if is_instance_valid(detail) or is_instance_valid(picker):
		return
	_active_step = step.level
	detail = Frame.new("Niveau %d" % step.level)
	layer.add_child(detail)
	frame.hide()
	var sc := S.scroll()
	detail.body.add_child(sc)
	var pad := S.panel(M.INK, Color.TRANSPARENT, 0, 16, 12)
	S.expand(pad)
	sc.add_child(pad)
	var list := S.col(8)
	pad.add_child(list)
	list.add_child(S.label("Ce palier sera accessible en atteignant ce niveau." if step.state == "todo" else "Palier atteint par ta compagnie.", 13, M.SOFT, M.POPPINS, true))
	for item: String in step.items:
		list.add_child(S.label(item, 15, M.TEXT, M.POPPINS, true))
	detail.dismissed.connect(close_top)
	detail.close.grab_focus.call_deferred()


func show_picker(current: int, can_remove: bool, pseudo: String) -> AvatarPicker:
	if is_instance_valid(picker):
		return picker
	picker = AvatarPicker.new()
	layer.add_child(picker)
	frame.hide()
	picker.closed.connect(func() -> void:
		picker = null
		frame.show()
		_avatar_button.grab_focus.call_deferred())
	picker.open(current, can_remove, pseudo, true)
	return picker


func close_top() -> void:
	if is_instance_valid(picker):
		picker.close_dialog()
	elif is_instance_valid(detail):
		detail.hide()
		detail.queue_free()
		detail = null
		frame.show()
		var opener: Control = _row_buttons.get(_active_step, _tabs.get_child(tab))
		opener.grab_focus.call_deferred()
	else:
		closed.emit()
