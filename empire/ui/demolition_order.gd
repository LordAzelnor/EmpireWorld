extends RefCounted
## Un devis n'est qu'une lecture. L'autorité reçoit la cible et l'empreinte du devis validé, jamais son montant.

const Demolition := preload("res://empire/core/game/demolition.gd")
const Visuals := preload("res://empire/ui/parcel_visuals.gd")

var _game: Node
var _panel: InfoPanel
var _view: ParcelView
var _pid: int
var _slot: int
var _service: bool
var _last: Dictionary
var _note := ""


func open(game: Node, pid: int, slot: int, service: bool) -> void:
	_game = game
	_view = game._parcel_view
	_pid = pid
	_slot = slot
	_service = service
	_last = _quote()
	_game._open_form("Démolir ce bâtiment ?", "", _fill, 736.0)
	_panel = game._info_panel
	_panel.set_meta("demolition_order", self)


func _quote() -> Dictionary:
	return Demolition.quote(DataRegistry.ruleset, _game._state(), _pid, _slot, _service)


func _valid() -> bool:
	return is_instance_valid(_game) and is_instance_valid(_panel) and _panel == _game._info_panel and (
		is_instance_valid(_view) and _view == _game._parcel_view and _pid == _game._parcel_view_id and
		_slot == (_view.hq_slot if _service else _game._activity_slot))


func _fill(dialog: NightDialog) -> void:
	var q := _last
	var k := dialog.k
	var size := NightKit.px(15.0, 13.0) * k
	var place := "Parcelle n° %d · %s %d · %s" % [_pid, "Service" if _service else "Activité", _slot + 1,
		str(_view._info.place_name).get_slice(" · ", 0)]
	dialog.set_heading("Démolir ce bâtiment ?" if q.reason == "" else "Démolition impossible", place)
	if _note != "":
		dialog.body.add_child(NightKit.paragraph(_note, size, UiNight.SELL, UiNight.SEMI))
	if q.reason != "":
		dialog.body.add_child(NightKit.paragraph(str(q.message), size, UiNight.ALERT))
		dialog.add_action("Fermer", "neutral", _game._close_info)
		return
	# Les réserves sur les archives restent en tête, même si les détails nécessitent un défilement.
	if int(q.estimated) > 0:
		dialog.body.add_child(NightKit.paragraph("Part estimée des dépenses retenues · %s" % Money.format(q.estimated), size, UiNight.SELL))
	if int(q.unknown) > 0:
		var count := "Un niveau non chiffrable, exclu" if int(q.unknown) == 1 else "%d niveaux non chiffrables, exclus" % q.unknown
		dialog.body.add_child(NightKit.paragraph(count + " du remboursement.", size, UiNight.SELL))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(NightKit.px(28.0, 16.0) * k))
	dialog.body.add_child(row)
	var left := NightKit.column(NightKit.px(8.0, 3.0) * k)
	row.add_child(left)
	var subject := HBoxContainer.new()
	subject.add_theme_constant_override("separation", roundi(10.0 * k))
	left.add_child(subject)
	var picture := Visuals.texture(Visuals.picture_path(q.kind, q.level).trim_prefix(Visuals.ROOT))
	subject.add_child(NightKit.picture(picture, NightKit.px(88.0, 52.0) * k))
	subject.add_child(NightKit.paragraph("%s\nNiveau %d" % [q.name, q.level], NightKit.px(18.0, 15.0) * k, UiNight.GOLD_LIGHT, UiNight.SEMI))
	var warning := "Tu perdras définitivement le bâtiment et tous ses niveaux."
	if q.has("energy_lost_milli"):
		warning = "Perte définitive du bâtiment, de ses niveaux et de %s d’énergie en surplus." % EnergyRules.exact_amount(q.energy_lost_milli)
	left.add_child(NightKit.paragraph(warning, size, UiNight.ALERT, UiNight.SEMI))
	left.add_child(NightKit.paragraph("Parcelle et stocks conservés. Seuls les Ducats sont remboursés.", size))
	if not _service:
		var team := "Aucun employé affecté."
		if not q.employees.is_empty():
			team = "Retour dans l’équipe · " + ", ".join(q.employees)
		left.add_child(NightKit.paragraph(team, size, UiNight.TEXT))
	var facts := NightKit.Facts.new(k)
	row.add_child(facts)
	facts.add("Construction", Money.amount(q.construction, true), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Améliorations", Money.amount(q.upgrades, true), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Taux", "%d %%" % q.percent)
	facts.add("Tu récupéreras", Money.amount(q.refund, true), UiNight.MAKE, NightKit.DUCAT)
	facts.add("Solde après", Money.amount(q.balance), UiNight.GOLD_LIGHT, NightKit.DUCAT)
	if not q.effects.is_empty():
		var effects := NightKit.grid(k, 2)
		effects.add_theme_constant_override("h_separation", roundi(NightKit.px(28.0, 16.0) * k))
		effects.add_theme_constant_override("v_separation", 0)
		dialog.body.add_child(effects)
		for effect: String in q.effects:
			effects.add_child(NightKit.paragraph(effect, size))

	var pending := bool(_game._demolitions_pending.has([_pid, _slot, _service]))
	if pending:
		dialog.add_action("Démolition en cours…", "neutral", _game._close_info).disabled = true
		return
	dialog.add_action("Annuler", "neutral", _game._close_info).name = "CancelDemolition"
	var label := "Démolir et récupérer %s Ducats" % Money.amount(q.refund, true)
	var accept := dialog.add_action(label, "sure", _submit.bind(q.stamp))
	accept.name = "ConfirmDemolition"
	accept.size_flags_stretch_ratio = 3.2
	accept.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	accept.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton and event.double_click) or (event is InputEventScreenTouch and event.double_tap):
			accept.accept_event())


func _review(q: Dictionary, note: String) -> void:
	if q.reason == "" and _last.instance != q.instance:
		note = "Le bâtiment d’origine a été remplacé. Ce nouveau devis concerne son remplaçant."
	_last = q
	_note = note
	_panel.dialog._scroll.scroll_vertical = 0
	_panel.dialog.rebuild()
	_panel.dialog.close_button.grab_focus(true)


func _submit(displayed: String) -> void:
	var key := [_pid, _slot, _service]
	if not _valid() or _last.reason != "" or _last.stamp != displayed or _game._demolitions_pending.has(key):
		return
	var fresh := _quote()
	if fresh.reason != "" or fresh.stamp != _last.stamp:
		_review(fresh, "Les conditions ont changé. Vérifie le nouveau devis avant de confirmer.")
		return
	# Maintient aussi le callback si la fenêtre est fermée avant la réponse du serveur.
	_game._demolitions_pending[key] = self
	_panel.dialog.rebuild()
	Authority.send(GameCommand.make("DemolishBuilding", Demolition.confirmation(_last)), _done)


func _done(result: CommandResult) -> void:
	var key := [_pid, _slot, _service]
	if not is_instance_valid(_game) or _game._demolitions_pending.get(key) != self:
		return
	_game._demolitions_pending.erase(key)
	if not _valid():
		return
	if not result.accepted:
		var note := result.detail if result.detail != "" else str(_game._reason_text(result.reason_code))
		if result.reason_code == "quote_changed":
			note = "Le devis a changé. Vérifie les nouvelles conditions avant de confirmer."
		_review(_quote(), note)
		return
	_game._close_info()
	_game._refresh_all()
	for event: GameEvent in result.events:
		if event.type == "BuildingDemolished" and event.payload.get("instance") == _last.instance:
			_view.show_vacancy(event.payload)
			return
