class_name EmployeesPanel
extends Node
## Onglet « Employés » : ton équipe à gauche, la fiche de la personne choisie à droite avec ses actions. Affecter et former changent la
## colonne de gauche ; vendre se règle à droite. Affichage pur : main.gd fournit les données (refresh) et réagit aux signaux.

signal market_pressed()
signal sell_pressed(employee_id: int)
signal dismiss_pressed(employee_id: int)
signal assign_pressed(employee_id: int)
signal unassign_pressed(employee_id: int)
signal picker_chosen(choice_id: String)
signal line_pressed(parcel_id: int, slot: int, line: int)
signal train_pressed(employee_id: int)                 # demande les compétences à former
signal train_confirmed(employee_id: int, skill: String)

var person := 0
var mode := ""                    # "" (fiche), "assign", "train", "price"
var active := false
var _w: NightWindow
var _info := {}
var _filter := ""
var _choices := []
var _choice := ""
var _train_info := {}
var _train_skill := ""
var _form: PriceForm
var _left_key := []
var _resume := 0
var _right_key := []
var _memory := {}
var _medals := {}                 # identifiant → médaillon de ce que produit sa ligne
var _clock := 0.0
var _box: VBoxContainer:
	get: return _w.left


func _init(window: NightWindow) -> void:
	_w = window


## `y` : position de lecture à retrouver.
func activate(on: bool, y: int = 0) -> void:
	active = on
	_resume = y
	_left_key = []
	_right_key = []
	if not on:
		_leave()


## info = {count, cap, team: [cartes], filters}. Une carte porte aussi `place`, `post` {building_id, line, parcel, slot} et `row` (ce que fait sa ligne).
func refresh(info: Dictionary) -> void:
	_info = info
	if not active:
		return
	if _card(person).is_empty():
		_leave()
		person = 0
		var team := _team()
		for card: Dictionary in team:
			if person == 0 and not card.assigned:
				person = int(card.id)
		if person == 0 and not team.is_empty():
			person = int(team[0].id)
	_show()


func focus_employee(id: int) -> void:
	_filter = ""
	_leave()
	person = id
	_show()
	await get_tree().process_frame
	var row := _w.left.find_child("Employee%d" % id, true, false) as Control
	if active and row != null:
		_w._left_scroll.ensure_control_visible(row)


func _process(delta: float) -> void:
	_clock += delta
	if _clock < 1.0 or not active or not _w.is_visible_in_tree():
		return
	_clock = 0.0
	_update_medals()


func _team() -> Array:
	return (_info.get("team", []) as Array).filter(func(e: Dictionary) -> bool:
		return _filter.is_empty() or _filter == e.family or (_filter == "manager" and int(e.manager_level) > 0))


func _card(id: int) -> Dictionary:
	for card: Dictionary in _info.get("team", []):
		if int(card.id) == id:
			return card
	return {}


func _show() -> void:
	if active:
		_show_left()
		_show_right()


## Revient à la fiche. Faux s'il n'y avait rien à fermer.
func back() -> bool:
	if mode.is_empty():
		return false
	_leave()
	_show()
	return true


func _leave() -> void:
	mode = ""
	_choices = []
	_choice = ""
	_train_info = {}
	_train_skill = ""
	_form = null


# --- Colonne de gauche -----------------------------------------------------------------------------------

func _show_left() -> void:
	var key := [_w.k, _w.small, "" if mode == "price" else mode, person, _filter, _choice, _choices, _train_info, _train_skill, _info.get("count", 0), _info.get("cap", 0),
		_team().map(func(e: Dictionary) -> Array: return [e.id, e.name, e.place, e.assigned, e.training, e.suspended, e.row.get("kind", ""), e.row.get("product", "")])]
	if key == _left_key:
		_update_medals()
		return
	var same: bool = not _left_key.is_empty() and _left_key[2] == key[2]
	var kept := _w._left_scroll.scroll_vertical if same else _resume
	_resume = 0
	var had: bool = is_inside_tree() and get_viewport().gui_get_focus_owner() != null and _w.left.is_ancestor_of(get_viewport().gui_get_focus_owner())
	_left_key = key
	_medals = {}
	NightWindow.clear_box(_w.left)
	match mode:
		"assign": _list_posts()
		"train": _list_skills()
		_: _list_team()
	if had:
		for row: NightKit.Row in _w.left.find_children("*", "PanelContainer", true, false).filter(func(node: Node) -> bool: return node is NightKit.Row and node.picked):
			row.button.grab_focus.call_deferred(true)
	await get_tree().process_frame
	if active:
		_w._left_scroll.scroll_vertical = kept


