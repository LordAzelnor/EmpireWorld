class_name EmployeesPanel
extends VBoxContainer
## Écran « Employés » : ta collection de cartes employés : affectation aux bâtiments et mise en vente (le recrutement se fait au Marché).
## Affichage pur : main.gd fournit les données (refresh) et réagit aux signaux.

const S := preload("res://empire/ui/management_style.gd")

signal closed()
signal market_pressed()
signal sell_pressed(employee_id: int)
signal assign_pressed(employee_id: int)
signal unassign_pressed(employee_id: int)
signal picker_chosen(choice_id: String)
signal train_pressed(employee_id: int)                 # ouvre la fiche « Former »
signal train_confirmed(employee_id: int, skill: String)   # lance la formation de la compétence choisie

var _info: Dictionary = {}
var _box: VBoxContainer
var _market_btn: Button
var _filter: String = ""
var _bar_holder: HFlowContainer
var _count_label: Label
var _picker: Control = null
var _training: Control = null
var _train_info: Dictionary = {}
var _train_skill: String = ""


var overlay_host: Control

func _init(host: Control) -> void:
	overlay_host = host
	add_theme_constant_override("separation", 8 * S.D)
	var top := S.row(5)
	add_child(top)
	top.add_child(S.label("Mon effectif", 15, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI))
	_count_label = S.label("", 12, ScreenModal.SOFT, ScreenModal.POPPINS, true)
	top.add_child(_count_label)
	_market_btn = S.button("Recruter au marché", market_pressed.emit, "gold")
	top.add_child(_market_btn)
	_bar_holder = S.flow(3)
	add_child(_bar_holder)
	_box = S.col(8)
	add_child(_box)

func focus_employee(id: int) -> void:
	_filter = ""
	_render()
	await get_tree().process_frame
	if is_inside_tree():
		var card := _box.find_child("Employee%d" % id, false, false) as Control
		if card != null:
			var sc := get_parent()
			while sc != null and not sc is ScrollContainer:
				sc = sc.get_parent()
			if sc != null:
				sc.ensure_control_visible(card.find_child("EmployeeHeading", true, false))

## info = { count_text, can_hire, team: [employee card dicts], pool: [candidate card dicts] } ; un dict
## « carte » : {id, name, rarity, rarity_color, age, spec_name, spec_color, skills_text, wage_text, assignment,
## assigned (bool), price_text, affordable, value_text}.
func refresh(info: Dictionary) -> void:
	if _info != info:
		_info = info
		_render()


func _render() -> void:
	_count_label.text = str(_info.get("count_text", ""))
	S.clear(_box)
	S.clear(_bar_holder)
	var filters: Array = [{"id":"", "name":"Tous"}]
	filters.append_array(_info.get("filters", []))
	filters.append({"id":"manager", "name":"Managers"})
	for f: Dictionary in filters:
		var caption := str({"manufacturing":"Industrie", "services_tech":"Services"}.get(f.id, f.name))
		var chip := S.button(caption, _select_filter.bind(str(f.id)), "selected_filter" if _filter == f.id else "filter")
		chip.accessibility_name = f.name
		chip.tooltip_text = f.name
		_bar_holder.add_child(chip)
	for e: Dictionary in _info.get("team", []):
		if _filter.is_empty() or _filter == e.family or (_filter == "manager" and int(e.manager_level) > 0):
			_box.add_child(_employee_row(e))
	if _box.get_child_count() == 0:
		_box.add_child(S.label("Aucun employé dans cette catégorie." if not _filter.is_empty() else "Aucun employé. Recrute des cartes au marché.", 13, ScreenModal.SOFT, ScreenModal.POPPINS, true))


func _select_filter(id: String) -> void:
	_filter = id
	_render()


