extends InfoPanel
## Fenêtre « Mon profil » : l'avatar et l'expérience à gauche ; Empire, Économie ou Déblocages à droite. Les montants, les paliers et
## les autorisations sont fournis par le jeu.

signal avatar_requested()

const TABS := [["empire", "Empire"], ["economy", "Économie"], ["steps", "Déblocages"]]
const FILTERS := [["todo", "À venir"], ["all", "Tous"], ["done", "Atteints"]]
const STATES := {"current": "Palier atteint", "done": "Débloqué", "todo": "À venir"}

var window := NightWindow.new()
var tab := "empire"
var filter := "todo"
var picker: AvatarPicker
var detail: NightDialog
var _model := {}
var _identity: VBoxContainer
var _content: VBoxContainer
var _avatar_button: Button
var _positions := {}
var _row_buttons := {}            # niveau → bouton de la ligne
var _active_step := -1


func _init() -> void:
	super("", false)
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(select_tab)
	window.refit.connect(_rebuild)
	window.set_scrolling(false)
	window.split(false)


func title_text() -> String:
	return "Mon profil"


func update_view(model: Dictionary) -> void:
	if _model == model:
		return
	var initial := _model.is_empty()
	var changed: bool = not initial and _model.identity != model.identity
	var page_changed: bool = not initial and _model[tab] != model[tab]
	_model = model
	if initial:
		_rebuild()
		return
	if changed:
		_draw_identity()
	if page_changed:
		_draw_page()