func _list_team() -> void:
	var k := _w.k
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(14.0, 8.0) * k))
	NightKit.tools(_w.left, bar, k)
	var title := NightKit.heading(k, "Ton équipe", "")
	bar.add_child(title)
	var count := UiNight.label("%d sur %d" % [int(_info.get("count", 0)), int(_info.get("cap", 0))], NightKit.px(15.0, 13.0) * k, UiNight.SOFT)
	count.name = "Count"
	bar.add_child(count)
	var jobs := [["", "Tous les métiers"]]
	for entry: Dictionary in _info.get("filters", []):
		jobs.append([str(entry.id), str(entry.name)])
	jobs.append(["manager", "Managers"])
	var pick := NightKit.options(k, jobs, _filter, _select_filter)
	pick.name = "Filter"
	pick.accessibility_name = "Métier"
	pick.custom_minimum_size.x = NightKit.px(0.0, 118.0) * k
	bar.add_child(pick)
	var hire := NightKit.small_button(k, "Recruter", "", market_pressed.emit)
	hire.name = "Recruit"
	bar.add_child(hire)
	if UiNight.phone():   # petit téléphone : le titre laisse sa place, l'onglet dit déjà « Employés » et « Recruter » reste entier
		var lane := bar.get_parent() as Control
		var need := bar.get_combined_minimum_size().x - 2.0 * k
		lane.resized.connect(func() -> void: title.visible = lane.size.x >= need)
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	_w.left.add_child(list)
	for card: Dictionary in _team():
		list.add_child(_person_row(card))
	if list.get_child_count() == 0:
		if _filter.is_empty():
			_w.left.add_child(NightKit.empty(k, "people", "Personne dans ton équipe", "Recrute quelqu’un au marché : il fera tourner tes lignes et tes rayons.", UiNight.button("Recruter au marché", "gold", k, market_pressed.emit)))
		else:
			_w.left.add_child(NightKit.empty(k, "people", "Personne dans ce métier", "Choisis un autre métier, ou recrute au marché.", UiNight.button("Voir toute l’équipe", "neutral", k, _select_filter.bind(""))))
	_update_medals()


func _person_row(card: Dictionary) -> NightKit.Row:
	var k := _w.k
	var id := int(card.id)
	var row := NightKit.Row.new(k, NightKit.Head.new(card, NightKit.px(54.0, 42.0) * k, true), str(card.name), str(card.place))
	row.name = "Employee%d" % id
	row.pressed.connect(_choose_person.bind(id))
	if card.suspended:
		row.show_detail("Suspendu, salaire impayé", UiNight.ALERT)
	var work: Dictionary = card.row
	if not card.assigned:
		row.show_value("Disponible", "", UiNight.GOLD)
	elif card.training:
		row.show_value("En formation", "", UiNight.SOFT)
	elif int(card.manager_level) > 0:
		row.show_value("Manager", "", UiNight.GOLD_LIGHT)
	elif work.get("kind", "free") == "free":
		row.show_value("Ligne libre" if not card.shop else "Rayon libre", "", UiNight.SOFT)
	else:
		var medal := NightMedallion.make(NightKit.px(48.0, 38.0) * k, NightKit.px(3.5, 2.5) * k, k)
		row.line_box.add_child(medal)
		_medals[id] = medal
	row.pick(id == person)
	return row


func _update_medals() -> void:
	var rows := []
	for card: Dictionary in _info.get("team", []):
		if _medals.has(int(card.id)):
			rows.append((card.row as Dictionary).merged({"person": int(card.id)}))
	for row: Dictionary in ActivityFeed.at(rows, _memory, Time.get_ticks_msec() / 1000.0):
		var paused: bool = row.left < 0.0 and not row.endless
		(_medals[row.person] as NightMedallion).show_lot(ParcelArtCatalog.texture(str(row.product)), float(row.ratio), UiNight.PALE if paused else (UiNight.SELL if row.kind == "sale" else UiNight.MAKE))


