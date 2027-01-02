class_name TeamView
extends Node
## « Équipe » d'un bâtiment : à gauche les personnes en poste puis celles qu'on peut affecter, à droite la fiche de la personne
## choisie, la ligne où la mettre et l'action. Affichage pur : chaque geste part par `asked`.

signal asked(kind: String, args: Array)

var person := 0                   # personne montrée à droite
var line := 0                     # ligne visée
var family := ""                  # métier filtré
var _w: NightWindow
var _info := {}
var _back := false
var _return_line := -1
var _left_key := []
var _right_key := []


func _init(window: NightWindow) -> void:
	_w = window
	_w.split(true)


## `return_line` : ligne qui attend quelqu'un ; la vue y revient dès l'affectation faite.
func refresh(info: Dictionary, back: bool, return_line: int) -> void:
	if _info.is_empty() and return_line >= 0:
		line = return_line
	_info = info
	_back = back
	_return_line = return_line
	line = clampi(line, 0, maxi((info.building.lines as Array).size() - 1, 0))
	if _card(person).is_empty():
		person = 0
	if person == 0:   # une personne à affecter d'abord, sinon la première en poste
		var pool := _pool()
		var ready := pool.filter(func(card: Dictionary) -> bool: return card.get("unavailable", "") == "")
		if int(info.building.free_slots) > 0 and not ready.is_empty():
			person = int(ready[0].id)
		elif not _posted().is_empty():
			person = int(_posted()[0].id)
		elif not pool.is_empty():
			person = int(pool[0].id)
	_show_left()
	_show_right()


func _posted() -> Array:
	return (_info.building.posts as Array).filter(func(card: Dictionary) -> bool: return not card.is_empty())


func _pool() -> Array:
	return (_info.get("pool", []) as Array).filter(func(card: Dictionary) -> bool: return family == "" or str(card.family) == family)


func _card(id: int) -> Dictionary:
	for card: Dictionary in _posted() + (_info.get("pool", []) as Array):
		if int(card.id) == id:
			return card
	return {}


static func _wage(card: Dictionary) -> String:
	return str(card.wage_text).get_slice(" / ", 0).get_slice(Money.NBSP + "ducat", 0)


func _here(card: Dictionary) -> bool:
	return int(card.person.assigned) == int(_info.building.building_id)


# --- Listes ------------------------------------------------------------------------------------------------

func _show_left() -> void:
	var key := [_w.k, _w.small, _back, _return_line, person, family, _info.building.free_slots, _posted().map(func(card: Dictionary) -> Array: return [card.id, card.line, card.yield_text, card.wage_text]),
		_pool().map(func(card: Dictionary) -> Array: return [card.id, card.where, card.yield_pct, card.wage_text])]
	if key == _left_key:
		return
	_left_key = key
	var k := _w.k
	var b: Dictionary = _info.building
	var side := NightKit.px(54.0, 42.0) * k
	NightWindow.clear_box(_w.left)
	if _back:
		_w.left.add_child(NightKit.small_button(k, "Retour", "left", asked.emit.bind("back", [])))
		_w.left.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	if _return_line >= 0:
		_w.left.add_child(NightKit.paragraph("Affecte quelqu’un à la ligne %d : tu y reviendras aussitôt." % (_return_line + 1), NightKit.px(15.0, 13.0) * k, UiNight.GOLD_LIGHT))
		_w.left.add_child(NightKit.gap(6.0 * k))
	_w.left.add_child(NightKit.heading(k, "En poste ici", "%d sur %d postes" % [int(b.slots) - int(b.free_slots), int(b.slots)]))
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var here := NightKit.Rows.new(k)
	_w.left.add_child(here)
	for card: Dictionary in _posted():
		var row := _person_row(card, side, "Ligne %d, %s" % [int(card.line) + 1, str(card.yield_text)[0].to_lower() + str(card.yield_text).substr(1)])
		here.add_child(row)
		row.pick(int(card.id) == person)
		row.show_value(_wage(card), "par jour", UiNight.TEXT, true)
		if bool(card.suspended):
			row.show_detail("Suspendu, salaire impayé", UiNight.ALERT)
	if int(b.free_slots) > 0:
		var medal := NightMedallion.make(side, 0.0, k)
		medal.show_free()
		var empty := NightKit.Row.new(k, medal, ActivityFeed.unit(int(b.free_slots), "poste libre", "postes libres"), "Choisis quelqu’un dans la liste")
		empty.button.disabled = true
		here.add_child(empty)
	_w.left.add_child(NightKit.gap(NightKit.px(16.0, 6.0) * k))
	var head := HBoxContainer.new()
	var has_unavailable := _pool().any(func(card: Dictionary) -> bool: return card.get("unavailable", "") != "")
	head.add_child(NightKit.heading(k, "Personnel" if has_unavailable else "Disponibles", ""))
	var jobs := [["", "Tous les métiers"]]
	for entry: Dictionary in _info.get("filters", []):
		jobs.append([str(entry.id), str(entry.name)])
	var pick := NightKit.options(k, jobs, family, func(id: String) -> void:
		family = id
		_show_left())
	pick.accessibility_name = "Métier"
	head.add_child(pick)
	_w.left.add_child(head)
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 4.0) * k))
	var free := NightKit.Rows.new(k)
	_w.left.add_child(free)
	for card: Dictionary in _pool():
		var where := str(card.where)
		var row := _person_row(card, side, ("Spécialiste, " if bool(card.star) else "%s, " % str(card.spec_name)) + where)
		free.add_child(row)
		row.pick(int(card.id) == person)
		if card.get("unavailable", "") != "":
			row.show_detail(str(card.unavailable), UiNight.ALERT)
		else:
			row.show_value("%d %%" % int(card.yield_pct), "de rendement", UiNight.GOLD_LIGHT)
	if free.get_child_count() == 0:
		_w.left.add_child(NightKit.paragraph("Personne de disponible%s. Recrute au marché." % (" dans ce métier" if family != "" else ""), NightKit.px(15.0, 13.0) * k))
	_w.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	_w.left.add_child(NightKit.paragraph("Plusieurs employés sur une ligne la rendent plus rapide ; un par ligne permet de lancer plusieurs productions. Améliorer le bâtiment ouvre des postes et des lignes.", NightKit.px(14.0, 12.0) * k))