func _employee_row(e: Dictionary) -> Control:
	var card := S.panel(ScreenModal.BODY, ScreenModal.LINE, 6, 1, 1)
	card.name = "Employee%d" % int(e.id)
	var identity := S.row(9)
	var actions := S.col(5)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	S.cells(card, identity, actions)
	var portrait := EmployeePortrait.make(e, 48 * S.D)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	identity.add_child(portrait)
	var info := S.col(2)
	S.expand(info)
	identity.add_child(info)
	var heading := S.flow(5)
	heading.name = "EmployeeHeading"
	info.add_child(heading)
	heading.add_child(EmployeePortrait.link(S.name_label(e.name, 205), e))
	heading.add_child(S.badge(e.spec_name))
	if int(e.manager_level) > 0:
		heading.add_child(S.badge("Manager niv. %d" % e.manager_level))
	info.add_child(S.label("%d ans · Formation niv. %d" % [e.age, e.train_level], 12, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	info.add_child(S.label(e.skills_text, 12, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	if int(e.manager_level) > 0:
		info.add_child(S.label(e.bonus_text, 12, ScreenModal.GOLD, ScreenModal.POPPINS, true))
	var state_color := S.RUN if e.assigned and not e.training else ScreenModal.GOLD
	if e.get("suspended", false) and not e.training:
		state_color = ScreenModal.ORANGE
	info.add_child(S.label(e.assignment, 12, state_color, ScreenModal.POPPINS, true))
	actions.add_child(S.label(e.wage_text, 12, ScreenModal.GOLD, ScreenModal.POPPINS_SEMI, true))
	var buttons := S.flow(4)
	actions.add_child(buttons)
	var id := int(e.id)
	buttons.add_child(S.button("Affecter", assign_pressed.emit.bind(id), "compact"))
	if e.assigned:
		buttons.add_child(S.button("Libérer", unassign_pressed.emit.bind(id), "compact"))
	var train := S.button("Former", train_pressed.emit.bind(id), "compact")
	train.name = "Train_%d" % id
	train.disabled = e.training
	buttons.add_child(train)
	var sell := S.button("Vendre", sell_pressed.emit.bind(id), "compact")
	sell.disabled = e.training
	buttons.add_child(sell)
	return card


## Même cadre et même échelle que la modale principale. Les choix peuvent
## défiler sans déplacer le titre ou les commandes de confirmation.
func _dialog(layer: Control, title: String, picture: String, on_close: Callable) -> VBoxContainer:
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_host.add_child(layer)
	var dim := ModalBackdrop.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(on_close)
	layer.add_child(dim)
	var frame := PanelContainer.new()
	var face := UiTheme.window_frame(S.D)
	face.set_content_margin_all(S.D)
	frame.add_theme_stylebox_override("panel", face)
	dim.panel = frame
	layer.add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var phone := UiTheme.phone_layout() or UiTheme.compact_mode()
	stack.add_child(UiTheme.window_header(title, picture, S.D, phone, on_close))
	var sc := S.scroll()
	sc.name = "DialogScroll"
	stack.add_child(sc)
	var pad := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 0, 12, 9)
	S.expand(pad)
	sc.add_child(pad)
	var body := S.col(6)
	pad.add_child(body)
	var footer := S.panel(ScreenModal.BAR, Color.TRANSPARENT, 5, 12, 6)
	stack.add_child(footer)
	var row := S.row(8)
	row.name = "DialogActions"
	row.alignment = BoxContainer.ALIGNMENT_END
	footer.add_child(row)
	row.add_child(S.button("Annuler", on_close))
	var layout := _fit_dialog.bind(layer, frame, sc, pad)
	layer.resized.connect(layout)
	frame.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	pad.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()
	return body


## La fenêtre épouse son contenu, sans dépasser la place d'une fenêtre ordinaire.
func _fit_dialog(layer: Control, frame: PanelContainer, scroll: ScrollContainer, content: Control) -> void:
	if not is_instance_valid(layer) or not is_instance_valid(frame):
		return
	var area := UiTheme.modal_rect(layer.size)
	if not area.has_area():
		return
	var unit := minf(UiTheme.panel_unit(layer.size), area.size.x / 550.0)
	var room := area.size / unit * S.D
	var others := frame.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
	var wanted := Vector2(minf(720 * S.D, room.x), clampf(others + content.get_combined_minimum_size().y, minf(240 * S.D, room.y), room.y))
	frame.scale = Vector2.ONE * unit / S.D
	frame.size = wanted
	frame.position = area.get_center() - wanted * frame.scale * 0.5


func show_picker(title: String, choices: Array) -> void:
	hide_picker()
	_picker = Control.new()
	var body := _dialog(_picker, title, "people", hide_picker)
	for c: Array in choices:
		var option := S.button(str(c[1]), _choose.bind(str(c[0])))
		option.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(option)


func _choose(id: String) -> void:
	hide_picker()
	picker_chosen.emit(id)

func hide_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.hide()
		_picker.queue_free()
	_picker = null


## Fiche « Former » : une seule compétence au choix ; progression exacte, coût, durée et effet sur le poste avant validation.
## info = {employee_id, name, level, cost_text, hours_text, skills: [{id, name, from, to, block, effect, end_text}]}
func show_training(info: Dictionary) -> void:
	if is_training_open() and info == _train_info:
		return
	_train_info = info
	if _train_skill == "" or not _skill_ids().has(_train_skill):
		_train_skill = ""
		for sk in info["skills"]:
			if str((sk as Dictionary)["block"]) == "":
				_train_skill = str((sk as Dictionary)["id"])
				break
	_render_training()


func _skill_ids() -> Array:
	var ids: Array = []
	for sk in _train_info.get("skills", []):
		ids.append(str((sk as Dictionary)["id"]))
	return ids


func _render_training() -> void:
	var position := 0
	if is_training_open():
		position = (_training.find_child("DialogScroll", true, false) as ScrollContainer).scroll_vertical
	hide_training(false)
	_training = Control.new()
	_training.name = "TrainingSheet"
	var v := _dialog(_training, "Former %s" % _train_info.name, "training", hide_training)
	v.add_child(S.label("Choisis une compétence. Elle gagne +1 à la fin de la formation. Niveau de formation actuel · %d." % _train_info.level, 13, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6 * S.D)
	grid.add_theme_constant_override("v_separation", 4 * S.D)
	v.add_child(grid)
	var chosen: Dictionary = {}
	for sk: Dictionary in _train_info.skills:
		var blocked := not str(sk.block).is_empty()
		var value := "%s %d → %d" % [sk.name, sk.from, sk.to] if not blocked else "%s %d · niveau maximum" % [sk.name, sk.from]
		var b := S.button(value, _choose_skill.bind(str(sk.id)), "gold" if sk.id == _train_skill else "action")
		b.name = "Skill_" + str(sk.id)
		b.disabled = blocked
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		S.expand(b)
		grid.add_child(b)
		if sk.id == _train_skill and not blocked:
			chosen = sk
	var detail := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 9, 6)
	v.add_child(detail)
	var lines := S.col(3)
	detail.add_child(lines)
	if chosen.is_empty():
		lines.add_child(S.label("Aucune compétence ne peut progresser.", 13, ScreenModal.GOLD))
	else:
		lines.add_child(S.label("Progression · %s %d → %d" % [chosen.name, chosen.from, chosen.to], 14, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI, true))
		lines.add_child(S.label("Coût · %s   Durée · %s (fin prévue %s)" % [_train_info.cost_text, _train_info.hours_text, chosen.end_text], 13, ScreenModal.GOLD, ScreenModal.POPPINS, true))
		lines.add_child(S.label(chosen.effect, 12, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	var ok := S.button("Lancer la formation · %s" % _train_info.cost_text, _confirm_training, "gold")
	ok.name = "TrainConfirm"
	ok.disabled = chosen.is_empty()
	_training.find_child("DialogActions", true, false).add_child(ok)
	_training.find_child("DialogScroll", true, false).set_deferred("scroll_vertical", position)


func _choose_skill(id: String) -> void:
	_train_skill = id
	_render_training()


func _confirm_training() -> void:
	train_confirmed.emit(int(_train_info.employee_id), _train_skill)

func hide_training(reset: bool = true) -> void:
	if _training != null and is_instance_valid(_training):
		overlay_host.remove_child(_training)
		_training.queue_free()
	_training = null
	if reset:
		_train_skill = ""
		_train_info = {}


func is_training_open() -> bool:
	return _training != null and is_instance_valid(_training)
