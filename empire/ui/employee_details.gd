extends NightDialog
## Fiche d'un employé, ouverte depuis un portrait : par-dessus tout, sans quitter l'écran en cours.


func _init(card: Dictionary, rs: Ruleset) -> void:
	var e: Dictionary = card.person
	var role := "%s%s, rang %s" % ["Manager, " if EmployeeRules.is_manager(e) else "", rs.family_name(e.spec).to_lower() if EmployeeRules.is_manager(e) else rs.family_name(e.spec), e.rarity]
	super(str(e.name), role, 560.0, func(dialog: NightDialog) -> void:
		var unit := dialog.k
		var plain := card.duplicate()
		plain.erase("person")   # le portrait de la fiche n'ouvre pas une seconde fiche
		var face := EmployeePortrait.make(plain, NightKit.px(84.0, 60.0) * unit)
		face.size_flags_horizontal = SIZE_SHRINK_CENTER
		dialog.body.add_child(face)
		EmployeeSheet.fill(dialog.body, unit, card, [["Poste", str(card.get("assignment", "Libre"))]]))
	name = "EmployeeDetails"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()