func _rebuild() -> void:
	if _model.is_empty():
		return
	var k := window.k
	window.setup("Mon profil", "", TABS, tab)
	window.clear()
	var halves := HBoxContainer.new()
	halves.size_flags_vertical = SIZE_EXPAND_FILL
	halves.add_theme_constant_override("separation", roundi(NightKit.px(40.0, 22.0) * k))
	window.left.add_child(halves)
	_identity = NightKit.column(NightKit.px(6.0, 1.0) * k)
	_identity.alignment = BoxContainer.ALIGNMENT_CENTER
	_identity.size_flags_stretch_ratio = 0.72
	halves.add_child(_identity)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	UiTheme.touch_scroll(_scroll)
	NightKit.dress_scroll(_scroll, k)
	halves.add_child(_scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = SIZE_EXPAND_FILL
	pad.size_flags_vertical = SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", roundi(NightKit.px(16.0, 10.0) * k))
	_scroll.add_child(pad)
	_content = NightKit.column()
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	pad.add_child(_content)
	_draw_identity()
	_draw_page()


static func _centred(text: String, size_px: float, color := UiNight.SOFT, face: Font = UiNight.POPPINS) -> Label:
	var made := NightKit.paragraph(text, size_px, color, face)
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return made


func _draw_identity() -> void:
	var k := window.k
	var had := is_instance_valid(_avatar_button) and _avatar_button.has_focus()
	NightWindow.clear_box(_identity)
	var id: Dictionary = _model.identity
	var seal := NightKit.Seal.person(NightKit.px(176.0, 104.0) * k, AvatarAtlas.texture(int(id.avatar)), str(id.username))
	seal.show_ring(float(id.xp) / maxf(float(id.need), 1.0) if int(id.need) > 0 else 1.0)
	seal.size_flags_horizontal = SIZE_SHRINK_CENTER
	_identity.add_child(seal)
	_identity.add_child(NightKit.gap(NightKit.px(6.0, 1.0) * k))
	_identity.add_child(_centred(str(id.username), NightKit.px(34.0 if str(id.username).length() < 18 else 24.0, 24.0 if str(id.username).length() < 18 else 17.0) * k, UiNight.TEXT, UiNight.PLAYFAIR))
	if str(id.company) != str(id.username):
		_identity.add_child(_centred(str(id.company), NightKit.px(15.0, 12.0) * k))
	_identity.add_child(_centred("Niveau %d sur %d" % [id.level, id.max_level], NightKit.px(17.0, 14.0) * k, UiNight.GOLD_LIGHT, UiNight.MEDIUM))
	_identity.add_child(_centred("%s sur %s points d’expérience" % [Money.grouped(id.xp), Money.grouped(id.need)] if int(id.need) > 0 else "Niveau le plus haut atteint", NightKit.px(14.0, 12.0) * k))
	_identity.add_child(NightKit.gap(NightKit.px(12.0, 2.0) * k))
	_avatar_button = NightKit.small_button(k, "Changer d’avatar", "people", avatar_requested.emit)
	_avatar_button.size_flags_horizontal = SIZE_SHRINK_CENTER
	_identity.add_child(_avatar_button)
	if had:
		_avatar_button.grab_focus.call_deferred(true)


func select_tab(id: String) -> void:
	if tab == id:
		return
	_positions[tab] = _scroll.scroll_vertical
	tab = id
	window.setup("Mon profil", "", TABS, tab)
	_draw_page()
	_scroll.set_deferred("scroll_vertical", _positions.get(id, 0))


func _draw_page() -> void:
	var kept := _scroll.scroll_vertical
	NightWindow.clear_box(_content)
	_row_buttons.clear()
	_content.alignment = BoxContainer.ALIGNMENT_BEGIN if tab == "steps" else BoxContainer.ALIGNMENT_CENTER
	match tab:
		"empire": _empire()
		"economy": _economy()
		"steps": _unlocks()
	_scroll.set_deferred("scroll_vertical", kept)


func _empire() -> void:
	var k := window.k
	var e: Dictionary = _model.empire
	_content.add_child(NightKit.heading(k, "Ton empire"))
	var facts := NightKit.Facts.new(k)
	_content.add_child(facts)
	facts.add("Entreprises", Money.grouped(e.companies))
	facts.add("Parcelles", Money.grouped(e.parcels))
	facts.add("Bâtiments", Money.grouped(e.buildings))
	facts.add("Niveaux de bâtiments cumulés", Money.grouped(e.levels))
	facts.add("Employés", Money.grouped(e.employees), UiNight.TEXT, null, "sur " + Money.grouped(e.capacity))
	facts.add("Managers", Money.grouped(e.managers))
	facts.add("Bonus de vente", str(_model.identity.bonus), UiNight.MAKE)
	facts.add("Valeur des entreprises", Money.amount(int(e.value), true), UiNight.TEXT, NightKit.DUCAT)


func _economy() -> void:
	var k := window.k
	var e: Dictionary = _model.economy
	_content.add_child(UiNight.label("Fortune estimée", NightKit.px(15.0, 13.0) * k, UiNight.SOFT))
	var fortune := NightKit.coin_label(FinanceReport.money(int(e.fortune)), NightKit.px(34.0, 24.0) * k, UiNight.GOLD_LIGHT, k)
	fortune.name = "Fortune"
	_content.add_child(fortune)
	_content.add_child(NightKit.gap(NightKit.px(14.0, 4.0) * k))
	var facts := NightKit.Facts.new(k)
	_content.add_child(facts)
	facts.add("Trésorerie", FinanceReport.money(int(e.cash)), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Valeur du stock", FinanceReport.money(int(e.stock)), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Salaires par jour", FinanceReport.money(int(e.wages)), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Cycles de production", Money.grouped(e.cycles))
	_content.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	_content.add_child(NightKit.paragraph("La fortune estimée réunit ta trésorerie, les ducats réservés aux enchères et la valeur de ton stock.", NightKit.px(14.0, 12.0) * k))


func _unlocks() -> void:
	var k := window.k
	var bar := HBoxContainer.new()
	_content.add_child(bar)
	var pills := NightKit.pill_row(k, FILTERS, filter, _set_filter)
	pills.name = "Filters"
	bar.add_child(pills)
	for i in FILTERS.size():
		pills.get_child(i).name = FILTERS[i][0]
	_content.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	_content.add_child(list)
	for step: Dictionary in _model.steps:
		if (filter == "todo" and step.state != "todo") or (filter == "done" and step.state == "todo"):
			continue
		var place := NightKit.Seal.place(NightKit.px(46.0, 40.0) * k, int(step.level), step.state != "todo")
		var more: int = step.items.size() - 1
		var row := NightKit.Row.new(k, place, str(step.items[0]), "et " + ActivityFeed.unit(more, "autre déblocage", "autres déblocages") if more > 0 else "")
		row.show_value("", STATES[step.state])
		row.button.accessibility_name = "Niveau %d, %s" % [step.level, row.button.accessibility_name]
		row.pressed.connect(show_step.bind(step))
		list.add_child(row)
		_row_buttons[int(step.level)] = row.button
	if _row_buttons.is_empty():
		_content.add_child(NightKit.empty(k, "trophy", "Tout est débloqué" if filter == "todo" else "Aucun palier atteint",
			"Tu as atteint tous les paliers." if filter == "todo" else "Gagne de l’expérience pour monter de niveau."))


func _set_filter(id: String) -> void:
	filter = id
	_scroll.scroll_vertical = 0
	_draw_page()


## Tout ce qu'un palier débloque.
func show_step(step: Dictionary) -> void:
	if is_instance_valid(detail) or is_instance_valid(picker):
		return
	_active_step = int(step.level)
	detail = NightDialog.new("Niveau %d" % int(step.level), "Accessible en atteignant ce niveau" if step.state == "todo" else "Palier atteint par ta compagnie", 460.0, func(dialog: NightDialog) -> void:
		for item: String in step.items:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", roundi(10.0 * dialog.k))
			var mark := UiNight.icon("checks" if step.state != "todo" else "lock", 18.0 * dialog.k, UiNight.MAKE if step.state != "todo" else UiNight.PALE)
			mark.size_flags_vertical = SIZE_SHRINK_CENTER
			line.add_child(mark)
			line.add_child(NightKit.paragraph(item, NightKit.px(16.0, 14.0) * dialog.k, UiNight.TEXT))
			dialog.body.add_child(line))
	add_child(detail)
	detail.dismissed.connect(close_top)


func show_picker(current: int, can_remove: bool, pseudo: String) -> AvatarPicker:
	if is_instance_valid(picker):
		return picker
	picker = AvatarPicker.new()
	add_child(picker)
	window.hide()
	picker.closed.connect(func() -> void:
		picker = null
		window.show()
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
		var opener: Control = _row_buttons.get(_active_step, window.tab_button(tab))
		opener.grab_focus.call_deferred()
	else:
		closed.emit()