func _select_filter(id: String) -> void:
	_filter = id
	_leave()
	if not _team().is_empty() and not _team().any(func(card: Dictionary) -> bool: return int(card.id) == person):
		person = int(_team()[0].id)
	_show()
	var pick := _w.left.find_child("Filter", true, false) as Control
	if pick != null:
		pick.grab_focus.call_deferred(true)


func _choose_person(id: int) -> void:
	if id == person and mode.is_empty():
		return
	_leave()
	person = id
	_show()


func _back_bar(title: String, note: String) -> void:
	var k := _w.k
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(14.0, 10.0) * k))
	var home := NightKit.small_button(k, "Retour", "left", back)
	home.name = "Back"
	bar.add_child(home)
	bar.add_child(NightKit.heading(k, title, ""))
	_w.left.add_child(bar)
	if not note.is_empty():
		_w.left.add_child(NightKit.gap(NightKit.px(8.0, 2.0) * k))
		_w.left.add_child(NightKit.paragraph(note, NightKit.px(14.0, 12.0) * k))
	_w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))


# --- Affecter ----------------------------------------------------------------------------------------------

## `choices` : [{id, title, detail, value, closed, here, product}]. Le premier poste sans personne est proposé.
func show_picker(choices: Array) -> void:
	_leave()
	mode = "assign"
	_choices = choices
	for want: String in ["value", ""]:
		for choice: Dictionary in choices:
			if _choice.is_empty() and not choice.closed and not choice.here and (want.is_empty() or choice.value == "Personne"):
				_choice = str(choice.id)
	_show()


## Les postes changent pendant qu'on choisit : le choix reste, s'il est encore possible.
func update_picker(choices: Array) -> void:
	_choices = choices
	if not choices.any(func(choice: Dictionary) -> bool: return str(choice.id) == _choice and not choice.closed):
		_choice = ""
	_show()


func is_picking() -> bool:
	return mode == "assign"


func _list_posts() -> void:
	var k := _w.k
	var card := _card(person)
	var boss := int(card.get("manager_level", 0)) > 0
	_back_bar("Où affecter %s ?" % str(card.name).get_slice(" ", 0), "Un manager donne ses bonus à toute l’entreprise." if boss else "Plusieurs personnes sur une ligne la rendent plus rapide.")
	var list := NightKit.Rows.new(k)
	_w.left.add_child(list)
	for choice: Dictionary in _choices:
		var medal: Control
		var side := NightKit.px(54.0, 42.0) * k
		if boss:
			medal = NightKit.disc(k, "building", side)
		else:
			medal = NightMedallion.make(side, 0.0, k)
			if str(choice.product).is_empty():
				(medal as NightMedallion).show_free()
			else:
				(medal as NightMedallion).show_product(ParcelArtCatalog.texture(str(choice.product)))
		var row := NightKit.Row.new(k, medal, str(choice.title), str(choice.detail), bool(choice.closed))
		row.name = "Post_" + str(choice.id).replace(":", "_")
		row.show_value("Poste actuel" if choice.here else str(choice.value), "", UiNight.GOLD if choice.value == "Personne" else UiNight.SOFT)
		row.pressed.connect(func() -> void:
			_choice = str(choice.id)
			_show())
		row.pick(str(choice.id) == _choice)
		list.add_child(row)


# --- Former ------------------------------------------------------------------------------------------------

## info = {employee_id, name, level, cost_text, cost_cents, hours_text, skills: [{id, name, from, to, block, effect, end_text}]}
func show_training(info: Dictionary) -> void:
	if mode != "train":
		_leave()
		mode = "train"
	person = int(info.employee_id)
	_train_info = info
	var ids: Array = (info.skills as Array).map(func(skill: Dictionary) -> String: return str(skill.id) if str(skill.block).is_empty() else "")
	if _train_skill.is_empty() or not ids.has(_train_skill):
		_train_skill = ""
		for id: String in ids:
			if _train_skill.is_empty():
				_train_skill = id
	_show()


func hide_training() -> void:
	if mode == "train":
		back()


func is_training_open() -> bool:
	return mode == "train"