func _person_row(card: Dictionary, side: float, detail: String) -> NightKit.Row:
	var row := NightKit.Row.new(_w.k, NightKit.Head.new(card, side, true), str(card.name), detail)
	row.name = "Person%d" % int(card.id)
	row.pressed.connect(func() -> void:
		if person != int(card.id):
			person = int(card.id)
			_show_left()
			_show_right())
	return row


# --- Fiche ---------------------------------------------------------------------------------------------------

func _show_right() -> void:
	var card := _card(person)
	var key := [_w.k, _w.small, person, line, _info.building.free_slots, card.get("line", -1), card.get("yield_text", card.get("yield_pct", 0)), card.get("wage_text", ""), card.get("where", ""), _info.building.lines.size()]
	if key == _right_key:
		return
	if _right_key.is_empty() or _right_key[2] != person:
		_w.scroll_to_top(true)
	_right_key = key
	var k := _w.k
	NightWindow.clear_box(_w.side)
	NightWindow.clear_box(_w.foot)
	if card.is_empty():
		_w.side.add_child(NightKit.empty(k, "people", "Personne à affecter", "Recrute quelqu’un au marché : il pourra travailler ici."))
		_w.foot.add_child(UiNight.button("Aller au marché", "gold", k, asked.emit.bind("market", [])))
		return
	var here := _here(card)
	var head := NightKit.Head.new(card, NightKit.px(96.0, 52.0) * k, true)
	_w.side.add_child(NightKit.hero(k, head, str(card.name), "%s, rang %s" % [str(card.spec_name), str(card.rarity)]))
	_w.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var facts := NightKit.Facts.new(k)
	_w.side.add_child(facts)
	facts.add("Rendement ici", str(card.yield_text).replace("rendement ", "") if here else "%d %%" % int(card.yield_pct), UiNight.GOLD_LIGHT)
	facts.add("Salaire par jour", _wage(card), UiNight.TEXT, NightKit.DUCAT)
	for skill: String in str(card.skills_text).split(" · "):
		facts.add(skill.get_slice(" ", 0) if skill.count(" ") == 1 else skill.rsplit(" ", true, 1)[0], skill.rsplit(" ", true, 1)[-1])
	if here:
		facts.add("Poste", "Ligne %d" % (int(card.line) + 1))
	else:
		_w.side.add_child(NightKit.gap(6.0 * k))
		_w.side.add_child(NightKit.paragraph(str(card.where)[0].to_upper() + str(card.where).substr(1), NightKit.px(14.0, 12.0) * k))
	_w.side.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	var count: int = _info.building.lines.size()
	if count > 1:
		_w.side.add_child(UiNight.label("Ligne", NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
		_w.side.add_child(NightKit.gap(NightKit.px(6.0, 0.0) * k))
		var entries := range(count).map(func(i: int) -> Array: return [str(i), str(i + 1)])
		var pills := NightKit.pills(k, entries, str(line), func(id: String) -> void:
			line = int(id)
			_show_right())
		pills.name = "TeamLines"
		_w.side.add_child(pills)
	var more := NightKit.link(k, "Voir sa fiche complète", func() -> void: EmployeePortrait.show_details(head, card))
	more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_w.side.add_child(more)
	var target := "la ligne %d" % (line + 1) if count > 1 else "ce bâtiment"
	var go := UiNight.button("", "gold", k, asked.emit.bind("assign", [int(card.id), line]))
	go.name = "Assign"
	go.clip_text = true
	go.set_meta("tut", "assign")
	if here:
		go.text = "Passer à la ligne %d" % (line + 1) if int(card.line) != line else "Déjà sur la ligne %d" % (line + 1)
		go.disabled = int(card.line) == line
		go.visible = count > 1
	else:
		go.text = "Affecter à " + target
		if int(_info.building.free_slots) <= 0:
			go.text = "Tous les postes sont pris"
			go.disabled = true
	if card.get("unavailable", "") != "" or card.get("suspended", false):
		go.disabled = true
		go.text = "Indisponible"
	if go.disabled:
		go.remove_meta("tut")
	if here:
		_w.foot.add_child(UiNight.button("Libérer", "neutral", k, asked.emit.bind("release", [int(card.id)])))
	_w.foot.add_child(go)
