class_name EmployeeSheet
extends RefCounted
## Tout ce que le joueur sait d'un employé, dans une colonne : poste, paie, formation, âge, bonus, compétences. Sert à la fenêtre
## Employés, au marché et à la fiche ouverte depuis un portrait.


static func _rules() -> Ruleset:   # par le chemin : les suites compilent ce fichier avant les autoloads
	return (Engine.get_main_loop() as SceneTree).root.get_node("DataRegistry").ruleset


## « Agriculture, rang E » ; un manager le dit d'abord.
static func role(card: Dictionary) -> String:
	return "%s%s, rang %s" % ["Manager niveau %d, " % int(card.manager_level) if int(card.get("manager_level", 0)) > 0 else "", str(card.spec_name).to_lower() if int(card.get("manager_level", 0)) > 0 else str(card.spec_name), card.rarity]


static func wage(card: Dictionary) -> String:
	return Money.amount(EmployeeRules.wage_cents_per_day(_rules(), card.person))


## `lead` : premières lignes propres à l'écran, [[libellé, texte, couleur, pièce, complément], …].
static func fill(box: VBoxContainer, k: float, card: Dictionary, lead: Array = []) -> void:
	var rs := _rules()
	var e: Dictionary = card.person
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	box.add_child(facts)
	for part: Array in lead:
		facts.add(part[0], part[1], part[2] if part.size() > 2 else UiNight.TEXT, part[3] if part.size() > 3 else null, part[4] if part.size() > 4 else "")
	facts.add("Paie", wage(card), UiNight.TEXT, NightKit.DUCAT, "par jour")
	facts.add("Formation", "niveau %d" % int(e.get("train_level", 1)))
	facts.add("Âge", "%d ans" % int(e.age))
	var family := str(card.get("context_family", ""))
	var effects := EmployeeRules.effects(e, family)
	var bonus := str(card.get("bonus_text", ""))
	if not bonus.is_empty() or not effects.is_empty():
		box.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
		box.add_child(NightKit.heading(k, "Bonus"))
		var list := NightKit.Facts.new(k)
		list.name = "Effects"
		box.add_child(list)
		if not bonus.is_empty():
			for part: String in bonus.split(" · "):
				list.add(part.get_slice(" ", 0) + " de l’entreprise", part.get_slice(" ", 1) + Money.NBSP + "%", UiNight.GOLD_LIGHT)
		for effect: Dictionary in effects:
			var domains := PackedStringArray()
			for f: String in effect.families:
				domains.append(rs.family_name(f))
			var usable := not bool(e.get("suspended", false)) and not EmployeeRules.is_training(e)
			var works: bool = bool(effect.active) and (usable or effect.target == "wage")
			var value := list.add("%s, %s" % [effect.name, str(EmployeeRules.EFFECT_LABELS[effect.target]).to_lower()], "%s%d%s%%" % ["+" if effect.target == "cadence" else "−", int(effect.pct), Money.NBSP], UiNight.MAKE if works and not family.is_empty() else UiNight.TEXT)
			var scope := "son salaire" if effect.target == "wage" else ("le rayon où il est" if family == "commerce" else "la ligne où il est")
			var state := "" if family.is_empty() else ("Actif. " if works else ("Inactif, employé indisponible. " if not usable else "Inactif ici, autre métier. "))
			var note := NightKit.paragraph("%sAgit sur %s, %s." % [state, scope, "dans tous les métiers" if domains.is_empty() else "en " + ", ".join(domains).to_lower()], NightKit.px(13.0, 12.0) * k)
			value.get_parent().tooltip_text = note.text
			list.add_child(note)
	box.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	box.add_child(NightKit.heading(k, "Compétences", "sur 100"))
	var skills := NightKit.Facts.new(k)
	skills.name = "Skills"
	box.add_child(skills)
	var families: Array = EmployeeRules.FAMILIES.duplicate()
	families.sort_custom(func(a: String, b: String) -> bool: return int(e.skills.get(a, 0)) > int(e.skills.get(b, 0)))
	for f: String in families:
		skills.add(rs.family_name(f), str(int(e.skills.get(f, 0))), UiNight.GOLD_LIGHT if f == str(e.spec) else UiNight.TEXT)