func _list_skills() -> void:
	var k := _w.k
	_back_bar("Former %s" % str(_train_info.name).get_slice(" ", 0), "Choisis une compétence : elle gagne 1 point à la fin de la formation.")
	var list := NightKit.Rows.new(k)
	_w.left.add_child(list)
	for skill: Dictionary in _train_info.skills:
		var blocked := not str(skill.block).is_empty()
		var row := NightKit.Row.new(k, NightKit.disc(k, "training", NightKit.px(44.0, 34.0) * k), str(skill.name), "Niveau maximum" if blocked else "", blocked)
		row.name = "Skill_" + str(skill.id)
		row.show_value(str(int(skill.from)) if blocked else "%d → %d" % [skill.from, skill.to], "", UiNight.SOFT if blocked else UiNight.TEXT)
		row.pressed.connect(func() -> void:
			_train_skill = str(skill.id)
			_show())
		row.pick(str(skill.id) == _train_skill)
		list.add_child(row)


# --- Vendre ------------------------------------------------------------------------------------------------

## `cfg` : voir PriceForm. `confirmed(unit, qty)` est à brancher par l'appelant.
func show_price(cfg: Dictionary) -> PriceForm:
	_leave()
	mode = "price"
	_form = PriceForm.new()
	_form.setup(cfg)
	_form.cancelled.connect(back)
	_show()
	return _form


# --- Fiche de droite ----------------------------------------------------------------------------------------

func _show_right() -> void:
	var card := _card(person)
	var key := [_w.k, _w.small, mode, person, card, _choice, _choices, _train_info, _train_skill]
	if key == _right_key:
		return
	if mode == "price" and not _right_key.is_empty() and _right_key.slice(0, 4) == key.slice(0, 4):   # la saisie du prix reste en place
		_right_key = key
		return
	if _right_key.is_empty() or _right_key[2] != mode or _right_key[3] != person:
		_w.scroll_to_top(true)
	_right_key = key
	var k := _w.k
	for box: VBoxContainer in [_w.side, _w.foot]:
		for child in box.get_children():
			box.remove_child(child)
			if child != _form and (_form == null or child != _form.foot):
				child.queue_free()
	if card.is_empty():
		_w.side.add_child(NightKit.empty(k, "people", "Personne à montrer", "Choisis quelqu’un dans la liste."))
		return
	if mode == "price":
		_w.side.add_child(_form)
		_w.foot.add_child(_form.foot)
		return
	var head := NightKit.Head.new(card, NightKit.px(96.0, 60.0) * k, true)
	_w.side.add_child(NightKit.hero(k, head, str(card.name), EmployeeSheet.role(card)))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	match mode:
		"assign": _sheet_assign(card)
		"train": _sheet_training()
		_: _sheet_person(card)


