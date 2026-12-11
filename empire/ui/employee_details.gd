extends "res://empire/ui/profile_frame.gd"

func _init(card: Dictionary, rs: Ruleset) -> void:
	super("Fiche employé")
	name = "EmployeeDetails"
	var e: Dictionary = card.person
	var scroll := S.scroll()
	body.add_child(scroll)
	var pad := S.panel(M.INK, Color.TRANSPARENT, 0, 14, 8)
	S.expand(pad)
	scroll.add_child(pad)
	var list := S.col(6)
	pad.add_child(list)
	var identity := S.row(10)
	list.add_child(identity)
	var image_card := card.duplicate()
	image_card.erase("person")
	identity.add_child(EmployeePortrait.make(image_card, 60 * D))
	var headings := S.col(2)
	S.expand(headings)
	identity.add_child(headings)
	headings.add_child(S.label(str(e.name), 21, M.TEXT, M.PLAYFAIR, true))
	headings.add_child(S.label("Rang %s · %s%s" % [e.rarity, "Manager · " if EmployeeRules.is_manager(e) else "", rs.family_name(e.spec)], 13, M.GOLD))
	list.add_child(S.label("Formation niv. %d · %s par jour" % [int(e.get("train_level", 1)), Money.format_short(EmployeeRules.wage_cents_per_day(rs, e))], 13))
	list.add_child(S.label(str(card.get("assignment", "Libre")), 12, M.SOFT, M.POPPINS, true))
	var family := str(card.get("context_family", ""))
	for effect: Dictionary in EmployeeRules.effects(e, family):
		var tile := S.panel(M.BAR, M.LINE, 5, 10, 7)
		list.add_child(tile)
		var lines := S.col(2)
		tile.add_child(lines)
		lines.add_child(S.label("%s · %s %s%d %%" % [effect.name, EmployeeRules.EFFECT_LABELS[effect.target], "+" if effect.target == "cadence" else "−", int(effect.pct)], 15, M.GOLD, M.POPPINS_SEMI, true))
		var domains := PackedStringArray()
		for f: String in effect.families:
			domains.append(rs.family_name(f))
		var scope := "Salaire de cet employé" if effect.target == "wage" else ("Rayon de vente" if family == "commerce" else "Ligne de production")
		var condition := "Toutes les catégories" if domains.is_empty() else ", ".join(domains)
		lines.add_child(S.label("%s · %s" % [scope, condition], 12, M.SOFT, M.POPPINS, true))
		if not family.is_empty():
			var available := not bool(e.get("suspended", false)) and not EmployeeRules.is_training(e)
			var active: bool = bool(effect.active) and (available or effect.target == "wage")
			lines.add_child(S.label("Actif" if active else ("Inactif · employé indisponible" if not available else "Inactif · catégorie incompatible"), 12, UiTheme.GREEN if active else M.SOFT))
	for f: String in EmployeeRules.FAMILIES:
		list.add_child(S.label("%s · %d / 100" % [rs.family_name(f), int(e.skills.get(f, 0))], 12))
	close.grab_focus.call_deferred()


func _layout() -> void:
	if UiTheme.phone_layout():
		super()
		return
	var area := UiTheme.modal_rect(size)
	if not area.has_area():
		return
	var unit := size.x / maxf(UiTheme.window_size().x, 1)
	panel.scale = Vector2.ONE * unit / D
	panel.size = (area.size / unit).min(Vector2(580, 540)) * D
	panel.position = area.get_center() - panel.size * panel.scale * 0.5


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()