func _sheet_person(card: Dictionary) -> void:
	var k := _w.k
	var id := int(card.id)
	var post: Dictionary = card.post
	var lead := []
	if not card.assigned:
		lead.append(["Poste", "Aucun", UiNight.GOLD])
	elif int(card.manager_level) > 0 and not card.training:
		lead.append(["Manager de", str(card.place)])
	elif not post.is_empty():
		lead.append(["Poste", str(card.job)])
		lead.append(["Parcelle", "%s, n° %d" % [card.town, post.parcel]])
	EmployeeSheet.fill(_w.side, k, card, lead)
	if card.training or card.suspended:   # l'état complet, avec sa date de fin, au-dessus des faits
		var note := NightKit.paragraph(str(card.assignment).replace(" · ", ", "), NightKit.px(14.0, 12.0) * k, UiNight.ALERT if card.suspended and not card.training else UiNight.GOLD_LIGHT)
		note.name = "State"
		_w.side.add_child(note)
		_w.side.move_child(note, 1)
	var go: Button
	if post.is_empty() or card.training:
		go = UiNight.button("En formation" if card.training else ("Affecter à une entreprise" if int(card.manager_level) > 0 else "Affecter à une ligne"), "gold", k, assign_pressed.emit.bind(id))
		if int(card.manager_level) > 0 and card.assigned and not card.training:
			go.text = "Changer d’entreprise"
		go.disabled = card.training
	else:
		go = UiNight.button("Voir son rayon" if card.shop else "Voir sa ligne", "gold", k, line_pressed.emit.bind(int(post.parcel), int(post.slot), int(post.line)))
	go.name = "Main"
	go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * k
	_w.foot.add_child(go)
	var more := GridContainer.new()
	more.name = "More"
	var actions := []
	if card.assigned and not post.is_empty() and not card.training:
		actions.append(["Déplacer", "Assign", assign_pressed, false])
	if card.assigned and not card.training:
		actions.append(["Libérer", "Release", unassign_pressed, false])
	actions.append(["Former", "Train_%d" % id, train_pressed, card.training])
	actions.append(["Vendre", "Sell", sell_pressed, card.training])
	more.columns = actions.size() if _w.small else 2
	for side: String in ["h_separation", "v_separation"]:
		more.add_theme_constant_override(side, roundi(NightKit.px(10.0, 6.0) * k))
	_w.foot.add_child(more)
	for action: Array in actions:
		var button := UiNight.button(action[0], "neutral", k, (action[2] as Signal).emit.bind(id))
		button.name = action[1]
		button.disabled = action[3]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _w.small and actions.size() > 2:
			button.add_theme_font_size_override("font_size", roundi(13.0 * k))
			for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
				var face: StyleBox = button.get_theme_stylebox(state).duplicate()
				face.content_margin_left = 2.0 * k
				face.content_margin_right = 2.0 * k
				button.add_theme_stylebox_override(state, face)
		more.add_child(button)
	var leave := UiNight.button("Licencier", "danger", k, dismiss_pressed.emit.bind(id))
	leave.name = "Dismiss"
	leave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _w.small:   # une action de plus en bas pousserait la liste hors de l'écran : le bouton finit la fiche qui défile
		_w.side.add_child(NightKit.gap(8.0 * k))
		_w.side.add_child(leave)
	else:   # à côté de la dernière action, ou seul sur toute la largeur
		(more if actions.size() % 2 == 1 else _w.foot).add_child(leave)


func _sheet_assign(card: Dictionary) -> void:
	var k := _w.k
	var chosen := {}
	for choice: Dictionary in _choices:
		if str(choice.id) == _choice:
			chosen = choice
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	facts.add("Poste actuel", str(card.job) if not str(card.job).is_empty() else "Aucun")
	if not chosen.is_empty():
		facts.add("Nouveau poste", str(chosen.title), UiNight.GOLD_LIGHT)
		_w.side.add_child(NightKit.gap(6.0 * k))
		_w.side.add_child(NightKit.paragraph(str(chosen.detail), NightKit.px(14.0, 12.0) * k))
	var go := UiNight.button("Affecter ici" if not chosen.is_empty() else "Choisis un poste", "gold", k, func() -> void:
		var id := _choice
		back()
		picker_chosen.emit(id))
	go.name = "AssignConfirm"
	go.disabled = chosen.is_empty() or chosen.here
	if not chosen.is_empty() and chosen.here:
		go.text = "Déjà à ce poste"
	go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * k
	_w.foot.add_child(go)


func _sheet_training() -> void:
	var k := _w.k
	var chosen := {}
	for skill: Dictionary in _train_info.skills:
		if str(skill.id) == _train_skill:
			chosen = skill
	if chosen.is_empty():
		_w.side.add_child(NightKit.paragraph("Toutes ses compétences sont au maximum.", NightKit.px(15.0, 13.0) * k, UiNight.GOLD_LIGHT))
	else:
		var facts := NightKit.Facts.new(k)
		_w.side.add_child(facts)
		facts.add("Formation actuelle", "niveau %d" % int(_train_info.level))
		facts.add(str(chosen.name), "%d → %d" % [chosen.from, chosen.to], UiNight.MAKE)
		facts.add("Coût", Money.amount(int(_train_info.cost_cents)), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Durée", str(_train_info.hours_text))
		facts.add("Fin prévue", str(chosen.end_text))
		_w.side.add_child(NightKit.gap(8.0 * k))
		_w.side.add_child(NightKit.paragraph(str(chosen.effect), NightKit.px(14.0, 12.0) * k))
	var go := UiNight.button("Lancer la formation" if not chosen.is_empty() else "Niveau maximum atteint", "gold", k, func() -> void: train_confirmed.emit(person, _train_skill))
	go.name = "TrainConfirm"
	go.disabled = chosen.is_empty()
	go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * k
	_w.foot.add_child(go)
